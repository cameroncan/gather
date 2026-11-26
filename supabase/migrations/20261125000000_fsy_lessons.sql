-- Youth Sunday lessons now come from the For the Strength of Youth guide (Aaronic Priesthood
-- quorums and Young Women classes, from September 2026). Each month: Fast Sunday studies the
-- chapter, the second and third Sundays go deeper, and the last Sunday has one lesson for Young
-- Women and another for Aaronic Priesthood quorums.
--
-- Empty lesson slots are filled with the week's lesson automatically (nightly, when the calendar
-- is extended, and when lessons are imported). A filled-in default doesn't count as a leader's
-- edit, so the slot still folds away when combined and is still cleared by a blackout.

-- ---------------------------------------------------------------- lesson catalog by audience
delete from public.lesson_catalog;  -- Come, Follow Me weeks (Sunday School) aren't these lessons
alter table public.lesson_catalog drop constraint lesson_catalog_pkey;
alter table public.lesson_catalog
  add column audience text not null default 'all'
    check (audience in ('all', 'young_women', 'aaronic_priesthood'));
alter table public.lesson_catalog add primary key (sunday, audience);

alter table public.groups
  add column lesson_audience text check (lesson_audience in ('young_women', 'aaronic_priesthood'));
comment on column public.groups.lesson_audience is
  'Which last-Sunday For the Strength of Youth lesson the group gets (null = shared lessons only).';

-- ---------------------------------------------------------------- defaults don't count as edits
create or replace function public.gathering_before_write() returns trigger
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

  if tg_op = 'UPDATE' and new.origin = 'generated' and v_person is not null
     and coalesce(current_setting('gather.system_fill', true), 'off') <> 'on'
     and ((new.date, new.start_time, new.end_time, new.title, new.lesson_url, new.location_id,
           new.place_name, new.private_address, new.notes)
          is distinct from
          (old.date, old.start_time, old.end_time, old.title, old.lesson_url, old.location_id,
           old.place_name, old.private_address, old.notes)
          or (new.status = 'cancelled' and old.status <> 'cancelled')) then
    new.customized := true;
  end if;

  new.holds_gym := coalesce((select l.is_gym from public.locations l where l.id = new.location_id), false);

  v_rule_fields_changed := tg_op = 'INSERT'
    or (new.date, new.start_time, new.end_time, new.location_id, new.place_name, new.status)
       is distinct from (old.date, old.start_time, old.end_time, old.location_id, old.place_name, old.status);

  if v_rule_fields_changed and new.status = 'planned' then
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

-- ---------------------------------------------------------------- filling empty lessons
create function public.fill_default_lessons(p_from date, p_to date) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_count integer;
begin
  perform set_config('gather.system_fill', 'on', true);
  update public.gatherings g
     set (title, lesson_url) = (
       select lc.title, lc.url
         from public.lesson_catalog lc
        where lc.sunday = g.date
          and lc.audience in ('all', coalesce((select gr.lesson_audience from public.groups gr where gr.id = g.slot_group_id), 'all'))
        order by (lc.audience = 'all')
        limit 1)
   where g.kind = 'lesson' and g.status = 'planned' and g.origin = 'generated'
     and not g.customized and g.title is null and g.lesson_url is null
     and g.date between p_from and p_to
     and exists (
       select 1 from public.lesson_catalog lc
        where lc.sunday = g.date
          and lc.audience in ('all', coalesce((select gr.lesson_audience from public.groups gr where gr.id = g.slot_group_id), 'all')));
  get diagnostics v_count = row_count;
  perform set_config('gather.system_fill', 'off', true);
  return v_count;
end $$;

create or replace function public.run_nightly() returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_today date := public.local_today();
begin
  perform public.generate_gatherings(v_today, v_today + 90);
  perform public.fill_default_lessons(v_today, v_today + 366);

  update public.gatherings set private_address = null
   where private_address is not null and date < v_today - 7;

  if v_today >= make_date(extract(year from v_today)::int, 1, 31) then
    delete from public.names where year < extract(year from v_today)::int;
  end if;
end $$;

create or replace function public.plan_ahead(p_until date) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_created integer;
begin
  if not (public.is_admin()
          or exists (select 1 from public.group_leaders gl where gl.person_id = public.current_person_id())) then
    raise exception 'Only leaders can extend the calendar.' using errcode = '42501';
  end if;
  if p_until > public.local_today() + 366 then
    raise exception 'You can plan up to a year ahead.' using errcode = 'P0001', hint = 'PLAN_TOO_FAR';
  end if;
  v_created := public.generate_gatherings(public.local_today(), p_until);
  perform public.fill_default_lessons(public.local_today(), p_until);
  return v_created;
end $$;

-- ---------------------------------------------------------------- combining
-- A slot holding only defaults (never edited by a leader) folds in like an empty one.
create or replace function public.combine_gathering(p_gathering uuid, p_group uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  g       public.gatherings;
  v_other public.gatherings;
begin
  if not public.can_edit_gathering(p_gathering) then
    raise exception 'You can only combine gatherings you can edit.' using errcode = '42501';
  end if;
  select * into g from public.gatherings where id = p_gathering;
  if g.status <> 'planned' then
    raise exception 'Only planned gatherings can be combined.' using errcode = 'P0001', hint = 'COMBINE_NOT_PLANNED';
  end if;

  select * into v_other from public.gatherings
   where origin = 'generated' and slot_group_id = p_group and kind = g.kind and date = g.date
     and status = 'planned' and id <> p_gathering;
  if found
     and (not v_other.customized
          or (v_other.title is null and v_other.notes is null and v_other.place_name is null
              and not exists (select 1 from public.gathering_people gp where gp.gathering_id = v_other.id)))
     and (select count(*) from public.gathering_groups gg where gg.gathering_id = v_other.id) <= 1 then
    update public.gatherings set status = 'merged', merged_into_id = p_gathering where id = v_other.id;
  end if;

  insert into public.gathering_groups (gathering_id, group_id) values (p_gathering, p_group)
  on conflict do nothing;
end $$;

revoke execute on function public.fill_default_lessons(date, date) from public, anon, authenticated;
