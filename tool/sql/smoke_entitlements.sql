-- Smoke test per 20260910110000_entitlements.sql
-- + 20260910120000_entitlement_hijack_guard.sql (guard anti-hijack indurito).
-- Gira come ruolo "postgres": tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_entitlements.sql

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'ent-a@smoke.test'),
  ('aaaaaaaa-0000-0000-0000-000000000002', 'ent-b@smoke.test');

-- ============================================================
-- 1. upsert_entitlement crea la riga (chiamata come service_role,
--    esattamente come farà la Edge Function).
-- ============================================================
set local role service_role;

do $$
declare
  v_row public.entitlements;
begin
  v_row := public.upsert_entitlement(
    '1000000111111111',
    'aaaaaaaa-0000-0000-0000-000000000001',
    'com.enzocorsiero.kite.pro.yearly',
    'Sandbox',
    now() - interval '1 day',
    now() + interval '364 days',
    null,
    true,
    '1000000111111111',
    now() - interval '1 day'
  );
  if v_row.user_id <> 'aaaaaaaa-0000-0000-0000-000000000001' then
    raise exception 'upsert_entitlement: user_id non salvato';
  end if;
  if v_row.expires_at is null then
    raise exception 'upsert_entitlement: expires_at non salvato';
  end if;
end $$;

-- ============================================================
-- 2. Monotonia: una notifica in ritardo (signed_date più vecchia) non
--    deve sovrascrivere lo stato più recente.
-- ============================================================
do $$
declare
  v_row public.entitlements;
begin
  -- rinnovo recente
  v_row := public.upsert_entitlement(
    '1000000111111111', 'aaaaaaaa-0000-0000-0000-000000000001',
    'com.enzocorsiero.kite.pro.yearly', 'Sandbox',
    now() - interval '1 day', now() + interval '400 days', null, true,
    '1000000111111112', now());
  if v_row.expires_at < now() + interval '390 days' then
    raise exception 'upsert_entitlement: rinnovo non applicato';
  end if;

  -- stessa riga, evento più vecchio che proverebbe a scadere l'abbonamento
  v_row := public.upsert_entitlement(
    '1000000111111111', 'aaaaaaaa-0000-0000-0000-000000000001',
    'com.enzocorsiero.kite.pro.yearly', 'Sandbox',
    now() - interval '1 day', now() - interval '1 hour', null, false,
    '1000000111111110', now() - interval '2 days');
  if v_row.expires_at < now() then
    raise exception 'upsert_entitlement: un evento vecchio ha sovrascritto lo stato recente';
  end if;
end $$;

-- ============================================================
-- 3. Un altro utente NON può appropriarsi di un abbonamento vivo.
-- ============================================================
do $$
declare
  v_row public.entitlements;
begin
  v_row := public.upsert_entitlement(
    '1000000111111111', 'aaaaaaaa-0000-0000-0000-000000000002',
    'com.enzocorsiero.kite.pro.yearly', 'Sandbox',
    now(), now() + interval '400 days', null, true,
    '1000000111111113', now());
  raise exception 'upsert_entitlement: trasferimento a un altro utente non bloccato';
exception
  when insufficient_privilege then null;  -- errcode 42501 atteso
end $$;

-- ============================================================
-- 4. has_premium(): true per il titolare, false per l'altro utente.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000001","role":"authenticated"}', true);

do $$
begin
  if not public.has_premium() then
    raise exception 'has_premium(): false per un abbonamento attivo';
  end if;
end $$;

-- Il titolare vede la propria riga...
do $$
declare v_n int;
begin
  select count(*) into v_n from public.entitlements;
  if v_n <> 1 then
    raise exception 'entitlements_select_own: il titolare vede % righe invece di 1', v_n;
  end if;
end $$;

