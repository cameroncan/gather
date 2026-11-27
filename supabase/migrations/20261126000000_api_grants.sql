-- Gather · Explicit table access for signed-in people
--
-- Hosted Supabase projects don't give the API roles access to new tables (the local stack did), so
-- the tables added after Phase 1 that the app reads directly were unreachable in production: the
-- Announcements page showed "You don't have permission" and phones couldn't turn notifications on.
-- Row-level security still decides which rows anyone sees.

grant select on public.announcements to authenticated;          -- writes go through functions
grant select, delete on public.push_subscriptions to authenticated;  -- adding goes through save_push_subscription()

-- Make every database behave like production from here on: a new table is reachable from the app
-- only once its migration grants it. (Functions are left alone; their migrations already say who
-- may run them.)
alter default privileges for role postgres in schema public
  revoke all on tables from anon, authenticated, service_role;
alter default privileges for role postgres in schema public
  revoke all on sequences from anon, authenticated, service_role;
