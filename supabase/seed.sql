-- Local development seed. Real ward data is entered through the app (or SETUP.md for the first
-- admin), never committed here. Names below are fictional.

-- Only two presets: the church (any room) and the gym. Anything else is typed as "Somewhere else".
insert into public.locations (id, name, in_building, is_gym) values
  ('00000000-0000-0000-0000-00000000a001', 'Church', true, false),
  ('00000000-0000-0000-0000-00000000a002', 'Gym',    true, true);

insert into public.communities (id, slug, name, sort, has_sunday) values
  ('00000000-0000-0000-0000-00000000c001', 'youth',   'Youth',   1, true),
  ('00000000-0000-0000-0000-00000000c002', 'primary', 'Primary', 2, false);

insert into public.groups (id, community_id, name, sort) values
  ('00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-00000000c001', 'Young Women',   1),
  ('00000000-0000-0000-0000-0000000000a2', '00000000-0000-0000-0000-00000000c001', 'Deacons',       2),
  ('00000000-0000-0000-0000-0000000000a3', '00000000-0000-0000-0000-00000000c001', 'Teachers',      3),
  ('00000000-0000-0000-0000-0000000000a4', '00000000-0000-0000-0000-00000000c001', 'Priests',       4),
  ('00000000-0000-0000-0000-0000000000b1', '00000000-0000-0000-0000-00000000c002', 'Younger Girls', 1),
  ('00000000-0000-0000-0000-0000000000b2', '00000000-0000-0000-0000-00000000c002', 'Older Girls',   2),
  ('00000000-0000-0000-0000-0000000000b3', '00000000-0000-0000-0000-00000000c002', 'Younger Boys',  3),
  ('00000000-0000-0000-0000-0000000000b4', '00000000-0000-0000-0000-00000000c002', 'Older Boys',    4);

insert into public.assignment_roles (group_id, name, slots, sort) values
  ('00000000-0000-0000-0000-0000000000a1', 'Greeting', 2, 1),
  ('00000000-0000-0000-0000-0000000000a2', 'Passing',  4, 1),
  ('00000000-0000-0000-0000-0000000000a3', 'Bread',    1, 1),
  ('00000000-0000-0000-0000-0000000000a4', 'Blessing', 2, 1);

-- Program year 2026–27: Wednesdays 7:00–8:30 pm at the church; building nights = 1st & 3rd.
insert into public.schedule_versions
  (id, label, effective_from, activity_weekday, activity_start, activity_end, default_location_id, building_nights)
values
  ('00000000-0000-0000-0000-00000000d001', '2026–27', '2026-08-01', 3, '19:00', '20:30',
   '00000000-0000-0000-0000-00000000a001', '{1,3}');

insert into public.community_schedules
  (schedule_version_id, community_id, activity_cadence, sunday_lesson_start, sunday_lesson_end)
values
  ('00000000-0000-0000-0000-00000000d001', '00000000-0000-0000-0000-00000000c001', 'every_week',      '11:35', '12:00'),
  ('00000000-0000-0000-0000-00000000d001', '00000000-0000-0000-0000-00000000c002', 'building_nights', null,    null);

-- Local dev sign-ins (magic links appear in the local mail viewer, Mailpit).
insert into public.people (id, name, email, is_admin) values
  ('00000000-0000-0000-0000-00000000e001', 'Dev Admin',       'admin@example.com',   true),
  ('00000000-0000-0000-0000-00000000e002', 'Deacons Leader',  'deacons@example.com', false),
  ('00000000-0000-0000-0000-00000000e003', 'Primary Leader',  'primary@example.com', false);

insert into public.group_leaders (person_id, group_id) values
  ('00000000-0000-0000-0000-00000000e002', '00000000-0000-0000-0000-0000000000a2'),
  ('00000000-0000-0000-0000-00000000e003', '00000000-0000-0000-0000-0000000000b3');

insert into public.announcers (community_id, priority, person_id) values
  ('00000000-0000-0000-0000-00000000c001', 1, '00000000-0000-0000-0000-00000000e001'),
  ('00000000-0000-0000-0000-00000000c002', 1, '00000000-0000-0000-0000-00000000e001');

select public.generate_gatherings(public.local_today(), public.local_today() + 90);

-- Which last-Sunday For the Strength of Youth lesson each youth group gets
update public.groups set lesson_audience = 'young_women' where id = '00000000-0000-0000-0000-0000000000a1';
update public.groups set lesson_audience = 'aaronic_priesthood'
 where id in ('00000000-0000-0000-0000-0000000000a2', '00000000-0000-0000-0000-0000000000a3', '00000000-0000-0000-0000-0000000000a4');

-- Combine shortcuts (admins can change these later)
insert into public.group_sets (id, community_id, name, sort) values
  ('00000000-0000-0000-0000-0000000005e1', '00000000-0000-0000-0000-00000000c001', 'All Youth', 1),
  ('00000000-0000-0000-0000-0000000005e2', '00000000-0000-0000-0000-00000000c001', 'All Young Men', 2),
  ('00000000-0000-0000-0000-0000000005e3', '00000000-0000-0000-0000-00000000c001', 'All Young Women', 3);
insert into public.group_set_members (set_id, group_id) values
  ('00000000-0000-0000-0000-0000000005e1', '00000000-0000-0000-0000-0000000000a1'),
  ('00000000-0000-0000-0000-0000000005e1', '00000000-0000-0000-0000-0000000000a2'),
  ('00000000-0000-0000-0000-0000000005e1', '00000000-0000-0000-0000-0000000000a3'),
  ('00000000-0000-0000-0000-0000000005e1', '00000000-0000-0000-0000-0000000000a4'),
  ('00000000-0000-0000-0000-0000000005e2', '00000000-0000-0000-0000-0000000000a2'),
  ('00000000-0000-0000-0000-0000000005e2', '00000000-0000-0000-0000-0000000000a3'),
  ('00000000-0000-0000-0000-0000000005e2', '00000000-0000-0000-0000-0000000000a4'),
  ('00000000-0000-0000-0000-0000000005e3', '00000000-0000-0000-0000-0000000000a1');
