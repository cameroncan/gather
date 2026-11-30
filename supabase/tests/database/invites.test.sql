-- Invitations: admins email someone they've added a link to sign in.
begin;
create extension if not exists pgtap with schema extensions;
select plan(7);

delete from auth.users where email in ('admin@example.com', 'deacons@example.com');
insert into auth.users (id, email, aud, role) values
  ('00000000-0000-0000-0000-000000009001', 'admin@example.com', 'authenticated', 'authenticated'),
  ('00000000-0000-0000-0000-000000009002', 'deacons@example.com', 'authenticated', 'authenticated');
insert into public.people (id, name, email) values
  ('00000000-0000-0000-0000-00000000e0a1', 'Lydia Example', 'Lydia+Gather@Example.com');
delete from public.notifications;

set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009002", "role": "authenticated"}';
select throws_ok($$select public.invite_person('00000000-0000-0000-0000-00000000e0a1')$$, '42501', null,
  'Leaders can''t send invitations');

set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009001", "role": "authenticated"}';
select lives_ok($$select public.invite_person('00000000-0000-0000-0000-00000000e0a1')$$, 'An admin can');
reset role;

select is((select count(*)::int from public.notifications where person_id = '00000000-0000-0000-0000-00000000e0a1'), 1,
  'One email is queued for them');
select is((select channels from public.notifications where person_id = '00000000-0000-0000-0000-00000000e0a1'), '{email}'::text[],
  'by email only (they have no phone set up yet)');
select ok((select url like '%/login?email=lydia%2Bgather@example.com' from public.notifications
            where person_id = '00000000-0000-0000-0000-00000000e0a1'),
  'The button opens sign-in with their address filled in');
select ok((select body like 'Hi Lydia,%Dev Admin added you to Gather%6-digit code%' from public.notifications
            where person_id = '00000000-0000-0000-0000-00000000e0a1'),
  'The email says who added them and how signing in works');
select ok((select invited_at is not null from public.people where id = '00000000-0000-0000-0000-00000000e0a1'),
  'The People screen can show when they were invited');

select * from finish();
rollback;
