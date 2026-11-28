-- Gather · Phase 4, part 2: planned work moves with the activity night
--
-- When a program-year change leaves a leader's planned activity without a night (e.g. activities
-- move from Wednesday to Tuesday), it moves with the night instead of blocking the change:
--   * weekly activities: to the new night in the same week (Sunday–Saturday);
--   * building-night activities (Primary): to the same position in the month (1st → 1st);
--   * title, people and notes come along; the time and place follow the new defaults unless the
--     leader had set their own;
--   * a gym hold that no longer lands on a building night (or meets another hold) is given up;
--   * groups combined into it move with it.
-- A move that can't happen (no night that week, already past, into another year, or onto a night the
-- group has already planned) still refuses the change and names it. Leaders get an email listing
-- what moved. Sundays and one-off events never move.

/** Where a planned activity goes when its night moves, or null when there's nowhere. */
create function public.move_target(p_date date, p_group uuid) returns date
language plpgsql stable security definer set search_path = '' as $$
declare
  v_weekday smallint;
  v_cadence public.activity_cadence;
  v_target  date;
  v_first   date;
  v_nth     integer;
begin
  select v.activity_weekday, cs.activity_cadence into v_weekday, v_cadence
    from public.groups gr
    cross join lateral (select sv.* from public.schedule_versions sv
                         where sv.effective_from <= p_date order by sv.effective_from desc limit 1) v
    join public.community_schedules cs on cs.schedule_version_id = v.id and cs.community_id = gr.community_id
   where gr.id = p_group;
  if v_weekday is null then
    return null;
  end if;

  if v_cadence = 'every_week' then
    v_target := p_date - extract(dow from p_date)::int + v_weekday;            -- same Sun–Sat week
  else
    v_nth := (extract(day from p_date)::int - 1) / 7;                          -- 0 = 1st, 1 = 2nd, …
    v_first := date_trunc('month', p_date)::date;
    v_first := v_first + ((v_weekday - extract(dow from v_first)::int + 7) % 7);
    v_target := v_first + v_nth * 7;
    if extract(month from v_target) <> extract(month from p_date) then
      return null;                                                             -- no 5th Tuesday
    end if;
  end if;

  if extract(year from v_target) <> extract(year from p_date)                  -- names belong to a year
     or not exists (select 1 from public.slot_defaults(v_target, p_group, 'activity')) then
    return null;
  end if;
  return v_target;
