-- Gather · Phase 2: announcements
--
-- Each community gets one WhatsApp announcement per day at most (docs/ARCHITECTURE.md §8):
--   * a weekly digest (default Sunday 3:00 pm) covering the next seven days, every week, even
--     when a group has nothing on ("No activity this week");
--   * a day-before reminder (default 8:00 am) when the community has something the next day,
--     except on the digest's own day, since the digest covers tomorrow;
--   * an update a leader asks for after a late change.
--
-- The database decides *when* an announcement is due and who to tell; the app builds the text
-- when the announcer taps Send (so late edits are included) and records what was sent.
--
-- Every 5 minutes announce_tick():
--   1. creates the digest and reminder rows that have come due,
--   2. tells the community's announcer (email, through the notifications outbox),
--   3. tells the backup if it still hasn't gone out 90 minutes later (3 hours for a digest),
--   4. marks announcements whose dates have passed as missed.
-- The send-notifications Edge Function delivers the outbox.

create type public.announcement_type   as enum ('digest', 'reminder', 'update');
create type public.announcement_status as enum
  ('pending', 'notified_primary', 'notified_backup', 'sent', 'skipped', 'missed');

create table public.announcements (
  id                   uuid primary key default gen_random_uuid(),
  community_id         uuid not null references public.communities (id) on delete cascade,
  type                 public.announcement_type not null,
  covers_from          date not null,
  covers_to            date not null,
  due_at               timestamptz not null default now(),
  status               public.announcement_status not null default 'pending',
  note                 text check (note is null or length(trim(note)) between 1 and 200),  -- update: what changed
  requested_by         uuid references public.people (id) on delete set null,
  notified_primary_at  timestamptz,
  notified_backup_at   timestamptz,
  sent_at              timestamptz,
  sent_by              uuid references public.people (id) on delete set null,
  sent_via             text check (sent_via in ('wa_link', 'copy')),
  snapshot_text        text,    -- exactly what was sent
  snapshot_data        jsonb,   -- what it was built from; later messages compare against it (🔄 / ❌)
  created_at           timestamptz not null default now(),
  check (covers_to >= covers_from),
  check ((status = 'sent') = (sent_at is not null))
);
create unique index announcements_scheduled_uniq
  on public.announcements (community_id, type, covers_from) where type <> 'update';
create index announcements_open_idx
  on public.announcements (due_at) where status in ('pending', 'notified_primary', 'notified_backup');

-- Outbox for emails to announcers (and, later, push). Only the server reads it.
create table public.notifications (
  id               bigint generated always as identity primary key,
  person_id        uuid not null references public.people (id) on delete cascade,
  announcement_id  uuid references public.announcements (id) on delete cascade,
  subject          text not null,
  body             text not null,
  url              text,
  created_at       timestamptz not null default now(),
  sent_at          timestamptz,
  attempts         smallint not null default 0,
  last_error       text
);
create index notifications_unsent_idx on public.notifications (id) where sent_at is null;

alter table public.announcements enable row level security;
alter table public.notifications enable row level security;
-- Every member can see announcements (leaders check their group's part). Changes go through the
-- functions below. Notifications have no policies: only the server reads them.
create policy announcements_select on public.announcements for select to authenticated using (public.is_member());

-- ---------------------------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------------------------
-- The community's settings in force on a date (from that date's program year).
create function public.community_schedule_on(p_date date, p_community uuid)
returns public.community_schedules
language sql stable set search_path = '' as $$
  select cs.*
    from public.community_schedules cs
    join public.schedule_versions v on v.id = cs.schedule_version_id
   where cs.community_id = p_community and v.effective_from <= p_date
   order by v.effective_from desc
   limit 1
$$;

-- Does the community have anything on (or anything cancelled) that day?
create function public.community_has_gatherings(p_community uuid, p_date date) returns boolean
language sql stable set search_path = '' as $$
  select exists (
    select 1
      from public.gatherings g
      join public.gathering_groups gg on gg.gathering_id = g.id
      join public.groups gr on gr.id = gg.group_id
     where g.date = p_date and g.status in ('planned', 'cancelled') and gr.community_id = p_community
  )
