-- Fase 3 — fonte di verità server dell'abbonamento Kite Pro (N95).
--
-- Perché lato server e non solo su device: un gate scritto solo nel client
-- è aggirabile, e soprattutto un ripristino acquisti su un altro iPhone non
-- avrebbe alcuno stato da ripristinare. La riga qui è scritta SOLO dalle
-- Edge Function `verify_purchase` (JWS della transazione StoreKit 2
-- verificato con le root CA Apple) e `app_store_notifications` (App Store
-- Server Notifications V2), entrambe con service_role: dal client si legge
-- e basta.
--
-- Chiave primaria: `original_transaction_id`. È l'identificatore stabile di
-- una catena di abbonamento (resta lo stesso attraverso rinnovi, upgrade
-- mensile→annuale e ripristini), quindi una riga per abbonamento, non una
-- per transazione: `latest_transaction_id`/`latest_signed_date` dicono da
-- quale evento arriva lo stato corrente.

create table public.entitlements (
  original_transaction_id text primary key check (char_length(original_transaction_id) between 1 and 64),
  user_id uuid not null references public.profiles(id) on delete cascade,
  product_id text not null check (char_length(product_id) between 1 and 120),
  environment text not null check (environment in ('Sandbox', 'Production')),
  purchased_at timestamptz not null,
  -- null solo in teoria (un non-consumabile non scade): per gli abbonamenti
  -- è sempre valorizzato. `expires_at <= now()` = premium finito.
  expires_at timestamptz,
  -- Rimborso/revoca (REFUND, REVOKE): toglie il premium subito, a
  -- prescindere da expires_at.
  revoked_at timestamptz,
  auto_renew boolean,
  latest_transaction_id text not null,
  -- `signedDate` dell'ultimo evento Apple applicato: rende l'upsert
  -- monotono (una notifica in ritardo non riporta indietro lo stato).
  latest_signed_date timestamptz not null,
  updated_at timestamptz not null default now()
);

create index entitlements_user_idx on public.entitlements (user_id, expires_at desc);

alter table public.entitlements enable row level security;

-- Sola lettura, solo le proprie righe. Nessuna policy di scrittura: RLS
-- deny-by-default lascia insert/update/delete al solo service_role.
create policy entitlements_select_own on public.entitlements
  for select to authenticated
  using (user_id = auth.uid());

-- ============================================================
-- Gate premium
-- ============================================================
-- security definer perché serve anche quando la chiamante è un'altra
-- funzione (coach) che non ha bisogno di vedere la riga intera; niente
-- parametri, così nessun utente può interrogare lo stato di un altro.
create or replace function public.has_premium()
returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.entitlements e
    where e.user_id = auth.uid()
      and e.revoked_at is null
      and (e.expires_at is null or e.expires_at > now())
  );
$$;

revoke execute on function public.has_premium() from public, anon;
grant execute on function public.has_premium() to authenticated;

-- Versione per le Edge Function (service_role): l'utente è quello del JWT
-- che la function ha già validato.
create or replace function public.has_premium_for(p_user uuid)
returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.entitlements e
    where e.user_id = p_user
      and e.revoked_at is null
      and (e.expires_at is null or e.expires_at > now())
  );
$$;

revoke execute on function public.has_premium_for(uuid) from public, anon, authenticated;
grant execute on function public.has_premium_for(uuid) to service_role;

-- ============================================================
-- Scrittura (solo Edge Function)
-- ============================================================
create or replace function public.upsert_entitlement(
  p_original_transaction_id text,
  p_user_id uuid,
  p_product_id text,
  p_environment text,
  p_purchased_at timestamptz,
  p_expires_at timestamptz,
  p_revoked_at timestamptz,
  p_auto_renew boolean,
  p_latest_transaction_id text,
  p_latest_signed_date timestamptz
) returns public.entitlements
language plpgsql security definer set search_path = public as $$
declare
  v_row public.entitlements;
begin
  select * into v_row from public.entitlements
    where original_transaction_id = p_original_transaction_id;

  -- Un abbonamento ancora vivo appartiene all'account Kite che l'ha
  -- verificato per primo: senza questo, due account potrebbero condividere
  -- lo stesso acquisto passandosi l'Apple ID. Il trasferimento è ammesso
  -- solo quando l'abbonamento è già scaduto o revocato.
  if found
     and v_row.user_id <> p_user_id
     and v_row.revoked_at is null
     and (v_row.expires_at is null or v_row.expires_at > now()) then
    raise exception 'entitlement_owned_by_other_user' using errcode = '42501';
  end if;

  insert into public.entitlements (
    original_transaction_id, user_id, product_id, environment, purchased_at,
    expires_at, revoked_at, auto_renew, latest_transaction_id, latest_signed_date, updated_at
  ) values (
    p_original_transaction_id, p_user_id, p_product_id, p_environment, p_purchased_at,
    p_expires_at, p_revoked_at, p_auto_renew, p_latest_transaction_id, p_latest_signed_date, now()
  )
  on conflict (original_transaction_id) do update set
    user_id = excluded.user_id,
    product_id = excluded.product_id,
    environment = excluded.environment,
    purchased_at = excluded.purchased_at,
    expires_at = excluded.expires_at,
    revoked_at = excluded.revoked_at,
    auto_renew = coalesce(excluded.auto_renew, entitlements.auto_renew),
    latest_transaction_id = excluded.latest_transaction_id,
    latest_signed_date = excluded.latest_signed_date,
    updated_at = now()
  -- Monotonia: applichiamo solo eventi non più vecchi di quello già
  -- registrato (le notifiche Apple possono arrivare fuori ordine).
  where excluded.latest_signed_date >= entitlements.latest_signed_date
  returning * into v_row;

  if v_row.original_transaction_id is null then
    -- WHERE dell'ON CONFLICT falso: in tabella c'è già uno stato più
    -- recente, lo restituiamo invariato (chiamata idempotente, non errore).
    select * into v_row from public.entitlements
      where original_transaction_id = p_original_transaction_id;
  end if;

  return v_row;
end $$;

revoke execute on function public.upsert_entitlement(text, uuid, text, text, timestamptz, timestamptz, timestamptz, boolean, text, timestamptz)
  from public, anon, authenticated;
grant execute on function public.upsert_entitlement(text, uuid, text, text, timestamptz, timestamptz, timestamptz, boolean, text, timestamptz)
  to service_role;
