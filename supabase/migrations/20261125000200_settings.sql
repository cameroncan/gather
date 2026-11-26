-- Settings screens (admins). Changing the schedule reshapes the calendar safely:
--  * reapply_schedule() brings every future generated slot in line with the settings: untouched
--    slots move to the new times/place or are removed when their night no longer exists, missing
--    slots are created. A slot a leader has planned is never moved or removed; if the change
--    would strand one, the change is refused and names it.
--  * save_program_year() saves a program year and reports what that did, or (preview) what it
--    would do without changing anything.
--  * Removing a blackout gives the date its default slots back.
--  * Adding, retiring or moving a group updates the calendar the same way.

-- ---------------------------------------------------------------- where a slot belongs
-- The defaults for a group's slot on a date, or no row if no slot belongs there.
create function public.slot_defaults(p_date date, p_group uuid, p_kind public.gathering_kind)
returns table (start_time time, end_time time, location_id uuid, schedule_version_id uuid)
language sql stable security definer set search_path = '' as $$
  select case when p_kind = 'activity' then v.activity_start else cs.sunday_lesson_start end,
         case when p_kind = 'activity' then v.activity_end else cs.sunday_lesson_end end,
         v.default_location_id,
         v.id
    from public.groups gr
    join public.communities c on c.id = gr.community_id
    cross join lateral (
      select sv.* from public.schedule_versions sv
       where sv.effective_from <= p_date
       order by sv.effective_from desc limit 1) v
    join public.community_schedules cs on cs.schedule_version_id = v.id and cs.community_id = gr.community_id
   where gr.id = p_group and gr.active
     and case p_kind
           when 'activity' then
             extract(dow from p_date)::int = v.activity_weekday
             and (cs.activity_cadence = 'every_week' or public.is_building_night(p_date))
             and not public.is_blacked_out(p_date, gr.community_id, 'activity')
           when 'lesson' then
             extract(dow from p_date)::int = 0 and c.has_sunday
             and not public.is_blacked_out(p_date, gr.community_id, 'sunday')
           else false
         end
$$;

