-- Infrastruttura notifiche (fase 3, E10.7): token dei dispositivi e coda di
-- invio. Nessun contenuto social qui: l'unico produttore previsto e'
-- l'alert vento (E10.8), coerente con la copy di prodotto che esclude
-- esplicitamente le notifiche sociali.
--
-- device_tokens: RLS own-only. Il token APNs identifica un dispositivo, non
-- e' un dato pubblico: nessun altro utente deve poterlo leggere.
-- notification_outbox: nessuna policy, quindi invisibile a anon e
-- authenticated (RLS deny-by-default). Ci scrivono solo le funzioni
-- security definer qui sotto, chiamate dal service_role dentro le Edge
-- Function.

create table public.device_tokens (
  token text primary key check (char_length(token) between 8 and 200),
  user_id uuid not null references public.profiles(id) on delete cascade,
  platform text not null check (platform in ('ios','android')),
  environment text not null default 'production' check (environment in ('sandbox','production')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index device_tokens_user_idx on public.device_tokens (user_id);

create table public.notification_outbox (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  kind text not null check (kind in ('wind_alert')),
  title text not null check (char_length(title) between 1 and 120),
  body text not null check (char_length(body) between 1 and 300),
  payload jsonb not null default '{}'::jsonb,
  -- Chiave di deduplica decisa dal produttore (E10.8 usa
  -- '<alert_id>:<ora locale della finestra>'): due tentativi di accodare la
  -- stessa notifica non generano due push.
  dedup_key text not null unique,
  created_at timestamptz not null default now(),
  claimed_at timestamptz,
  sent_at timestamptz,
  attempts integer not null default 0,
  last_error text
);
create index notification_outbox_pending_idx
  on public.notification_outbox (created_at)
  where sent_at is null;

alter table public.device_tokens enable row level security;
alter table public.notification_outbox enable row level security; -- nessuna policy: solo service_role

create policy device_tokens_select_own on public.device_tokens for select to authenticated
  using (user_id = auth.uid());
create policy device_tokens_insert_own on public.device_tokens for insert to authenticated
  with check (user_id = auth.uid());
create policy device_tokens_update_own on public.device_tokens for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy device_tokens_delete_own on public.device_tokens for delete to authenticated
  using (user_id = auth.uid());

-- Idempotente sul dedup_key: ritorna l'id esistente invece di sollevare.
create or replace function public.notifications_enqueue(
  p_user uuid, p_kind text, p_title text, p_body text,
  p_payload jsonb, p_dedup_key text
) returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  insert into public.notification_outbox (user_id, kind, title, body, payload, dedup_key)
  values (p_user, p_kind, p_title, p_body, coalesce(p_payload, '{}'::jsonb), p_dedup_key)
  on conflict (dedup_key) do nothing
  returning id into v_id;

  if v_id is null then
    select id into v_id from public.notification_outbox where dedup_key = p_dedup_key;
  end if;
  return v_id;
end $$;

-- Reclamo con `for update skip locked`: due invocazioni concorrenti della
-- function `push` non spediscono la stessa notifica due volte. Una riga
-- reclamata torna disponibile dopo 10 minuti (worker morto a meta' strada)
-- e viene abbandonata dopo MAX_ATTEMPTS tentativi.
create or replace function public.notifications_claim_batch(p_limit integer default 50)
returns setof public.notification_outbox
language sql security definer set search_path = public as $$
  update public.notification_outbox o
     set claimed_at = now(), attempts = o.attempts + 1
   where o.id in (
     select id from public.notification_outbox
      where sent_at is null
        and attempts < 5
        and (claimed_at is null or claimed_at < now() - interval '10 minutes')
      order by created_at
      limit greatest(coalesce(p_limit, 50), 1)
      for update skip locked
   )
  returning o.*;
$$;

create or replace function public.notifications_mark_sent(p_ids uuid[])
returns void language sql security definer set search_path = public as $$
  update public.notification_outbox set sent_at = now(), last_error = null
   where id = any(p_ids);
$$;

create or replace function public.notifications_mark_failed(p_id uuid, p_error text)
returns void language sql security definer set search_path = public as $$
  update public.notification_outbox
     set last_error = left(coalesce(p_error, 'unknown'), 300), claimed_at = null
   where id = p_id;
$$;

-- APNs risponde 410/BadDeviceToken quando l'app e' stata disinstallata:
-- quel token va cancellato, non ritentato.
create or replace function public.device_tokens_drop(p_tokens text[])
returns void language sql security definer set search_path = public as $$
  delete from public.device_tokens where token = any(p_tokens);
$$;

revoke execute on function public.notifications_enqueue(uuid, text, text, text, jsonb, text) from public, anon, authenticated;
revoke execute on function public.notifications_claim_batch(integer) from public, anon, authenticated;
revoke execute on function public.notifications_mark_sent(uuid[]) from public, anon, authenticated;
revoke execute on function public.notifications_mark_failed(uuid, text) from public, anon, authenticated;
revoke execute on function public.device_tokens_drop(text[]) from public, anon, authenticated;

grant execute on function public.notifications_enqueue(uuid, text, text, text, jsonb, text) to service_role;
grant execute on function public.notifications_claim_batch(integer) to service_role;
grant execute on function public.notifications_mark_sent(uuid[]) to service_role;
grant execute on function public.notifications_mark_failed(uuid, text) to service_role;
grant execute on function public.device_tokens_drop(text[]) to service_role;
