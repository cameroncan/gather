-- Default youth Sunday lessons (For the Strength of Youth) fill empty lesson slots.
begin;
create extension if not exists pgtap with schema extensions;
select plan(9);

delete from public.gatherings where date between '2026-11-01' and '2027-01-31';
update public.groups set lesson_audience = 'young_women' where id = '00000000-0000-0000-0000-0000000000a1';
update public.groups set lesson_audience = 'aaronic_priesthood' where id in ('00000000-0000-0000-0000-0000000000a2', '00000000-0000-0000-0000-0000000000a3');
insert into public.lesson_catalog (sunday, audience, title, url, source) values
  ('2026-12-06', 'all',                'Test chapter',      'https://www.churchofjesuschrist.org/test/01', 'test'),
  ('2026-12-27', 'young_women',        'Test daughter',     'https://www.churchofjesuschrist.org/test/04a', 'test'),
  ('2026-12-27', 'aaronic_priesthood', 'Test son',          'https://www.churchofjesuschrist.org/test/04b', 'test')
on conflict (sunday, audience) do update set title = excluded.title, url = excluded.url;
select public.generate_gatherings('2026-12-01', '2026-12-31');
select ok(public.fill_default_lessons('2026-12-01', '2026-12-31') >= 4, 'Empty lesson slots are filled');

create temp table l as
select g.id, g.date, g.slot_group_id, g.title, g.lesson_url, g.customized
  from public.gatherings g where g.kind = 'lesson' and g.date in ('2026-12-06', '2026-12-27');
grant select on l to authenticated;
select is((select title from l where date = '2026-12-06' and slot_group_id = '00000000-0000-0000-0000-0000000000a2'),
  'Test chapter', 'Shared lessons go to every youth group');
select is((select title from l where date = '2026-12-27' and slot_group_id = '00000000-0000-0000-0000-0000000000a1'),
  'Test daughter', 'Young Women get the Young Women last-Sunday lesson');
select is((select title from l where date = '2026-12-27' and slot_group_id = '00000000-0000-0000-0000-0000000000a2'),
  'Test son', 'Quorums get the Aaronic Priesthood last-Sunday lesson');
select is((select lesson_url from l where date = '2026-12-27' and slot_group_id = '00000000-0000-0000-0000-0000000000a2'),
  'https://www.churchofjesuschrist.org/test/04b', 'The lesson link is filled too');
select ok(not exists (select 1 from l where customized), 'Filled defaults are not counted as a leader''s edit');

delete from auth.users where email = 'deacons@example.com';
insert into auth.users (id, email, aud, role)
values ('00000000-0000-0000-0000-000000009002', 'deacons@example.com', 'authenticated', 'authenticated');
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009002", "role": "authenticated"}';

select public.combine_gathering(
  (select id from l where date = '2026-12-06' and slot_group_id = '00000000-0000-0000-0000-0000000000a2'),
  '00000000-0000-0000-0000-0000000000a3');
select is((select status::text from public.gatherings where id = (select id from l where date = '2026-12-06' and slot_group_id = '00000000-0000-0000-0000-0000000000a3')),
  'merged', 'A slot holding only the default lesson folds in when combined');

update public.gatherings set title = 'Our own lesson'
 where id = (select id from l where date = '2026-12-27' and slot_group_id = '00000000-0000-0000-0000-0000000000a2');
select ok((select customized from public.gatherings where id = (select id from l where date = '2026-12-27' and slot_group_id = '00000000-0000-0000-0000-0000000000a2')),
  'A leader changing the lesson counts as an edit');
reset role;
select is(public.fill_default_lessons('2026-12-27', '2026-12-27'), 0, 'Filling never overwrites a leader''s lesson');

select * from finish();
rollback;
