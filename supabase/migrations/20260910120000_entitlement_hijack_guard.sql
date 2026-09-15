-- Fase 3 — chiusura di due buchi del guard anti-hijack di
-- 20260910110000_entitlements.sql (quel file è già pushato: qui una
-- migration nuova, non una modifica).
--
-- 1) TOCTOU. Il controllo di proprietà era una `select … into v_row`
--    separata dall'`insert … on conflict`, senza lock e senza ripetere il
--    predicato nel `where` dell'ON CONFLICT. Due `verify_purchase`
--    concorrenti per lo stesso `original_transaction_id` da due account
--    Kite diversi leggevano entrambe lo stato pre-insert, passavano
--    entrambe il guard, e la seconda vinceva con `user_id =
--    excluded.user_id`: l'abbonamento vivo si trasferiva, cioè
--    esattamente ciò che il guard esiste per impedire.
--    Servono due rimedi insieme, perché coprono due corse diverse:
--      - `for update` sulla `select`: serializza le due chiamate quando la
--        riga esiste già (in READ COMMITTED il secondo lettore, ottenuto
--        il lock, rilegge la versione aggiornata e vede il proprietario
--        vero);
--      - il predicato di proprietà ripetuto nel `where` dell'ON CONFLICT:
--        copre il caso in cui la riga NON esiste ancora e le due chiamate
--        arrivano entrambe all'insert (lì `for update` non ha nulla da
--        bloccare; è l'unique index a serializzare, e la DO UPDATE viene
--        rivalutata sulla riga appena committata dall'altra transazione).
--
-- 2) No-op indistinguibile da successo. Quando il `where` di monotonia
--    era falso, la funzione rileggeva e restituiva la riga esistente
--    anche se apparteneva a un ALTRO utente (entitlement scaduto di A —
--    che il guard lascia passare, perché il trasferimento su riga morta è
--    lecito — più un evento più vecchio di quello registrato: nessuna
--    scrittura, e il chiamante che ha passato `p_user_id = B` si vedeva
--    tornare la riga di A senza errore). Non è idempotenza: è un fallito
--    travestito da riuscito, e scarica sul chiamante (E10.12) un confronto
--    che nessuno gli ha specificato. Ora la funzione non restituisce mai
--    una riga il cui `user_id` diverge dall'argomento: solleva lo stesso
--    `entitlement_owned_by_other_user` (errcode 42501) del guard.
--
-- Il resto del contratto è invariato: firma, security definer,
-- idempotenza a parità di proprietario, monotonia su `latest_signed_date`,
-- grant al solo service_role.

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
    revoked_at = excluded.revoked_at,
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

revoke execute on function public.upsert_entitlement(text, uuid, text, text, timestamptz, timestamptz, timestamptz, boolean, text, timestamptz)
  from public, anon, authenticated;
grant execute on function public.upsert_entitlement(text, uuid, text, text, timestamptz, timestamptz, timestamptz, boolean, text, timestamptz)
  to service_role;
