-- Announcements: when they come due, who is told, escalation, sending, and what messages are built from.
begin;
create extension if not exists pgtap with schema extensions;
select plan(32);

-- A clean future (rolled back at the end, so local data is untouched).
delete from public.announcements;
delete from public.notifications;
delete from public.gatherings where date >= public.local_today();
delete from public.blackouts where date >= public.local_today();
delete from public.schedule_versions where effective_from > public.local_today();
select public.generate_gatherings(public.local_today(), public.local_today() + 90);

delete from auth.users where email in ('admin@example.com', 'deacons@example.com', 'primary@example.com');
insert into auth.users (id, email, aud, role) values
  ('00000000-0000-0000-0000-000000009001', 'admin@example.com', 'authenticated', 'authenticated'),
  ('00000000-0000-0000-0000-000000009002', 'deacons@example.com', 'authenticated', 'authenticated'),
  ('00000000-0000-0000-0000-000000009003', 'primary@example.com', 'authenticated', 'authenticated');

-- Youth: Dev Admin posts, Deacons Leader is the backup. Primary: Dev Admin only.
delete from public.announcers;
delete from public.announcements;  -- the local scheduler may have made real ones (rolled back at the end)
insert into public.announcers (community_id, priority, person_id) values
  ('00000000-0000-0000-0000-00000000c001', 1, '00000000-0000-0000-0000-00000000e001'),
  ('00000000-0000-0000-0000-00000000c001', 2, '00000000-0000-0000-0000-00000000e002'),
  ('00000000-0000-0000-0000-00000000c002', 1, '00000000-0000-0000-0000-00000000e001');

-- A Sunday at least a week out; the week after it has a Wednesday activity night that isn't a
-- building night (so only Youth meets that Wednesday, not Primary).
create temp table d as
select s as sun, s + 2 as tue, s + 3 as wed, s + 4 as thu
  from (select min(x)::date as s from generate_series(public.local_today() + 8, public.local_today() + 42, '1 day') x
         where extract(dow from x) = 0 and not public.is_building_night(x::date + 3)) q;
grant select on d to authenticated;

create function pg_temp.at(p_date date, p_time time) returns timestamptz
language sql as $$ select (p_date + p_time) at time zone 'America/Chicago' $$;

-- ------------------------------------------------------------------ weekly digest
select public.announce_tick(pg_temp.at((select sun from d), '14:59'));
select is((select count(*)::int from public.announcements where type = 'digest'), 0,
  'No weekly announcement before its time');

select public.announce_tick(pg_temp.at((select sun from d), '15:00'));
select is((select count(*)::int from public.announcements where type = 'digest'), 2,
  'At 3:00 pm Sunday, each community gets its weekly announcement');
select is((select covers_from || '…' || covers_to from public.announcements
            where type = 'digest' and community_id = '00000000-0000-0000-0000-00000000c001'),
          ((select sun from d) + 1) || '…' || ((select sun from d) + 7),
  'It covers Monday through the next Sunday');
select ok(exists (select 1 from public.announcements
                   where type = 'digest' and community_id = '00000000-0000-0000-0000-00000000c002'),
  'Primary gets one every week, even with nothing on');
select is((select count(*)::int from public.announcements where status = 'notified_primary'), 2,
  'The announcer is told');
select is((select count(*)::int from public.notifications
            where person_id = '00000000-0000-0000-0000-00000000e001' and sent_at is null), 2,
  'An email to the announcer waits in the outbox');
select ok((select subject from public.notifications order by id limit 1) like 'Youth weekly announcement (week of %) is ready to send',
  'The email says what is ready');

select public.announce_tick(pg_temp.at((select sun from d), '15:05'));
select is((select count(*)::int from public.announcements), 2, 'Running again creates nothing new');
select is((select count(*)::int from public.notifications), 2, 'and sends no second email');

-- ------------------------------------------------------------------ escalation
select public.announce_tick(pg_temp.at((select sun from d), '17:59'));
select is((select count(*)::int from public.announcements where status = 'notified_backup'), 0,
  'The backup isn''t asked before 3 hours');
select public.announce_tick(pg_temp.at((select sun from d), '18:00'));
select is((select status::text from public.announcements
            where type = 'digest' and community_id = '00000000-0000-0000-0000-00000000c001'), 'notified_backup',
  'After 3 hours unsent, the backup is asked');
select ok((select subject from public.notifications where person_id = '00000000-0000-0000-0000-00000000e002')
          like 'Still to send: Youth weekly announcement%',
  'The backup''s email says it still needs sending');
select is((select status::text from public.announcements
            where type = 'digest' and community_id = '00000000-0000-0000-0000-00000000c002'), 'notified_primary',
  'A community without a backup just waits');

-- ------------------------------------------------------------------ day-before reminders
select public.announce_tick(pg_temp.at((select tue from d), '07:59'));
select is((select count(*)::int from public.announcements where type = 'reminder'), 0,
  'No reminder before 8:00 am');
