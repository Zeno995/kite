-- Fase 3 — la revoca non deve poter sparire da sola (fix review E10.13).
--
-- Il buco: `upsert_entitlement` (20260910110000 + 20260910120000, entrambe
-- già pushate: qui una migration NUOVA, non una modifica) scriveva
-- `revoked_at = excluded.revoked_at` senza alcuna difesa. La revoca però vive
-- sulla RIGA, non sulla singola transazione firmata: REFUND e REVOKE la
-- scrivono leggendo `revocationDate`, ma la notifica successiva sulla stessa
-- catena di abbonamento — DID_CHANGE_RENEWAL_STATUS, RENEWAL_EXTENDED,
-- DID_RENEW, OFFER_REDEEMED — porta una transazione senza `revocationDate`.
-- Risultato: `revoked_at` tornava a null, `expires_at` restava nel futuro e
-- `has_premium()`/`has_premium_for()` (che filtrano solo quelle due colonne)
-- rendevano il premium a un utente rimborsato o revocato, in silenzio.
-- Scenario reale: REVOKE da condivisione famiglia seguito, anche mesi dopo,
-- da un DID_CHANGE_RENEWAL_STATUS.
--
-- Il rimedio non può essere un `coalesce(excluded.revoked_at,
-- entitlements.revoked_at)` secco: renderebbe la revoca eterna e romperebbe i
-- due casi in cui azzerarla è giusto — REFUND_REVERSED (Apple annulla il
-- rimborso) e un riacquisto/riabbonamento sulla stessa catena (SUBSCRIBED, o
-- il `verify_purchase` del client). Serve che sia il chiamante — l'unico che
-- conosce il significato dell'evento — a dichiararlo.
--
-- Quindi: nuovo parametro `p_preserve_revoked`, default `false` = esattamente
-- il comportamento di prima, così `verify_purchase`, lo smoke di E10.11 e
-- qualunque chiamata a 10 argomenti restano invariati. Solo
-- `app_store_notifications` passa `true`, e solo per gli eventi che non hanno
-- titolo per togliere una revoca.
--
-- Il resto del contratto è invariato rispetto a 20260910120000: guard
-- anti-hijack con `for update` + predicato ripetuto nell'ON CONFLICT,
-- monotonia su `latest_signed_date`, no-op mai spacciato per successo,
-- security definer, grant al solo service_role.
--
-- `drop` + `create` e non `create or replace`: aggiungendo un parametro
-- cambia la firma, e le due versioni convivrebbero come overload ambigui
-- (`function public.upsert_entitlement(...) is not unique` su ogni chiamata a
-- 10 argomenti). Il drop toglie di mezzo la vecchia; nessuna vista o funzione
-- dipende da essa.

drop function if exists public.upsert_entitlement(
  text, uuid, text, text, timestamptz, timestamptz, timestamptz, boolean, text, timestamptz);

create function public.upsert_entitlement(
  p_original_transaction_id text,
  p_user_id uuid,
  p_product_id text,
  p_environment text,
  p_purchased_at timestamptz,
  p_expires_at timestamptz,
  p_revoked_at timestamptz,
  p_auto_renew boolean,
  p_latest_transaction_id text,
  p_latest_signed_date timestamptz,
  -- true = "questo evento non parla di rimborsi": se non porta una revoca,
  -- quella eventualmente già registrata resta dov'è.
  p_preserve_revoked boolean default false
) returns public.entitlements
language plpgsql security definer set search_path = public as $$
declare
  v_row public.entitlements;
begin
  -- `for update`: da qui in poi nessun'altra transazione può cambiare il
  -- proprietario di questa riga finché la nostra non chiude.
  select * into v_row from public.entitlements
    where original_transaction_id = p_original_transaction_id
    for update;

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
    -- Unica differenza rispetto a 20260910120000.
    revoked_at = case
      when p_preserve_revoked and excluded.revoked_at is null then entitlements.revoked_at
      else excluded.revoked_at
    end,
    auto_renew = coalesce(excluded.auto_renew, entitlements.auto_renew),
    latest_transaction_id = excluded.latest_transaction_id,
    latest_signed_date = excluded.latest_signed_date,
    updated_at = now()
  -- Monotonia: applichiamo solo eventi non più vecchi di quello già
  -- registrato (le notifiche Apple possono arrivare fuori ordine).
  where excluded.latest_signed_date >= entitlements.latest_signed_date
    -- Proprietà, ricontrollata sulla riga vera al momento della scrittura
    -- (la `select … for update` sopra può aver visto "nessuna riga" mentre
    -- un'altra transazione la stava inserendo): si scrive solo sulla
    -- propria riga, o su una riga morta che quindi può cambiare padrone.
    and (entitlements.user_id = excluded.user_id
         or entitlements.revoked_at is not null
         or (entitlements.expires_at is not null and entitlements.expires_at <= now()))
  returning * into v_row;

  if v_row.original_transaction_id is null then
    -- WHERE dell'ON CONFLICT falso: nessuna scrittura. Rileggiamo la riga
    -- in tabella per capire perché.
    select * into v_row from public.entitlements
      where original_transaction_id = p_original_transaction_id;

    if v_row.user_id <> p_user_id then
      -- La riga è di un altro utente: restituirla sarebbe un no-op
      -- indistinguibile da un successo, e il chiamante crederebbe di aver
      -- registrato l'abbonamento per p_user_id.
      raise exception 'entitlement_owned_by_other_user' using errcode = '42501';
    end if;
    -- Stesso proprietario, evento più vecchio di quello registrato:
    -- chiamata idempotente, si restituisce lo stato corrente invariato.
  end if;

  return v_row;
end $$;

revoke execute on function public.upsert_entitlement(text, uuid, text, text, timestamptz, timestamptz, timestamptz, boolean, text, timestamptz, boolean)
  from public, anon, authenticated;
grant execute on function public.upsert_entitlement(text, uuid, text, text, timestamptz, timestamptz, timestamptz, boolean, text, timestamptz, boolean)
  to service_role;