-- ...e non può scriverci (nessuna policy insert/update/delete).
do $$
declare v_rows int;
begin
  insert into public.entitlements
    (original_transaction_id, user_id, product_id, environment, purchased_at,
     expires_at, latest_transaction_id, latest_signed_date)
  values ('9999999999', 'aaaaaaaa-0000-0000-0000-000000000001',
          'com.enzocorsiero.kite.pro.yearly', 'Production', now(),
          now() + interval '1 year', '9999999999', now());
  raise exception 'entitlements: INSERT dal client non bloccato';
exception
  when insufficient_privilege then null;
end $$;

do $$
declare v_rows int;
begin
  update public.entitlements set expires_at = now() + interval '99 years';
  get diagnostics v_rows = row_count;
  if v_rows <> 0 then
    raise exception 'entitlements: UPDATE dal client ha toccato % righe', v_rows;
  end if;
end $$;

-- ...e non può eseguire le due funzioni riservate alle Edge Function.
-- has_premium_for(uuid): se fosse eseguibile da `authenticated`, qualunque
-- utente loggato leggerebbe lo stato premium di chiunque altro passando un
-- uuid arbitrario.
do $$
begin
  perform public.has_premium_for('aaaaaaaa-0000-0000-0000-000000000002');
  raise exception 'has_premium_for(): eseguibile da authenticated';
exception
  when insufficient_privilege then null;
end $$;

-- upsert_entitlement(): security definer che bypassa RLS. Se fosse
-- eseguibile da `authenticated`, un utente loggato si forgerebbe
-- l'abbonamento da solo e l'intero gate premium cadrebbe.
-- original_transaction_id nuovo e p_user_id = se stesso: l'unico 42501
-- possibile qui è quello del grant mancante, non quello del guard anti-hijack.
do $$
begin
  perform public.upsert_entitlement(
    '1000000122222222', 'aaaaaaaa-0000-0000-0000-000000000001',
    'com.enzocorsiero.kite.pro.yearly', 'Sandbox',
    now(), now() + interval '400 days', null, true,
    '1000000122222222', now());
  raise exception 'upsert_entitlement(): eseguibile da authenticated';
exception
  when insufficient_privilege then null;
end $$;

-- L'altro utente non vede nulla e non è premium.
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}', true);
do $$
declare v_n int;
begin
  select count(*) into v_n from public.entitlements;
  if v_n <> 0 then
    raise exception 'entitlements_select_own: utente B vede % righe altrui', v_n;
  end if;
  if public.has_premium() then
    raise exception 'has_premium(): true per un utente senza abbonamento';
  end if;
end $$;

-- anon: niente lettura, niente has_premium (nessun grant).
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
do $$
declare v_n int;
begin
  select count(*) into v_n from public.entitlements;
  if v_n <> 0 then
    raise exception 'entitlements: anon vede % righe', v_n;
  end if;
end $$;

do $$
begin
  perform public.has_premium();
  raise exception 'has_premium(): eseguibile da anon';
exception
  when insufficient_privilege then null;
end $$;

do $$
begin
  perform public.has_premium_for('aaaaaaaa-0000-0000-0000-000000000001');
  raise exception 'has_premium_for(): eseguibile da anon';
exception
  when insufficient_privilege then null;
end $$;

do $$
begin
  perform public.upsert_entitlement(
    '1000000144444444', 'aaaaaaaa-0000-0000-0000-000000000001',
    'com.enzocorsiero.kite.pro.yearly', 'Sandbox',
    now(), now() + interval '400 days', null, true,
    '1000000144444444', now());
  raise exception 'upsert_entitlement(): eseguibile da anon';
exception
  when insufficient_privilege then null;
end $$;

-- ============================================================
-- 5. La SCADENZA (senza alcun evento REFUND) toglie il premium.
--    È il modo più comune di perdere il premium: rinnovo non pagato.
--    Riga di B, revoked_at null, expires_at nel passato.
-- ============================================================
set local role service_role;
do $$
declare v_row public.entitlements;
begin
  v_row := public.upsert_entitlement(
    '1000000133333333', 'aaaaaaaa-0000-0000-0000-000000000002',
    'com.enzocorsiero.kite.pro.monthly', 'Sandbox',
    now() - interval '60 days', now() - interval '1 hour', null, false,
    '1000000133333333', now());
  if v_row.expires_at is null or v_row.expires_at > now() then
    raise exception 'setup scadenza: expires_at non nel passato';
  end if;
  if v_row.revoked_at is not null then
    raise exception 'setup scadenza: la riga risulta revocata, non scaduta';
  end if;
