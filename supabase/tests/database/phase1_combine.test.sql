-- Combining groups, uncombining, deleting combined gatherings, and ensure_name.
begin;
create extension if not exists pgtap with schema extensions;
select plan(14);

-- Start from a clean slate for these dates (rolled back at the end, so local data is untouched).
delete from public.gatherings where date between '2026-11-01' and '2027-01-31';
delete from public.assignments where date between '2026-11-01' and '2027-01-31';
delete from public.blackouts where date between '2026-11-01' and '2027-01-31';

select public.generate_gatherings('2026-12-01', '2026-12-31');

-- Start from a known sign-in account (any real local one is restored by the rollback).
delete from auth.users where email = 'deacons@example.com';
insert into auth.users (id, email, aud, role)
values ('00000000-0000-0000-0000-000000009002', 'deacons@example.com', 'authenticated', 'authenticated');
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009002", "role": "authenticated"}';

-- Deacons (a2) combine their Dec 9 activity with Teachers (a3)
select lives_ok(
  $$select public.combine_gathering(
      (select id from public.gatherings where slot_group_id = '00000000-0000-0000-0000-0000000000a2' and kind = 'activity' and date = '2026-12-09'),
      '00000000-0000-0000-0000-0000000000a3')$$,
  'A leader can combine their activity with another group');
select is(
  (select status::text from public.gatherings where slot_group_id = '00000000-0000-0000-0000-0000000000a3' and kind = 'activity' and date = '2026-12-09'),
  'merged', 'The other group''s untouched slot folds into the combined gathering');
select ok(
  not (select customized from public.gatherings where slot_group_id = '00000000-0000-0000-0000-0000000000a3' and kind = 'activity' and date = '2026-12-09'),
  'Folding a slot does not mark it as planned work');
select is(
  (select count(*)::int from public.gathering_groups gg join public.gatherings g on g.id = gg.gathering_id
    where g.slot_group_id = '00000000-0000-0000-0000-0000000000a2' and g.kind = 'activity' and g.date = '2026-12-09'),
  2, 'The combined gathering lists both groups');

-- Undo it
select lives_ok(
  $$select public.uncombine_gathering(
      (select id from public.gatherings where slot_group_id = '00000000-0000-0000-0000-0000000000a2' and kind = 'activity' and date = '2026-12-09'),
      '00000000-0000-0000-0000-0000000000a3')$$,
  'A leader can uncombine');
select is(
  (select status::text from public.gatherings where slot_group_id = '00000000-0000-0000-0000-0000000000a3' and kind = 'activity' and date = '2026-12-09'),
  'planned', 'Uncombining gives the group its own slot back');

select throws_ok(
  $$select public.uncombine_gathering(
      (select id from public.gatherings where slot_group_id = '00000000-0000-0000-0000-0000000000a2' and kind = 'activity' and date = '2026-12-09'),
      '00000000-0000-0000-0000-0000000000a2')$$,
  'P0001', 'A gathering needs at least one group.', 'The last group cannot be removed');

-- A group whose leader already planned that night cannot be absorbed
reset role;
update public.gatherings set title = 'Teachers plan'
 where slot_group_id = '00000000-0000-0000-0000-0000000000a3' and kind = 'activity' and date = '2026-12-16';
update public.gatherings set customized = true
 where slot_group_id = '00000000-0000-0000-0000-0000000000a3' and kind = 'activity' and date = '2026-12-16';
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009002", "role": "authenticated"}';
select lives_ok(
  $$select public.combine_gathering(
      (select id from public.gatherings where slot_group_id = '00000000-0000-0000-0000-0000000000a2' and kind = 'activity' and date = '2026-12-16'),
      '00000000-0000-0000-0000-0000000000a3')$$,
  'Combining with a group that already planned that day is allowed');
select is(
  (select status::text from public.gatherings where slot_group_id = '00000000-0000-0000-0000-0000000000a3' and kind = 'activity' and date = '2026-12-16'),
  'planned', 'Their own plan is kept (they now have two plans that day to resolve)');
reset role;
update public.gatherings set title = null, customized = true
 where slot_group_id = '00000000-0000-0000-0000-0000000000a3' and kind = 'activity' and date = '2026-12-16';
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009002", "role": "authenticated"}';
select public.combine_gathering(
  (select id from public.gatherings where slot_group_id = '00000000-0000-0000-0000-0000000000a2' and kind = 'activity' and date = '2026-12-16'),
  '00000000-0000-0000-0000-0000000000a3');
select is(
  (select status::text from public.gatherings where slot_group_id = '00000000-0000-0000-0000-0000000000a3' and kind = 'activity' and date = '2026-12-16'),
  'merged', 'Combining again after their plan was moved away folds the emptied slot');

-- Deleting a combined one-off restores the folded slot
insert into public.gatherings (id, kind, date, start_time, title, location_id)
values ('00000000-0000-0000-0000-000000009200', 'oneoff', '2026-12-30', '18:00', 'Combined event', '00000000-0000-0000-0000-00000000a001');
insert into public.gathering_groups values ('00000000-0000-0000-0000-000000009200', '00000000-0000-0000-0000-0000000000a2');
reset role;
-- Simulate a merged activity slot pointing at the one-off
update public.gatherings set status = 'merged', merged_into_id = '00000000-0000-0000-0000-000000009200'
 where slot_group_id = '00000000-0000-0000-0000-0000000000a4' and kind = 'activity' and date = '2026-12-30';
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009002", "role": "authenticated"}';
delete from public.gatherings where id = '00000000-0000-0000-0000-000000009200';
reset role;
select is(
  (select status::text from public.gatherings where slot_group_id = '00000000-0000-0000-0000-0000000000a4' and kind = 'activity' and date = '2026-12-30'),
  'planned', 'Deleting a combined gathering restores folded slots');

-- ensure_name
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009002", "role": "authenticated"}';
select is(
  public.ensure_name(2026, '  Ava   M. '),
  public.ensure_name(2026, 'ava m.'),
  'ensure_name reuses an existing name regardless of spacing and case');
select isnt(
  public.ensure_name(2027, 'Ava M.'),
  public.ensure_name(2026, 'Ava M.'),
  'The same name in another year is a separate entry');
select throws_ok($$select public.ensure_name(2026, '   ')$$, 'P0001', 'Names must be 1–40 characters.', 'Blank names are refused');

reset role;
select * from finish();
rollback;