end $$;
revoke all on function public.move_target(date, uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------- reapply, now moving plans
create or replace function public.reapply_schedule(p_report_conflicts boolean default false) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_today     date := public.local_today();
  v_until     date;
  v_conflicts jsonb;
  v_first     jsonb;
  v_removed   integer;
  v_changed   integer;
  v_added     integer;
  v_moved     jsonb := '[]'::jsonb;
  v_released  jsonb := '[]'::jsonb;
  rec         record;
  v_new       record;
  v_old       record;
  v_start     time;
  v_end       time;
  v_loc       uuid;
  v_reason    text;
  v_gym_gone  boolean;
begin
  select greatest(v_today + 90, coalesce(max(g.date), v_today)) into v_until
    from public.gatherings g where g.origin = 'generated';

  -- The settings as they were before this change (save_program_year keeps a copy; otherwise the
  -- current ones stand in, and a moved plan simply keeps its own time and place)
  if to_regclass('pg_temp.reapply_old_versions') is null then
    create temp table reapply_old_versions on commit drop as select * from public.schedule_versions;
  end if;

  drop table if exists pg_temp.reapply_slots;
  create temp table reapply_slots on commit drop as
  select g.id, g.date, g.kind, g.status, g.title, g.holds_gym, g.slot_group_id,
         g.start_time, g.end_time, g.location_id, g.place_name, g.override_reason,
         public.slot_is_planned(g.id) as planned_by_leader,
         gr.community_id,
         d.start_time as d_start, d.end_time as d_end, d.location_id as d_location,
         d.schedule_version_id as d_version
    from public.gatherings g
    join public.groups gr on gr.id = g.slot_group_id
    left join lateral public.slot_defaults(g.date, g.slot_group_id, g.kind) d on true
   where g.origin = 'generated' and g.kind in ('activity', 'lesson')
     and g.date between v_today and v_until;

  -- Planned activities whose night is gone, and where each would go
  drop table if exists pg_temp.reapply_moves;
  create temp table reapply_moves on commit drop as
  select r.id, r.slot_group_id, r.date as from_date, public.move_target(r.date, r.slot_group_id) as to_date
    from reapply_slots r
   where r.kind = 'activity' and r.status = 'planned' and r.planned_by_leader and r.d_version is null
     and not public.is_blacked_out(r.date, r.community_id, 'activity');

  -- … unless that's in the past, or the group (or a group combined into it) already planned that night
  update reapply_moves m set to_date = null
   where m.to_date is not null
     and (m.to_date < v_today
          or exists (select 1 from reapply_moves m2
                      where m2.slot_group_id = m.slot_group_id and m2.to_date = m.to_date and m2.id <> m.id)
          or exists (select 1 from public.gatherings o
                      where o.origin = 'generated' and o.kind = 'activity' and o.date = m.to_date
                        and o.id <> m.id and o.merged_into_id is distinct from m.id
                        and public.slot_is_planned(o.id) and o.status <> 'merged'
                        and (o.slot_group_id = m.slot_group_id
                             or o.slot_group_id in (select c.slot_group_id from public.gatherings c where c.merged_into_id = m.id))
                        and not exists (select 1 from reapply_moves away where away.id = o.id)));

  -- Leaders' plans that would still be stranded: nowhere to move to
  select jsonb_agg(jsonb_build_object(
           'date', r.date, 'kind', r.kind, 'group', gr.name, 'title', r.title, 'reason', 'no_slot')
         order by r.date, gr.sort)
    into v_conflicts
    from reapply_slots r
    join public.groups gr on gr.id = r.slot_group_id
   where r.status = 'planned' and r.planned_by_leader and r.d_version is null
     -- a leader's plan on a blacked-out date is already their call (see blackout_after_change)
     and not public.is_blacked_out(r.date, r.community_id,
               case when r.kind = 'lesson' then 'sunday' else 'activity' end::public.blackout_scope)
     and not exists (select 1 from reapply_moves m where m.id = r.id and m.to_date is not null);

  if v_conflicts is not null and not p_report_conflicts then
    v_first := v_conflicts -> 0;
    raise exception '% already planned % on % (%), and there''s no new night to move it to.%',
      v_first ->> 'group',
      case when v_first ->> 'kind' = 'lesson' then 'a lesson' else 'an activity' end,
      to_char((v_first ->> 'date')::date, 'FMMon FMDD'),
      coalesce(v_first ->> 'title', 'no title yet'),
      case when jsonb_array_length(v_conflicts) > 1
           then format(' %s more are affected.', jsonb_array_length(v_conflicts) - 1) else '' end
      using errcode = 'P0001', hint = 'RESCHEDULE_CONFLICT',
            detail = 'Move or cancel those first, or pick a start date after them.';
  end if;

  perform set_config('gather.system_fill', 'on', true);

  -- Move the plans. First clear untouched slots already sitting on the target nights.
  delete from public.gatherings g
   using reapply_moves m
   where m.to_date is not null
     and g.origin = 'generated' and g.kind = 'activity' and g.date = m.to_date and g.id <> m.id
     and (g.slot_group_id = m.slot_group_id
          or g.slot_group_id in (select c.slot_group_id from public.gatherings c where c.merged_into_id = m.id))
     and g.merged_into_id is distinct from m.id
     and not public.slot_is_planned(g.id);

  for rec in
    select mv.id, mv.from_date, mv.to_date, mv.slot_group_id, r.start_time, r.end_time, r.location_id,
           r.place_name, r.override_reason, r.holds_gym, r.title, gr.name as group_name
      from reapply_moves mv
      join reapply_slots r on r.id = mv.id
      join public.groups gr on gr.id = mv.slot_group_id
     where mv.to_date is not null
     order by mv.to_date, gr.sort
  loop
    select * into v_new from public.slot_defaults(rec.to_date, rec.slot_group_id, 'activity');
    select o.activity_start, o.activity_end, o.default_location_id into v_old
      from pg_temp.reapply_old_versions o where o.effective_from <= rec.from_date
     order by o.effective_from desc limit 1;

    -- The old defaults become the new ones; a leader's own time or place stays
    v_start := rec.start_time;
    v_end := rec.end_time;
    if (rec.start_time, rec.end_time) is not distinct from (v_old.activity_start, v_old.activity_end) then
      v_start := v_new.start_time;
      v_end := v_new.end_time;
    end if;
    v_loc := rec.location_id;
    if rec.place_name is null and rec.location_id is not distinct from v_old.default_location_id then
      v_loc := v_new.location_id;
    end if;

    -- The gym needs a building night, and only one gathering can hold it
    v_gym_gone := false;
    if coalesce((select l.is_gym from public.locations l where l.id = v_loc), false)
       and (not public.is_building_night(rec.to_date)
            or exists (select 1 from public.gatherings h
                        where h.date = rec.to_date and h.holds_gym and h.status = 'planned' and h.id <> rec.id)) then
      v_loc := v_new.location_id;
      v_gym_gone := true;
    end if;

    v_reason := rec.override_reason;
    if v_reason is null
       and public.building_night_warning(rec.to_date, v_start, v_end, v_loc, rec.place_name) is not null then
      v_reason := 'Planned before the activity night changed';
    end if;

    update public.gatherings
       set date = rec.to_date, start_time = v_start, end_time = v_end, location_id = v_loc,
           override_reason = v_reason, schedule_version_id = v_new.schedule_version_id
     where id = rec.id;
    update public.gatherings set date = rec.to_date where merged_into_id = rec.id and status = 'merged';

    v_moved := v_moved || jsonb_build_object(
      'group_id', rec.slot_group_id, 'group', rec.group_name, 'title', rec.title,
      'from', rec.from_date, 'to', rec.to_date, 'gym_released', v_gym_gone,
      'groups', (select jsonb_agg(gg.group_id) from public.gathering_groups gg where gg.gathering_id = rec.id));
  end loop;

  -- Moved plans (and what's combined into them) are settled; leave them out of the steps below
  delete from reapply_slots r
   where r.id in (select id from reapply_moves where to_date is not null)
      or r.id in (select g.id from public.gatherings g join reapply_moves mv on mv.id = g.merged_into_id
                   where mv.to_date is not null);

  -- A gym hold on a night that's no longer a building night is given up
  for rec in
    select r.id, r.date, r.title, r.d_location, r.slot_group_id, gr.name as group_name
      from reapply_slots r join public.groups gr on gr.id = r.slot_group_id
     where r.status = 'planned' and r.holds_gym and r.d_version is not null
       and not public.is_building_night(r.date)
  loop
    update public.gatherings set location_id = rec.d_location where id = rec.id;
    v_released := v_released || jsonb_build_object(
      'group_id', rec.slot_group_id, 'group', rec.group_name, 'title', rec.title, 'date', rec.date,
      'groups', (select jsonb_agg(gg.group_id) from public.gathering_groups gg where gg.gathering_id = rec.id));
  end loop;

  -- Untouched slots on nights that no longer have one go away.
  delete from public.gatherings g
   using reapply_slots r
   where g.id = r.id and r.d_version is null
     and (not r.planned_by_leader or r.status <> 'planned');
  get diagnostics v_removed = row_count;

  -- Untouched slots take the new default time and place.
  update public.gatherings g
     set start_time = r.d_start, end_time = r.d_end, location_id = r.d_location,
         schedule_version_id = r.d_version
    from reapply_slots r
   where g.id = r.id and r.d_version is not null and r.status = 'planned' and not r.planned_by_leader
     and (r.start_time, r.end_time, r.location_id) is distinct from (r.d_start, r.d_end, r.d_location);
  get diagnostics v_changed = row_count;
  perform set_config('gather.system_fill', 'off', true);

  drop table reapply_slots;
  drop table reapply_moves;
  drop table pg_temp.reapply_old_versions;
  v_added := public.generate_gatherings(v_today, v_until);
  perform public.fill_default_lessons(v_today, v_until);

  return jsonb_build_object('removed', v_removed, 'changed', v_changed, 'added', v_added,
                            'moved', v_moved, 'released', v_released,
                            'conflicts', coalesce(v_conflicts, '[]'::jsonb));
end $$;

-- ---------------------------------------------------------------- tell the leaders
/** Emails each leader of a group whose plans moved (or lost the gym) what changed. */
create function public.notify_reschedule(p_summary jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_lines jsonb := '[]'::jsonb;
begin
  -- One line per change, tagged with every group it concerns
  select coalesce(jsonb_agg(x), '[]'::jsonb) into v_lines from (
    select jsonb_build_object(
             'groups', coalesce(e -> 'groups', jsonb_build_array(e -> 'group_id')),
             'sort', e ->> 'from',
             'line', to_char((e ->> 'from')::date, 'Dy FMMon FMDD') || ' → ' || to_char((e ->> 'to')::date, 'Dy FMMon FMDD')
                     || ': ' || coalesce(e ->> 'title', e ->> 'group' || ' activity')
                     || case when (e ->> 'gym_released')::boolean then ' (now at the church: the gym isn''t free that night)' else '' end) as x
      from jsonb_array_elements(coalesce(p_summary -> 'moved', '[]'::jsonb)) e
    union all
    select jsonb_build_object(
             'groups', coalesce(e -> 'groups', jsonb_build_array(e -> 'group_id')),
             'sort', e ->> 'date',
             'line', to_char((e ->> 'date')::date, 'Dy FMMon FMDD') || ': ' || coalesce(e ->> 'title', e ->> 'group' || ' activity')
                     || ' is back at the church (the gym is only for building nights)')
      from jsonb_array_elements(coalesce(p_summary -> 'released', '[]'::jsonb)) e) t;

  if jsonb_array_length(v_lines) = 0 then
    return;
  end if;

  insert into public.notifications (person_id, subject, body, url, channels)
  select p.id,
         'Your plans moved to the new activity night',
         'Hi ' || split_part(p.name, ' ', 1) || ',' || E'\n\n'
           || 'The activity night changed, so Gather moved what you''d planned:' || E'\n\n'
           || string_agg('• ' || t.line, E'\n' order by t.sort, t.line) || E'\n\n'
           || 'Everything you''d filled in came along. Check them here:' || E'\n'
           || coalesce(public.app_url() || '/plan', 'Gather → Plan') || E'\n\n' || '— Gather',
         public.app_url() || '/plan',
         '{email}'
    from (select distinct gl.person_id, l ->> 'sort' as sort, l ->> 'line' as line
            from jsonb_array_elements(v_lines) l
            join public.group_leaders gl on (l -> 'groups') ? gl.group_id::text) t
    join public.people p on p.id = t.person_id
   group by p.id, p.name;
  perform public.request_notification_send();
end $$;
revoke all on function public.notify_reschedule(jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------- saving a program year
create or replace function public.save_program_year(p_version jsonb, p_communities jsonb, p_preview boolean default false)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_id      uuid := nullif(p_version ->> 'id', '')::uuid;
  v_from    date := (p_version ->> 'effective_from')::date;
  v_old     public.schedule_versions;
  v_nights  smallint[];
  v_summary jsonb;
begin
  if not public.is_admin() then
    raise exception 'Only admins can change the program year.' using errcode = '42501';
  end if;

  select coalesce(array_agg(distinct x::smallint order by x::smallint), '{}')
    into v_nights from jsonb_array_elements_text(coalesce(p_version -> 'building_nights', '[]'::jsonb)) x;
  if cardinality(v_nights) = 0 then
    raise exception 'Pick at least one building night.' using errcode = 'P0001', hint = 'NO_BUILDING_NIGHTS';
  end if;
  if (p_version ->> 'activity_end')::time <= (p_version ->> 'activity_start')::time then
    raise exception 'Activities have to end after they start.' using errcode = 'P0001', hint = 'TIME_ORDER';
  end if;
  if exists (select 1 from jsonb_to_recordset(p_communities) as r(sunday_lesson_start time, sunday_lesson_end time)
              where r.sunday_lesson_end <= r.sunday_lesson_start) then
    raise exception 'Lessons have to end after they start.' using errcode = 'P0001', hint = 'TIME_ORDER';
  end if;

  if v_id is not null then
    select * into v_old from public.schedule_versions where id = v_id;
    if not found then
      raise exception 'That program year no longer exists.' using errcode = 'P0001', hint = 'VERSION_MISSING';
    end if;
    if v_old.effective_from <> v_from and (v_old.effective_from <= public.local_today() or v_from <= public.local_today()) then
      raise exception 'Only a program year that hasn''t started can change its start date, and only to a future date.'
        using errcode = 'P0001', hint = 'VERSION_STARTED';
    end if;
  elsif v_from <= public.local_today() then
    raise exception 'A new program year has to start after today.' using errcode = 'P0001', hint = 'VERSION_PAST';
  end if;
  if exists (select 1 from public.schedule_versions where effective_from = v_from and id is distinct from v_id) then
    raise exception 'Another program year already starts on %.', to_char(v_from, 'FMMon FMDD, YYYY')
      using errcode = 'P0001', hint = 'VERSION_DATE_TAKEN';
  end if;

  perform set_config('gather.in_save', 'on', true);
  begin
    -- What the settings were, so plans on the old defaults can take the new ones
    drop table if exists pg_temp.reapply_old_versions;
    create temp table reapply_old_versions on commit drop as select * from public.schedule_versions;

    if v_id is null then
      insert into public.schedule_versions
        (label, effective_from, status, activity_weekday, activity_start, activity_end, default_location_id, building_nights)
      values
        (p_version ->> 'label', v_from, 'final', (p_version ->> 'activity_weekday')::smallint,
         (p_version ->> 'activity_start')::time, (p_version ->> 'activity_end')::time,
         (p_version ->> 'default_location_id')::uuid, v_nights)
      returning id into v_id;
    else
      update public.schedule_versions
         set label = p_version ->> 'label', effective_from = v_from, status = 'final',
             activity_weekday = (p_version ->> 'activity_weekday')::smallint,
             activity_start = (p_version ->> 'activity_start')::time,
             activity_end = (p_version ->> 'activity_end')::time,
             default_location_id = (p_version ->> 'default_location_id')::uuid,
             building_nights = v_nights
       where id = v_id;
    end if;

    insert into public.community_schedules
      (schedule_version_id, community_id, activity_cadence, sunday_lesson_start, sunday_lesson_end,
       digest_weekday, digest_time, reminder_time)
    select v_id, r.community_id, r.activity_cadence,
           case when c.has_sunday then r.sunday_lesson_start end,
           case when c.has_sunday then r.sunday_lesson_end end,
           coalesce(r.digest_weekday, 0), coalesce(r.digest_time, '15:00'), coalesce(r.reminder_time, '08:00')
      from jsonb_to_recordset(p_communities) as r(
             community_id uuid, activity_cadence public.activity_cadence, sunday_lesson_start time,
             sunday_lesson_end time, digest_weekday smallint, digest_time time, reminder_time time)
      join public.communities c on c.id = r.community_id
    on conflict (schedule_version_id, community_id) do update
      set activity_cadence = excluded.activity_cadence,
          sunday_lesson_start = excluded.sunday_lesson_start,
          sunday_lesson_end = excluded.sunday_lesson_end,
          digest_weekday = excluded.digest_weekday,
          digest_time = excluded.digest_time,
          reminder_time = excluded.reminder_time;

    v_summary := public.reapply_schedule(p_preview) || jsonb_build_object('id', v_id);
    if p_preview then
      raise exception 'preview' using errcode = 'GA001';  -- undo everything above
    end if;
    perform public.notify_reschedule(v_summary);
  exception when sqlstate 'GA001' then
    null;
  end;
  perform set_config('gather.in_save', 'off', true);
  return v_summary;
end $$;
