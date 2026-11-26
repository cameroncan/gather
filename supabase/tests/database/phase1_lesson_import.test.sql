-- Importing lessons replaces a month's catalog, and untouched defaults follow the catalog.
begin;
create extension if not exists pgtap with schema extensions;
select plan(10);

delete from public.gatherings where date between '2026-11-01' and '2027-01-31';
delete from vault.secrets where name in ('gather_project_url', 'gather_lesson_import_secret');
update public.groups set lesson_audience = 'young_women' where id = '00000000-0000-0000-0000-0000000000a1';
update public.groups set lesson_audience = 'aaronic_priesthood' where id in ('00000000-0000-0000-0000-0000000000a2', '00000000-0000-0000-0000-0000000000a3');

-- An earlier import put the last lesson on the 5th Sunday (Jan 31).
select public.import_lessons('[
  {"sunday": "2026-12-06", "audience": "all", "title": "December chapter", "url": "https://www.churchofjesuschrist.org/study/ftsoy/2026/12/fsy-lessons/01"},
  {"sunday": "2027-01-03", "audience": "all", "title": "January chapter", "url": "https://www.churchofjesuschrist.org/study/ftsoy/2027/01/fsy-lessons/01"},
  {"sunday": "2027-01-31", "audience": "young_women", "title": "Old daughter", "url": "https://www.churchofjesuschrist.org/study/ftsoy/2027/01/fsy-lessons/04a"},
  {"sunday": "2027-01-31", "audience": "aaronic_priesthood", "title": "Old son", "url": "https://www.churchofjesuschrist.org/study/ftsoy/2027/01/fsy-lessons/04b"}
]'::jsonb);
select public.generate_gatherings('2026-12-01', '2027-01-31');
select public.fill_default_lessons('2026-12-01', '2027-01-31');

create temp table slot as
select g.id, g.date, g.slot_group_id from public.gatherings g
 where g.kind = 'lesson' and g.date in ('2027-01-24', '2027-01-31') and g.origin = 'generated';
grant select on slot to authenticated;
select is((select title from public.gatherings where id = (select id from slot where date = '2027-01-31' and slot_group_id = '00000000-0000-0000-0000-0000000000a2')),
  'Old son', 'Before: the 5th Sunday holds the old default');

-- A leader writes their own lesson on the 5th Sunday for the Teachers.
update public.gatherings set title = 'Teachers'' own lesson', customized = true
 where id = (select id from slot where date = '2027-01-31' and slot_group_id = '00000000-0000-0000-0000-0000000000a3');

-- The new import puts it on the 4th Sunday (Jan 24) and covers January only.
select ok(public.import_lessons('[
  {"sunday": "2027-01-03", "audience": "all", "title": "January chapter", "url": "https://www.churchofjesuschrist.org/study/ftsoy/2027/01/fsy-lessons/01"},
  {"sunday": "2027-01-24", "audience": "young_women", "title": "New daughter", "url": "https://www.churchofjesuschrist.org/study/ftsoy/2027/01/fsy-lessons/04a"},
  {"sunday": "2027-01-24", "audience": "aaronic_priesthood", "title": "New son", "url": "https://www.churchofjesuschrist.org/study/ftsoy/2027/01/fsy-lessons/04b"}
]'::jsonb) >= 6, 'Import reports the lesson slots it changed');

select ok(not exists (select 1 from public.lesson_catalog where sunday = '2027-01-31'), 'The old 5th-Sunday catalog rows are gone');
select ok(exists (select 1 from public.lesson_catalog where sunday = '2026-12-06'), 'Months not in the import are kept');
select is((select title from public.gatherings where id = (select id from slot where date = '2027-01-24' and slot_group_id = '00000000-0000-0000-0000-0000000000a2')),
  'New son', 'The 4th Sunday gets the quorum lesson');
select is((select title from public.gatherings where id = (select id from slot where date = '2027-01-24' and slot_group_id = '00000000-0000-0000-0000-0000000000a1')),
  'New daughter', 'and the Young Women lesson');
select is((select (title, lesson_url)::text from public.gatherings where id = (select id from slot where date = '2027-01-31' and slot_group_id = '00000000-0000-0000-0000-0000000000a2')),
  '(,)', 'The untouched 5th-Sunday default is emptied');
select is((select title from public.gatherings where id = (select id from slot where date = '2027-01-31' and slot_group_id = '00000000-0000-0000-0000-0000000000a3')),
  'Teachers'' own lesson', 'A leader''s own lesson is never touched');

select is(public.request_lesson_import(), null, 'The weekly job does nothing until Vault holds its address and secret');

delete from auth.users where email = 'deacons@example.com';
insert into auth.users (id, email, aud, role)
values ('00000000-0000-0000-0000-000000009002', 'deacons@example.com', 'authenticated', 'authenticated');
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009002", "role": "authenticated"}';
select throws_ok($$select public.import_lessons('[]'::jsonb)$$, '42501', null, 'Leaders can''t import lessons');
reset role;

select * from finish();
rollback;
