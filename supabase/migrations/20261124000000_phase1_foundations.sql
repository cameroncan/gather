-- Gather · Phase 1 foundations
-- Schema, planning rules, permissions (RLS) and gathering generation.
--
-- Conventions
--   * Every `date` is a local calendar date in America/Chicago; every `time` is local wall-clock
--     time. Never store a gathering as a UTC instant: 7:00 pm must stay 7:00 pm across DST.
--   * Rules live in the database (triggers + constraints) so no client can bypass them.
--     Rule violations raise SQLSTATE P0001 with a machine-readable HINT the app maps to UI.

create extension if not exists citext with schema extensions;

-- ---------------------------------------------------------------------------------------------
-- Types
-- ---------------------------------------------------------------------------------------------
create type public.gathering_kind   as enum ('activity', 'lesson', 'oneoff');
create type public.gathering_status as enum ('planned', 'cancelled', 'merged');
create type public.gathering_origin as enum ('generated', 'manual');
create type public.activity_cadence as enum ('every_week', 'building_nights');
create type public.blackout_scope   as enum ('activity', 'sunday', 'all');
create type public.person_slot      as enum ('in_charge', 'assisting');
create type public.version_status   as enum ('provisional', 'final');

-- ---------------------------------------------------------------------------------------------
-- People and organisation
-- ---------------------------------------------------------------------------------------------
-- Adults who sign in. Their email is used only for sign-in and notifications, never published.
create table public.people (
  id            uuid primary key default gen_random_uuid(),
  auth_user_id  uuid unique references auth.users (id) on delete set null,
  name          text not null check (length(trim(name)) between 1 and 80),
  email         extensions.citext not null unique,
  is_admin      boolean not null default false,
  created_at    timestamptz not null default now()
);

create table public.communities (
  id          uuid primary key default gen_random_uuid(),
  slug        text not null unique check (slug ~ '^[a-z0-9-]+$'),
  name        text not null check (length(trim(name)) between 1 and 40),
  sort        smallint not null default 0,
  has_sunday  boolean not null default false   -- youth: lessons + assignments; primary: none
);

create table public.groups (
  id                   uuid primary key default gen_random_uuid(),
  community_id         uuid not null references public.communities (id) on delete restrict,
  name                 text not null check (length(trim(name)) between 1 and 40),
  sort                 smallint not null default 0,
  active               boolean not null default true,
  split_from_group_id  uuid references public.groups (id) on delete set null,
  unique (community_id, name)
);

create table public.group_leaders (
  person_id  uuid not null references public.people (id) on delete cascade,
  group_id   uuid not null references public.groups (id) on delete cascade,
  primary key (person_id, group_id)
);
create index group_leaders_group_idx on public.group_leaders (group_id);

create table public.announcers (
  community_id  uuid not null references public.communities (id) on delete cascade,
  priority      smallint not null check (priority in (1, 2)),   -- 1 = primary, 2 = backup
  person_id     uuid not null references public.people (id) on delete cascade,
  primary key (community_id, priority),
  unique (community_id, person_id)
);

-- ---------------------------------------------------------------------------------------------
-- Places
-- ---------------------------------------------------------------------------------------------
-- Shared, public places only. A member's home is typed into the gathering (place_name +
-- private_address), never stored here.
create table public.locations (
  id           uuid primary key default gen_random_uuid(),
  name         text not null unique check (length(trim(name)) between 1 and 60),
  address      text check (address is null or length(address) <= 80),
  in_building  boolean not null default false,  -- counts as "default location" on building nights
  is_gym       boolean not null default false,  -- the one reservable location
  active       boolean not null default true,
  check (not is_gym or in_building)
);
create unique index locations_single_gym on public.locations ((true)) where is_gym;

