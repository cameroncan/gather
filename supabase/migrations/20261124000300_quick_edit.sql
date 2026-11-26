-- Quick-edit support for the planning grids: set a list of people in one call, set an
-- assignment's names in one call, and swap two dates' plans. Each runs as one transaction, so a
-- rule violation leaves everything as it was.

-- Replace the people in one slot ("In charge" or "Assisting") of a gathering.
create function public.set_gathering_people(p_gathering uuid, p_slot public.person_slot, p_names text[])
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_year integer;
  v_name text;
  v_i    integer := 0;
begin
  if not public.can_edit_gathering(p_gathering) then
    raise exception 'You can only change gatherings for your own groups.' using errcode = '42501';
  end if;
  select extract(year from g.date)::int into v_year from public.gatherings g where g.id = p_gathering;

  delete from public.gathering_people where gathering_id = p_gathering and slot = p_slot;
  foreach v_name in array coalesce(p_names, '{}') loop
    continue when length(trim(coalesce(v_name, ''))) = 0;
    insert into public.gathering_people (gathering_id, name_id, slot, sort)
    values (p_gathering, public.ensure_name(v_year, v_name), p_slot, v_i)
    on conflict (gathering_id, name_id, slot) do nothing;
    v_i := v_i + 1;
  end loop;
end $$;

-- Replace the names on one Sunday assignment (e.g. Passing on Dec 6).
create function public.set_assignment_names(p_role uuid, p_date date, p_names text[])
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_group uuid;
  v_name  text;
  v_i     integer := 0;
begin
  select r.group_id into v_group from public.assignment_roles r where r.id = p_role;
  if v_group is null or not (public.is_admin() or public.leads_group(v_group)) then
    raise exception 'You can only change assignments for your own groups.' using errcode = '42501';
  end if;

  delete from public.assignments where assignment_role_id = p_role and date = p_date;
  foreach v_name in array coalesce(p_names, '{}') loop
    continue when length(trim(coalesce(v_name, ''))) = 0;
    insert into public.assignments (date, assignment_role_id, name_id, sort)
    values (p_date, p_role, public.ensure_name(extract(year from p_date)::int, v_name), v_i)
    on conflict (date, assignment_role_id, name_id) do nothing;
    v_i := v_i + 1;
  end loop;
end $$;

-- Swap what's planned on two dates for the same group: everything but the date moves, including
-- the people. Rules are checked at the new dates (e.g. the gym or a non-default time arriving on
-- a building night). Combined gatherings can't be swapped.
create function public.swap_gatherings(p_a uuid, p_b uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  a public.gatherings;
  b public.gatherings;
  v_people jsonb;
begin
  if p_a = p_b then
    return;
  end if;
  if not (public.can_edit_gathering(p_a) and public.can_edit_gathering(p_b)) then
    raise exception 'You can only move gatherings for your own groups.' using errcode = '42501';
  end if;
  select * into a from public.gatherings where id = p_a;
  select * into b from public.gatherings where id = p_b;
  if a.kind <> b.kind then
    raise exception 'Only gatherings of the same kind can swap dates.' using errcode = 'P0001', hint = 'SWAP_KIND';
  end if;
  if (select count(*) from public.gathering_groups where gathering_id = p_a) <> 1
     or (select count(*) from public.gathering_groups where gathering_id = p_b) <> 1
     or (select group_id from public.gathering_groups where gathering_id = p_a)
        <> (select group_id from public.gathering_groups where gathering_id = p_b) then
    raise exception 'Combined gatherings can''t swap dates. Uncombine first, or change the date in its details.'
      using errcode = 'P0001', hint = 'SWAP_COMBINED';
  end if;

  -- Free the gym first if either holds it, so the swap can't collide with itself.
  update public.gatherings set location_id = null where id in (p_a, p_b) and holds_gym;

  update public.gatherings set
    start_time = b.start_time, end_time = b.end_time, title = b.title, lesson_url = b.lesson_url,
    location_id = b.location_id, place_name = b.place_name, private_address = b.private_address,
    notes = b.notes, status = b.status, override_reason = b.override_reason
  where id = p_a;
  update public.gatherings set
    start_time = a.start_time, end_time = a.end_time, title = a.title, lesson_url = a.lesson_url,
    location_id = a.location_id, place_name = a.place_name, private_address = a.private_address,
    notes = a.notes, status = a.status, override_reason = a.override_reason
  where id = p_b;

  select jsonb_agg(jsonb_build_object('g', gathering_id, 'n', name_id, 's', slot, 'o', sort))
    into v_people from public.gathering_people where gathering_id in (p_a, p_b);
  delete from public.gathering_people where gathering_id in (p_a, p_b);
  insert into public.gathering_people (gathering_id, name_id, slot, sort)
  select case when x.g = p_a then p_b else p_a end, x.n, x.s, x.o
    from jsonb_to_recordset(coalesce(v_people, '[]')) as x(g uuid, n uuid, s public.person_slot, o smallint);
end $$;

-- Swap all of a group's Sunday assignments between two Sundays.
create function public.swap_assignments(p_group uuid, p_a date, p_b date) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_rows jsonb;
begin
  if not (public.is_admin() or public.leads_group(p_group)) then
    raise exception 'You can only change assignments for your own groups.' using errcode = '42501';
  end if;
  if p_a = p_b then
    return;
  end if;
  select jsonb_agg(jsonb_build_object('d', a.date, 'r', a.assignment_role_id, 'n', a.name_id, 'o', a.sort))
    into v_rows
    from public.assignments a
    join public.assignment_roles r on r.id = a.assignment_role_id
   where r.group_id = p_group and a.date in (p_a, p_b);
  delete from public.assignments a
   using public.assignment_roles r
   where r.id = a.assignment_role_id and r.group_id = p_group and a.date in (p_a, p_b);
  insert into public.assignments (date, assignment_role_id, name_id, sort)
  select case when x.d = p_a then p_b else p_a end, x.r, x.n, x.o
    from jsonb_to_recordset(coalesce(v_rows, '[]')) as x(d date, r uuid, n uuid, o smallint);
end $$;

revoke execute on function
  public.set_gathering_people(uuid, public.person_slot, text[]),
  public.set_assignment_names(uuid, date, text[]),
  public.swap_gatherings(uuid, uuid),
  public.swap_assignments(uuid, date, date)
from public, anon;
grant execute on function
  public.set_gathering_people(uuid, public.person_slot, text[]),
  public.set_assignment_names(uuid, date, text[]),
  public.swap_gatherings(uuid, uuid),
  public.swap_assignments(uuid, date, date)
to authenticated;
