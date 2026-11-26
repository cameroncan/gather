-- Gather · Phase 2: phone push notifications
--
-- Each device someone turns notifications on for is a push subscription (Web Push). The
-- send-notifications Edge Function delivers every outbox notification by email and, the first time
-- it tries, as a push to each of that person's devices. A device that is gone (the push service
-- answers 404/410) is removed.

create table public.push_subscriptions (
  id            uuid primary key default gen_random_uuid(),
  person_id     uuid not null references public.people (id) on delete cascade,
  endpoint      text not null unique check (endpoint ~ '^https://'),
  p256dh        text not null,
  auth          text not null,
  device        text check (device is null or length(device) <= 80),   -- "iPhone", "Android", "Chrome on Linux"
  created_at    timestamptz not null default now(),
  last_used_at  timestamptz
);
create index push_subscriptions_person_idx on public.push_subscriptions (person_id);

alter table public.push_subscriptions enable row level security;
-- People see and remove their own devices; adding goes through save_push_subscription().
create policy push_subscriptions_own_select on public.push_subscriptions for select to authenticated
  using (person_id = public.current_person_id());
create policy push_subscriptions_own_delete on public.push_subscriptions for delete to authenticated
  using (person_id = public.current_person_id());
revoke insert, update on public.push_subscriptions from anon, authenticated;

-- Which ways a notification goes out. A test from the device settings is push only.
alter table public.notifications
  add column channels text[] not null default '{email,push}' check (channels <@ '{email,push}' and channels <> '{}');

-- Turning notifications on for this device. The same device signing in as someone else moves to them.
create function public.save_push_subscription(p_endpoint text, p_p256dh text, p_auth text, p_device text)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_person uuid := public.current_person_id();
begin
  if v_person is null then
    raise exception 'Sign in first.' using errcode = '42501';
  end if;
  insert into public.push_subscriptions (person_id, endpoint, p256dh, auth, device)
  values (v_person, p_endpoint, p_p256dh, p_auth, left(nullif(trim(p_device), ''), 80))
  on conflict (endpoint) do update
    set person_id = excluded.person_id, p256dh = excluded.p256dh, auth = excluded.auth,
        device = excluded.device, created_at = now();
end $$;

-- "Send a test" from the device settings: a push to all of my devices, no email.
create function public.send_test_push() returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_person uuid := public.current_person_id();
begin
  if not exists (select 1 from public.push_subscriptions where person_id = v_person) then
    raise exception 'Notifications aren''t on for any of your devices yet.' using errcode = 'P0001', hint = 'NO_DEVICES';
  end if;
  insert into public.notifications (person_id, subject, body, url, channels)
  values (v_person, 'Gather notifications are on',
          'This is how you''ll hear that an announcement is ready to send.',
          public.app_url() || '/announce', '{push}');
  perform public.request_notification_send();
end $$;

-- The outbox now also hands over the person's devices, on the first try only (a retry is for the
-- email; the push already went).
drop function public.claim_notifications(integer);
create function public.claim_notifications(p_limit integer default 25)
returns table (id bigint, email text, name text, subject text, body text, url text,
               announcement_id uuid, send_email boolean, devices jsonb)
language sql security definer set search_path = '' as $$
  with picked as (
    select n.id from public.notifications n
     where n.sent_at is null and n.attempts < 5
     order by n.id
     limit p_limit
     for update skip locked
  )
  update public.notifications n set attempts = n.attempts + 1
    from picked, public.people p
   where n.id = picked.id and p.id = n.person_id
  returning n.id, p.email::text, p.name, n.subject, n.body, n.url, n.announcement_id,
            'email' = any (n.channels),
            case when 'push' = any (n.channels) and n.attempts = 1 then
              coalesce((select jsonb_agg(jsonb_build_object('endpoint', s.endpoint, 'p256dh', s.p256dh, 'auth', s.auth))
                          from public.push_subscriptions s where s.person_id = n.person_id), '[]'::jsonb)
            else '[]'::jsonb end
$$;

-- After a push: note the device worked, or forget it if the push service says it's gone.
create function public.push_result(p_endpoint text, p_gone boolean) returns void
language sql security definer set search_path = '' as $$
  delete from public.push_subscriptions where endpoint = p_endpoint and p_gone;
  update public.push_subscriptions set last_used_at = now() where endpoint = p_endpoint and not p_gone;
$$;

revoke execute on function
  public.claim_notifications(integer),
  public.push_result(text, boolean)
from public, anon, authenticated;
grant execute on function public.claim_notifications(integer), public.push_result(text, boolean) to service_role;

revoke execute on function public.save_push_subscription(text, text, text, text), public.send_test_push() from public, anon;
grant execute on function public.save_push_subscription(text, text, text, text), public.send_test_push() to authenticated;
