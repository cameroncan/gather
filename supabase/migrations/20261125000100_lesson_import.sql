-- Youth lessons, round 2:
--  * The Young Women / Aaronic Priesthood lessons go on the 4th Sunday; a 5th Sunday stays open.
--    (Placement lives in supabase/functions/import-lessons/fsy.js.)
--  * Lessons are imported automatically every week: pg_cron calls the import-lessons Edge Function,
--    which reads the published lessons and calls import_lessons().
--  * Filling keeps defaults in step with the catalog: a slot still holding an untouched default is
--    updated (or emptied) when the catalog changes. Anything a leader wrote is left alone.

-- ---------------------------------------------------------------- keep defaults in step
create or replace function public.fill_default_lessons(p_from date, p_to date) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_count integer;
begin
  perform set_config('gather.system_fill', 'on', true);
  with target as (
    select g.id, lc.title, lc.url
      from public.gatherings g
      left join public.groups gr on gr.id = g.slot_group_id
      left join lateral (
        select c.title, c.url
          from public.lesson_catalog c
         where c.sunday = g.date
           and c.audience in ('all', coalesce(gr.lesson_audience, 'all'))
         order by (c.audience = 'all')
         limit 1) lc on true
     where g.kind = 'lesson' and g.status = 'planned' and g.origin = 'generated'
       and not g.customized
       and g.date between p_from and p_to
       -- empty, or holding a default this function put there earlier
       and ((g.title is null and g.lesson_url is null)
            or g.lesson_url like 'https://www.churchofjesuschrist.org/study/ftsoy/%')
       and (g.title, g.lesson_url) is distinct from (lc.title, lc.url))
  update public.gatherings g
     set title = t.title, lesson_url = t.url
    from target t
   where g.id = t.id;
  get diagnostics v_count = row_count;
  perform set_config('gather.system_fill', 'off', true);
  return v_count;
end $$;

-- ---------------------------------------------------------------- import
-- p_rows: [{sunday, audience, title, url}, ...] covering whole months. Within those months the
-- catalog becomes exactly p_rows (so a lesson that moved to another Sunday leaves its old one).
create function public.import_lessons(p_rows jsonb) returns integer
language plpgsql security definer set search_path = '' as $$
begin
  create temp table incoming on commit drop as
  select r.sunday, r.audience, r.title, r.url
    from jsonb_to_recordset(p_rows) as r(sunday date, audience text, title text, url text);

  if exists (select 1 from incoming where sunday is null or audience is null or title is null or url is null) then
    raise exception 'Every lesson needs a sunday, audience, title and url.' using errcode = 'P0001', hint = 'LESSON_IMPORT_ROW';
  end if;

  delete from public.lesson_catalog lc
   where lc.source = 'for-the-strength-of-youth'
     and date_trunc('month', lc.sunday) in (select date_trunc('month', i.sunday) from incoming i)
     and not exists (select 1 from incoming i where i.sunday = lc.sunday and i.audience = lc.audience);

  insert into public.lesson_catalog (sunday, audience, title, url, source)
  select sunday, audience, title, url, 'for-the-strength-of-youth' from incoming
  on conflict (sunday, audience) do update
    set title = excluded.title, url = excluded.url, source = excluded.source;

  drop table incoming;
  return public.fill_default_lessons(public.local_today(), public.local_today() + 366);
end $$;

revoke execute on function public.import_lessons(jsonb) from public, anon, authenticated;
grant execute on function public.import_lessons(jsonb) to service_role;

-- ---------------------------------------------------------------- weekly schedule
-- The Edge Function's address and secret live in Vault (see docs/SETUP.md). Until they're set,
-- the job does nothing.
create extension if not exists pg_net with schema extensions;

create function public.request_lesson_import() returns bigint
language plpgsql security definer set search_path = '' as $$
declare
  v_url    text;
  v_secret text;
begin
  select decrypted_secret into v_url from vault.decrypted_secrets where name = 'gather_project_url';
  select decrypted_secret into v_secret from vault.decrypted_secrets where name = 'gather_lesson_import_secret';
  if v_url is null or v_secret is null then
    raise notice 'Lesson import isn''t set up: add gather_project_url and gather_lesson_import_secret to Vault.';
    return null;
  end if;
  return net.http_post(
    url := rtrim(v_url, '/') || '/functions/v1/import-lessons',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-import-secret', v_secret),
    body := '{}'::jsonb,
    timeout_milliseconds := 120000);
end $$;

revoke execute on function public.request_lesson_import() from public, anon, authenticated;

-- Mondays 09:30 UTC (3:30–4:30 am Central), after the nightly job.
select cron.schedule('gather-lessons', '30 9 * * 1', $$select public.request_lesson_import()$$);