end $$;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}', true);
do $$
declare v_n int;
begin
  select count(*) into v_n from public.entitlements;
  if v_n <> 1 then
    raise exception 'setup scadenza: B vede % righe invece della propria', v_n;
  end if;
  if public.has_premium() then
    raise exception 'has_premium(): true su un abbonamento scaduto';
  end if;
end $$;

-- ============================================================
-- 6. Un no-op non deve somigliare a un successo: se il where di
--    monotonia è falso e la riga in tabella è di un ALTRO utente, la
--    funzione non può restituirla al chiamante come se fosse sua.
--    (riga scaduta di B + evento vecchio inviato da A)
-- ============================================================
set local role service_role;
do $$
declare v_row public.entitlements;
begin
  v_row := public.upsert_entitlement(
    '1000000133333333', 'aaaaaaaa-0000-0000-0000-000000000001',
    'com.enzocorsiero.kite.pro.monthly', 'Sandbox',
    now() - interval '60 days', now() + interval '30 days', null, true,
    '1000000133333332', now() - interval '2 days');
  raise exception 'upsert_entitlement: no-op su riga altrui restituito come successo (user_id=%)', v_row.user_id;
exception
  when insufficient_privilege then null;  -- errcode 42501 atteso
end $$;

-- ...ma su una riga MORTA il passaggio di proprietà resta lecito con un
-- evento più recente (il predicato di proprietà nell'ON CONFLICT non deve
-- bloccare questo caso).
do $$
declare v_row public.entitlements;
begin
  v_row := public.upsert_entitlement(
    '1000000133333333', 'aaaaaaaa-0000-0000-0000-000000000001',
    'com.enzocorsiero.kite.pro.monthly', 'Sandbox',
    now(), now() + interval '30 days', null, true,
    '1000000133333334', now() + interval '1 second');
  if v_row.user_id <> 'aaaaaaaa-0000-0000-0000-000000000001' then
    raise exception 'upsert_entitlement: riacquisto su abbonamento scaduto non trasferito (user_id=%)', v_row.user_id;
  end if;
end $$;

-- ============================================================
-- 7. La revoca (rimborso) toglie il premium.
-- ============================================================
set local role service_role;
do $$
declare v_row public.entitlements;
begin
  v_row := public.upsert_entitlement(
    '1000000111111111', 'aaaaaaaa-0000-0000-0000-000000000001',
    'com.enzocorsiero.kite.pro.yearly', 'Sandbox',
    now() - interval '1 day', now() + interval '400 days', now(), false,
    '1000000111111114', now() + interval '1 second');
  if v_row.revoked_at is null then
    raise exception 'upsert_entitlement: revoked_at non salvato';
  end if;

  -- Anche l'abbonamento riacquistato nella sezione 6 va revocato, altrimenti
  -- il controllo qui sotto misurerebbe quello e non la revoca.
  v_row := public.upsert_entitlement(
    '1000000133333333', 'aaaaaaaa-0000-0000-0000-000000000001',
    'com.enzocorsiero.kite.pro.monthly', 'Sandbox',
    now(), now() + interval '30 days', now(), false,
    '1000000133333335', now() + interval '2 seconds');
  if v_row.revoked_at is null then
    raise exception 'upsert_entitlement: revoked_at non salvato (riga 2)';
  end if;
end $$;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000001","role":"authenticated"}', true);
do $$
begin
  if public.has_premium() then
    raise exception 'has_premium(): true su un abbonamento rimborsato';
  end if;
end $$;

rollback;