-- ---------------------------------------------------------------------------------------------
-- Schedule settings, versioned by program year (normally effective Aug 1)
-- ---------------------------------------------------------------------------------------------
create table public.schedule_versions (
  id                   uuid primary key default gen_random_uuid(),
  label                text not null check (length(trim(label)) between 1 and 20),
  effective_from       date not null unique,
  status               public.version_status not null default 'final',
  activity_weekday     smallint not null check (activity_weekday between 1 and 6),  -- 1 = Monday … 6 = Saturday
  activity_start       time not null,
  activity_end         time not null,
  default_location_id  uuid not null references public.locations (id),
  building_nights      smallint[] not null default '{1,3}' check (building_nights <@ '{1,2,3,4,5}'::smallint[]),
  check (activity_end > activity_start)
);

create table public.community_schedules (
  schedule_version_id  uuid not null references public.schedule_versions (id) on delete cascade,
  community_id         uuid not null references public.communities (id) on delete cascade,
  activity_cadence     public.activity_cadence not null,
  sunday_lesson_start  time,
  sunday_lesson_end    time,
  digest_weekday       smallint not null default 0 check (digest_weekday between 0 and 6),  -- 0 = Sunday
  digest_time          time not null default '15:00',
  reminder_time        time not null default '08:00',
  primary key (schedule_version_id, community_id),
  check (sunday_lesson_end is null or sunday_lesson_start is null or sunday_lesson_end > sunday_lesson_start)
);

create table public.blackouts (
  id            uuid primary key default gen_random_uuid(),
  date          date not null,
  community_id  uuid references public.communities (id) on delete cascade,  -- null = whole ward
  applies_to    public.blackout_scope not null default 'all',
  reason        text not null check (length(trim(reason)) between 1 and 80)
);
create index blackouts_date_idx on public.blackouts (date);

create table public.assignment_roles (
  id        uuid primary key default gen_random_uuid(),
  group_id  uuid not null references public.groups (id) on delete cascade,
  name      text not null check (length(trim(name)) between 1 and 40),
  slots     smallint not null default 1 check (slots between 1 and 12),
  sort      smallint not null default 0,
  active    boolean not null default true,
  unique (group_id, name)
);

-- ---------------------------------------------------------------------------------------------
-- Names: typed by hand, shared across groups, scoped to the calendar year of the date they're
-- used on. Previous years' names are purged on Jan 31.
-- ---------------------------------------------------------------------------------------------
create table public.names (
  id            uuid primary key default gen_random_uuid(),
  year          smallint not null check (year between 2020 and 2100),
  display_name  text not null check (length(trim(display_name)) between 1 and 40),
  created_by    uuid references public.people (id) on delete set null,
  created_at    timestamptz not null default now()
);
create unique index names_year_display_uniq on public.names (year, lower(trim(display_name)));

-- ---------------------------------------------------------------------------------------------
-- Gatherings
-- ---------------------------------------------------------------------------------------------
create table public.gatherings (
  id                   uuid primary key default gen_random_uuid(),
  kind                 public.gathering_kind not null,
  date                 date not null,
  start_time           time,
  end_time             time,
  title                text check (title is null or length(title) <= 60),
  lesson_url           text check (lesson_url is null or lesson_url ~ '^https://'),
  location_id          uuid references public.locations (id),
  place_name           text check (place_name is null or length(place_name) <= 60),
  private_address      text check (private_address is null or length(private_address) <= 80),
  notes                text check (notes is null or length(notes) <= 2000),
  status               public.gathering_status not null default 'planned',
  merged_into_id       uuid references public.gatherings (id) on delete set null,
  origin               public.gathering_origin not null default 'manual',
  customized           boolean not null default false,   -- a person has edited a generated slot
  slot_group_id        uuid references public.groups (id) on delete cascade,
  schedule_version_id  uuid references public.schedule_versions (id) on delete set null,
  holds_gym            boolean not null default false,   -- maintained by trigger from location
  override_reason      text check (override_reason is null or length(trim(override_reason)) between 1 and 200),
  created_by           uuid references public.people (id) on delete set null,
  updated_by           uuid references public.people (id) on delete set null,
  created_at           timestamptz not null default now(),
  updated_at           timestamptz not null default now(),
  constraint one_kind_of_place    check (location_id is null or place_name is null),
  constraint address_needs_place  check (private_address is null or place_name is not null),
  constraint end_after_start      check (start_time is null or end_time is null or end_time > start_time),
  constraint generated_has_slot   check ((origin = 'generated') = (slot_group_id is not null)),
  constraint merged_has_target    check ((status = 'merged') = (merged_into_id is not null))
);
create unique index gatherings_generated_slot_uniq
  on public.gatherings (slot_group_id, kind, date) where origin = 'generated';
