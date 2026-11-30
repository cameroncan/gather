-- Parent links: who can make them, what they show, and what they never show.
begin;
create extension if not exists pgtap with schema extensions;
select plan(16);

delete from public.public_links;
delete from auth.users where email in ('admin@example.com', 'deacons@example.com');
insert into auth.users (id, email, aud, role) values
  ('00000000-0000-0000-0000-000000009001', 'admin@example.com', 'authenticated', 'authenticated'),
  ('00000000-0000-0000-0000-000000009002', 'deacons@example.com', 'authenticated', 'authenticated');

-- A Deacons outing at someone's home, and a Priests one, a few days out (not on a building night,
-- which has to stay at the church)
create temp table outing as
select min(x)::date as d from generate_series(public.local_today() + 3, public.local_today() + 10, '1 day') x
 where not public.is_building_night(x::date);
insert into public.gatherings (id, kind, date, title, place_name, private_address, notes)
values ('00000000-0000-0000-0000-00000000f301', 'oneoff', (select d from outing),
        'Pizza night', 'Smith home', '12 Elm Street', 'Gate code 4455'),
       ('00000000-0000-0000-0000-00000000f302', 'oneoff', (select d from outing),
        'Temple trip', null, null, null);
insert into public.gathering_groups (gathering_id, group_id) values
  ('00000000-0000-0000-0000-00000000f301', '00000000-0000-0000-0000-0000000000a2'),  -- Deacons
  ('00000000-0000-0000-0000-00000000f302', '00000000-0000-0000-0000-0000000000a4');  -- Priests

-- Leaders can't make links
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009002", "role": "authenticated"}';
select throws_ok($$select public.renew_public_link(p_group => '00000000-0000-0000-0000-0000000000a2')$$,
  '42501', null, 'A group leader can''t make a parent link');

-- Admins can
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009001", "role": "authenticated"}';
create temp table t (name text, token text);
grant all on t to authenticated, anon;
insert into t select 'deacons1', public.renew_public_link(p_group => '00000000-0000-0000-0000-0000000000a2');
select ok((select token ~ '^[A-Za-z0-9_-]{22}$' from t where name = 'deacons1'), 'A link token is 22 URL-safe characters');
insert into t select 'deacons2', public.renew_public_link(p_group => '00000000-0000-0000-0000-0000000000a2');
insert into t select 'youth', public.renew_public_link(p_community => '00000000-0000-0000-0000-00000000c001');
select is((select count(*)::int from public.public_links where revoked_at is null), 2,
  'Replacing a link leaves one working link per group');
select throws_ok($$select public.renew_public_link()$$, '22023', null, 'A link needs a community or a group');

-- Leaders can see the links, to pass them on
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009002", "role": "authenticated"}';
select is((select count(*)::int from public.public_links), 3, 'Leaders can see the parent links');

-- Parents: no sign-in
set local role anon;
select throws_ok($$select count(*) from public.public_links$$, '42501', null, 'The links table itself is out of reach without signing in');
select is(public.public_schedule((select token from t where name = 'deacons1')), null, 'A replaced link shows nothing');
select is(public.public_schedule('not-a-real-token-at-all'), null, 'An unknown link shows nothing');
select is(public.public_schedule((select token from t where name = 'deacons2'))->>'title', 'Deacons', 'A group link shows that group');

select ok(public.public_schedule((select token from t where name = 'deacons2'))->'items' @> '[{"title": "Pizza night", "place": "Smith home"}]',
  'It lists the group''s gathering with its place name');
select ok(public.public_schedule((select token from t where name = 'deacons2'))::text !~ '12 Elm',
  'A home address is never shown');
select ok(public.public_schedule((select token from t where name = 'deacons2'))->'items' @> '[{"title": "Pizza night", "notes": "Gate code 4455"}]',
  'Notes are shown');
select ok(not (public.public_schedule((select token from t where name = 'deacons2'))->'items' @> '[{"title": "Temple trip"}]'),
  'Other groups'' gatherings are left out');
select ok(public.public_schedule((select token from t where name = 'youth'))->'items' @> '[{"title": "Temple trip"}, {"title": "Pizza night"}]',
  'A community link shows every group');
select is(public.public_schedule((select token from t where name = 'youth'), '2000-01-01', '2100-01-01')->>'from',
  ((now() at time zone 'America/Chicago')::date - 60)::text, 'Dates are clamped to 60 days back');

-- Turning a link off
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009001", "role": "authenticated"}';
select public.stop_public_link(p_community => '00000000-0000-0000-0000-00000000c001');
set local role anon;
select is(public.public_schedule((select token from t where name = 'youth')), null, 'A turned-off link shows nothing');

select * from finish();
rollback;
