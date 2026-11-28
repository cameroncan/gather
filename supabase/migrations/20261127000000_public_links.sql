-- Gather · Phase 3: pages and calendar feeds for parents
--
-- Each community and each group can have one unlisted link. Anyone holding it can see what's
-- coming up (a web page) or subscribe to it (a calendar feed); nobody can find it without being
-- given it. An admin can replace a link, which stops the old one working.
--
-- What a link shows is narrower than what leaders see: dates, times, titles, place names, the
-- addresses of shared public places, names of who's in charge or teaching, notes, lesson links and
-- Sunday assignments. Never a home address (gatherings.private_address), never anything about the
-- adults who sign in.

create table public.public_links (
  id           uuid primary key default gen_random_uuid(),
  community_id uuid references public.communities (id) on delete cascade,
  group_id     uuid references public.groups (id) on delete cascade,
  token        text not null unique,
  created_at   timestamptz not null default now(),
  created_by   uuid references public.people (id) on delete set null,
  revoked_at   timestamptz,
  constraint public_links_one_target check ((community_id is null) <> (group_id is null))
);

-- One working link per community or group
create unique index public_links_community_live on public.public_links (community_id) where revoked_at is null and community_id is not null;
create unique index public_links_group_live on public.public_links (group_id) where revoked_at is null and group_id is not null;

alter table public.public_links enable row level security;

-- Leaders can see the links (to pass them on); creating and replacing them is for admins, below.
create policy public_links_select on public.public_links for select to authenticated using (public.is_member());
grant select on public.public_links to authenticated;

-- 22 URL-safe characters, 122 random bits
create function public.new_link_token() returns text
language sql volatile set search_path = '' as $$
  select translate(rtrim(encode(decode(replace(gen_random_uuid()::text, '-', ''), 'hex'), 'base64'), '='), '+/', '-_')
$$;
revoke all on function public.new_link_token() from public, anon, authenticated;

/** Gives a community or a group a link, replacing (and stopping) any it had. Admins only. */
create function public.renew_public_link(p_community uuid default null, p_group uuid default null) returns text
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_token text := public.new_link_token();
begin
  if not public.is_admin() then
    raise exception 'Only admins can make or replace parent links.' using errcode = '42501';
  end if;
  if (p_community is null) = (p_group is null) then
    raise exception 'Choose a community or a group.' using errcode = '22023';
  end if;
  if p_community is not null and not exists (select 1 from public.communities where id = p_community) then
    raise exception 'That community doesn''t exist.' using errcode = 'P0002';
  end if;
  if p_group is not null and not exists (select 1 from public.groups where id = p_group) then
    raise exception 'That group doesn''t exist.' using errcode = 'P0002';
  end if;

  update public.public_links set revoked_at = now()
   where revoked_at is null
     and (community_id = p_community or group_id = p_group);
  insert into public.public_links (community_id, group_id, token, created_by)
  values (p_community, p_group, v_token,
          (select p.id from public.people p where p.auth_user_id = (select auth.uid())));
  return v_token;
end $$;

/** Turns a link off without making a new one. Admins only. */
create function public.stop_public_link(p_community uuid default null, p_group uuid default null) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can turn off parent links.' using errcode = '42501';
  end if;
  update public.public_links set revoked_at = now()
   where revoked_at is null
     and (community_id = p_community or group_id = p_group);
end $$;

revoke all on function public.renew_public_link(uuid, uuid) from public, anon;
revoke all on function public.stop_public_link(uuid, uuid) from public, anon;
grant execute on function public.renew_public_link(uuid, uuid) to authenticated;
grant execute on function public.stop_public_link(uuid, uuid) to authenticated;

/**
 * What a parent link shows, for anyone holding it (no sign-in). Returns null for an unknown or
 * turned-off link. The dates are clamped: from up to 60 days back to a year ahead.
 */