-- The gym is a simple one-per-day hold. The trigger gives a friendly message; this index makes
-- two simultaneous saves impossible.
create unique index gatherings_one_gym_hold_per_day
  on public.gatherings (date) where holds_gym and status = 'planned';
create index gatherings_date_idx on public.gatherings (date);

create table public.gathering_groups (
  gathering_id  uuid not null references public.gatherings (id) on delete cascade,
  group_id      uuid not null references public.groups (id) on delete cascade,
  primary key (gathering_id, group_id)
);
create index gathering_groups_group_idx on public.gathering_groups (group_id);

create table public.gathering_people (
  id            uuid primary key default gen_random_uuid(),
  gathering_id  uuid not null references public.gatherings (id) on delete cascade,
  name_id       uuid not null references public.names (id) on delete cascade,
  slot          public.person_slot not null,
  sort          smallint not null default 0,
  unique (gathering_id, name_id, slot)
);

create table public.assignments (
  id                  uuid primary key default gen_random_uuid(),
  date                date not null,
  assignment_role_id  uuid not null references public.assignment_roles (id) on delete cascade,
  name_id             uuid not null references public.names (id) on delete cascade,
  sort                smallint not null default 0,
  unique (date, assignment_role_id, name_id)
);
create index assignments_date_idx on public.assignments (date);

create table public.rule_overrides (
  id            uuid primary key default gen_random_uuid(),
  gathering_id  uuid not null references public.gatherings (id) on delete cascade,
  rule          text not null,
  reason        text not null,
  person_id     uuid references public.people (id) on delete set null,
  at            timestamptz not null default now()
);

-- ---------------------------------------------------------------------------------------------
-- Calendar helpers
-- ---------------------------------------------------------------------------------------------
create function public.local_today() returns date
language sql stable set search_path = '' as $$
  select (now() at time zone 'America/Chicago')::date
$$;

-- Building nights: the configured nth activity weekdays of the month (default 1st and 3rd).
-- On these nights Primary meets, the gym can be held, and the defaults-only rule applies.
create function public.is_building_night(p_date date) returns boolean
language sql stable set search_path = '' as $$
  select coalesce((
    select extract(dow from p_date)::int = v.activity_weekday
       and ((extract(day from p_date)::int - 1) / 7 + 1)::smallint = any (v.building_nights)
      from public.schedule_versions v
     where v.effective_from <= p_date
     order by v.effective_from desc
     limit 1
  ), false)
$$;

create function public.is_blacked_out(p_date date, p_community uuid, p_scope public.blackout_scope)
returns boolean
language sql stable set search_path = '' as $$
  select exists (
    select 1 from public.blackouts b
     where b.date = p_date
       and (b.community_id is null or b.community_id = p_community)
       and (b.applies_to = 'all' or b.applies_to = p_scope)
  )
$$;

-- Returns a warning when a gathering on a building night strays from the default time or
-- leaves the church building; null when it's fine. Used by the trigger and by the UI (RPC).
create function public.building_night_warning(
  p_date date, p_start time, p_end time, p_location uuid, p_place text
) returns text
language sql stable set search_path = '' as $$
  select case
    when not public.is_building_night(p_date) then null
    when p_place is not null
      or (p_location is not null
          and not coalesce((select l.in_building from public.locations l where l.id = p_location), false))
      then 'Building nights should stay at the church.'
    when (p_start is not null and p_start <> v.activity_start)
      or (p_end is not null and p_end <> v.activity_end)
      then format('Building nights should keep the default time (%s–%s).',
                  to_char('2000-01-01'::date + v.activity_start, 'FMHH12:MI am'),
                  to_char('2000-01-01'::date + v.activity_end, 'FMHH12:MI am'))
    else null
  end
  from (select * from public.schedule_versions
         where effective_from <= p_date
         order by effective_from desc limit 1) v
