# Gather: Setup

## Local development

Requirements: Docker, Node 24 (`nvm use` reads `.nvmrc`).

```sh
npx supabase start            # local Postgres, auth, mail viewer (first run downloads images)
npx supabase db reset         # re-apply migrations + seed.sql (fictional dev data)
npx supabase test db          # database rule tests (pgTAP)

cd app
cp .env.example .env          # fill in the publishable key from `npx supabase status`
npm install
npm run dev                   # http://127.0.0.1:5173
```

Sign in as a seeded user: `admin@example.com` (admin), `deacons@example.com` (Deacons leader) or
`primary@example.com` (Younger Boys leader). The sign-in email appears in the local mail viewer at
http://127.0.0.1:54324. Open the link in the same browser.

After editing `supabase/config.jsonc` (e.g. auth redirect URLs), restart the local stack, since
the settings are only read at start: `npx supabase stop && npx supabase start`.

After changing a migration, regenerate the app's database types:
```sh
npx supabase gen types typescript --local > app/src/lib/database.types.ts
```

## Production (one-time)

Everything below is on free plans and uses your email for the accounts. The only cost is the
domain you already own.

### 1. Supabase
1. Create an account at supabase.com and a project named **gather** in a US region. Save the
   database password in a password manager.
2. From this repo:
   ```sh
   npx supabase login
   npx supabase link --project-ref <project-ref>
   npx supabase db push          # applies supabase/migrations (not the dev seed)
   ```
3. In **SQL Editor**, open `supabase/bootstrap.sql`, replace `<YOUR NAME>` and `<YOUR EMAIL>`,
   and run it.
4. **Authentication → URL Configuration:**
   - Site URL: `https://gather.<your-domain>`
   - Redirect URLs: `https://gather.<your-domain>/**`
5. **Authentication → Sign In / Providers → Email:** leave **Confirm email** on. Without it, anyone
   could sign up through the API with a leader's email and a password, skip proving it's theirs, and
   be linked to that leader. On the same page, check **Email OTP Length** is `6` (the sign-in code)
   and **Email OTP Expiration** is `3600` (one hour).
