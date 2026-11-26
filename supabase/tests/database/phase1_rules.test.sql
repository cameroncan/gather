-- Phase 1 rules: generation, building nights, gym holds, names, assignments, blackouts,
-- program years, the admin invariant and row-level security.
-- Run with: npx supabase test db
begin;
create extension if not exists pgtap with schema extensions;
select plan(39);

-- Start from a clean slate for these dates (rolled back at the end, so local data is untouched).
delete from public.gatherings where date between '2026-11-01' and '2027-01-31';
delete from public.assignments where date between '2026-11-01' and '2027-01-31';
delete from public.blackouts where date between '2026-11-01' and '2027-01-31';

select public.generate_gatherings('2026-12-01', '2026-12-31');

-- ---------------------------------------------------------------- building nights
select ok(public.is_building_night('2026-12-02'), '1st Wednesday is a building night');
select ok(not public.is_building_night('2026-12-09'), '2nd Wednesday is not a building night');
select ok(public.is_building_night('2026-12-16'), '3rd Wednesday is a building night');

-- ---------------------------------------------------------------- generation
select is(
  (select count(*)::int from public.gatherings g join public.groups gr on gr.id = g.slot_group_id
    where gr.community_id = '00000000-0000-0000-0000-00000000c001' and g.kind = 'activity'
      and g.date between '2026-12-01' and '2026-12-31'),
  20, 'Youth: 4 groups × 5 Wednesdays in December');
select is(
  (select count(*)::int from public.gatherings g join public.groups gr on gr.id = g.slot_group_id
    where gr.community_id = '00000000-0000-0000-0000-00000000c002' and g.kind = 'activity'
      and g.date between '2026-12-01' and '2026-12-31'),
  8, 'Primary: 4 groups × 2 building nights in December');
select is(
  (select count(*)::int from public.gatherings g join public.groups gr on gr.id = g.slot_group_id
    where gr.community_id = '00000000-0000-0000-0000-00000000c001' and g.kind = 'lesson'
      and g.date between '2026-12-01' and '2026-12-31'),
  16, 'Youth: 4 groups × 4 Sunday lessons in December');
select is(
  (select count(*)::int from public.gatherings g join public.groups gr on gr.id = g.slot_group_id
    where gr.community_id = '00000000-0000-0000-0000-00000000c002' and g.kind = 'lesson'),
  0, 'Primary has no Sunday lessons');
select is(public.generate_gatherings('2026-12-01', '2026-12-31'), 0, 'Generation is idempotent');
select is(
  (select start_time::text || '-' || end_time::text from public.gatherings
    where slot_group_id = '00000000-0000-0000-0000-0000000000a2' and kind = 'lesson' and date = '2026-12-06'),
  '11:35:00-12:00:00', 'Youth lessons use the 11:35–12:00 default');

-- ---------------------------------------------------------------- gym
select throws_ok(
  $$update public.gatherings set location_id = '00000000-0000-0000-0000-00000000a002'
     where slot_group_id = '00000000-0000-0000-0000-0000000000a2' and kind = 'activity' and date = '2026-12-09'$$,
  'P0001', 'The gym can only be held on building nights.', 'Gym cannot be held on a non-building night');
select lives_ok(
  $$update public.gatherings set location_id = '00000000-0000-0000-0000-00000000a002'
     where slot_group_id = '00000000-0000-0000-0000-0000000000a2' and kind = 'activity' and date = '2026-12-02'$$,
  'Deacons hold the gym on a building night');
select throws_ok(
  $$update public.gatherings set location_id = '00000000-0000-0000-0000-00000000a002'
     where slot_group_id = '00000000-0000-0000-0000-0000000000b3' and kind = 'activity' and date = '2026-12-02'$$,
  'P0001', 'The gym is already held that night by Deacons.', 'A second gym hold the same night is refused, naming the holder');

-- ---------------------------------------------------------------- building-night defaults
select throws_ok(
  $$update public.gatherings set start_time = '18:00'
     where slot_group_id = '00000000-0000-0000-0000-0000000000a1' and kind = 'activity' and date = '2026-12-16'$$,
  'P0001', 'Building nights should keep the default time (7:00 pm–8:30 pm).', 'Non-default time on a building night needs a reason');
