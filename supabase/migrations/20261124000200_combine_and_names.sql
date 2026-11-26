-- Combining groups into one gathering, and finding-or-adding names.

-- ---------------------------------------------------------------------------------------------
-- "Customized" now means a person changed the content of a generated slot. Merging or
-- restoring a slot (status bookkeeping) no longer counts.
-- ---------------------------------------------------------------------------------------------
create or replace function public.gathering_before_write() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_person  uuid := public.current_person_id();
  v_warning text;
  v_holder  text;
  v_rule_fields_changed boolean;
begin
  new.updated_at := now();
  if tg_op = 'INSERT' then
    new.created_by := coalesce(new.created_by, v_person);
  end if;
  new.updated_by := coalesce(v_person, new.updated_by);

  if tg_op = 'UPDATE' and new.origin = 'generated' and v_person is not null
     and ((new.date, new.start_time, new.end_time, new.title, new.lesson_url, new.location_id,
           new.place_name, new.private_address, new.notes)
          is distinct from
          (old.date, old.start_time, old.end_time, old.title, old.lesson_url, old.location_id,
           old.place_name, old.private_address, old.notes)
          or (new.status = 'cancelled' and old.status <> 'cancelled')) then
    new.customized := true;
  end if;

  new.holds_gym := coalesce((select l.is_gym from public.locations l where l.id = new.location_id), false);

  v_rule_fields_changed := tg_op = 'INSERT'
    or (new.date, new.start_time, new.end_time, new.location_id, new.place_name, new.status)
       is distinct from (old.date, old.start_time, old.end_time, old.location_id, old.place_name, old.status);

  if v_rule_fields_changed and new.status = 'planned' then
    if new.holds_gym then
      if not public.is_building_night(new.date) then
        raise exception 'The gym can only be held on building nights.'
          using errcode = 'P0001', hint = 'GYM_NOT_BUILDING_NIGHT';
      end if;
      select coalesce(nullif(string_agg(gr.name, ' & ' order by gr.sort), ''), 'another gathering')
        into v_holder
        from public.gatherings g
        left join public.gathering_groups gg on gg.gathering_id = g.id
        left join public.groups gr on gr.id = gg.group_id
       where g.date = new.date and g.holds_gym and g.status = 'planned' and g.id <> new.id
       group by g.id
       limit 1;
      if v_holder is not null then
        raise exception 'The gym is already held that night by %.', v_holder
          using errcode = 'P0001', hint = 'GYM_ALREADY_HELD';
      end if;
    end if;

    v_warning := public.building_night_warning(new.date, new.start_time, new.end_time, new.location_id, new.place_name);
    if v_warning is not null and new.override_reason is null then
      raise exception '%', v_warning using errcode = 'P0001', hint = 'BUILDING_NIGHT_DEFAULTS';
    end if;
    if v_warning is null then
      new.override_reason := null;
    end if;
  end if;

  return new;
end $$;

-- Deleting a combined gathering gives the merged groups their own slots back.
create function public.gathering_before_delete() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.gatherings set status = 'planned', merged_into_id = null
   where merged_into_id = old.id;
  return old;
end $$;

create trigger gatherings_before_delete
  before delete on public.gatherings
  for each row execute function public.gathering_before_delete();

-- ---------------------------------------------------------------------------------------------
-- Combine: add a group to a gathering. If that group has its own untouched default slot of the
-- same kind that day, it folds into this one. If its leader already planned something, refuse.
-- ---------------------------------------------------------------------------------------------
create function public.combine_gathering(p_gathering uuid, p_group uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  g       public.gatherings;
  v_other public.gatherings;
  v_name  text;
begin
  if not public.can_edit_gathering(p_gathering) then
    raise exception 'You can only combine gatherings you can edit.' using errcode = '42501';
  end if;
  select * into g from public.gatherings where id = p_gathering;
  if g.status <> 'planned' then
    raise exception 'Only planned gatherings can be combined.' using errcode = 'P0001', hint = 'COMBINE_NOT_PLANNED';
  end if;
  if exists (select 1 from public.gathering_groups where gathering_id = p_gathering and group_id = p_group) then
    return;
  end if;

  select * into v_other from public.gatherings
   where origin = 'generated' and slot_group_id = p_group and kind = g.kind and date = g.date
     and status = 'planned' and id <> p_gathering;
  if found then
    if v_other.customized or exists (select 1 from public.gathering_people gp where gp.gathering_id = v_other.id) then
      select name into v_name from public.groups where id = p_group;
      raise exception '% already planned something that day. Ask their leader to combine from their side.', v_name
        using errcode = 'P0001', hint = 'COMBINE_CONFLICT';
    end if;
    update public.gatherings set status = 'merged', merged_into_id = p_gathering where id = v_other.id;
  end if;

  insert into public.gathering_groups (gathering_id, group_id) values (p_gathering, p_group);
end $$;

-- Uncombine: remove a group from a gathering and give it back its own default slot.
create function public.uncombine_gathering(p_gathering uuid, p_group uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.can_edit_gathering(p_gathering) then
    raise exception 'You can only change gatherings you can edit.' using errcode = '42501';
  end if;
  if (select count(*) from public.gathering_groups where gathering_id = p_gathering) <= 1 then
    raise exception 'A gathering needs at least one group.' using errcode = 'P0001', hint = 'LAST_GROUP';
  end if;
  delete from public.gathering_groups where gathering_id = p_gathering and group_id = p_group;
  update public.gatherings set status = 'planned', merged_into_id = null
   where merged_into_id = p_gathering and slot_group_id = p_group;
end $$;

-- ---------------------------------------------------------------------------------------------
-- Names: return the id of this year's matching name, adding it if it's new.
-- ---------------------------------------------------------------------------------------------
create function public.ensure_name(p_year integer, p_display text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_clean text := trim(regexp_replace(coalesce(p_display, ''), '\s+', ' ', 'g'));
  v_id    uuid;
begin
  if not public.is_member() then
    raise exception 'Not allowed.' using errcode = '42501';
  end if;
  if length(v_clean) = 0 or length(v_clean) > 40 then
    raise exception 'Names must be 1–40 characters.' using errcode = 'P0001', hint = 'NAME_INVALID';
  end if;
  select id into v_id from public.names where year = p_year and lower(trim(display_name)) = lower(v_clean);
  if v_id is null then
    insert into public.names (year, display_name) values (p_year, v_clean) returning id into v_id;
  end if;
  return v_id;
end $$;

revoke execute on function
  public.combine_gathering(uuid, uuid),
  public.uncombine_gathering(uuid, uuid),
  public.ensure_name(integer, text),
  public.gathering_before_delete()
from public, anon;
grant execute on function
  public.combine_gathering(uuid, uuid),
  public.uncombine_gathering(uuid, uuid),
  public.ensure_name(integer, text)
to authenticated;
