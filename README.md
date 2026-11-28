# Gather

Planning and announcements for the ward's youth (12–18) and Primary (8–11) programs.

Gather does two things:

1. **Makes planning easy.** Group leaders plan their group's gatherings up to 90 days out. The
   defaults are already filled in, and scheduling rules (gym holds, building nights) are checked
   as they go.
2. **Makes communication easy.** Each week Gather writes the WhatsApp announcements for each
   community. The announcer gets a notification, taps once, and posts the message to the
   community's Announcements group. Nothing is sent without a person tapping Send, so it stays
   within WhatsApp's Terms of Service.

## Status

- **Phase 0 (WhatsApp link test):** done. `spikes/wa-link/`
- **Phase 1 (foundations):** done. Database schema, rules, permissions, generation
  (113 database tests); sign-in; **Upcoming**; **Plan**, an editable grid per group with tabs for
  Activities, Lessons, Assignments and Events (edit in place, swap dates, live updates from other
  leaders, default For the Strength of Youth lessons imported weekly, combining groups with
  conflict hand-off, gym holds); **Settings** for admins (people and announcers, groups, combine
  options, Sunday assignments, no-meeting dates, program year with a change preview, places).
- **Phase 2 (announcements):** done, pending a check on real phones. Weekly announcements and
  day-before reminders created on schedule; email and phone notifications to the announcer, then
  the backup; the send page (preview, gaps, Send in WhatsApp, copy, split long messages); updates
  after late changes (155 database tests, 8 message tests).
- **Phase 3 (parent pages and calendars):** built. An unlisted page and calendar feed per group
  and per community (Settings → Parent links), showing names, times, places and lesson links but
  never home addresses (174 database tests, 15 unit tests).
- **Phase 4 (year-round upkeep), part 1:** built. Settings → Names (rename, merge, remove; likely
  doubles suggested), a reminder to confirm a copied-forward program year, and copies of sent
  announcements cleared a week after their dates (192 database tests, 20 unit tests).
- **Next:** Phase 4, part 2: moving planned work along when the activity night changes.

## Repository

| Path | What |
|---|---|
| `supabase/migrations/` | Database schema, rules, permissions, generation (source of truth) |
| `supabase/tests/` | Database rule tests (`npx supabase test db`) |
| `supabase/seed.sql` | Fictional local dev data |
| `supabase/functions/import-lessons/` | Weekly import of the youth Sunday lessons (For the Strength of Youth) |
| `supabase/functions/send-notifications/` | Delivers announcer emails from the outbox |
| `app/src/lib/announce/` | Builds the WhatsApp messages (`npm run test:unit`) |
| `app/src/lib/public/` | Parent pages and the calendar feed format |
| `app/functions/cal/` | Calendar feed (`/cal/<link>.ics`), a Cloudflare Pages Function |
| `scripts/import-fsy-lessons.mjs` | Same import, run by hand |
| `supabase/bootstrap.sql` | One-time production setup |
| `app/` | SvelteKit static web app (Cloudflare Pages) |
| `docs/` | Architecture, data model, message formats, setup, runbook |
| `spikes/` | Throwaway experiments |

## Docs

- [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md): goals, constraints, stack, rules, decisions
- [`docs/DATA_MODEL.md`](docs/DATA_MODEL.md): entities overview
- [`docs/MESSAGES.md`](docs/MESSAGES.md): announcement formats and length safeguards
- [`docs/SETUP.md`](docs/SETUP.md): local development and production setup
- [`docs/RUNBOOK.md`](docs/RUNBOOK.md): day-to-day operations and hand-off