create function public.public_schedule(p_token text, p_from date default null, p_to date default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_link      public.public_links;
  v_today     date := (now() at time zone 'America/Chicago')::date;
  v_from      date;
  v_to        date;
  v_community uuid;
  v_groups    uuid[];
begin
  if p_token is null or length(p_token) < 16 then
    return null;
  end if;
  select * into v_link from public.public_links where token = p_token and revoked_at is null;
  if not found then
    return null;
  end if;

  v_from := greatest(coalesce(p_from, v_today), v_today - 60);
  v_to   := least(coalesce(p_to, v_today + 56), v_today + 366);

  if v_link.group_id is not null then
    select g.community_id, array[g.id] into v_community, v_groups from public.groups g where g.id = v_link.group_id;
  else
    v_community := v_link.community_id;
    select coalesce(array_agg(g.id), '{}') into v_groups from public.groups g where g.community_id = v_community and g.active;
  end if;

  return jsonb_build_object(
    'scope', case when v_link.group_id is null then 'community' else 'group' end,
    'title', coalesce((select g.name from public.groups g where g.id = v_link.group_id),
                      (select c.name from public.communities c where c.id = v_community)),
    'community', (select jsonb_build_object('name', c.name, 'has_sunday', c.has_sunday)
                    from public.communities c where c.id = v_community),
    'time_zone', 'America/Chicago',
    'today', v_today,
    'from', v_from,
    'to', v_to,
    -- Every group in the community, to name who else a combined gathering is with
    'groups', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name) order by g.sort, g.name)
                          from public.groups g where g.community_id = v_community), '[]'::jsonb),
    'shown_groups', to_jsonb(v_groups),
    'items', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', ga.id, 'kind', ga.kind, 'date', ga.date,
               'start', to_char(ga.start_time, 'HH24:MI'), 'end', to_char(ga.end_time, 'HH24:MI'),
               'title', ga.title, 'lesson_url', ga.lesson_url, 'status', ga.status,
               'place', coalesce(l.name, ga.place_name),
               'address', l.address,            -- shared places only; never a typed-in (home) address
               'in_building', coalesce(l.in_building, false),
               'notes', ga.notes,
               'people', coalesce((select jsonb_agg(n.display_name order by gp.sort, n.display_name)
                                     from public.gathering_people gp join public.names n on n.id = gp.name_id
                                    where gp.gathering_id = ga.id), '[]'::jsonb),
               'groups', (select jsonb_agg(gg.group_id) from public.gathering_groups gg where gg.gathering_id = ga.id),
               'updated_at', ga.updated_at)
             order by ga.date, ga.start_time nulls first, ga.created_at)
        from public.gatherings ga
        left join public.locations l on l.id = ga.location_id
       where ga.date between v_from and v_to
         and ga.status in ('planned', 'cancelled')
         and exists (select 1 from public.gathering_groups gg where gg.gathering_id = ga.id and gg.group_id = any (v_groups))),
      '[]'::jsonb),
    'assignments', coalesce((
      select jsonb_agg(jsonb_build_object('date', x.date, 'group', r.group_id, 'role', r.name, 'names', x.names)
                       order by x.date, r.sort, r.name)
        from (select a.date, a.assignment_role_id,
                     jsonb_agg(n.display_name order by a.sort, n.display_name) as names
                from public.assignments a join public.names n on n.id = a.name_id
               where a.date between v_from and v_to
               group by a.date, a.assignment_role_id) x
        join public.assignment_roles r on r.id = x.assignment_role_id
       where r.group_id = any (v_groups) and r.active), '[]'::jsonb),
    'blackouts', coalesce((
      select jsonb_agg(jsonb_build_object('date', b.date, 'reason', b.reason, 'applies_to', b.applies_to) order by b.date)
        from public.blackouts b
       where b.date between v_from and v_to
         and (b.community_id is null or b.community_id = v_community)), '[]'::jsonb)
  );
end $$;

revoke all on function public.public_schedule(text, date, date) from public;
grant execute on function public.public_schedule(text, date, date) to anon, authenticated;
