-- Settings: program-year changes reshape the calendar safely; blackouts and groups too.
begin;
create extension if not exists pgtap with schema extensions;
select plan(24);

-- A clean future (rolled back at the end, so local data is untouched).
delete from public.gatherings where date >= public.local_today();
delete from public.blackouts where date >= public.local_today();
delete from public.schedule_versions where effective_from > public.local_today();
select public.generate_gatherings(public.local_today(), public.local_today() + 90);

delete from auth.users where email in ('admin@example.com', 'deacons@example.com');
insert into auth.users (id, email, aud, role) values
  ('00000000-0000-0000-0000-000000009001', 'admin@example.com', 'authenticated', 'authenticated'),
  ('00000000-0000-0000-0000-000000009002', 'deacons@example.com', 'authenticated', 'authenticated');

-- The current program year, as the settings screen would send it
create temp table yr as
select jsonb_build_object(
         'id', v.id, 'label', v.label, 'effective_from', v.effective_from,
         'activity_weekday', v.activity_weekday, 'activity_start', v.activity_start,
         'activity_end', v.activity_end, 'default_location_id', v.default_location_id,
         'building_nights', to_jsonb(v.building_nights)) as v,
       (select jsonb_agg(to_jsonb(cs) - 'schedule_version_id') from public.community_schedules cs
         where cs.schedule_version_id = v.id) as c
  from public.schedule_versions v
 where v.effective_from <= public.local_today()
 order by v.effective_from desc limit 1;
grant select on yr to authenticated;

create temp table wed as
select min(date) as d from public.gatherings
 where kind = 'activity' and slot_group_id = '00000000-0000-0000-0000-0000000000a2' and date > public.local_today() + 7;
grant select on wed to authenticated;

set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009002", "role": "authenticated"}';
select throws_ok($$select public.save_program_year((select v from yr), (select c from yr))$$,
  '42501', null, 'Leaders can''t change the program year');

set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009001", "role": "authenticated"}';

-- ---------------------------------------------------------------- preview changes nothing
create temp table pv as
select public.save_program_year((select v || '{"activity_weekday": 2}' from yr), (select c from yr), true) as s;
select ok((select (s ->> 'removed')::int > 0 and (s ->> 'added')::int > 0 from pv),
  'Preview of Wednesday → Tuesday reports slots removed and added');
select is((select extract(dow from d)::int from wed), 3, 'Preview keeps Wednesday activities');
select is((select activity_weekday::int from public.schedule_versions where id = ((select v from yr) ->> 'id')::uuid), 3,
  'Preview keeps the setting');

-- ---------------------------------------------------------------- a leader's plan moves with the night
-- (the moves themselves are tested in phase4_reschedule)
update public.gatherings set title = 'Chair soccer'
 where kind = 'activity' and slot_group_id = '00000000-0000-0000-0000-0000000000a2' and date = (select d from wed);
select is((select jsonb_array_length(public.save_program_year((select v || '{"activity_weekday": 2}' from yr), (select c from yr), true) -> 'moved')),
  1, 'Preview lists the planned activity that would move to Tuesday');
select is((select jsonb_array_length(public.save_program_year((select v || '{"activity_weekday": 2}' from yr), (select c from yr), true) -> 'conflicts')),
  0, '... and nothing in the way');

-- ---------------------------------------------------------------- time change
select lives_ok($$select public.save_program_year((select v || '{"activity_start": "18:30"}' from yr), (select c from yr))$$,
  'Moving the start time to 6:30 saves');
select is((select start_time from public.gatherings
            where kind = 'activity' and slot_group_id = '00000000-0000-0000-0000-0000000000a3' and date = (select d from wed)),
  '18:30'::time, 'Untouched activities take the new time');
select ok(not (select customized from public.gatherings
            where kind = 'activity' and slot_group_id = '00000000-0000-0000-0000-0000000000a3' and date = (select d from wed)),
  'and that isn''t counted as a leader''s edit');
select is((select start_time from public.gatherings
            where kind = 'activity' and slot_group_id = '00000000-0000-0000-0000-0000000000a2' and date = (select d from wed)),
  '19:00'::time, 'A planned activity keeps its time');