$$;

-- ---------------------------------------------------------------------------------------------
-- Identity helpers (security definer so policies can use them without recursion)
-- ---------------------------------------------------------------------------------------------
create function public.current_person_id() returns uuid
language sql stable security definer set search_path = '' as $$
  select p.id from public.people p where p.auth_user_id = (select auth.uid())
$$;

create function public.is_member() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.people p where p.auth_user_id = (select auth.uid()))
$$;

create function public.is_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select p.is_admin from public.people p where p.auth_user_id = (select auth.uid())), false)
$$;

create function public.leads_group(p_group uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.group_leaders gl
      join public.people p on p.id = gl.person_id
     where p.auth_user_id = (select auth.uid()) and gl.group_id = p_group
  )
$$;

-- Admins, any leader of a participating group, or the creator of a gathering that has no
-- groups attached yet (the moment between creating it and attaching groups).
create function public.can_edit_gathering(p_gathering uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select public.is_admin()
      or exists (select 1 from public.gathering_groups gg
                  where gg.gathering_id = p_gathering and public.leads_group(gg.group_id))
      or exists (select 1 from public.gatherings g
                  where g.id = p_gathering
                    and g.created_by = public.current_person_id()
                    and not exists (select 1 from public.gathering_groups gg where gg.gathering_id = g.id))
$$;

-- ---------------------------------------------------------------------------------------------
-- Triggers: identity linking and the admin invariant
-- ---------------------------------------------------------------------------------------------
-- A person is added by an admin (by email); when they first sign in, their auth user links up.
create function public.link_auth_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.people set auth_user_id = new.id
   where email = new.email::extensions.citext and auth_user_id is null;
  return new;
end $$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.link_auth_user();

create function public.people_link_existing_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.auth_user_id is null then
    select u.id into new.auth_user_id from auth.users u where lower(u.email) = lower(new.email::text);
  end if;
  return new;
end $$;

create trigger people_link_existing_user
  before insert or update of email on public.people
  for each row execute function public.people_link_existing_user();

create function public.keep_one_admin() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.people) and not exists (select 1 from public.people where is_admin) then
    raise exception 'At least one admin is required.' using errcode = 'P0001', hint = 'LAST_ADMIN';
  end if;
  return null;
end $$;

create trigger people_keep_one_admin
  after update or delete on public.people
  for each statement execute function public.keep_one_admin();

-- ---------------------------------------------------------------------------------------------
-- Triggers: planning rules
-- ---------------------------------------------------------------------------------------------
create function public.gathering_before_write() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_person  uuid := public.current_person_id();
  v_warning text;
  v_holder  text;
  v_rule_fields_changed boolean;
