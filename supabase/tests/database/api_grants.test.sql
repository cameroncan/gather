-- Every table the app reads is reachable for signed-in people. Production grants nothing by
-- default, so a table whose migration forgets its grant fails here rather than in the browser.
begin;
create extension if not exists pgtap with schema extensions;
select plan(3);

select is(
  array(select c.relname::text
          from pg_class c join pg_namespace n on n.oid = c.relnamespace
         where n.nspname = 'public' and c.relkind in ('r', 'v')
           and c.relname <> 'notifications'                      -- the outbox: functions only
           and not has_table_privilege('authenticated', c.oid, 'select')
         order by 1),
  '{}'::text[],
  'Signed-in people can read every table the app uses (rows are still limited by RLS)');

select ok(not has_table_privilege('authenticated', 'public.notifications', 'select'),
  'The notifications outbox stays out of reach');

select ok(has_table_privilege('authenticated', 'public.push_subscriptions', 'delete')
          and not has_table_privilege('authenticated', 'public.push_subscriptions', 'insert'),
  'People can remove their devices; adding goes through save_push_subscription()');

select * from finish();
rollback;
