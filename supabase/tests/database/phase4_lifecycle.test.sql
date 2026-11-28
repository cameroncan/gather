-- Year-round upkeep: names (rename, merge, remove), clearing copies of sent messages, and the
-- reminder to confirm a copied-forward program year.
begin;
create extension if not exists pgtap with schema extensions;
select plan(18);

delete from auth.users where email in ('admin@example.com', 'deacons@example.com');
insert into auth.users (id, email, aud, role) values
  ('00000000-0000-0000-0000-000000009001', 'admin@example.com', 'authenticated', 'authenticated'),
  ('00000000-0000-0000-0000-000000009002', 'deacons@example.com', 'authenticated', 'authenticated');

-- Two spellings of one deacon, both on the same Sunday outing and one on that Sunday's passing
insert into public.names (id, year, display_name) values
  ('00000000-0000-0000-0000-00000000aa01', 2026, 'Ethan B.'),
  ('00000000-0000-0000-0000-00000000aa02', 2026, 'Ethan B'),
  ('00000000-0000-0000-0000-00000000aa03', 2026, 'Liam K.');
insert into public.gatherings (id, kind, date, title)
values ('00000000-0000-0000-0000-00000000f401', 'oneoff', '2026-12-20', 'Caroling');
insert into public.gathering_groups values ('00000000-0000-0000-0000-00000000f401', '00000000-0000-0000-0000-0000000000a2');
insert into public.gathering_people (gathering_id, name_id, slot) values
  ('00000000-0000-0000-0000-00000000f401', '00000000-0000-0000-0000-00000000aa01', 'in_charge'),
  ('00000000-0000-0000-0000-00000000f401', '00000000-0000-0000-0000-00000000aa02', 'in_charge'),
  ('00000000-0000-0000-0000-00000000f401', '00000000-0000-0000-0000-00000000aa03', 'in_charge');
insert into public.assignment_roles (id, group_id, name, slots, sort)
values ('00000000-0000-0000-0000-00000000ab01', '00000000-0000-0000-0000-0000000000a2', 'Test passing', 4, 99);
insert into public.assignments (date, assignment_role_id, name_id) values
  ('2026-12-20', '00000000-0000-0000-0000-00000000ab01', '00000000-0000-0000-0000-00000000aa02');

set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009002", "role": "authenticated"}';
select throws_ok($$select public.merge_names('00000000-0000-0000-0000-00000000aa02', '00000000-0000-0000-0000-00000000aa01')$$,
  '42501', null, 'Only admins can merge names');
select throws_ok($$select public.name_list(2026)$$, '42501', null, 'Only admins can see the names list');

set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009001", "role": "authenticated"}';
select is((select (e->>'uses')::int from jsonb_array_elements(public.name_list(2026)) e where e->>'name' = 'Ethan B'), 2,
  'The list counts where a name is used (a date and an assignment)');
select ok((select e->'groups' ? 'Deacons' from jsonb_array_elements(public.name_list(2026)) e where e->>'name' = 'Ethan B'),
  'The list says which groups use a name');

select throws_ok($$select public.rename_name('00000000-0000-0000-0000-00000000aa02', 'ethan b.')$$,
  'P0001', null, 'Renaming to a name already on the list is refused (merge instead)');

select lives_ok($$select public.merge_names('00000000-0000-0000-0000-00000000aa02', '00000000-0000-0000-0000-00000000aa01')$$,
  'An admin can merge two spellings');
select is((select count(*)::int from public.names where id = '00000000-0000-0000-0000-00000000aa02'), 0, 'The merged name is gone');
select is((select count(*)::int from public.gathering_people
            where gathering_id = '00000000-0000-0000-0000-00000000f401' and name_id = '00000000-0000-0000-0000-00000000aa01'), 1,
  'Listed twice on the same date becomes listed once');
select is((select count(*)::int from public.gathering_people where gathering_id = '00000000-0000-0000-0000-00000000f401'), 2,
  'Other people on that date are untouched');
select is((select name_id from public.assignments where assignment_role_id = '00000000-0000-0000-0000-00000000ab01'),
  '00000000-0000-0000-0000-00000000aa01'::uuid, 'Assignments move to the kept name');
select throws_ok($$select public.merge_names('00000000-0000-0000-0000-00000000aa01', '00000000-0000-0000-0000-00000000aa01')$$,
  '22023', null, 'A name can''t be merged with itself');

select lives_ok($$select public.rename_name('00000000-0000-0000-0000-00000000aa01', '  Ethan   Brown ')$$, 'An admin can rename');
select is((select display_name from public.names where id = '00000000-0000-0000-0000-00000000aa01'), 'Ethan Brown',
  'Renaming tidies spaces');

select public.remove_name('00000000-0000-0000-0000-00000000aa03');
select is((select count(*)::int from public.gathering_people where gathering_id = '00000000-0000-0000-0000-00000000f401'), 1,
  'Removing a name takes it off every date');
reset role;

-- Copies of sent messages are cleared a week after their dates
insert into public.announcements (id, community_id, type, covers_from, covers_to, status, sent_at, snapshot_text, snapshot_data) values
  ('00000000-0000-0000-0000-00000000ac01', '00000000-0000-0000-0000-00000000c001', 'reminder',
   public.local_today() - 10, public.local_today() - 10, 'sent', now(), 'Pizza at 12 Elm St', '{}'),
  ('00000000-0000-0000-0000-00000000ac02', '00000000-0000-0000-0000-00000000c001', 'reminder',
   public.local_today() - 2, public.local_today() - 2, 'sent', now(), 'Pizza at 12 Elm St', '{}');

-- A copied-forward year starting in a month (inserted without its triggers: only the reminder is
-- under test here, not how a new year reshapes the calendar)
set local session_replication_role = replica;
insert into public.schedule_versions (label, effective_from, status, activity_weekday, activity_start, activity_end, default_location_id, building_nights)
select 'Test year', public.local_today() + 30, 'provisional', activity_weekday, activity_start, activity_end, default_location_id, building_nights
  from public.schedule_versions where status = 'final' order by effective_from desc limit 1;
insert into public.community_schedules
select (select id from public.schedule_versions where label = 'Test year'), community_id, activity_cadence,
       sunday_lesson_start, sunday_lesson_end, digest_weekday, digest_time, reminder_time
  from public.community_schedules
 where schedule_version_id = (select id from public.schedule_versions where status = 'final' order by effective_from desc limit 1);
delete from public.notifications;
set local session_replication_role = origin;

select public.run_nightly();
select is((select snapshot_text from public.announcements where id = '00000000-0000-0000-0000-00000000ac01'), null,
  'A sent message''s copy is cleared a week after its date');
select is((select snapshot_text from public.announcements where id = '00000000-0000-0000-0000-00000000ac02'), 'Pizza at 12 Elm St',
  'A recent one is kept (later reminders compare against it)');
select is((select count(*)::int from public.notifications where subject = 'Set up the Test year program year'),
  (select count(*)::int from public.people where is_admin), 'Every admin is emailed about the copied-forward year');
select public.run_nightly();
select is((select count(*)::int from public.notifications where subject = 'Set up the Test year program year'),
  (select count(*)::int from public.people where is_admin), '... once');

select * from finish();
rollback;