$$;

-- Admins, and the community's announcers, can send, skip and undo.
create function public.can_announce(p_community uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select public.is_admin()
      or exists (select 1 from public.announcers a
                  where a.community_id = p_community and a.person_id = public.current_person_id())
$$;

create function public.app_url() returns text
language sql stable security definer set search_path = '' as $$
  select rtrim(decrypted_secret, '/') from vault.decrypted_secrets where name = 'gather_app_url'
$$;

-- "Youth weekly announcement (week of Nov 30)" / "Youth reminder for Wed, Dec 2" / "Youth update"
create function public.announcement_label(p_announcement uuid) returns text
language sql stable set search_path = '' as $$
  select c.name || ' ' || case a.type
           when 'digest'   then 'weekly announcement (week of ' || to_char(a.covers_from, 'FMMon FMDD') || ')'
           when 'reminder' then 'reminder for ' || to_char(a.covers_from, 'Dy, FMMon FMDD')
           else 'update'
         end
    from public.announcements a join public.communities c on c.id = a.community_id
   where a.id = p_announcement
$$;

-- Puts an email to one person in the outbox.
create function public.queue_announcement_notice(p_announcement uuid, p_person uuid, p_escalation boolean)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_label  text := public.announcement_label(p_announcement);
  v_url    text := public.app_url() || '/a/' || p_announcement;
  v_name   text;
  v_first  text;
begin
  select split_part(p.name, ' ', 1) into v_name from public.people p where p.id = p_person;
  if p_escalation then
    select p.name into v_first
      from public.announcements a
      join public.announcers an on an.community_id = a.community_id and an.priority = 1
      join public.people p on p.id = an.person_id
     where a.id = p_announcement;
  end if;
  insert into public.notifications (person_id, announcement_id, subject, body, url)
  values (
    p_person, p_announcement,
    case when p_escalation then 'Still to send: ' || v_label
         else upper(left(v_label, 1)) || substr(v_label, 2) || ' is ready to send' end,
    'Hi ' || coalesce(v_name, 'there') || ',' || E'\n\n'
      || case when p_escalation
              then coalesce(v_first, 'The announcer') || ' hasn''t posted the ' || v_label
                   || ' yet. Could you post it?'
              else 'The ' || v_label || ' is ready.' end
      || E'\n\n' || 'Open it, check it, and tap Send in WhatsApp:' || E'\n'
      || coalesce(v_url, 'Open Gather → Announcements.')
      || E'\n\n' || '— Gather',
    v_url);
end $$;

-- Tells the announcer an announcement is ready: the first announcer, or the backup when there is
-- no first, or every admin when the community has no announcer at all.
create function public.notify_announcement(p_announcement uuid, p_now timestamptz default now())
returns void
language plpgsql security definer set search_path = '' as $$
declare
  a        public.announcements;
  v_first  uuid;
  v_backup uuid;
  v_admin  uuid;
begin
  select * into a from public.announcements where id = p_announcement for update;
  if a.status <> 'pending' then return; end if;
  select person_id into v_first  from public.announcers where community_id = a.community_id and priority = 1;
  select person_id into v_backup from public.announcers where community_id = a.community_id and priority = 2;

  if v_first is not null then
    perform public.queue_announcement_notice(a.id, v_first, false);
    update public.announcements set status = 'notified_primary', notified_primary_at = p_now where id = a.id;
  elsif v_backup is not null then
    perform public.queue_announcement_notice(a.id, v_backup, false);
    update public.announcements set status = 'notified_backup', notified_backup_at = p_now where id = a.id;
  else
    for v_admin in select id from public.people where is_admin order by name loop
      perform public.queue_announcement_notice(a.id, v_admin, false);
    end loop;
    update public.announcements set status = 'notified_backup', notified_backup_at = p_now where id = a.id;
  end if;
end $$;

-- Asks the send-notifications Edge Function to deliver the outbox. Does nothing until its address
-- and secret are in Vault (docs/SETUP.md); queued emails wait until then.
create function public.request_notification_send() returns bigint
language plpgsql security definer set search_path = '' as $$
declare
  v_url    text;
  v_secret text;
begin
  select decrypted_secret into v_url from vault.decrypted_secrets where name = 'gather_project_url';
  select decrypted_secret into v_secret from vault.decrypted_secrets where name = 'gather_notify_secret';
  if v_url is null or v_secret is null then return null; end if;
  return net.http_post(
    url := rtrim(v_url, '/') || '/functions/v1/send-notifications',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-notify-secret', v_secret),
    body := '{}'::jsonb,
    timeout_milliseconds := 60000);
end $$;

-- ---------------------------------------------------------------------------------------------
-- The scheduler (every 5 minutes). p_now is only for tests.
-- ---------------------------------------------------------------------------------------------
create function public.announce_tick(p_now timestamptz default now()) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_local    timestamp := p_now at time zone 'America/Chicago';
  v_today    date := v_local::date;
  v_time     time := v_local::time;
  v_dow      int := extract(dow from v_local)::int;
  c          record;
  cs         public.community_schedules;
  a          record;
  v_backup   uuid;
  v_created  int := 0;
  v_notified int := 0;
  v_escalated int := 0;
  v_missed   int := 0;
  v_n        int;
begin
  for c in select id from public.communities order by sort loop
    cs := public.community_schedule_on(v_today, c.id);
    continue when cs.community_id is null;

    if v_dow = cs.digest_weekday and v_time >= cs.digest_time then
      insert into public.announcements (community_id, type, covers_from, covers_to, due_at)
      values (c.id, 'digest', v_today + 1, v_today + 7,
              (v_today + cs.digest_time) at time zone 'America/Chicago')
      on conflict (community_id, type, covers_from) where type <> 'update' do nothing;
      get diagnostics v_n = row_count;
      v_created := v_created + v_n;
    end if;

    if v_dow <> cs.digest_weekday and v_time >= cs.reminder_time
       and public.community_has_gatherings(c.id, v_today + 1) then
      insert into public.announcements (community_id, type, covers_from, covers_to, due_at)
      values (c.id, 'reminder', v_today + 1, v_today + 1,
              (v_today + cs.reminder_time) at time zone 'America/Chicago')
      on conflict (community_id, type, covers_from) where type <> 'update' do nothing;
      get diagnostics v_n = row_count;
      v_created := v_created + v_n;
    end if;
  end loop;

  -- Too late to be useful: every day it covers has passed.
  update public.announcements set status = 'missed'
   where status in ('pending', 'notified_primary', 'notified_backup') and covers_to < v_today;
  get diagnostics v_missed = row_count;

  for a in select id from public.announcements
            where status = 'pending' and due_at <= p_now order by due_at loop
    perform public.notify_announcement(a.id, p_now);
    v_notified := v_notified + 1;
  end loop;

  for a in select an.id, an.community_id, ap.person_id as first_person
             from public.announcements an
             left join public.announcers ap on ap.community_id = an.community_id and ap.priority = 1
            where an.status = 'notified_primary'
              and p_now >= an.notified_primary_at
                           + case an.type when 'digest' then interval '3 hours' else interval '90 minutes' end
  loop
    select person_id into v_backup from public.announcers where community_id = a.community_id and priority = 2;
    continue when v_backup is null or v_backup = a.first_person;
    perform public.queue_announcement_notice(a.id, v_backup, true);
    update public.announcements set status = 'notified_backup', notified_backup_at = p_now where id = a.id;
    v_escalated := v_escalated + 1;
  end loop;

  if exists (select 1 from public.notifications where sent_at is null and attempts < 5) then
    perform public.request_notification_send();
  end if;

  return jsonb_build_object('created', v_created, 'notified', v_notified,
                            'escalated', v_escalated, 'missed', v_missed);
end $$;

-- ---------------------------------------------------------------------------------------------
-- What the app builds a message from: everything on (or cancelled) for the community's groups in
-- the date range, their assignments, and no-meeting dates. Includes home addresses, which may
-- appear in WhatsApp messages only.
-- ---------------------------------------------------------------------------------------------
create function public.announcement_data(p_community uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_member() then
    raise exception 'Sign in to see announcements.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'community', (select jsonb_build_object('id', c.id, 'name', c.name, 'has_sunday', c.has_sunday)
                    from public.communities c where c.id = p_community),
    'from', p_from,
    'to', p_to,
    'groups', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name) order by g.sort, g.name)
                          from public.groups g where g.community_id = p_community and g.active), '[]'::jsonb),
    'items', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', g.id, 'kind', g.kind, 'date', g.date,
               'start', to_char(g.start_time, 'HH24:MI'), 'end', to_char(g.end_time, 'HH24:MI'),
               'title', g.title, 'lesson_url', g.lesson_url, 'status', g.status,
               'place', coalesce(l.name, g.place_name),
               -- Everyone knows where the church is; other places get their address
               'address', case when l.id is not null then (case when l.in_building then null else l.address end)
                               else g.private_address end,
               'notes', g.notes,
               'people', coalesce((select jsonb_agg(n.display_name order by gp.sort, n.display_name)
                                     from public.gathering_people gp join public.names n on n.id = gp.name_id
                                    where gp.gathering_id = g.id), '[]'::jsonb),
               'groups', (select jsonb_agg(gg.group_id) from public.gathering_groups gg where gg.gathering_id = g.id))
             order by g.date, g.start_time nulls first, g.created_at)
        from public.gatherings g
        left join public.locations l on l.id = g.location_id
       where g.date between p_from and p_to
         and g.status in ('planned', 'cancelled')
         and exists (select 1 from public.gathering_groups gg join public.groups gr on gr.id = gg.group_id
                      where gg.gathering_id = g.id and gr.community_id = p_community)), '[]'::jsonb),
    'assignments', coalesce((
      select jsonb_agg(jsonb_build_object('date', x.date, 'group', r.group_id, 'role', r.name, 'names', x.names)
                       order by x.date, r.sort, r.name)
        from (select a.date, a.assignment_role_id,
                     jsonb_agg(n.display_name order by a.sort, n.display_name) as names
                from public.assignments a join public.names n on n.id = a.name_id
               where a.date between p_from and p_to
               group by a.date, a.assignment_role_id) x
        join public.assignment_roles r on r.id = x.assignment_role_id
        join public.groups gr on gr.id = r.group_id
       where gr.community_id = p_community and r.active), '[]'::jsonb),
    'blackouts', coalesce((
      select jsonb_agg(jsonb_build_object('date', b.date, 'reason', b.reason, 'applies_to', b.applies_to)
                       order by b.date)
        from public.blackouts b
       where b.date between p_from and p_to
         and (b.community_id is null or b.community_id = p_community)), '[]'::jsonb)
  );
