-- Gather · Invitations
--
-- Adding someone in Settings → People used to let them in without telling them; they only found
-- out if the admin told them to open Gather and ask for a code. invite_person() emails them a short
-- invitation with a button to the sign-in page (their address filled in). The People screen sends
-- it when someone is added and can send it again until they've signed in.

alter table public.people add column invited_at timestamptz;

/** Emails someone an invitation to sign in. Admins only. Returns when it was sent. */
create function public.invite_person(p_person uuid) returns timestamptz
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_person public.people;
  v_from   text;
  v_url    text;
begin
  if not public.is_admin() then
    raise exception 'Only admins can invite people.' using errcode = '42501';
  end if;
  select * into v_person from public.people where id = p_person;
  if not found then
    raise exception 'That person is no longer on the list.' using errcode = 'P0002';
  end if;
  select p.name into v_from from public.people p where p.id = public.current_person_id();

  -- The sign-in page with their address filled in (the few characters that matter in a query string)
  v_url := public.app_url() || '/login?email='
        || replace(replace(replace(replace(replace(lower(trim(v_person.email)),
             '%', '%25'), '+', '%2B'), '&', '%26'), '#', '%23'), ' ', '%20');

  insert into public.notifications (person_id, subject, body, url, channels)
  values (
    v_person.id,
    'You’re invited to Gather',
    'Hi ' || split_part(v_person.name, ' ', 1) || ',' || E'\n\n'
      || coalesce(v_from, 'The ward') || ' added you to Gather, where the ward plans Youth and Primary '
      || 'activities, lessons and announcements.' || E'\n\n'
      || 'To sign in, open Gather and enter this email address (' || lower(trim(v_person.email)) || '). '
      || 'We’ll email you a 6-digit code to type in. There’s no password.' || E'\n'
      || coalesce(v_url, 'Gather → Sign in') || E'\n\n'
      || '— Gather',
    v_url,
    '{email}');

  update public.people set invited_at = now() where id = p_person;
  perform public.request_notification_send();
  return now();
end $$;

revoke all on function public.invite_person(uuid) from public, anon;
grant execute on function public.invite_person(uuid) to authenticated;
