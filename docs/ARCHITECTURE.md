# Gather: Architecture

_Last updated 2026-11-24 (design phase)._

## 1. Context

- **Two WhatsApp communities** in one ward. Groups are listed in message order:
  - **Youth** (ages 12–18): Young Women, Deacons, Teachers, Priests. Young Women may later be split
    into several groups, and adding or splitting groups must be easy.
  - **Primary** (ages 8–11): Younger Girls, Older Girls, Younger Boys, Older Boys.
- **Kinds of gatherings:**
  - **Activity night:** the youth meet every week; Primary meets on the 1st and 3rd activity nights of the month, at the same time as the youth. The night is currently Wednesday and can change each program year.
  - **Sunday lesson** (youth only): has a lesson link.
  - **Sunday assignments** (youth only): sacrament duties and greeting.
  - **One-off gatherings:** can include several groups, in either community.
- **Audience:** parents follow only their own child's group. Messages must let a parent find their group quickly and see everything for that group in one place.
- **Time zone:** US Central (`America/Chicago`).

## 2. Hard constraints

| Constraint | Consequence |
|---|---|
| No WhatsApp ToS violations | No unofficial bots or linked-device automation. A person sends every WhatsApp message through a pre-filled `wa.me` link (assisted send). |
| Meta's official Groups API caps groups at 8 participants and can't use existing groups | Not usable for posting to the community |
| Sending must be **simple** so a message is never missed | **One message per community**, in its Announcements group, sent by **one announcer** with a **backup** |
| No private information beyond names | Only names of youth and children are stored. No phones, birthdates or parent details. **Home addresses can appear in WhatsApp messages but never on public pages or calendar feeds**, and are cleared after the gathering (§7a). Adult users' email addresses are stored for sign-in and notifications only and are never published. |
| Names are entered by hand, reused across groups, and reset each calendar year | Name lists are scoped to a calendar year (see §7) |
| Avoid Church trademarks | Neutral product name and branding; nothing that looks official |

## 3. Roles

| Role | Can |
|---|---|
| **Admin** | Edit program-year settings, groups, assignment roles, locations and blackout dates; edit any group; grant and revoke admin (at least one admin must always remain). The first admin is the project owner. |
| **Group leader** | Plan their own group(s): gatherings, people, assignments, gym holds |
| **Announcer** (primary and backup, per community) | Receive notifications, preview and send announcements |

One person can hold several roles. Sign-in is by a code sent by email; there are no passwords.

## 4. Components

```
┌──────────────────────── Web app (mobile-first PWA) ───────────────────────┐
│ Planning grid · Gathering editor · Settings · Announcement preview/send   │
│ Public group pages (unlisted) · .ics calendar feeds                       │
└───────────────┬──────────────────────────────────────────┬────────────────┘
                │                                          │
          Postgres database                       Scheduler (cron, every 5 min)
   (all data + rule enforcement)                  ├─ extend generation to +90 days
                                                  ├─ create due announcements
                                                  ├─ notify announcer → backup
                                                  └─ purge previous year's names
                │
     Email (transactional) + Web Push (VAPID)
```

No server has to run all the time, and nothing connects to WhatsApp.

**Stack (decided 2026-11-24):**

| Piece | Choice | Notes |
|---|---|---|
| Database, sign-in, scheduled jobs, server functions | **Supabase** (free plan) | Postgres constraints and row-level security enforce the rules (§6) and permissions (§3). `pg_cron` runs nightly generation and a weekly Edge Function that imports youth Sunday lessons. Free projects pause after about 7 days without database activity; the nightly job should count as activity. Restoring a paused project is in `RUNBOOK.md`. |
| Front end | **SvelteKit** static single-page app (`app/`) | No app server; the browser talks to Supabase directly. |
| Hosting | **Cloudflare Pages** (free) | On a subdomain of the ward's existing domain |
| Email | **Resend** (free: 100/day, 3,000/month) | Connected to Supabase as its mail sender (SMTP) |
| Push | Web Push (VAPID) from the `send-notifications` Edge Function | Phase 2 (done) |
| Accounts | Owned by the project owner's email for now | Move to a ward-owned account before handing off |

The database migration in `supabase/migrations/` is the source of truth for the data model and
rules. `supabase/tests/` holds the tests that check them.

## 5. Schedule defaults and program years

All defaults live on one **Settings → Program year** screen. Each program year is a **schedule
version** with an `effective_from` date (normally **Aug 1**), and a new version can take effect on
any date if needed (e.g. a January change to Sunday meeting times).

Ward-wide, per program year:

| Setting | Example |
|---|---|
| Activity weekday | Wednesday |
| Activity time | 7:00–8:30 pm (used by both communities) |
| Default location | Church |
| **Building nights** | The 1st and 3rd activity weekday of each month. On these nights Primary meets, the gym can be held, and the defaults-only rule applies (§6). |
| Blackout dates | General Conference, stake conference, holidays. They can apply to activity nights, Sundays or both. |

Per program year, per community:

| Setting | Youth | Primary |
|---|---|---|
| Activity cadence | Every week | Building nights only |
| Sunday lessons and assignments | Yes, lessons 11:35 am–12:00 pm | No |
| Weekly digest | Sun 3:00 pm | Sun 3:00 pm |
| Day-before reminder | 8:00 am | 8:00 am |

A community can override the ward-wide time or location if that ever changes. By default, Primary
uses the ward-wide values.

Per group (optional overrides): its own time or location, and its **assignment roles** (0..n).
Defaults: Young Women → Greeting ×2, Deacons → Passing ×4, Teachers → Bread ×1, Priests →
Blessing ×2.

### Generation
A nightly job keeps every group's calendar filled **90 days ahead**:
- an activity on each of the community's activity nights,
- a lesson every Sunday (youth only),
- assignment slots every Sunday (youth only),

skipping blackout dates. Generation is idempotent (one slot per group, kind and date). When a date
falls in a program year that hasn't been set up yet, the current year's settings are copied as a
**provisional** version and an admin is nudged ("Set up 2027–28 by May 3"), which is 90 days before
Aug 1.

### Changing the defaults (e.g. Wednesday → Tuesday)
Saving a schedule version that affects already-generated dates opens a **Reschedule preview**
before anything changes:

| Case | Handling |
|---|---|
| Generated slot, not yet edited | Moved silently |
| Edited weekly activity | Moved to the new weekday **in the same week**, content kept |
| Edited 1st/3rd-cadence activity (Primary) | Mapped by **position in the month** (1st → 1st, 3rd → 3rd), content kept |
| Gym hold no longer on a building night (or the gym is taken on the new night) | Released to the default place; the leader is emailed |
| Edited activity with nowhere to go (target blacked out, already planned, in the past, in another calendar year, or no matching building night) | The change is refused and names it |
| One-off gatherings and Sundays | Not moved |

The time and place follow the new defaults unless the leader had set their own. Groups combined
into a moved gathering move with it. Leaders of every group concerned get one email listing what
moved. A plan on a building night whose time differs from the default gets an override reason
("Planned before the activity night changed") so it isn't refused by the building-night rule.

Example: in Sep 2027, the 1st Wednesday is Sep 1 but the 1st Tuesday is Sep 7, so building nights
and the gatherings on them don't line up week-for-week. The preview shows this before it's applied.
Changes are applied in one transaction, and affected leaders are notified.

## 6. Planning rules

Every rule is checked on the server on every save; the UI only shows the result.

| Rule | Severity | Detail |
|---|---|---|
| **Gym hold** | Block | The gym can be held **only on building nights**, by **one gathering per day** (one combined gathering may cover several groups). The message names the holder: "Gym held by Deacons (Bro. Smith)". Enforced by a database unique constraint on `(gym, date)`. |
| **Building-night defaults** | Warn + override | On building nights, a time or location other than the default gives a warning. Saving anyway requires a short reason, which is logged and shown to admins and announcers. Rooms inside the church building (including the gym) count as the default location. |
| **Missing details** | Nudge | Gatherings in the next ~10 days without a title, location or person in charge feed the leader's planning nudges and are highlighted in the announcer's preview. |

## 7. Names

- **Entered by hand.** Autocomplete draws from the names list for that **calendar year**, shared
  across all groups and both communities, and favours names used recently in the current group.
- **Keyed by the year of the gathering's date, not today's date.** When a leader plans January in
  December, the new year's list starts empty, so January changes (youth moving up a group) never
  conflict with planning that has already been done.
- **Purge:** on **Jan 31**, the previous year's names are deleted. Past gatherings keep their
  details with the names removed.
- **Merge tool** for near-duplicates ("Ethan B." vs "Ethan B").
- Each gathering has two people fields, **In charge** and **Assisting**. For lessons the labels
  are **Teaching** and **Assisting**. Either field takes youth or adult names.

## 7a. Home addresses

- **Locations are either shared places** (church, temple, park; kept in a list with public
  addresses) **or a one-time place typed into the gathering**, e.g. "Smith home" plus an address.
- **A typed-in address is marked private:**
  - It appears **only in WhatsApp messages**.
  - Public pages and `.ics` feeds show only the place name ("Smith home").
  - It is **cleared 7 days after the gathering**; the place name stays.

## 8. Announcements

**One message per community per day at most.** All messages go to that community's Announcements
group.

