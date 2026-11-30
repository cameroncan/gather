# Gather: Runbook

Run SQL snippets in Supabase → **SQL Editor** (as the project owner).

## Project paused (free plan)
Supabase pauses free projects after about 7 days of low database activity and emails a warning
first. To restore: Supabase dashboard → the project → **Restore project**. Data is kept. If it
keeps happening, check the nightly job is running (below).

## Is the nightly job running?
```sql
select start_time, status, return_message
  from cron.job_run_details order by start_time desc limit 5;
```

## Fill in the calendar now
```sql
select public.generate_gatherings(public.local_today(), public.local_today() + 90);
```

## Add a leader

In **Settings → People**, click **Add person**, fill in their name and email, tick the groups they
lead, and click **Add person**. With "Email them an invitation" ticked (the default), Gather emails
them a button to the sign-in page with their address filled in; they enter the 6-digit code it
sends.

The list shows each person's groups, Admin, announcer roles, and **Not signed in yet** /
**Invited (date)** until they sign in. Tap someone to change their details, send the invitation
again, or remove them. Search finds people by name, email or group ("priests"). If an invitation
never arrives, check the address, then their spam folder.

## Make someone an admin / announcer

Tap them in Settings → People and tick **Admin**. Announcers (and a backup) are chosen under
**Announcers** on the same screen. At least one admin must always remain; the database refuses to
remove the last one.

## Add a blackout date
```sql
insert into public.blackouts (date, community_id, applies_to, reason)
values ('2027-04-04', null, 'all', 'General Conference');   -- null community = whole ward
```
Untouched default slots on that date are removed. Anything a leader already planned stays.

## Handing Gather to someone else
1. **Supabase:** add them as an Owner (Organization → Team).
2. **Cloudflare:** add them as a member (Manage Account → Members).
3. **Resend:** add them to the team.
4. **GitHub:** transfer the repository, or add them as an admin.
5. **Gather:** make them an admin in the app, then remove yourself if you're leaving.

## Youth Sunday lessons

Youth Sunday lessons come from the For the Strength of Youth guide ("FSY Sunday Lessons" in Gospel
Library). The Church publishes them a month or two ahead. **They load automatically every Monday**:
the `gather-lessons` cron job calls the `import-lessons` Edge Function, which reads the public lesson
pages, stores them in `lesson_catalog` and fills every empty lesson slot. The nightly job also fills
slots created later (e.g. when the calendar is extended).

How lessons land on dates (`supabase/functions/import-lessons/fsy.js`): 1st Sunday = Fast Sunday
lesson (titled with the month's chapter), 2nd and 3rd Sundays = the next two lessons, 4th Sunday =
the Young Women or Aaronic Priesthood lesson (by each group's `lesson_audience`). A 5th Sunday is left
for leaders. General Conference (first Sunday of April and October) gets no lesson, so that month's
Fast Sunday lesson isn't placed. Leaders can change any lesson; a lesson a leader has changed is
never overwritten. An untouched default follows the catalog if a lesson moves.

**Check it ran:** Supabase → Edge Functions → import-lessons → Logs (one line per month, then
"N lessons"), or in SQL Editor:

```sql
select status_code, content from net._http_response order by created desc limit 3;
select sunday, audience, title from lesson_catalog order by sunday desc limit 5;
```

A failed run changes nothing (e.g. the Church site was down or changed its page layout); the next
Monday tries again. **To load right away** (a new month just appeared, or the function is failing):

```sh
. "$HOME/.nvm/nvm.sh" && nvm use
node scripts/import-fsy-lessons.mjs | psql "$DATABASE_URL"
# local: DATABASE_URL=postgresql://postgres:postgres@127.0.0.1:54322/postgres
# production: the connection string from Supabase → Project Settings → Database
```

or in SQL Editor: `select public.request_lesson_import();`

## Names

**Settings → Names** lists everyone typed into the plans for the year, how often and in which
groups. Fix a spelling there (it changes everywhere), **merge** a person typed two ways ("Ethan B."
and "Ethan B"; Gather suggests likely pairs), or remove a name from every date. Each calendar year
has its own list; the previous year's names are deleted on **January 31**.

## Next program year

When the calendar reaches a program year nobody has set up (normally Aug 1), Gather copies the
current settings forward as **provisional** so planning carries on. Within 90 days of it starting,
admins get one email and a banner on Upcoming until someone opens **Settings → Program year**,
checks the activity night, times and building nights, and confirms it.

## Changing the activity night

Change it in **Settings → Program year** (for the rest of this year, or from a new year's start
date). Before saving, Gather shows what will happen:

- Activities a leader has planned move to the new night in the same week (Primary: the same
  building night of the month, 1st → 1st). Title, people, notes and combined groups come along;
  a time or place the leader chose stays. Their leaders get an email.
- A gym booking that no longer lands on a building night moves back to the church.
- If a plan has nowhere to go (say the new night is a no-meeting date), the change is refused and
  names it. Ask that leader to move it, or start the change after it.
- Sunday lessons and one-off events never move.

## What's cleared automatically

- Home addresses typed into a gathering: 7 days after it.
- The copy of each sent announcement (it can hold addresses and names): 7 days after its dates.
- Last year's names: January 31.

## Parent links

**Settings → Parent links** gives each group, and each community as a whole, an unlisted page
(`/p/<link>`) and a calendar feed (`/cal/<link>.ics`). Share them with parents, e.g. in the
WhatsApp group description. No sign-in is needed, and the page offers "Add to your calendar".

- They show dates, times, titles, place names, the addresses of shared places, names of who's in
  charge or teaching, notes, Sunday assignments and lesson links. Never home addresses, so keep
  those (and anything else private, like gate codes) out of notes.
- **New link** replaces a link (the old one stops working at once); **Turn off** stops it with no
  replacement. Do this if a link ends up somewhere it shouldn't.
- Calendars refresh on their own schedule: Apple within hours, Google up to about a day.
- The feed is cached for 15 minutes.

## Announcements

Each community's announcer (and backup) is set in **Settings → People → Announcers**.

- **Weekly announcement:** every week on the community's digest day and time (default Sunday
  3:00 pm), covering the next seven days. Every group appears; a group with nothing on says so
  ("No activity this week" for Primary).
- **Reminder:** the morning before any day the community has something on (default 8:00 am), with
  lesson links and Sunday assignments. None on the weekly announcement's own day.
- **Update:** a leader asks for one on the Announcements page after a last-minute change.

The announcer gets an email, opens the link, checks the message and taps **Send in WhatsApp**. If
it hasn't gone out 90 minutes later (3 hours for the weekly one), the backup gets an email too.
Announcements whose dates pass unsent show as "Not sent". The Announcements page lists them all.

**Phone notifications:** announcers (and admins) can also turn on notifications on the
Announcements page, per device. Each notification goes out as an email and a push to every device
they turned on. On an **iPhone**, Gather has to be added to the Home Screen first (Safari → Share →
Add to Home Screen), then opened from there; iOS doesn't allow notifications for web pages in
Safari itself. **Send a test** on the Announcements page checks a device. A device that stops
accepting pushes (the app was removed, the browser was reset) is forgotten automatically.

**Check emails are going out** (SQL Editor):

```sql
select id, subject, channels, created_at, sent_at, attempts, last_error from notifications order by id desc limit 10;
select device, created_at, last_used_at from push_subscriptions;   -- phones with notifications on
select status_code, content from net._http_response order by created desc limit 3;
```

An email that fails is retried every 5 minutes, up to 5 times. Send any waiting now with
`select public.request_notification_send();`.

**An announcement was marked sent by mistake:** open it and tap "I didn't actually send it".
