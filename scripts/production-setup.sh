#!/usr/bin/env bash
# One-time production setup for Gather's background jobs: deploys the two Edge Functions, makes
# their secrets, and tells the database (Vault) where to call. Run it yourself in a terminal, from
# anywhere, after `supabase link` and `db push`:
#
#   bash ~/dev/gather/scripts/production-setup.sh gather.bvward.com
#
# The secrets are generated here and sent straight to Supabase. Nothing secret is printed or saved;
# the only output worth keeping is the public push key, for Cloudflare's PUBLIC_VAPID_KEY.
# The Resend API key is NOT handled here: add it as the SMTP_PASS secret in the dashboard.
#
# Running it again would replace the push keys and turn notifications off on every phone, so it
# stops if the secrets already exist.
set -euo pipefail

APP_HOST="${1:?Usage: production-setup.sh <app host, e.g. gather.bvward.com>}"
APP_HOST="${APP_HOST#https://}"
APP_HOST="${APP_HOST%/}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

# shellcheck disable=SC1091
. "$HOME/.nvm/nvm.sh" >/dev/null
nvm use 24 >/dev/null

REF="$(cat supabase/.temp/project-ref 2>/dev/null || true)"
if [[ -z "$REF" ]]; then
  echo "This folder isn't linked to a Supabase project. Run: npx supabase link --project-ref <ref>" >&2
  exit 1
fi
DOMAIN="${APP_HOST#*.}"

echo "Project:  $REF"
echo "App:      https://$APP_HOST"
echo "Emails from: Gather <gather@$DOMAIN>"
read -r -p "Set up production for this project? Type yes: " answer
[[ "$answer" == "yes" ]] || { echo "Stopped. Nothing changed."; exit 1; }

sb() { npx supabase "$@" --project-ref "$REF" --yes; }

if sb secrets list 2>/dev/null | grep -q 'NOTIFY_SECRET'; then
  echo "Secrets are already set up on this project. Nothing changed." >&2
  exit 1
fi

TMP="$(mktemp -d)"
chmod 700 "$TMP"
trap 'rm -rf "$TMP"' EXIT

echo "Making keys..."
NOTIFY_SECRET="$(openssl rand -hex 32)"
LESSON_SECRET="$(openssl rand -hex 32)"
npx --yes web-push@3.6.7 generate-vapid-keys --json >"$TMP/vapid.json"
VAPID_PUBLIC="$(node -p "require('$TMP/vapid.json').publicKey")"
VAPID_PRIVATE="$(node -p "require('$TMP/vapid.json').privateKey")"

umask 077
cat >"$TMP/secrets.env" <<EOF
NOTIFY_SECRET=$NOTIFY_SECRET
LESSON_IMPORT_SECRET=$LESSON_SECRET
VAPID_PUBLIC_KEY=$VAPID_PUBLIC
VAPID_PRIVATE_KEY=$VAPID_PRIVATE
VAPID_SUBJECT=https://$APP_HOST
SMTP_HOST=smtp.resend.com
SMTP_PORT=465
SMTP_USER=resend
SMTP_FROM=Gather <gather@$DOMAIN>
EOF

echo "Deploying the Edge Functions..."
sb functions deploy import-lessons --use-api >/dev/null
sb functions deploy send-notifications --use-api >/dev/null

echo "Saving the function secrets..."
sb secrets set --env-file "$TMP/secrets.env" >/dev/null

echo "Saving where the database calls (Vault)..."
cat >"$TMP/vault.sql" <<EOF
do \$\$
declare
  v record;
begin
  for v in select * from (values
      ('gather_project_url', 'https://$REF.supabase.co'),
      ('gather_app_url', 'https://$APP_HOST'),
      ('gather_notify_secret', '$NOTIFY_SECRET'),
      ('gather_lesson_import_secret', '$LESSON_SECRET')) as t(name, value)
  loop
    if exists (select 1 from vault.secrets s where s.name = v.name) then
      perform vault.update_secret((select s.id from vault.secrets s where s.name = v.name), v.value);
    else
      perform vault.create_secret(v.value, v.name);
    end if;
  end loop;
end \$\$;
-- Anything the scheduler queued before sending was possible is stale now
delete from public.notifications where sent_at is null;
select public.request_lesson_import();
EOF
npx supabase db query --remote="$REF" --yes -f "$TMP/vault.sql" >/dev/null

echo
echo "Done. Functions deployed, secrets set, lessons loading."
echo
echo "Still to do:"
echo "  1. Supabase dashboard > Edge Functions > Secrets: add SMTP_PASS = your Resend API key"
echo "  2. Cloudflare Pages > Settings > Variables: PUBLIC_VAPID_KEY = the key below, then redeploy"
echo
echo "PUBLIC_VAPID_KEY=$VAPID_PUBLIC"
