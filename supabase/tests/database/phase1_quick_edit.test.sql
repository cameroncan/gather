-- Quick-edit grid support: people lists, assignment lists, swapping dates.
begin;
create extension if not exists pgtap with schema extensions;
select plan(17);

-- Start from a clean slate for these dates (rolled back at the end, so local data is untouched).
delete from public.gatherings where date between '2026-11-01' and '2027-01-31';
delete from public.assignments where date between '2026-11-01' and '2027-01-31';
delete from public.blackouts where date between '2026-11-01' and '2027-01-31';

select public.generate_gatherings('2026-12-01', '2026-12-31');

delete from auth.users where email = 'deacons@example.com';
insert into auth.users (id, email, aud, role)
values ('00000000-0000-0000-0000-000000009002', 'deacons@example.com', 'authenticated', 'authenticated');
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009002", "role": "authenticated"}';

create temp table ids as
select
  (select id from public.gatherings where slot_group_id = '00000000-0000-0000-0000-0000000000a2' and kind = 'activity' and date = '2026-12-02') as d02,
  (select id from public.gatherings where slot_group_id = '00000000-0000-0000-0000-0000000000a2' and kind = 'activity' and date = '2026-12-09') as d09,
  (select id from public.gatherings where slot_group_id = '00000000-0000-0000-0000-0000000000a3' and kind = 'activity' and date = '2026-12-09') as t09,
  (select id from public.assignment_roles where name = 'Passing') as passing,
  (select id from public.assignment_roles where name = 'Bread') as bread;

-- People lists
select lives_ok(
  $$select public.set_gathering_people((select d09 from ids), 'in_charge', array['Ethan B.', ' liam  k.', '', 'ethan b.'])$$,
  'Set the people in charge from a typed list');
select is(
  (select string_agg(n.display_name, ', ' order by gp.sort) from public.gathering_people gp join public.names n on n.id = gp.name_id
    where gp.gathering_id = (select d09 from ids) and gp.slot = 'in_charge'),
  'Ethan B., liam k.', 'Blanks and repeats are dropped; order is kept');
select lives_ok(
  $$select public.set_gathering_people((select d09 from ids), 'in_charge', array['Owen P.'])$$,
  'Replacing the list works');
select is(
  (select count(*)::int from public.gathering_people where gathering_id = (select d09 from ids) and slot = 'in_charge'),
  1, 'The old list is replaced, not added to');
select throws_ok(
  $$select public.set_gathering_people((select t09 from ids), 'in_charge', array['Someone'])$$,
  '42501', null, 'A leader cannot set people on another group''s gathering');

-- Assignment lists
select lives_ok(
  $$select public.set_assignment_names((select passing from ids), '2026-12-06', array['Ethan B.', 'Owen P.'])$$,
  'Set the names on an assignment');
select throws_ok(
  $$select public.set_assignment_names((select passing from ids), '2026-12-06', array['A', 'B', 'C', 'D', 'E'])$$,
  'P0001', 'All 4 spots for this assignment are filled.', 'Too many names for the spots is refused');
select is(
  (select count(*)::int from public.assignments where assignment_role_id = (select passing from ids) and date = '2026-12-06'),
  2, 'A refused change leaves the previous names in place');
select throws_ok(
  $$select public.set_assignment_names((select bread from ids), '2026-12-06', array['Ethan B.'])$$,
  '42501', null, 'A leader cannot set another group''s assignment');

-- Swapping dates
update public.gatherings set title = 'Food bank', location_id = '00000000-0000-0000-0000-00000000a002'
 where id = (select d02 from ids);   -- Dec 2 is a building night; Deacons hold the gym
update public.gatherings set title = 'Bowling', start_time = '18:00', location_id = null, place_name = 'Bowling alley'
 where id = (select d09 from ids);   -- Dec 9 is not a building night, so this is fine there
select throws_ok(
  $$select public.swap_gatherings((select d02 from ids), (select d09 from ids))$$,
  'P0001', null, 'A swap that would break a building-night rule is refused');
select is((select title from public.gatherings where id = (select d02 from ids)), 'Food bank', 'A refused swap changes nothing');

update public.gatherings set start_time = '19:00', location_id = '00000000-0000-0000-0000-00000000a001', place_name = null
 where id = (select d09 from ids);
select throws_ok(
  $$select public.swap_gatherings((select d02 from ids), (select d09 from ids))$$,
  'P0001', 'The gym can only be held on building nights.', 'A swap cannot carry the gym to a non-building night');
update public.gatherings set location_id = '00000000-0000-0000-0000-00000000a001' where id = (select d02 from ids);
select public.swap_gatherings((select d02 from ids), (select d09 from ids));
select is(
  (select title || ' / ' || coalesce((select string_agg(n.display_name, ',') from public.gathering_people gp join public.names n on n.id = gp.name_id where gp.gathering_id = g.id), '-')
     from public.gatherings g where g.id = (select d02 from ids)),
  'Bowling / Owen P.', 'Swapping moves the plan and its people to the other date');

-- Assignments swap between Sundays
select public.swap_assignments('00000000-0000-0000-0000-0000000000a2', '2026-12-06', '2026-12-13');
select is(
  (select count(*)::int from public.assignments where assignment_role_id = (select passing from ids) and date = '2026-12-13'),
  2, 'Assignments swap between Sundays');

-- Calendar helpers
select is(
  (select array_agg(d order by d) from public.building_nights('2026-12-01', '2026-12-31') d),
  array['2026-12-02', '2026-12-16']::date[], 'Building nights are the 1st and 3rd Wednesdays');
select lives_ok($$select public.plan_ahead(public.local_today() + 120)$$, 'A leader can extend the calendar');
select throws_ok($$select public.plan_ahead(public.local_today() + 400)$$, 'P0001', 'You can plan up to a year ahead.',
  'Extending more than a year ahead is refused');

reset role;
select * from finish();
rollback;
