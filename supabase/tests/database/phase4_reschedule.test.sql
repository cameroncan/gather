-- When the activity night changes, leaders' plans move with it (Phase 4, part 2).
begin;
create extension if not exists pgtap with schema extensions;
select plan(20);

-- A clean future (rolled back at the end, so local data is untouched)
delete from public.gatherings where date >= public.local_today();
delete from public.blackouts where date >= public.local_today();
delete from public.schedule_versions where effective_from > public.local_today();
delete from public.notifications;
select public.generate_gatherings(public.local_today(), public.local_today() + 90);

delete from auth.users where email in ('admin@example.com');
insert into auth.users (id, email, aud, role) values
  ('00000000-0000-0000-0000-000000009001', 'admin@example.com', 'authenticated', 'authenticated');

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

-- d1: a Wednesday a week or more out that isn't a building night; dB: one that is
create temp table d as
select (select min(g.date) from public.gatherings g
         where g.kind = 'activity' and g.date > public.local_today() + 7 and extract(doy from g.date) > 1
           and not public.is_building_night(g.date)) as d1,
       (select min(g.date) from public.gatherings g
         where g.kind = 'activity' and g.date > public.local_today() + 7 and public.is_building_night(g.date)) as db;
grant select on yr, d to authenticated;

-- Plans (written as the system, marked as a leader's work)
create temp table plan as
select (select id from public.gatherings where slot_group_id = '00000000-0000-0000-0000-0000000000a2' and kind = 'activity' and date = (select d1 from d)) as deacons,
       (select id from public.gatherings where slot_group_id = '00000000-0000-0000-0000-0000000000a3' and kind = 'activity' and date = (select d1 from d)) as teachers,
       (select id from public.gatherings where slot_group_id = '00000000-0000-0000-0000-0000000000a1' and kind = 'activity' and date = (select d1 from d)) as yw,
       (select id from public.gatherings where slot_group_id = '00000000-0000-0000-0000-0000000000b3' and kind = 'activity' and date = (select db from d)) as boys,
       (select id from public.gatherings where slot_group_id = '00000000-0000-0000-0000-0000000000a4' and kind = 'activity' and date = (select db from d)) as priests;
grant select on plan to authenticated;

update public.gatherings set title = 'Chair soccer', customized = true where id = (select deacons from plan);
insert into public.names (id, year, display_name) values ('00000000-0000-0000-0000-00000000aa01', extract(year from (select d1 from d))::int, 'Ethan B.');
insert into public.gathering_people (gathering_id, name_id, slot) values ((select deacons from plan), '00000000-0000-0000-0000-00000000aa01', 'in_charge');
update public.gatherings set title = 'Baking', start_time = '18:00', customized = true where id = (select yw from plan);
update public.gatherings set title = 'Obstacle course', location_id = '00000000-0000-0000-0000-00000000a002', customized = true
 where id = (select boys from plan);

set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009001", "role": "authenticated"}';
select public.combine_gathering((select deacons from plan), '00000000-0000-0000-0000-0000000000a3');

-- ---------------------------------------------------------------- nowhere to go: still refused
reset role;
insert into public.blackouts (date, applies_to, community_id, reason)
values ((select d1 from d) - 1, 'activity', '00000000-0000-0000-0000-00000000c001', 'Stake youth night');
set local role authenticated;
select throws_ok($$select public.save_program_year((select v || '{"activity_weekday": 2}' from yr), (select c from yr))$$,
  'P0001', null, 'A plan with no new night to go to (blacked out) still refuses the change');
reset role;
delete from public.blackouts where date = (select d1 from d) - 1;
set local role authenticated;

-- ---------------------------------------------------------------- preview
select is((select jsonb_array_length(public.save_program_year((select v || '{"activity_weekday": 2, "activity_start": "18:30"}' from yr), (select c from yr), true) -> 'moved')),
  3, 'Preview lists the three plans that would move');
select is((select date from public.gatherings where id = (select deacons from plan)), (select d1 from d), 'Preview moves nothing');

-- ---------------------------------------------------------------- Wednesday → Tuesday, 6:30
savepoint before_move;
select lives_ok($$select public.save_program_year((select v || '{"activity_weekday": 2, "activity_start": "18:30"}' from yr), (select c from yr))$$,
  'Wednesday → Tuesday saves with plans on the calendar');
select is((select date from public.gatherings where id = (select deacons from plan)), (select d1 from d) - 1,
  'A weekly plan moves to Tuesday the same week');
select is((select title from public.gatherings where id = (select deacons from plan)), 'Chair soccer', '... keeping its title');
select is((select count(*)::int from public.gathering_people where gathering_id = (select deacons from plan)), 1, '... and who''s in charge');
select is((select start_time from public.gatherings where id = (select deacons from plan)), '18:30'::time,
  '... and taking the new default time');
select is((select date from public.gatherings where id = (select teachers from plan)), (select d1 from d) - 1,
  'The group combined into it comes along');
select is((select count(*)::int from public.gatherings where slot_group_id = '00000000-0000-0000-0000-0000000000a3' and kind = 'activity' and date = (select d1 from d) - 1),
  1, '... without a second Teachers slot that night');
select is((select start_time from public.gatherings where id = (select yw from plan)), '18:00'::time,
  'A leader''s own start time stays');
select ok((select extract(dow from date) = 2 and public.is_building_night(date) and holds_gym
             and ((extract(day from date)::int - 1) / 7) = ((extract(day from (select db from d))::int - 1) / 7)
             from public.gatherings where id = (select boys from plan)),
  'A building-night plan moves to the same Tuesday of the month and keeps the gym');
select is((select count(*)::int from public.gatherings
            where kind = 'activity' and origin = 'generated' and status <> 'merged'
              and date >= public.local_today() and extract(dow from date) = 3),
  0, 'No Wednesday activities remain');

reset role;
select ok((select count(*) = 1 and bool_and(n.body like '%Chair soccer%') from public.notifications n
             join public.people p on p.id = n.person_id where p.name = 'Deacons Leader'),
  'The Deacons leader is emailed what moved');
select ok((select count(*) = 1 and bool_and(n.body like '%Obstacle course%' and n.body not like '%Chair soccer%')
             from public.notifications n join public.people p on p.id = n.person_id where p.name = 'Primary Leader'),
  'The Primary leader hears only about their own');
select is((select count(*)::int from public.notifications n join public.people p on p.id = n.person_id where p.name = 'Dev Admin'),
  0, 'Nobody else is emailed');
rollback to savepoint before_move;

-- ---------------------------------------------------------------- building nights move to the 2nd and 4th
update public.gatherings set location_id = '00000000-0000-0000-0000-00000000a001' where id = (select boys from plan);
update public.gatherings set title = 'Dodgeball', location_id = '00000000-0000-0000-0000-00000000a002', customized = true
 where id = (select priests from plan);
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009001", "role": "authenticated"}';
select throws_ok($$select public.save_program_year((select v || '{"building_nights": [2, 4]}' from yr), (select c from yr))$$,
  'P0001', null, 'A Primary plan on a night that stops being a building night refuses the change (Primary only meets on those)');

reset role;
set local request.jwt.claims = '{}';
update public.gatherings set title = null, location_id = '00000000-0000-0000-0000-00000000a001', customized = false
 where id = (select boys from plan);
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009001", "role": "authenticated"}';
create temp table nights as
select public.save_program_year((select v || '{"building_nights": [2, 4]}' from yr), (select c from yr)) as s;
select is((select jsonb_array_length(s -> 'released') from nights), 1, 'Once that''s cleared, the change reports the gym hold it gave up');
select ok((select not holds_gym and title = 'Dodgeball' and date = (select db from d) from public.gatherings where id = (select priests from plan)),
  '... and the Priests'' activity stays, back at the church');
select is((select jsonb_array_length(s -> 'conflicts') from nights), 0, '... with nothing blocking it');

select * from finish();
rollback;