| Type | When | Covers |
|---|---|---|
| Weekly digest | Sun 3:00 pm | Mon → next Sun, every group |
| Day-before reminder | 8:00 am the day before any day with gatherings | Only the groups with something on that day; Saturday's reminder carries lesson links and assignments |
| Update (manual) | When a leader edits something within 24 h of it and chooses "Notify announcer" | The changed items |

Messages are **sectioned by group, in the same order every week**, so each parent learns where to
look. Format and examples are in [`MESSAGES.md`](MESSAGES.md).

### The send flow (must be simple)

```
due_at ─► push + email to PRIMARY announcer: "Youth reminder ready – tap to send"
              │
              ▼
        Gather page: preview (gaps highlighted) + one big [Send in WhatsApp] button
              │  tap = recorded as sent (tracked redirect → wa.me/?text=…)
              ▼
        WhatsApp opens with text filled in → pick Announcements → Send

Not tapped within 90 min (reminders) / 3 h (digest) ─► notify BACKUP
Either announcer opening it later sees "Sent by Sister Y at 3:05 pm" (prevents double-posting)
Fallback: [Copy text] + "I sent it" for desktop or very long messages
```

The text is built **when the button is tapped**, so late edits are always included, and the sent
text is saved as a snapshot. Later reminders compare against that snapshot and mark items 🔄 changed
or ❌ cancelled.

## 9. Public pages and calendar feeds (safety net)

- **Per-community and per-group pages** at unguessable, non-indexed URLs. They always show the next
  several weeks.
- **Per-group `.ics` feed**, so a parent who subscribes once sees every gathering and change in
  their calendar, independent of the WhatsApp message.
- **Content:** names, place names, public-place addresses and notes. Private (home) addresses are
  never shown.
- **Refresh caveat:** Google Calendar can take up to about a day to refresh subscribed feeds.

## 10. Phases

0. **Spike:** test `wa.me` links with a **full-length sectioned youth digest** on iPhone, Android
   and desktop, and confirm the length limits and copy fallback.
1. **Foundations:** settings and program years, groups, locations, blackouts, generation, planning
   grid, rules, names.
2. **Announcements:** rendering, preview, notifications, send tracking, escalation to backup.
3. **Parent-facing:** public pages and `.ics` feeds.
4. **Lifecycle:** reschedule preview, provisional years, name purge and merge.
5. **Goals** (not yet designed).

## 11. Decisions log

| Date | Decision |
|---|---|
| 2026-11-24 | Assisted send only (no unofficial WhatsApp automation); one message per community, sectioned by group |
| 2026-11-24 | One announcer plus a backup per community; notified by email and web push |
| 2026-11-24 | Weekly digest Sun afternoon; day-before reminders at 8 am |
| 2026-11-24 | Building nights (1st and 3rd activity night) drive Primary's activities, gym availability and the defaults-only rule |
| 2026-11-24 | Any room in the church counts as the default location |
| 2026-11-24 | Home addresses allowed in WhatsApp only, never on public pages or feeds |
| 2026-11-24 | Primary uses the youth activity times and has no Sunday lessons |
| 2026-11-24 | Program year starts Aug 1; names reset each calendar year |
| 2026-11-24 | Youth Sunday lessons default to 11:35 am–12:00 pm |
| 2026-11-24 | Home addresses are cleared 7 days after the gathering |
| 2026-11-24 | When a group splits, its existing plans are copied to every new group |
| 2026-11-24 | Phase 0 passed on Android: `wa.me` delivered a 16k-character link intact. Link budget set to 8,000 characters, with a split-at-group-boundary fallback (see MESSAGES.md) |
| 2026-11-24 | Stack: Supabase + SvelteKit static app on Cloudflare Pages + Resend, on the ward's existing domain; accounts under the project owner's email to start |
| 2026-11-24 | Activity times and default location are ward-wide only (no per-group or per-community time overrides) until a real need appears |
| 2026-11-25 | The Primary weekly announcement goes out every week, saying "No activity this week" in weeks without one |
| 2026-11-25 | No day-before reminder on the weekly announcement's own day (the weekly one covers tomorrow) |
| 2026-11-25 | Announcer emails go through an outbox table delivered by the `send-notifications` Edge Function over SMTP (Resend) |
| 2026-11-27 | Sign-in by a 6-digit email code (works on any device); the email's button still works in the browser that asked |
| 2026-11-29 | Adding someone emails them an invitation (a button to sign-in with their address filled in); admins can send it again until they sign in |
| 2026-11-28 | Planned activities move with a changed activity night (same week; Primary by position in the month) and their leaders are emailed, instead of the change being refused |
| 2026-11-28 | Sent announcements' saved text and data are cleared 7 days after their dates (they can hold home addresses and names) |
| 2026-11-28 | Names: admins rename, merge and remove in Settings → Names; likely doubles are suggested, never merged automatically |
| 2026-11-27 | Parent links: admins make them (one live link per group and per community); leaders can see them. Pages and feeds show notes but never home addresses. The feed is a Cloudflare Pages Function calling `public_schedule()` with the public key |