select lives_ok(
  $$update public.gatherings set start_time = '18:00', override_reason = 'Temple trip needs an early start'
     where slot_group_id = '00000000-0000-0000-0000-0000000000a1' and kind = 'activity' and date = '2026-12-16'$$,
  'With a reason, the override is allowed');
select is((select count(*)::int from public.rule_overrides), 1, 'The override is logged');
select throws_ok(
  $$update public.gatherings set location_id = null, place_name = 'Smith home'
     where slot_group_id = '00000000-0000-0000-0000-0000000000a3' and kind = 'activity' and date = '2026-12-16'$$,
  'P0001', 'Building nights should stay at the church.', 'Leaving the church on a building night needs a reason');
select lives_ok(
  $$update public.gatherings set start_time = '18:00', location_id = null, place_name = 'Smith home', private_address = '12 Oak St'
     where slot_group_id = '00000000-0000-0000-0000-0000000000a3' and kind = 'activity' and date = '2026-12-09'$$,
  'Other nights can change time and place freely');

-- ---------------------------------------------------------------- names
insert into public.names (id, year, display_name) values
  ('00000000-0000-0000-0000-00000000f001', 2026, '  Ethan   B. '),
  ('00000000-0000-0000-0000-00000000f002', 2027, 'Ethan B.'),
  ('00000000-0000-0000-0000-00000000f003', 2026, 'Jacob T.'),
  ('00000000-0000-0000-0000-00000000f004', 2026, 'Owen P.');
select is((select display_name from public.names where id = '00000000-0000-0000-0000-00000000f001'), 'Ethan B.', 'Names are tidied on entry');
select throws_ok(
  $$insert into public.names (year, display_name) values (2026, 'ethan b.')$$,
  '23505', null, 'The same name cannot be entered twice in one year');
select throws_ok(
  $$insert into public.gathering_people (gathering_id, name_id, slot)
    select id, '00000000-0000-0000-0000-00000000f002', 'in_charge' from public.gatherings
     where slot_group_id = '00000000-0000-0000-0000-0000000000a2' and kind = 'activity' and date = '2026-12-23'$$,
  'P0001', 'Use a name from the same year as the gathering.', 'A 2027 name cannot be used on a 2026 gathering');
select lives_ok(
  $$insert into public.gathering_people (gathering_id, name_id, slot)
    select id, '00000000-0000-0000-0000-00000000f001', 'in_charge' from public.gatherings
     where slot_group_id = '00000000-0000-0000-0000-0000000000a2' and kind = 'activity' and date = '2026-12-30'$$,
  'A same-year name can be used');
select ok(
  (select customized from public.gatherings
    where slot_group_id = '00000000-0000-0000-0000-0000000000a2' and kind = 'activity' and date = '2026-12-30'),
  'Adding a person marks a generated slot as customized');

-- ---------------------------------------------------------------- assignments
select lives_ok(
  $$insert into public.assignments (date, assignment_role_id, name_id)
    select '2026-12-06', r.id, '00000000-0000-0000-0000-00000000f003' from public.assignment_roles r where r.name = 'Bread'$$,
  'Bread is assigned');
select throws_ok(
  $$insert into public.assignments (date, assignment_role_id, name_id)
    select '2026-12-06', r.id, '00000000-0000-0000-0000-00000000f004' from public.assignment_roles r where r.name = 'Bread'$$,
  'P0001', 'All 1 spots for this assignment are filled.', 'An assignment cannot exceed its spots');
select throws_ok(
  $$insert into public.assignments (date, assignment_role_id, name_id)
    select '2026-12-07', r.id, '00000000-0000-0000-0000-00000000f004' from public.assignment_roles r where r.name = 'Passing'$$,
  'P0001', 'Assignments are for Sundays.', 'Assignments must be on a Sunday');