-- ---------------------------------------------------------------- Tuesday, once the plan moves
reset role;  -- undo the plan as the system, not as a leader
set local request.jwt.claims = '{}';
update public.gatherings set title = null, customized = false
 where kind = 'activity' and slot_group_id = '00000000-0000-0000-0000-0000000000a2' and date = (select d from wed);
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009001", "role": "authenticated"}';
select lives_ok($$select public.save_program_year((select v || '{"activity_weekday": 2}' from yr), (select c from yr))$$,
  'With nothing planned, Wednesday → Tuesday saves');
select is((select count(*)::int from public.gatherings
            where kind = 'activity' and origin = 'generated' and date >= public.local_today() and extract(dow from date) = 3),
  0, 'No Wednesday activities remain');
select ok((select count(*) > 0 from public.gatherings
            where kind = 'activity' and origin = 'generated' and date >= public.local_today() and extract(dow from date) = 2),
  'Tuesday activities exist');

-- ---------------------------------------------------------------- new program year
select throws_ok($$select public.save_program_year((select v - 'id' from yr), (select c from yr))$$,
  'P0001', null, 'A new program year can''t start in the past');
select lives_ok($$select public.save_program_year(
    (select v - 'id' || jsonb_build_object('label', 'Spring', 'effective_from', public.local_today() + 30, 'activity_weekday', 4) from yr),
    (select c from yr))$$,
  'A new program year can start mid-year');
select ok((select count(*) = 0 from public.gatherings
            where kind = 'activity' and origin = 'generated' and date >= public.local_today() + 30 and extract(dow from date) <> 4),
  'From then on, activities are on Thursdays');

-- ---------------------------------------------------------------- blackouts both ways
reset role;
create temp table sun as select min(date) as d from public.gatherings where kind = 'lesson' and date > public.local_today() + 7;
grant select on sun to authenticated;
set local role authenticated;
insert into public.blackouts (date, applies_to, reason) values ((select d from sun), 'sunday', 'Stake conference');
select is((select count(*)::int from public.gatherings where kind = 'lesson' and date = (select d from sun)), 0,
  'A Sunday blackout clears the lessons');
delete from public.blackouts where date = (select d from sun);
select ok((select count(*) >= 4 from public.gatherings where kind = 'lesson' and date = (select d from sun)),
  'Removing it brings the lessons back');

-- ---------------------------------------------------------------- groups
update public.groups set active = false where id = '00000000-0000-0000-0000-0000000000a4';
select is((select count(*)::int from public.gatherings where slot_group_id = '00000000-0000-0000-0000-0000000000a4' and date >= public.local_today()),
  0, 'Retiring a group removes its untouched future slots');
update public.groups set active = true where id = '00000000-0000-0000-0000-0000000000a4';
select ok((select count(*) > 0 from public.gatherings where slot_group_id = '00000000-0000-0000-0000-0000000000a4' and date >= public.local_today()),
  'Bringing it back fills its calendar again');

-- ---------------------------------------------------------------- places
select throws_ok($$update public.locations set active = false where id = (select default_location_id from public.schedule_versions limit 1)$$,
  'P0001', null, 'The default place can''t be retired');

-- ---------------------------------------------------------------- deleting combined gatherings
reset role;
create temp table pair as
select (select id from public.gatherings where kind = 'activity' and slot_group_id = '00000000-0000-0000-0000-0000000000a2' and date > public.local_today() + 7 order by date limit 1) as a,
       (select id from public.gatherings where kind = 'activity' and slot_group_id = '00000000-0000-0000-0000-0000000000a3' and date > public.local_today() + 7 order by date limit 1) as b;
select public.combine_gathering((select a from pair), '00000000-0000-0000-0000-0000000000a3');
select is((select status::text from public.gatherings where id = (select b from pair)), 'merged', 'Teachers'' slot folded in');
select lives_ok($$delete from public.gatherings where id in ((select a from pair), (select b from pair))$$,
  'A combined gathering and its folded slot can be deleted together');
delete from public.gatherings where id = (select a from pair);
select lives_ok($$delete from public.gatherings where false$$, 'Deleting nothing is fine');

select * from finish();
rollback;