select public.announce_tick(pg_temp.at((select tue from d), '08:00'));
select is((select covers_from from public.announcements
            where type = 'reminder' and community_id = '00000000-0000-0000-0000-00000000c001'),
          (select wed from d),
  'At 8:00 am the day before Youth''s activity, a reminder is due');
select is((select count(*)::int from public.announcements where type = 'reminder' and status = 'notified_primary'), 1,
  'and the announcer is told');

select public.announce_tick(pg_temp.at((select wed from d), '08:00'));
select is((select count(*)::int from public.announcements where type = 'reminder' and covers_from = (select thu from d)), 0,
  'No reminder when nothing is on the next day');

-- Something on the Monday: Sunday is the weekly announcement's day, which already covers it
insert into public.gatherings (id, kind, date, title, origin) values
  ('00000000-0000-0000-0000-00000000f001', 'oneoff', (select sun from d) + 8, 'Service project', 'manual');
insert into public.gathering_groups values
  ('00000000-0000-0000-0000-00000000f001', '00000000-0000-0000-0000-0000000000a1');
select public.announce_tick(pg_temp.at((select sun from d) + 7, '08:00'));
select is((select count(*)::int from public.announcements where type = 'reminder' and covers_from = (select sun from d) + 8), 0,
  'No reminder on the weekly announcement''s day');

-- ------------------------------------------------------------------ missed
select is((select status::text from public.announcements
            where type = 'reminder' and covers_from = (select wed from d)), 'missed',
  'A reminder never sent is marked missed once its day has passed');

-- ------------------------------------------------------------------ sending
create temp table yd as
select id from public.announcements where type = 'digest' and covers_from = (select sun from d) + 1
   and community_id = '00000000-0000-0000-0000-00000000c001';
grant select on yd to authenticated;

set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009003", "role": "authenticated"}';
select throws_ok($$select public.record_announcement_sent((select id from yd), 'x', '{}', 'wa_link')$$,
  '42501', null, 'Someone who isn''t an announcer can''t mark it sent');
select throws_ok($$select count(*) from public.notifications$$, '42501', null, 'Leaders can''t read the email outbox');
select ok((select count(*) from public.announcements) > 0, 'Leaders can see announcements');

set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009002", "role": "authenticated"}';
select lives_ok($$select public.record_announcement_sent((select id from yd), 'Hello', '{"items": []}', 'wa_link')$$,
  'The backup announcer can send it');
reset role;
select is((select status::text || ' by ' || p.name from public.announcements a join public.people p on p.id = a.sent_by
            where a.id = (select id from yd)), 'sent by Deacons Leader',
  'It is recorded as sent, and by whom');

set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009002", "role": "authenticated"}';
select lives_ok($$select public.undo_announcement_sent((select id from yd))$$, 'Sending can be undone');
reset role;
select is((select status::text from public.announcements where id = (select id from yd)), 'notified_backup',
  'Undo puts it back to waiting');

-- ------------------------------------------------------------------ late-change updates
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009003", "role": "authenticated"}';
select throws_ok($$select public.request_update('00000000-0000-0000-0000-00000000c001', public.local_today() + 1, 'Moved')$$,
  '42501', null, 'A Primary leader can''t ask for a Youth update');
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009002", "role": "authenticated"}';
select lives_ok($$select public.request_update('00000000-0000-0000-0000-00000000c001', public.local_today() + 1, 'Time changed')$$,
  'A Youth leader can ask for an update');
reset role;
select is((select status::text from public.announcements where type = 'update'), 'notified_primary',
  'The announcer is told right away');

-- ------------------------------------------------------------------ message data
update public.gatherings
   set location_id = null, place_name = 'Smith home', private_address = '12 Oak St', title = 'Crafts'
 where kind = 'activity' and date = (select wed from d) and slot_group_id = '00000000-0000-0000-0000-0000000000a1';
update public.gatherings set status = 'cancelled'
 where kind = 'activity' and date = (select wed from d) and slot_group_id = '00000000-0000-0000-0000-0000000000a4';

set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-000000009003", "role": "authenticated"}';
create temp table msg as
select public.announcement_data('00000000-0000-0000-0000-00000000c001', (select wed from d), (select wed from d)) as j;
reset role;
select is((select x->>'address' from msg, jsonb_array_elements(j->'items') x where x->>'title' = 'Crafts'), '12 Oak St',
  'Message data includes the home address (WhatsApp only)');
select is((select count(*)::int from msg, jsonb_array_elements(j->'items') x where x->>'status' = 'cancelled'), 1,
  'and cancelled gatherings, so the message can say so');
update public.locations set address = '1 Church Rd' where id = '00000000-0000-0000-0000-00000000a001';
select ok((select bool_and(x->>'address' is null)
             from jsonb_array_elements(public.announcement_data('00000000-0000-0000-0000-00000000c001', (select wed from d), (select wed from d))->'items') x
            where x->>'place' = 'Church'),
  'The church''s street address is left out (everyone knows it)');

select * from finish();
rollback;
