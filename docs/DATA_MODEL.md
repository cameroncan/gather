# Gather: Data Model

> **The source of truth is now `supabase/migrations/`.** This page is the design-level overview.
> Phase 1 differs from it in a few places:
> - Activity time and default location live on `schedule_versions` (ward-wide), together with
>   `building_nights`. `community_schedules` keeps only cadence, Sunday lesson times and
>   announcement times. `group_schedule_override` was dropped.
> - `gatherings.holds_gym` is kept in sync by a trigger from the location and backs the one-per-day
>   unique index. Combined slots use `status = 'merged'` with `merged_into_id`.
> - A split group records `split_from_group_id` on each new group, not `replaced_by_group_id` on
>   the old one.
> - `announcement` and `public_link` arrive in Phases 2 and 3.

_Draft written in Postgres terms. The constraints matter more than the exact column types._

## Organisation

```
community        id, name, sort, announcements_chat_label
                 has_sunday (bool)                -- youth: true, primary: false
group            id, community_id, name, short_label, sort, active,
                 replaced_by_group_id?            -- e.g. when Young Women splits; on split,
                                                  -- future gatherings of the old group are
                                                  -- copied to every new group
group_set        id, community_id, label            -- "Young Women", "All Youth" (labels in messages)
group_set_member group_set_id, group_id

person           id, name, email (unique), is_admin       -- adults who sign in; never published
                 -- invariant: at least one person with is_admin = true
group_leader     person_id, group_id
announcer        person_id, community_id, priority (1 = primary, 2 = backup)
```

## Schedule settings (versioned by program year)

```
schedule_version id, label ("2026–27"), effective_from (date), status (provisional|final),
                 activity_weekday (0–6), activity_start, activity_end, default_location_id

community_schedule
  schedule_version_id, community_id,
  activity_cadence (every_week | building_nights),
  activity_start?, activity_end?, default_location_id?,   -- null = use ward-wide values
  sunday_lesson_start?, sunday_lesson_end?,               -- only when community.has_sunday
  digest_weekday, digest_time, reminder_time

group_schedule_override
  schedule_version_id, group_id, activity_start?, activity_end?, default_location_id?

building_nights  schedule_version_id, nth_of_month int[]   -- {1,3} of the activity weekday

blackout         id, date, community_id? (null = ward), applies_to (activity|sunday|all), reason

assignment_role  id, group_id, name, slots, sort, active
```

The effective settings for a date come from the `schedule_version` with the latest
`effective_from <= date`.

## Places

```
location  id, name, address?            -- shared public places only; homes are typed into the gathering
          in_building bool              -- counts as "default" on building nights
          is_gym bool                   -- the one reservable location
```

## Planning

```
gathering
  id, kind (activity|lesson|oneoff), date, start_time?, end_time?,
  title, lesson_url?,
  location_id?,                                        -- shared place, OR:
  place_name?, private_address?,                       -- "Smith home" + address (WhatsApp only;
                                                       --  cleared 7 days after the date)
  notes, status (planned|cancelled),
  origin (generated|manual), customized bool,           -- customized = edited by a leader
  schedule_version_id?, override_reason?,
  created_by, updated_by, updated_at

gathering_group      gathering_id, group_id             -- many-to-many (combined events)
gathering_person     gathering_id, name_id, role (in_charge|assisting), sort

assignment           id, date, assignment_role_id, name_id, sort
```

### Key constraints
- **Generation idempotency:** unique `(group_id, kind, date)` over generated gatherings, through
  `gathering_group`. In practice a generated slot key on `gathering`, `(slot_group_id, kind, date)`,
  is simpler.
- **Gym hold:** a unique index on `(date)` for gatherings whose location `is_gym` and status is
  `planned`. The location must be `is_gym` only on building nights, enforced by a check in the
  write path (a trigger or service layer).
- **Combining:** "Combine with Teachers" merges two generated activity slots into one gathering
  with two `gathering_group` rows. The absorbed slot is marked so regeneration doesn't recreate it.

## Names

```
name   id, year (int), display_name, created_by, created_at
       unique (year, lower(display_name))
```

- `gathering_person.name_id` and `assignment.name_id` must reference a `name` whose `year` equals
  the year of the gathering's or assignment's date.
- **Jan 31 purge:** delete names where `year < current_year`. The referencing rows are deleted too,
  or set to null to keep a "1 person" count.

## Announcements

```
announcement
  id, community_id, type (digest|reminder|update),
  covers_from, covers_to, due_at,
  status (pending|notified_primary|notified_backup|sent|skipped),
  notified_primary_at?, notified_backup_at?,
  sent_at?, sent_by?, sent_via (wa_link|copy),
  snapshot_text?        -- exact text at send time
  snapshot_data jsonb?  -- structured copy, used to detect 🔄 / ❌ later
```

## Rule audit

```
rule_override  id, gathering_id, rule (building_night_default), reason, person_id, at
```

## Public access

```
public_link  id, scope (community|group), target_id, token (random, unguessable), revoked_at?
             -- built as public_links (community_id or group_id); read through public_schedule(token)
```