## 12. Open questions

1. **iPhone and desktop** `wa.me` behaviour hasn't been tested yet. Needed if any announcer uses
   them.

### 2026-11-24: Planning grid, round 2
- Planning is a grid per group and kind (Activities, Lessons, Assignments, Events), edited in place;
  no click-through to a separate page. Time, notes, an off-site place and lesson links open a small
  dialog. Saves show in the page header, never in the row.
- One people list per gathering ("In charge", or "Teaching" for lessons). "Assisting" was dropped.
- Places: only Church (default) and Gym are presets; anything else is "Somewhere else" with a name
  and a WhatsApp-only address. The gym shows 🔒 with the holder's name when another group has it.
- Combining never refuses. If the other group already planned that day, its plan stays and its grid
  shades both rows with a note to move theirs (swap to an open date, then the emptied slot folds
  into the combined plan) or cancel it. Group sets (All Youth, All Young Men, All Young Women) add
  several groups at once.
- Leaders can extend the calendar 4 weeks at a time, up to a year ahead (`plan_ahead`).
- Grids refresh every 15 s (and when the tab regains focus), leaving rows being edited alone; changed
  rows flash briefly.
- Youth Sunday lessons default to the For the Strength of Youth guide (the Church's youth Sunday
  curriculum since September 2026): `lesson_catalog` is loaded every Monday by the `import-lessons`
  Edge Function (called by pg_cron through `pg_net`, with a shared secret kept in Vault and in the
  function's secrets) and empty lesson slots are filled automatically, without counting as a
  leader's edit. Young Women and quorums get their own 4th-Sunday lesson (`groups.lesson_audience`);
  5th Sundays stay open. Untouched defaults follow the catalog when it changes. Leaders can
  overwrite any lesson.

### 2026-11-25: Settings (admins)
- One **Settings** page with tabs: People (who can sign in, which groups they lead, admin,
  announcer and backup per community), Groups (order, 4th-Sunday lesson, retire, combine options,
  Sunday assignment jobs), No-meeting dates, and Program year (plus the Church and Gym names and
  addresses).
- Settings changes reshape the calendar through `reapply_schedule()`: dates nobody has planned
  move to the new time or place, leave nights that no longer have activities, and appear on new
  ones. A date counts as planned by a leader once it was edited, has notes or its own place, names
  someone, or is combined. When the activity night changes, planned activities move with it as §5
  describes (`move_target()`); one with nowhere to go refuses the change and names it.
- Saving a program year (`save_program_year`) first shows the §5 reschedule preview: plans that
  move, gym holds given up, and the unplanned dates added, moved or removed.
- Removing a no-meeting date gives the date its default slots back. Retiring a group removes its
  unplanned dates; a group whose leader planned ahead can't be retired until those are moved.
- Adding new shared places isn't offered (only Church and Gym; anywhere else is typed in).


### 2026-11-25: Announcements (Phase 2, part 1)

- `announcements` rows are created by `announce_tick()` (pg_cron, every 5 minutes) from each
  community's digest and reminder settings. Status: pending → notified_primary → notified_backup
  (after 90 min / 3 h) → sent, or skipped / missed.
- Emails go into `notifications` (outbox, server-only) and the `send-notifications` Edge Function
  delivers them by email and Web Push.
- The send page (`/a/<id>`) rebuilds the text from `announcement_data()` when Send is tapped, records
  it with `record_announcement_sent()` (text + the data it was built from), then opens `wa.me`.
  Later messages compare against that data for 🔄 / ❌ / 🆕.
- `/announce` lists each community's announcements, previews the next weekly one and tomorrow's
  reminder, and lets a leader ask for an update (`request_update()`).

### 2026-11-25: Phone notifications (Phase 2, part 2)

- `push_subscriptions` holds one row per device (endpoint + keys), visible only to its owner;
  `save_push_subscription()` adds or moves a device to whoever is signed in on it.
- Every outbox notification goes by email and, on its first try, as a push to each device; a push
  service answering 404/410 removes the device. `send_test_push()` is push-only.
- The app has a manifest, icons and a service worker (`src/service-worker.ts`) that only shows
  notifications and opens the send page when one is tapped; it caches nothing.
- Tested end to end with Firefox (Mozilla's push service). Headless Chrome can't subscribe to push,
  so Chrome/Android and iPhone still need a check on a real phone.
