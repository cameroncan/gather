-- Planning grid, round 2:
--  * one list of people per gathering ("In charge" / "Teaching"); "Assisting" is folded in
--  * group sets for combining (All Youth, All Young Men, All Young Women, …)
--  * combining no longer refuses when the other group already has a plan: both stay on that
--    group's calendar and the grid shows the date as needing a decision
--  * plan_ahead() lets leaders extend the calendar beyond the nightly 90 days (up to a year)
--  * building_nights() for the grid's gym and date hints
--  * lesson_catalog: Come, Follow Me weeks (title + link) for suggesting Sunday lessons

-- ---------------------------------------------------------------- one people list
insert into public.gathering_people (gathering_id, name_id, slot, sort)
select gathering_id, name_id, 'in_charge', sort + 100
  from public.gathering_people where slot = 'assisting'
on conflict (gathering_id, name_id, slot) do nothing;
delete from public.gathering_people where slot = 'assisting';
comment on column public.gathering_people.slot is
  'Always in_charge since 2026-11-24 (the app no longer distinguishes Assisting).';

-- ---------------------------------------------------------------- group sets
create table public.group_sets (
  id            uuid primary key default gen_random_uuid(),
  community_id  uuid not null references public.communities (id) on delete cascade,
  name          text not null check (length(trim(name)) between 1 and 40),
  sort          smallint not null default 0,
  unique (community_id, name)
);
create table public.group_set_members (
  set_id    uuid not null references public.group_sets (id) on delete cascade,
  group_id  uuid not null references public.groups (id) on delete cascade,
  primary key (set_id, group_id)
);
alter table public.group_sets enable row level security;
alter table public.group_set_members enable row level security;
create policy group_sets_select on public.group_sets for select to authenticated using (public.is_member());
create policy group_sets_write on public.group_sets for all to authenticated
  using (public.is_admin()) with check (public.is_admin());
create policy group_set_members_select on public.group_set_members for select to authenticated using (public.is_member());
create policy group_set_members_write on public.group_set_members for all to authenticated
  using (public.is_admin()) with check (public.is_admin());
revoke all on public.group_sets, public.group_set_members from anon;
grant select, insert, update, delete on public.group_sets, public.group_set_members to authenticated;

-- ---------------------------------------------------------------- combining
-- The other group's own default slot that day is folded in only when nothing has been planned
-- in it (no title, notes, place or people). Otherwise it stays, and that group sees two plans on
-- the date until their leader moves or cancels one. Calling it again for a group that is already
-- combined folds the slot once it has been emptied (e.g. after moving its plan to another date).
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
     and v_other.title is null and v_other.notes is null and v_other.place_name is null
     and not exists (select 1 from public.gathering_people gp where gp.gathering_id = v_other.id)
     and (select count(*) from public.gathering_groups gg where gg.gathering_id = v_other.id) <= 1 then
    update public.gatherings set status = 'merged', merged_into_id = p_gathering where id = v_other.id;
  end if;

  insert into public.gathering_groups (gathering_id, group_id) values (p_gathering, p_group)
  on conflict do nothing;
end $$;

-- ---------------------------------------------------------------- calendar helpers
create function public.building_nights(p_from date, p_to date) returns setof date
language sql stable security definer set search_path = '' as $$
  select d::date
    from generate_series(p_from, least(p_to, p_from + 400), interval '1 day') as d
   where public.is_member() and public.is_building_night(d::date)
$$;

create function public.plan_ahead(p_until date) returns integer
language plpgsql security definer set search_path = '' as $$
begin
  if not (public.is_admin()
          or exists (select 1 from public.group_leaders gl where gl.person_id = public.current_person_id())) then
    raise exception 'Only leaders can extend the calendar.' using errcode = '42501';
  end if;
  if p_until > public.local_today() + 366 then
    raise exception 'You can plan up to a year ahead.' using errcode = 'P0001', hint = 'PLAN_TOO_FAR';
  end if;
  return public.generate_gatherings(public.local_today(), p_until);
end $$;

-- ---------------------------------------------------------------- Come, Follow Me
create table public.lesson_catalog (
  sunday  date primary key check (extract(isodow from sunday) = 7),
  title   text not null check (length(title) between 1 and 60),
  url     text not null check (url like 'https://www.churchofjesuschrist.org/%'),
  source  text not null
);
alter table public.lesson_catalog enable row level security;
create policy lesson_catalog_select on public.lesson_catalog for select to authenticated using (public.is_member());
create policy lesson_catalog_write on public.lesson_catalog for all to authenticated
  using (public.is_admin()) with check (public.is_admin());
revoke all on public.lesson_catalog from anon;
grant select, insert, update, delete on public.lesson_catalog to authenticated;

revoke execute on function public.building_nights(date, date), public.plan_ahead(date) from public, anon;
grant execute on function public.building_nights(date, date), public.plan_ahead(date) to authenticated;