end $$;

-- ---------------------------------------------------------------------------------------------
-- Actions from the send page
-- ---------------------------------------------------------------------------------------------
create function public.record_announcement_sent(p_id uuid, p_text text, p_data jsonb, p_via text)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_community uuid;
begin
  select community_id into v_community from public.announcements where id = p_id;
  if v_community is null then
    raise exception 'That announcement doesn''t exist.' using errcode = 'P0002';
  end if;
  if not public.can_announce(v_community) then
    raise exception 'Only this community''s announcers can send it.' using errcode = '42501';
  end if;
  update public.announcements
     set status = 'sent', sent_at = now(), sent_by = public.current_person_id(), sent_via = p_via,
         snapshot_text = p_text, snapshot_data = p_data
   where id = p_id;
  -- Nobody needs a nudge any more
  delete from public.notifications where announcement_id = p_id and sent_at is null;
end $$;

-- "I didn't send it after all": back to waiting, as it was.
create function public.undo_announcement_sent(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  a public.announcements;
begin
  select * into a from public.announcements where id = p_id;
  if a.id is null or not public.can_announce(a.community_id) then
    raise exception 'Only this community''s announcers can change it.' using errcode = '42501';
  end if;
  update public.announcements
     set status = case when a.notified_backup_at is not null then 'notified_backup'
                       when a.notified_primary_at is not null then 'notified_primary'
                       else 'pending' end::public.announcement_status,
         sent_at = null, sent_by = null, sent_via = null, snapshot_text = null, snapshot_data = null
   where id = p_id and status = 'sent';
end $$;

-- "Don't send this one" (e.g. it was announced in person).
create function public.skip_announcement(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  a public.announcements;
begin
  select * into a from public.announcements where id = p_id;
  if a.id is null or not public.can_announce(a.community_id) then
    raise exception 'Only this community''s announcers can change it.' using errcode = '42501';
  end if;
  if a.status = 'sent' then
    raise exception 'It''s already been sent.' using errcode = 'P0001', hint = 'ALREADY_SENT';
  end if;
  update public.announcements set status = 'skipped' where id = p_id;
  delete from public.notifications where announcement_id = p_id and sent_at is null;
end $$;

-- A leader made a late change and wants it announced. Covers today through the given date.
create function public.request_update(p_community uuid, p_to date, p_note text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid;
begin
  if not (public.can_announce(p_community)
          or exists (select 1 from public.group_leaders gl join public.groups g on g.id = gl.group_id
                      where gl.person_id = public.current_person_id() and g.community_id = p_community)) then
    raise exception 'Only this community''s leaders can ask for an update.' using errcode = '42501';
  end if;
  if p_to < public.local_today() or p_to > public.local_today() + 7 then
    raise exception 'Updates are for the coming week.' using errcode = 'P0001', hint = 'UPDATE_RANGE';
  end if;
  insert into public.announcements (community_id, type, covers_from, covers_to, note, requested_by)
  values (p_community, 'update', public.local_today(), p_to, nullif(trim(p_note), ''), public.current_person_id())
  returning id into v_id;
  perform public.notify_announcement(v_id);
  perform public.request_notification_send();
  return v_id;
end $$;

-- ---------------------------------------------------------------------------------------------
-- Outbox delivery (the send-notifications Edge Function, as service_role)
-- ---------------------------------------------------------------------------------------------
create function public.claim_notifications(p_limit integer default 25)
returns table (id bigint, email text, name text, subject text, body text, url text)
language sql security definer set search_path = '' as $$
  with picked as (
    select n.id from public.notifications n
     where n.sent_at is null and n.attempts < 5
     order by n.id
     limit p_limit
     for update skip locked
  )
  update public.notifications n set attempts = n.attempts + 1
    from picked, public.people p
   where n.id = picked.id and p.id = n.person_id
  returning n.id, p.email::text, p.name, n.subject, n.body, n.url
$$;

create function public.finish_notification(p_id bigint, p_error text default null) returns void
language sql security definer set search_path = '' as $$
  update public.notifications
     set sent_at = case when p_error is null then now() end,
         last_error = p_error
   where id = p_id
$$;

-- ---------------------------------------------------------------------------------------------
-- Permissions
-- ---------------------------------------------------------------------------------------------
revoke execute on function
  public.community_schedule_on(date, uuid),
  public.community_has_gatherings(uuid, date),
  public.app_url(),
  public.announcement_label(uuid),
  public.queue_announcement_notice(uuid, uuid, boolean),
  public.notify_announcement(uuid, timestamptz),
  public.request_notification_send(),
  public.announce_tick(timestamptz),
  public.claim_notifications(integer),
  public.finish_notification(bigint, text)
from public, anon, authenticated;

revoke execute on function
  public.can_announce(uuid),
  public.announcement_data(uuid, date, date),
  public.record_announcement_sent(uuid, text, jsonb, text),
  public.undo_announcement_sent(uuid),
  public.skip_announcement(uuid),
  public.request_update(uuid, date, text)
from public, anon;
grant execute on function
  public.can_announce(uuid),
  public.announcement_data(uuid, date, date),
  public.record_announcement_sent(uuid, text, jsonb, text),
  public.undo_announcement_sent(uuid),
  public.skip_announcement(uuid),
  public.request_update(uuid, date, text)
to authenticated;

grant execute on function public.claim_notifications(integer), public.finish_notification(bigint, text)
to service_role;

revoke all on public.notifications from anon, authenticated;
revoke insert, update, delete on public.announcements from anon, authenticated;

select cron.schedule('gather-announce', '*/5 * * * *', $$select public.announce_tick()$$);