begin
  new.updated_at := now();
  if tg_op = 'INSERT' then
    new.created_by := coalesce(new.created_by, v_person);
  end if;
  new.updated_by := coalesce(v_person, new.updated_by);

  -- A generated slot edited by a person is "customized": generation and reschedules treat it
  -- as planned work, not an empty default.
  if tg_op = 'UPDATE' and new.origin = 'generated' and v_person is not null then
    new.customized := true;
  end if;

  new.holds_gym := coalesce((select l.is_gym from public.locations l where l.id = new.location_id), false);

  v_rule_fields_changed := tg_op = 'INSERT'
    or (new.date, new.start_time, new.end_time, new.location_id, new.place_name, new.status)
       is distinct from (old.date, old.start_time, old.end_time, old.location_id, old.place_name, old.status);

  if v_rule_fields_changed and new.status = 'planned' then
    -- Gym: only on building nights, one hold per day.
    if new.holds_gym then
      if not public.is_building_night(new.date) then
        raise exception 'The gym can only be held on building nights.'
          using errcode = 'P0001', hint = 'GYM_NOT_BUILDING_NIGHT';
      end if;
      select coalesce(nullif(string_agg(gr.name, ' & ' order by gr.sort), ''), 'another gathering')
        into v_holder
        from public.gatherings g
        left join public.gathering_groups gg on gg.gathering_id = g.id
        left join public.groups gr on gr.id = gg.group_id
       where g.date = new.date and g.holds_gym and g.status = 'planned' and g.id <> new.id
       group by g.id
       limit 1;
      if v_holder is not null then
        raise exception 'The gym is already held that night by %.', v_holder
          using errcode = 'P0001', hint = 'GYM_ALREADY_HELD';
      end if;
    end if;

    -- Building nights keep the default time and stay in the church, unless a reason is given.
    v_warning := public.building_night_warning(new.date, new.start_time, new.end_time, new.location_id, new.place_name);
    if v_warning is not null and new.override_reason is null then
      raise exception '%', v_warning using errcode = 'P0001', hint = 'BUILDING_NIGHT_DEFAULTS';
    end if;
    if v_warning is null then
      new.override_reason := null;
    end if;
  end if;

  return new;
end $$;

create trigger gatherings_before_write
  before insert or update on public.gatherings
  for each row execute function public.gathering_before_write();

create function public.gathering_after_write() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.override_reason is not null
     and (tg_op = 'INSERT' or new.override_reason is distinct from old.override_reason) then
    insert into public.rule_overrides (gathering_id, rule, reason, person_id)
    values (new.id, 'building_night_defaults', new.override_reason, public.current_person_id());
  end if;
  return null;
end $$;

create trigger gatherings_after_write
  after insert or update on public.gatherings
  for each row execute function public.gathering_after_write();

create function public.gathering_people_before_write() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if (select n.year from public.names n where n.id = new.name_id)
     <> (select extract(year from g.date)::int from public.gatherings g where g.id = new.gathering_id) then
    raise exception 'Use a name from the same year as the gathering.'
      using errcode = 'P0001', hint = 'NAME_YEAR_MISMATCH';
  end if;
  return new;
end $$;

create trigger gathering_people_before_write
  before insert or update on public.gathering_people
  for each row execute function public.gathering_people_before_write();

-- Filling in people marks a generated slot as customized.
create function public.gathering_people_after_write() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.gatherings set customized = true
   where id = new.gathering_id and origin = 'generated' and not customized;
  return null;
end $$;

create trigger gathering_people_after_write
  after insert or update on public.gathering_people
  for each row execute function public.gathering_people_after_write();

create function public.assignment_before_write() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_slots smallint;
begin
  if extract(isodow from new.date) <> 7 then
    raise exception 'Assignments are for Sundays.' using errcode = 'P0001', hint = 'ASSIGNMENT_NOT_SUNDAY';
  end if;
  if (select n.year from public.names n where n.id = new.name_id) <> extract(year from new.date)::int then
    raise exception 'Use a name from the same year as the assignment.'
      using errcode = 'P0001', hint = 'NAME_YEAR_MISMATCH';
  end if;
  select r.slots into v_slots from public.assignment_roles r where r.id = new.assignment_role_id;
  if (select count(*) from public.assignments a
       where a.date = new.date and a.assignment_role_id = new.assignment_role_id and a.id <> new.id) >= v_slots then
    raise exception 'All % spots for this assignment are filled.', v_slots
      using errcode = 'P0001', hint = 'ASSIGNMENT_FULL';
  end if;
  return new;
end $$;

create trigger assignments_before_write
  before insert or update on public.assignments
  for each row execute function public.assignment_before_write();

create function public.names_before_insert() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  new.display_name := trim(regexp_replace(new.display_name, '\s+', ' ', 'g'));
  new.created_by := coalesce(new.created_by, public.current_person_id());
  return new;
end $$;

create trigger names_before_insert
  before insert on public.names
  for each row execute function public.names_before_insert();

