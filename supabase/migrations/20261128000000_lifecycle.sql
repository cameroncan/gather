-- Gather · Phase 4, part 1: year-round upkeep
--
-- 1. Sent announcements keep a copy of their text (and the data it was built from) only while a
--    later reminder might compare against it. A week after the dates it covered, the copy is
--    cleared, like home addresses on gatherings: those copies hold addresses and youth names.
-- 2. Names: admins can rename, merge near-duplicates ("Ethan B." and "Ethan B") and remove names.
-- 3. A program year Gather copied forward ("provisional") gets the admins' attention: an email
--    once it's within 90 days of starting, and a banner in the app until someone confirms it.

alter table public.schedule_versions add column nudged_at timestamptz;

create or replace function public.run_nightly() returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_today date := public.local_today();
  v_ver   public.schedule_versions;
begin
  perform public.generate_gatherings(v_today, v_today + 90);
  perform public.fill_default_lessons(v_today, v_today + 366);

  update public.gatherings set private_address = null
   where private_address is not null and date < v_today - 7;

  -- The same week later, the copies of sent messages go too (they can hold home addresses)
  update public.announcements set snapshot_text = null, snapshot_data = null
   where (snapshot_text is not null or snapshot_data is not null) and covers_to < v_today - 7;

  if v_today >= make_date(extract(year from v_today)::int, 1, 31) then
    delete from public.names where year < extract(year from v_today)::int;
  end if;

  -- A copied-forward program year starting within 90 days: tell the admins, once
  for v_ver in
    select * from public.schedule_versions
     where status = 'provisional' and nudged_at is null and effective_from <= v_today + 90
     order by effective_from
  loop
    insert into public.notifications (person_id, subject, body, url, channels)
    select p.id,
           'Set up the ' || v_ver.label || ' program year',
           'Hi ' || split_part(p.name, ' ', 1) || ',' || E'\n\n'
             || 'The ' || v_ver.label || ' program year starts ' || to_char(v_ver.effective_from, 'FMMonth FMDD')
             || '. Gather has copied this year''s settings forward (activity night, times, building nights) so '
             || 'leaders can keep planning. Please check them, change anything that''s different, and confirm:'
             || E'\n' || coalesce(public.app_url() || '/settings?tab=year', 'Gather → Settings → Program year')
             || E'\n\n' || '— Gather',
           public.app_url() || '/settings?tab=year',
           '{email}'
      from public.people p
     where p.is_admin;
    update public.schedule_versions set nudged_at = now() where id = v_ver.id;
    perform public.request_notification_send();
  end loop;
end $$;

-- Confirming a provisional year (save_program_year sets status = 'final') ends the banner; a year
-- that goes back to provisional isn't possible, so nudged_at never needs clearing.

-- ---------------------------------------------------------------------------------------------
-- Names (admins)
-- ---------------------------------------------------------------------------------------------

/** Every name used in a year, with how often and where. Admins only. */
create function public.name_list(p_year integer) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can manage names.' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', n.id, 'name', n.display_name, 'uses', u.uses, 'last', u.last,
             'groups', coalesce(u.groups, '[]'::jsonb))
           order by lower(n.display_name))
      from public.names n
      left join lateral (
        select count(*)::int as uses, max(x.date) as last,
               (select jsonb_agg(distinct gr.name)
                  from (select gg.group_id from public.gathering_people gp
                          join public.gathering_groups gg on gg.gathering_id = gp.gathering_id
                         where gp.name_id = n.id
                        union
                        select r.group_id from public.assignments a
                          join public.assignment_roles r on r.id = a.assignment_role_id
                         where a.name_id = n.id) t
                  join public.groups gr on gr.id = t.group_id) as groups
          from (select g.date from public.gathering_people gp join public.gatherings g on g.id = gp.gathering_id
                 where gp.name_id = n.id
                union all
                select a.date from public.assignments a where a.name_id = n.id) x
      ) u on true
     where n.year = p_year), '[]'::jsonb);
end $$;

/** Renames a name everywhere it's used. Refuses a name that's already on the list (merge instead). */
create function public.rename_name(p_id uuid, p_display text) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_clean text := trim(regexp_replace(coalesce(p_display, ''), '\s+', ' ', 'g'));
  v_year  smallint;
begin
  if not public.is_admin() then
    raise exception 'Only admins can manage names.' using errcode = '42501';
  end if;
  if length(v_clean) = 0 or length(v_clean) > 40 then
    raise exception 'Names must be 1–40 characters.' using errcode = 'P0001', hint = 'NAME_INVALID';
  end if;
  select year into v_year from public.names where id = p_id;
  if not found then
    raise exception 'That name is no longer on the list.' using errcode = 'P0002';
  end if;
  if exists (select 1 from public.names where year = v_year and id <> p_id
                and lower(trim(display_name)) = lower(v_clean)) then
    raise exception '"%" is already on the list. Merge the two instead.', v_clean
      using errcode = 'P0001', hint = 'NAME_TAKEN';
  end if;
  update public.names set display_name = v_clean where id = p_id;
end $$;

/** Folds one name into another: every date and assignment that used it uses the other. */
create function public.merge_names(p_from uuid, p_into uuid) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_from public.names;
  v_into public.names;
begin
  if not public.is_admin() then
    raise exception 'Only admins can manage names.' using errcode = '42501';
  end if;
  select * into v_from from public.names where id = p_from;
  select * into v_into from public.names where id = p_into;
  if v_from.id is null or v_into.id is null then
    raise exception 'One of those names is no longer on the list.' using errcode = 'P0002';
  end if;
  if v_from.id = v_into.id then
    raise exception 'Choose two different names.' using errcode = '22023';
  end if;
  if v_from.year <> v_into.year then
    raise exception 'Names from different years can''t be merged.' using errcode = '22023';
  end if;

  -- Where both were listed on the same thing, keep one
  delete from public.gathering_people gp
   where gp.name_id = p_from
     and exists (select 1 from public.gathering_people x
                  where x.gathering_id = gp.gathering_id and x.slot = gp.slot and x.name_id = p_into);
  update public.gathering_people set name_id = p_into where name_id = p_from;

  delete from public.assignments a
   where a.name_id = p_from
     and exists (select 1 from public.assignments x
                  where x.date = a.date and x.assignment_role_id = a.assignment_role_id and x.name_id = p_into);
  update public.assignments set name_id = p_into where name_id = p_from;

  delete from public.names where id = p_from;
end $$;

/** Removes a name from the list and from every date and assignment it's on. */
create function public.remove_name(p_id uuid) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can manage names.' using errcode = '42501';
  end if;
  delete from public.names where id = p_id;
end $$;

revoke all on function public.name_list(integer), public.rename_name(uuid, text),
  public.merge_names(uuid, uuid), public.remove_name(uuid) from public, anon;
grant execute on function public.name_list(integer), public.rename_name(uuid, text),
  public.merge_names(uuid, uuid), public.remove_name(uuid) to authenticated;
