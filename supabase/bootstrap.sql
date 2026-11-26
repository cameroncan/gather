-- One-time production setup. Run in the Supabase dashboard → SQL Editor after `supabase db push`.
-- Replace the two <PLACEHOLDERS> first. Safe to read; nothing here is fictional sample data.

-- Places
-- Places: the church (any room) and the gym. Anything else is typed as "Somewhere else".
insert into public.locations (name, in_building, is_gym) values
  ('Church', true, false),
  ('Gym',    true, true);

-- Communities and groups (message order)
with c as (
  insert into public.communities (slug, name, sort, has_sunday) values
    ('youth', 'Youth', 1, true),
    ('primary', 'Primary', 2, false)
  returning id, slug
)
insert into public.groups (community_id, name, sort)
select c.id, g.name, g.sort
  from c
  join (values
    ('youth', 'Young Women', 1), ('youth', 'Deacons', 2), ('youth', 'Teachers', 3), ('youth', 'Priests', 4),
    ('primary', 'Younger Girls', 1), ('primary', 'Older Girls', 2),
    ('primary', 'Younger Boys', 3), ('primary', 'Older Boys', 4)
  ) as g(slug, name, sort) on g.slug = c.slug;

-- Sunday assignments
insert into public.assignment_roles (group_id, name, slots, sort)
select gr.id, r.name, r.slots, 1
  from public.groups gr
  join (values ('Young Women', 'Greeting', 2), ('Deacons', 'Passing', 4),
               ('Teachers', 'Bread', 1), ('Priests', 'Blessing', 2)) as r(grp, name, slots)
    on r.grp = gr.name;

-- Program year 2026–27: Wednesdays 7:00–8:30 pm at the church; building nights = 1st & 3rd.
with v as (
  insert into public.schedule_versions
    (label, effective_from, activity_weekday, activity_start, activity_end, default_location_id, building_nights)
  select '2026–27', '2026-08-01', 3, '19:00', '20:30', l.id, '{1,3}'
    from public.locations l where l.name = 'Church'
  returning id
)
insert into public.community_schedules
  (schedule_version_id, community_id, activity_cadence, sunday_lesson_start, sunday_lesson_end)
select v.id, c.id,
       case c.slug when 'youth' then 'every_week' else 'building_nights' end::public.activity_cadence,
       case c.slug when 'youth' then '11:35'::time end,
       case c.slug when 'youth' then '12:00'::time end
  from v cross join public.communities c;

-- First admin (you). Add everyone else in Gather: Settings → People.
insert into public.people (name, email, is_admin) values ('<YOUR NAME>', '<YOUR EMAIL>', true);

-- Fill the next 90 days now (the nightly job keeps it filled after this).
select public.generate_gatherings(public.local_today(), public.local_today() + 90);

-- Combine shortcuts
insert into public.group_sets (community_id, name, sort)
select c.id, v.name, v.sort
  from public.communities c
  join (values ('All Youth', 1), ('All Young Men', 2), ('All Young Women', 3)) as v(name, sort) on c.slug = 'youth';
insert into public.group_set_members (set_id, group_id)
select s.id, g.id
  from public.group_sets s
  join public.groups g on g.community_id = s.community_id
 where s.name = 'All Youth'
    or (s.name = 'All Young Men' and g.name in ('Deacons', 'Teachers', 'Priests'))
    or (s.name = 'All Young Women' and g.name = 'Young Women');

-- Which last-Sunday For the Strength of Youth lesson each youth group gets
update public.groups set lesson_audience = 'young_women' where name like 'Young Women%';
update public.groups set lesson_audience = 'aaronic_priesthood' where name in ('Deacons', 'Teachers', 'Priests');