-- A new blackout clears untouched generated slots on that date. Customized ones stay so a
-- leader decides what happens to planned work.
create function public.blackout_after_insert() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.gatherings g
   where g.origin = 'generated' and not g.customized and g.date = new.date
     and (new.applies_to = 'all'
          or (new.applies_to = 'activity' and g.kind = 'activity')
          or (new.applies_to = 'sunday' and g.kind = 'lesson'))
     and (new.community_id is null
          or exists (select 1 from public.groups gr
                      where gr.id = g.slot_group_id and gr.community_id = new.community_id));
  return null;
end $$;

create trigger blackouts_after_insert
  after insert on public.blackouts
  for each row execute function public.blackout_after_insert();

-- ---------------------------------------------------------------------------------------------
-- Generation
-- ---------------------------------------------------------------------------------------------
-- When the horizon reaches a program year (Aug 1) with no settings yet, copy the latest
-- settings as a provisional version so planning can continue; an admin confirms it later.
create function public.ensure_program_years(p_until date) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_start  date;
  v_latest public.schedule_versions;
  v_new_id uuid;
begin
  v_start := make_date(extract(year from p_until)::int
                       - case when extract(month from p_until) < 8 then 1 else 0 end, 8, 1);
  if exists (select 1 from public.schedule_versions where effective_from >= v_start) then
    return;
  end if;
  select * into v_latest from public.schedule_versions
   where effective_from < v_start order by effective_from desc limit 1;
  if not found then
    return;
  end if;

  insert into public.schedule_versions
    (label, effective_from, status, activity_weekday, activity_start, activity_end,
     default_location_id, building_nights)
  values
    (format('%s–%s', extract(year from v_start)::int, right((extract(year from v_start)::int + 1)::text, 2)),
     v_start, 'provisional', v_latest.activity_weekday, v_latest.activity_start, v_latest.activity_end,
     v_latest.default_location_id, v_latest.building_nights)
  returning id into v_new_id;

  insert into public.community_schedules
    (schedule_version_id, community_id, activity_cadence, sunday_lesson_start, sunday_lesson_end,
     digest_weekday, digest_time, reminder_time)
  select v_new_id, cs.community_id, cs.activity_cadence, cs.sunday_lesson_start, cs.sunday_lesson_end,
         cs.digest_weekday, cs.digest_time, cs.reminder_time
    from public.community_schedules cs
   where cs.schedule_version_id = v_latest.id;
end $$;

-- Fills every active group's calendar with default slots: an activity on each of its
-- community's activity nights, and a lesson each Sunday where the community has Sundays.
-- Idempotent: existing slots (edited or not) are left alone. Returns the number created.
create function public.generate_gatherings(p_from date, p_to date) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  d         date;
  v         public.schedule_versions;
  cs        record;
  g         record;
  v_new_id  uuid;
  v_created integer := 0;