6. **Authentication → Emails → Templates:** in both **Confirm signup** (a leader's first sign-in)
   and **Magic Link** (every one after), set the subject to `Your Gather sign-in code` and paste
   `supabase/templates/sign-in.html` as the body. The email carries a 6-digit code that works on any
   device, plus a button for the device that asked.

### 2. Email (Resend)
1. Create an account at resend.com, add the domain, and add the DNS records it shows (SPF/DKIM)
   at your DNS provider. Wait for it to show **Verified**.
2. Create an API key with sending access.
3. In Supabase, go to **Authentication → Emails → SMTP Settings** and enable custom SMTP:
   - Host `smtp.resend.com`, port `465`, user `resend`, password = the API key
   - Sender: `gather@<your-domain>`, name `Gather`
4. The sign-in email itself is set up under Supabase (section 1, step 6).

### 3. Code and hosting
1. Create a **private** GitHub repository and push this repo to it.
2. Cloudflare dashboard → **Workers & Pages → Create → Pages → Connect to Git**, pick the repo:
   - Root directory: `app`
   - Build command: `npm run build`
   - Output directory: `build`
   - Environment variables: `NODE_VERSION=24`, `PUBLIC_SUPABASE_URL`,
     `PUBLIC_SUPABASE_PUBLISHABLE_KEY` (Supabase → Project Settings → API). The calendar feed
     (`app/functions/cal/`, run by Cloudflare next to the app) reads the same two variables.
3. **Custom domains → Set up a domain** → `gather.<your-domain>`. If the domain's DNS isn't on
   Cloudflare, add the CNAME it shows at your DNS provider.

### 4. Check it works
- Open `https://gather.<your-domain>`, sign in with your email, and confirm you see the next
  8 weeks of gatherings.
- In Supabase SQL Editor: `select jobname, schedule from cron.job;` shows `gather-nightly`,
  `gather-lessons` and `gather-announce`.

## Youth Sunday lessons

Lessons load every Monday through the `import-lessons` Edge Function (see RUNBOOK). To set it up
after `db push` and `bootstrap.sql`:

```sh
. "$HOME/.nvm/nvm.sh" && nvm use
SECRET=$(openssl rand -hex 24)
npx supabase functions deploy import-lessons            # verify_jwt is off in config.jsonc
npx supabase secrets set LESSON_IMPORT_SECRET="$SECRET"
echo "$SECRET"                                          # for the next step, then clear your terminal
```

In Supabase SQL Editor, tell the weekly job where to call (paste the secret from above):

```sql
select vault.create_secret('https://<project-ref>.supabase.co', 'gather_project_url');
select vault.create_secret('<the secret>', 'gather_lesson_import_secret');
select public.request_lesson_import();   -- load now instead of waiting for Monday
```

A few seconds later, `select count(*) from lesson_catalog;` should be above zero, and
`select jobname, schedule from cron.job;` should list `gather-lessons`.

Locally, the function only runs while it's being served:
`npx supabase functions serve --env-file <file with LESSON_IMPORT_SECRET=...>`. Without that, use
`node scripts/import-fsy-lessons.mjs | psql "$DATABASE_URL"`.

## Announcement emails

Every 5 minutes the `gather-announce` cron job creates announcements that have come due and queues
an email to the announcer (and later the backup). The `send-notifications` Edge Function delivers
them through Resend. To set it up after `db push` and `bootstrap.sql`:

```sh
. "$HOME/.nvm/nvm.sh" && nvm use
SECRET=$(openssl rand -hex 24)
npx supabase functions deploy send-notifications        # verify_jwt is off in config.jsonc
npx supabase secrets set NOTIFY_SECRET="$SECRET" SMTP_HOST=smtp.resend.com SMTP_PORT=465 \
  SMTP_USER=resend SMTP_PASS="<Resend API key>" SMTP_FROM="Gather <gather@<your-domain>>"
echo "$SECRET"                                          # for the next step, then clear your terminal
```

In Supabase SQL Editor (`gather_project_url` may already be there from the lesson import):

```sql
select vault.create_secret('<the secret>', 'gather_notify_secret');
select vault.create_secret('https://gather.<your-domain>', 'gather_app_url');   -- links in emails
```

**Phone notifications (Web Push)** need a key pair. Generate it once and keep the private key secret:

```sh
npx --yes web-push@3.6.7 generate-vapid-keys --json
npx supabase secrets set VAPID_PUBLIC_KEY="<publicKey>" VAPID_PRIVATE_KEY="<privateKey>" \
  VAPID_SUBJECT="https://gather.<your-domain>"
```

and add `PUBLIC_VAPID_KEY=<publicKey>` to the Cloudflare Pages environment variables (then redeploy).
Without the keys, only emails go out and the notifications setting is hidden. Changing the keys
later turns notifications off on every device (people turn them on again).

Check: `select public.announce_tick();` returns counts; Supabase → Edge Functions →
send-notifications → Logs shows "N sent, 0 failed" after an announcement comes due.

**Locally** emails go to Mailpit (http://127.0.0.1:54324). `supabase/functions/.env` (not committed)
holds the local settings:

```sh
NOTIFY_SECRET=<any random string>
SMTP_HOST=inbucket          # the Mailpit container; Deno can't resolve names with underscores
SMTP_PORT=1025
SMTP_FROM=Gather <gather@localhost>
VAPID_PUBLIC_KEY=<from generate-vapid-keys>
VAPID_PRIVATE_KEY=<from generate-vapid-keys>
VAPID_SUBJECT=mailto:gather@localhost
```

with the same public key as `PUBLIC_VAPID_KEY` in `app/.env`

and the local Vault needs `gather_project_url` = `http://supabase_kong_gather:8000`,
`gather_notify_secret` = the same random string, and `gather_app_url` = `http://localhost:5173`.
`npx supabase start` serves the functions with that file; `npx supabase functions serve` does too.