-- ---------------------------------------------------------------- blackouts
insert into public.blackouts (date, applies_to, reason) values ('2026-12-23', 'activity', 'Christmas week');
select is(
  (select count(*)::int from public.gatherings where kind = 'activity' and date = '2026-12-23'),
  0, 'A blackout clears untouched activity slots');
insert into public.blackouts (date, applies_to, reason) values ('2026-12-30', 'activity', 'New Year week');
select is(
  (select count(*)::int from public.gatherings where kind = 'activity' and date = '2026-12-30'),
  1, 'A blackout keeps slots a leader already planned');

-- ---------------------------------------------------------------- program years
select public.generate_gatherings('2027-08-01', '2027-08-10');
select is(
  (select status::text || ' ' || label from public.schedule_versions where effective_from = '2027-08-01'),
  'provisional 2027–28', 'Reaching August creates a provisional program year');

-- ---------------------------------------------------------------- admin invariant
select throws_ok($$update public.people set is_admin = false$$, 'P0001', 'At least one admin is required.', 'The last admin cannot be removed');

-- ---------------------------------------------------------------- permissions (as the Deacons leader)
-- Start from a known sign-in account (any real local one is restored by the rollback).
delete from auth.users where email = 'deacons@example.com';
insert into auth.users (id, email, aud, role)
values ('00000000-0000-0000-0000-000000009002', 'deacons@example.com', 'authenticated', 'authenticated');
select is(
  (select auth_user_id from public.people where email = 'deacons@example.com'),
  '00000000-0000-0000-0000-000000009002'::uuid, 'Signing in links the auth user to the person by email');

set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009002", "role": "authenticated"}';

select ok((select count(*) from public.gatherings) > 0, 'A leader can read gatherings');

update public.gatherings set title = 'Food bank service'
 where slot_group_id = '00000000-0000-0000-0000-0000000000a2' and kind = 'activity' and date = '2026-12-16';
select is(
  (select title from public.gatherings where slot_group_id = '00000000-0000-0000-0000-0000000000a2' and kind = 'activity' and date = '2026-12-16'),
  'Food bank service', 'A leader can edit their own group');

update public.gatherings set title = 'Not mine'
 where slot_group_id = '00000000-0000-0000-0000-0000000000a3' and kind = 'activity' and date = '2026-12-16';
select is(
  (select title from public.gatherings where slot_group_id = '00000000-0000-0000-0000-0000000000a3' and kind = 'activity' and date = '2026-12-16'),
  null, 'A leader cannot edit another group');

select throws_ok($$insert into public.locations (name) values ('Park')$$, '42501', null, 'A leader cannot change settings');
select is((select count(*)::int from public.people), 1, 'A leader sees only their own person row (no emails)');
select is((select count(*)::int from public.people_directory), 3, 'A leader sees everyone''s name in the directory');
select throws_ok($$select public.generate_gatherings('2027-01-01', '2027-01-02')$$, '42501', null, 'A leader cannot run generation directly');

insert into public.gatherings (id, kind, date, start_time, title, location_id)
values ('00000000-0000-0000-0000-000000009100', 'oneoff', '2026-12-05', '10:00', 'Christmas service project', '00000000-0000-0000-0000-00000000a001');
insert into public.gathering_groups values ('00000000-0000-0000-0000-000000009100', '00000000-0000-0000-0000-0000000000a2');
insert into public.gathering_groups values ('00000000-0000-0000-0000-000000009100', '00000000-0000-0000-0000-0000000000a3');
select is(
  (select count(*)::int from public.gathering_groups where gathering_id = '00000000-0000-0000-0000-000000009100'),
  2, 'A leader can create a one-off and combine it with another group');

insert into public.gatherings (id, kind, date, title)
values ('00000000-0000-0000-0000-000000009101', 'oneoff', '2026-12-12', 'Not my group');
select throws_ok(
  $$insert into public.gathering_groups values ('00000000-0000-0000-0000-000000009101', '00000000-0000-0000-0000-0000000000b1')$$,
  '42501', null, 'The first group on a new gathering must be one the leader leads');

reset role;
select * from finish();
rollback;