begin
  perform public.ensure_program_years(p_to);

  for d in select generate_series(p_from, p_to, interval '1 day')::date loop
    select * into v from public.schedule_versions
     where effective_from <= d order by effective_from desc limit 1;
    continue when not found;

    for cs in
      select s.community_id, c.has_sunday, s.activity_cadence, s.sunday_lesson_start, s.sunday_lesson_end
        from public.community_schedules s
        join public.communities c on c.id = s.community_id
       where s.schedule_version_id = v.id
    loop
      -- Activity nights
      if extract(dow from d)::int = v.activity_weekday
         and (cs.activity_cadence = 'every_week' or public.is_building_night(d))
         and not public.is_blacked_out(d, cs.community_id, 'activity') then
        for g in select gr.id from public.groups gr where gr.community_id = cs.community_id and gr.active loop
          v_new_id := null;
          insert into public.gatherings
            (kind, date, start_time, end_time, location_id, origin, slot_group_id, schedule_version_id)
          values
            ('activity', d, v.activity_start, v.activity_end, v.default_location_id, 'generated', g.id, v.id)
          on conflict (slot_group_id, kind, date) where origin = 'generated' do nothing
          returning id into v_new_id;
          if v_new_id is not null then
            insert into public.gathering_groups (gathering_id, group_id) values (v_new_id, g.id);
            v_created := v_created + 1;
          end if;
        end loop;
      end if;

      -- Sunday lessons
      if extract(dow from d)::int = 0 and cs.has_sunday
         and not public.is_blacked_out(d, cs.community_id, 'sunday') then
        for g in select gr.id from public.groups gr where gr.community_id = cs.community_id and gr.active loop
          v_new_id := null;
          insert into public.gatherings
            (kind, date, start_time, end_time, location_id, origin, slot_group_id, schedule_version_id)
          values
            ('lesson', d, cs.sunday_lesson_start, cs.sunday_lesson_end, v.default_location_id, 'generated', g.id, v.id)
          on conflict (slot_group_id, kind, date) where origin = 'generated' do nothing
          returning id into v_new_id;
          if v_new_id is not null then
            insert into public.gathering_groups (gathering_id, group_id) values (v_new_id, g.id);
            v_created := v_created + 1;
          end if;
        end loop;
      end if;
    end loop;
  end loop;

  return v_created;
end $$;

-- Admin button: "Fill in the next 90 days now".
create function public.admin_generate_gatherings() returns integer
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can do this.' using errcode = '42501';
  end if;
  return public.generate_gatherings(public.local_today(), public.local_today() + 90);
end $$;

-- Nightly housekeeping: keep the 90-day horizon filled, clear home addresses 7 days after the
-- gathering, and purge last year's names from Jan 31.
create function public.run_nightly() returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_today date := public.local_today();
begin
  perform public.generate_gatherings(v_today, v_today + 90);

  update public.gatherings set private_address = null
   where private_address is not null and date < v_today - 7;

  if v_today >= make_date(extract(year from v_today)::int, 1, 31) then
    delete from public.names where year < extract(year from v_today)::int;
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------
-- Directory: lets leaders see each other's names without seeing email addresses.
-- ---------------------------------------------------------------------------------------------
create view public.people_directory with (security_invoker = false) as
  select p.id, p.name from public.people p where public.is_member();

-- ---------------------------------------------------------------------------------------------
-- Row-level security
-- ---------------------------------------------------------------------------------------------
alter table public.people               enable row level security;
alter table public.communities          enable row level security;
alter table public.groups               enable row level security;
alter table public.group_leaders        enable row level security;
alter table public.announcers           enable row level security;
alter table public.locations            enable row level security;
alter table public.schedule_versions    enable row level security;
alter table public.community_schedules  enable row level security;
alter table public.blackouts            enable row level security;
alter table public.assignment_roles     enable row level security;
alter table public.names                enable row level security;
alter table public.gatherings           enable row level security;
alter table public.gathering_groups     enable row level security;
alter table public.gathering_people     enable row level security;
alter table public.assignments          enable row level security;
alter table public.rule_overrides       enable row level security;

-- People: admins manage everyone; each person can read their own row.
create policy people_select on public.people for select to authenticated
  using (public.is_admin() or auth_user_id = (select auth.uid()));
create policy people_admin_insert on public.people for insert to authenticated with check (public.is_admin());
create policy people_admin_update on public.people for update to authenticated using (public.is_admin()) with check (public.is_admin());
create policy people_admin_delete on public.people for delete to authenticated using (public.is_admin());

-- Settings tables: every member reads; admins write.
do $$
declare t text;
begin
  foreach t in array array['communities', 'groups', 'group_leaders', 'announcers', 'locations',
                           'schedule_versions', 'community_schedules', 'blackouts']
  loop
    execute format('create policy %1$s_member_select on public.%1$s for select to authenticated using (public.is_member())', t);
    execute format('create policy %1$s_admin_insert on public.%1$s for insert to authenticated with check (public.is_admin())', t);
    execute format('create policy %1$s_admin_update on public.%1$s for update to authenticated using (public.is_admin()) with check (public.is_admin())', t);
    execute format('create policy %1$s_admin_delete on public.%1$s for delete to authenticated using (public.is_admin())', t);
  end loop;