-- A slot counts as planned by a leader once its content was edited, it has notes or a place of its
-- own, someone was named, or another group was combined into it.
create function public.slot_is_planned(p_gathering uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select g.customized
      or g.notes is not null
      or g.place_name is not null
      or exists (select 1 from public.gathering_people gp where gp.gathering_id = g.id)
      or (select count(*) from public.gathering_groups gg where gg.gathering_id = g.id) > 1
    from public.gatherings g where g.id = p_gathering
$$;

-- ---------------------------------------------------------------- reapply
create function public.reapply_schedule(p_report_conflicts boolean default false) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_today     date := public.local_today();
  v_until     date;
  v_conflicts jsonb;
  v_first     jsonb;
  v_removed   integer;
  v_changed   integer;
  v_added     integer;
begin
  select greatest(v_today + 90, coalesce(max(g.date), v_today)) into v_until
    from public.gatherings g where g.origin = 'generated';

  drop table if exists pg_temp.reapply_slots;
  create temp table reapply_slots on commit drop as
  select g.id, g.date, g.kind, g.status, g.title, g.holds_gym, g.slot_group_id,
         g.start_time, g.end_time, g.location_id,
         public.slot_is_planned(g.id) as planned_by_leader,
         d.start_time as d_start, d.end_time as d_end, d.location_id as d_location,
         d.schedule_version_id as d_version
    from public.gatherings g
    left join lateral public.slot_defaults(g.date, g.slot_group_id, g.kind) d on true
   where g.origin = 'generated' and g.kind in ('activity', 'lesson')
     and g.date between v_today and v_until;

  -- Leaders' plans that would be stranded: no slot that night any more, or the gym on a night
  -- that's no longer a building night.
  select jsonb_agg(jsonb_build_object(
           'date', r.date, 'kind', r.kind, 'group', gr.name, 'title', r.title,
           'reason', case when r.d_version is null then 'no_slot' else 'gym' end)
         order by r.date, gr.sort)
    into v_conflicts
    from reapply_slots r
    join public.groups gr on gr.id = r.slot_group_id
   where r.status = 'planned' and r.planned_by_leader
     and ((r.d_version is null
           -- a leader's plan on a blacked-out date is already their call (see blackout_after_change)
           and not public.is_blacked_out(r.date, gr.community_id,
                     case when r.kind = 'lesson' then 'sunday' else 'activity' end::public.blackout_scope))
          or (r.holds_gym and not public.is_building_night(r.date)));

  if v_conflicts is not null and not p_report_conflicts then
    v_first := v_conflicts -> 0;
    raise exception '% already planned % on % (%), which this change would leave without a %.%',
      v_first ->> 'group',
      case when v_first ->> 'kind' = 'lesson' then 'a lesson' else 'an activity' end,
      to_char((v_first ->> 'date')::date, 'FMMon FMDD'),
      coalesce(v_first ->> 'title', 'no title yet'),
      case when v_first ->> 'reason' = 'gym' then 'building night for the gym' else 'slot' end,
      case when jsonb_array_length(v_conflicts) > 1
           then format(' %s more are affected.', jsonb_array_length(v_conflicts) - 1) else '' end
      using errcode = 'P0001', hint = 'RESCHEDULE_CONFLICT',
            detail = 'Move or cancel those first, or pick a start date after them.';
  end if;

  -- Untouched slots on nights that no longer have one go away.
  delete from public.gatherings g
   using reapply_slots r
   where g.id = r.id and r.d_version is null
     and (not r.planned_by_leader or r.status <> 'planned');
  get diagnostics v_removed = row_count;

  -- Untouched slots take the new default time and place.
  perform set_config('gather.system_fill', 'on', true);
  update public.gatherings g
     set start_time = r.d_start, end_time = r.d_end, location_id = r.d_location,
         schedule_version_id = r.d_version
    from reapply_slots r
   where g.id = r.id and r.d_version is not null and r.status = 'planned' and not r.planned_by_leader
     and (r.start_time, r.end_time, r.location_id) is distinct from (r.d_start, r.d_end, r.d_location);
  get diagnostics v_changed = row_count;
  perform set_config('gather.system_fill', 'off', true);

  drop table reapply_slots;
  v_added := public.generate_gatherings(v_today, v_until);
  perform public.fill_default_lessons(v_today, v_until);

  return jsonb_build_object('removed', v_removed, 'changed', v_changed, 'added', v_added,
                            'conflicts', coalesce(v_conflicts, '[]'::jsonb));
end $$;

-- Any change to the schedule tables or groups reshapes the calendar (unless save_program_year is
-- doing that itself, or this is a nested change made by generation).
create function public.schedule_after_change() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if pg_trigger_depth() > 1 or coalesce(current_setting('gather.in_save', true), 'off') = 'on' then
    return null;
  end if;
  perform public.reapply_schedule(false);
  return null;
end $$;

create trigger schedule_versions_reapply
  after insert or update or delete on public.schedule_versions
  for each statement execute function public.schedule_after_change();
create trigger community_schedules_reapply
  after insert or update or delete on public.community_schedules
  for each statement execute function public.schedule_after_change();
create trigger groups_reapply
  after insert or delete or update of active, community_id, lesson_audience on public.groups
  for each statement execute function public.schedule_after_change();

-- ---------------------------------------------------------------- saving a program year
-- p_version: {id?, label, effective_from, activity_weekday, activity_start, activity_end,
--             default_location_id, building_nights: [1,3]}
-- p_communities: [{community_id, activity_cadence, sunday_lesson_start, sunday_lesson_end,
--                  digest_weekday, digest_time, reminder_time}]
-- Returns {id, removed, changed, added, conflicts}. With p_preview nothing is kept.
create function public.save_program_year(p_version jsonb, p_communities jsonb, p_preview boolean default false)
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
  exception when sqlstate 'GA001' then
    null;
  end;
  perform set_config('gather.in_save', 'off', true);
  return v_summary;
end $$;

revoke execute on function public.reapply_schedule(boolean) from public, anon, authenticated;
revoke execute on function public.slot_defaults(date, uuid, public.gathering_kind) from public, anon;
grant execute on function public.save_program_year(jsonb, jsonb, boolean) to authenticated;

-- ---------------------------------------------------------------- blackouts both ways
-- Adding a blackout clears untouched slots on that date (planned ones stay for their leader to
-- decide); removing or moving one gives the date its default slots back.
create function public.blackout_after_change() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_until date;
begin
  if tg_op in ('INSERT', 'UPDATE') then
    delete from public.gatherings g
     where g.origin = 'generated' and g.date = new.date
       and not public.slot_is_planned(g.id)
       and (new.applies_to = 'all'
            or (new.applies_to = 'activity' and g.kind = 'activity')
            or (new.applies_to = 'sunday' and g.kind = 'lesson'))
       and (new.community_id is null
            or exists (select 1 from public.groups gr
                        where gr.id = g.slot_group_id and gr.community_id = new.community_id));
  end if;

  if tg_op in ('UPDATE', 'DELETE') and old.date >= public.local_today() then
    select greatest(public.local_today() + 90, coalesce(max(g.date), public.local_today())) into v_until
      from public.gatherings g where g.origin = 'generated';
    if old.date <= v_until then
      perform public.generate_gatherings(old.date, old.date);
      perform public.fill_default_lessons(old.date, old.date);
    end if;
  end if;
  return null;
end $$;

drop trigger blackouts_after_insert on public.blackouts;
drop function public.blackout_after_insert();
create trigger blackouts_after_change
  after insert or update or delete on public.blackouts
  for each row execute function public.blackout_after_change();

-- ---------------------------------------------------------------- places
-- The default place of a program year can't be retired.
create function public.location_before_update() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if not new.active and old.active
     and exists (select 1 from public.schedule_versions v where v.default_location_id = new.id) then
    raise exception '% is the default place, so it can''t be retired.', old.name
      using errcode = 'P0001', hint = 'LOCATION_IN_USE';
  end if;
  return new;
end $$;

create trigger locations_before_update
  before update on public.locations
  for each row execute function public.location_before_update();
