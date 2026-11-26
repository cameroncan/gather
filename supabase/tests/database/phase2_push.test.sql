-- Phone push: saving a device, privacy, test pushes, and handing devices to the sender.
begin;
create extension if not exists pgtap with schema extensions;
select plan(10);

delete from public.notifications;
delete from public.push_subscriptions;
delete from auth.users where email in ('admin@example.com', 'deacons@example.com');
insert into auth.users (id, email, aud, role) values
  ('00000000-0000-0000-0000-000000009001', 'admin@example.com', 'authenticated', 'authenticated'),
  ('00000000-0000-0000-0000-000000009002', 'deacons@example.com', 'authenticated', 'authenticated');

set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009002", "role": "authenticated"}';
select throws_ok($$select public.send_test_push()$$, 'P0001', null, 'A test needs a device first');
select lives_ok($$select public.save_push_subscription('https://push.example/a', 'key-a', 'auth-a', 'Android')$$,
  'A leader can turn on notifications for their phone');
select lives_ok($$select public.save_push_subscription('https://push.example/a', 'key-a2', 'auth-a2', 'Android')$$,
  'Turning it on again just refreshes it');
select is((select count(*)::int from public.push_subscriptions), 1, 'They see their device');
select throws_ok($$insert into public.push_subscriptions (person_id, endpoint, p256dh, auth)
                   values ('00000000-0000-0000-0000-00000000e001', 'https://push.example/x', 'k', 'a')$$,
  '42501', null, 'Devices can''t be added for someone else');
select lives_ok($$select public.send_test_push()$$, 'A test push can be sent');

set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009001", "role": "authenticated"}';
select is((select count(*)::int from public.push_subscriptions), 0, 'Nobody else sees someone''s devices');
reset role;

select is((select channels from public.notifications), '{push}'::text[], 'The test is a push, not an email');
create temp table first as select * from public.claim_notifications(10);
select is((select devices->0->>'p256dh' from first), 'key-a2', 'The sender gets the device''s current keys');
update public.notifications set sent_at = null;
select public.push_result('https://push.example/a', true);
select is((select count(*)::int from public.push_subscriptions), 0, 'A device the push service says is gone is removed');

select * from finish();
rollback;