end $$;

-- Assignment roles: admins, or the leaders of that group, can customize them.
create policy assignment_roles_select on public.assignment_roles for select to authenticated using (public.is_member());
create policy assignment_roles_write on public.assignment_roles for all to authenticated
  using (public.is_admin() or public.leads_group(group_id))
  with check (public.is_admin() or public.leads_group(group_id));

-- Names: any member reads and adds; admins fix or merge.
create policy names_select on public.names for select to authenticated using (public.is_member());
create policy names_insert on public.names for insert to authenticated with check (public.is_member());
create policy names_admin_update on public.names for update to authenticated using (public.is_admin()) with check (public.is_admin());
create policy names_admin_delete on public.names for delete to authenticated using (public.is_admin());

-- Gatherings: any member reads (needed for combined events and gym holders); leaders write
-- their own groups' gatherings; any leader may create a new one.
create policy gatherings_select on public.gatherings for select to authenticated using (public.is_member());
create policy gatherings_insert on public.gatherings for insert to authenticated
  with check (public.is_admin()
              or exists (select 1 from public.group_leaders gl where gl.person_id = public.current_person_id()));
create policy gatherings_update on public.gatherings for update to authenticated
  using (public.can_edit_gathering(id)) with check (public.can_edit_gathering(id));
create policy gatherings_delete on public.gatherings for delete to authenticated
  using (public.can_edit_gathering(id));

-- Gathering groups: whoever can edit the gathering can attach or detach groups, but the first
-- group attached must be one they lead (or they're an admin).
create policy gathering_groups_select on public.gathering_groups for select to authenticated using (public.is_member());
create policy gathering_groups_insert on public.gathering_groups for insert to authenticated
  with check (public.can_edit_gathering(gathering_id)
              and (public.is_admin()
                   or public.leads_group(group_id)
                   or exists (select 1 from public.gathering_groups gg where gg.gathering_id = gathering_groups.gathering_id)));
create policy gathering_groups_delete on public.gathering_groups for delete to authenticated
  using (public.can_edit_gathering(gathering_id));

create policy gathering_people_select on public.gathering_people for select to authenticated using (public.is_member());
create policy gathering_people_write on public.gathering_people for all to authenticated
  using (public.can_edit_gathering(gathering_id)) with check (public.can_edit_gathering(gathering_id));

create policy assignments_select on public.assignments for select to authenticated using (public.is_member());
create policy assignments_write on public.assignments for all to authenticated
  using (public.is_admin() or public.leads_group((select r.group_id from public.assignment_roles r where r.id = assignment_role_id)))
  with check (public.is_admin() or public.leads_group((select r.group_id from public.assignment_roles r where r.id = assignment_role_id)));

-- Overrides are written only by the trigger; members read them (shown to admins and announcers).
create policy rule_overrides_select on public.rule_overrides for select to authenticated using (public.is_member());

-- ---------------------------------------------------------------------------------------------
-- Grants (explicit; never rely on platform defaults). Nothing is exposed to signed-out users.
-- ---------------------------------------------------------------------------------------------
revoke all on all tables in schema public from anon;
revoke all on all functions in schema public from public, anon;
grant usage on schema public to authenticated;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant select on public.people_directory to authenticated;

grant execute on function
  public.local_today(),
  public.is_building_night(date),
  public.is_blacked_out(date, uuid, public.blackout_scope),
  public.building_night_warning(date, time, time, uuid, text),
  public.current_person_id(),
  public.is_member(),
  public.is_admin(),
  public.leads_group(uuid),
  public.can_edit_gathering(uuid),
  public.admin_generate_gatherings()
to authenticated;

-- Internal only (cron, triggers, admin wrapper)
revoke execute on function
  public.generate_gatherings(date, date),
  public.ensure_program_years(date),
  public.run_nightly()
from authenticated;
