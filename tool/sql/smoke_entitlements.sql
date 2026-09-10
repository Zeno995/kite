-- Smoke test per 20260910110000_entitlements.sql.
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

-- ============================================================
-- 5. Revoca (rimborso) e scadenza tolgono il premium.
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
