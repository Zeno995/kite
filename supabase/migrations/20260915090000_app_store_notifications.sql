-- Fase 3 — ricezione delle App Store Server Notifications V2 (E10.13).
--
-- Perché serve: `verify_purchase` (E10.12) scrive l'entitlement una volta,
-- al momento dell'acquisto. Tutto ciò che succede dopo — rinnovo mensile,
-- disdetta, scadenza, rimborso, upgrade da mensile ad annuale, grace period
-- per un problema di fatturazione — Apple lo comunica solo qui. Senza questo
-- endpoint `has_premium()` continuerebbe a dire "sì" a chi ha chiesto il
-- rimborso e "no" a chi ha appena rinnovato fuori dall'app.
--
-- Questa migration NON contiene logica di dominio: la mappatura
-- notifica → stato vive nella Edge Function ed è testata con `deno test`.
-- Qui c'è solo ciò che il database deve garantire: idempotenza (una notifica
-- applicata una sola volta) e attribuzione (da quale catena di abbonamento
-- si risale a quale utente Kite).

create table public.app_store_notifications (
  -- `notificationUUID`: identificativo che Apple mantiene identico su tutte
  -- le riconsegne della STESSA notifica (fino a 5 tentativi in 3 giorni).
  notification_uuid text primary key check (char_length(notification_uuid) between 1 and 64),
  notification_type text not null check (char_length(notification_type) between 1 and 64),
  subtype text check (subtype is null or char_length(subtype) between 1 and 64),
  original_transaction_id text
    check (original_transaction_id is null or char_length(original_transaction_id) between 1 and 64),
  signed_date timestamptz,
  received_at timestamptz not null default now(),
  -- Valorizzata solo quando l'entitlement è stato effettivamente aggiornato.
  -- Finché è null la notifica va rielaborata: se avessimo dedotto "già vista"
  -- dalla sola presenza della riga, una consegna finita in errore (database
  -- irraggiungibile, utente non ancora noto) verrebbe scartata al retry e lo
  -- stato dell'abbonamento resterebbe indietro per sempre.
  applied_at timestamptz
);

create index app_store_notifications_txn_idx
  on public.app_store_notifications (original_transaction_id, signed_date desc);

alter table public.app_store_notifications enable row level security;
-- Nessuna policy, di proposito: è un log interno di eventi Apple, non
-- contiene niente che serva al client. RLS deny-by-default lo rende
-- invisibile ad `anon` e `authenticated`; ci scrive solo il service_role
-- attraverso le funzioni qui sotto.

-- ============================================================
-- Idempotenza
-- ============================================================
-- Ritorna `true` se il chiamante deve elaborare la notifica: o è la prima
-- consegna, o una riconsegna di qualcosa che non era andato a buon fine.
-- `false` solo quando l'entitlement è già stato aggiornato con questa
-- notifica.
create or replace function public.claim_app_store_notification(
  p_notification_uuid text,
  p_notification_type text,
  p_subtype text,
  p_original_transaction_id text,
  p_signed_date timestamptz
) returns boolean
language plpgsql security definer set search_path = public as $$
declare
  v_applied_at timestamptz;
begin
  insert into public.app_store_notifications (
    notification_uuid, notification_type, subtype, original_transaction_id, signed_date
  ) values (
    p_notification_uuid, p_notification_type, p_subtype, p_original_transaction_id, p_signed_date
  )
  on conflict (notification_uuid) do nothing;

  select applied_at into v_applied_at
    from public.app_store_notifications
   where notification_uuid = p_notification_uuid;

  return v_applied_at is null;
end $$;

revoke execute on function public.claim_app_store_notification(text, text, text, text, timestamptz)
  from public, anon, authenticated;
grant execute on function public.claim_app_store_notification(text, text, text, text, timestamptz)
  to service_role;

create or replace function public.mark_app_store_notification_applied(p_notification_uuid text)
returns void
language sql security definer set search_path = public as $$
  update public.app_store_notifications
     set applied_at = now()
   where notification_uuid = p_notification_uuid
     and applied_at is null;
$$;

revoke execute on function public.mark_app_store_notification_applied(text)
  from public, anon, authenticated;
grant execute on function public.mark_app_store_notification_applied(text) to service_role;

-- ============================================================
-- Attribuzione
-- ============================================================
-- Una notifica Apple non contiene l'utente Kite: contiene la catena di
-- abbonamento. Il legame con `auth.users` esiste solo perché `verify_purchase`
-- l'ha creato quando il client ha inviato la transazione firmata. Questa
-- funzione è quindi la sola via per sapere a chi applicare l'aggiornamento —
-- ed è service_role-only perché altrimenti chiunque potrebbe scoprire a quale
-- account appartiene un dato abbonamento.
create or replace function public.entitlement_owner(p_original_transaction_id text)
returns uuid
language sql stable security definer set search_path = public as $$
  select e.user_id
    from public.entitlements e
   where e.original_transaction_id = p_original_transaction_id;
$$;

revoke execute on function public.entitlement_owner(text) from public, anon, authenticated;
grant execute on function public.entitlement_owner(text) to service_role;
