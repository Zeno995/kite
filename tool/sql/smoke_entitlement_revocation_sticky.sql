-- Smoke test per 20260916090000_entitlement_revocation_sticky.sql.
-- tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_entitlement_revocation_sticky.sql
--
-- Prova la SEQUENZA di notifiche, che è il punto in cui il difetto viveva:
-- una singola upsert era corretta, erano due in fila a perdere la revoca.

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('cccccccc-0000-0000-0000-000000000001', 'revoke-a@smoke.test'),
  ('cccccccc-0000-0000-0000-000000000002', 'revoke-b@smoke.test');

set local role service_role;

-- ============================================================
-- 1. Acquisto verificato da verify_purchase (chiamata a 10 argomenti:
--    il nuovo parametro ha un default, il contratto di E10.12 non cambia).
-- ============================================================
do $$
declare v_row public.entitlements;
begin
  v_row := public.upsert_entitlement(
    '3000000100000001', 'cccccccc-0000-0000-0000-000000000001',
    'com.enzocorsiero.kite.pro.yearly', 'Sandbox',
    now() - interval '2 hours', now() + interval '365 days', null, true,
    '3000000100000001', now() - interval '2 hours');
  if v_row.revoked_at is not null then
    raise exception 'setup: la riga nasce revocata';
  end if;
  if not public.has_premium_for('cccccccc-0000-0000-0000-000000000001') then
    raise exception 'setup: premium non attivo dopo l''acquisto';
  end if;
end $$;

-- ============================================================
-- 2. REVOKE (condivisione famiglia): revoked_at scritto, premium spento.
-- ============================================================
do $$
declare v_row public.entitlements;
begin
  v_row := public.upsert_entitlement(
    '3000000100000001', 'cccccccc-0000-0000-0000-000000000001',
    'com.enzocorsiero.kite.pro.yearly', 'Sandbox',
    now() - interval '2 hours', now() + interval '365 days',
    now() - interval '1 hour', false,
    '3000000100000001', now() - interval '1 hour',
    true);
  if v_row.revoked_at is null then
    raise exception 'REVOKE: revoked_at non scritto';
  end if;
  if public.has_premium_for('cccccccc-0000-0000-0000-000000000001') then
    raise exception 'REVOKE: premium ancora attivo';
  end if;
end $$;

-- ============================================================
-- 3. IL CASO DEL DIFETTO — notifica successiva che NON parla di rimborsi
--    (DID_CHANGE_RENEWAL_STATUS): transazione senza revocationDate, quindi
--    p_revoked_at null. Con p_preserve_revoked la revoca resta.
-- ============================================================
do $$
declare v_row public.entitlements;
begin
  v_row := public.upsert_entitlement(
    '3000000100000001', 'cccccccc-0000-0000-0000-000000000001',
    'com.enzocorsiero.kite.pro.yearly', 'Sandbox',
    now() - interval '2 hours', now() + interval '365 days', null, false,
    '3000000100000001', now(),
    true);
  if v_row.revoked_at is null then
    raise exception 'DID_CHANGE_RENEWAL_STATUS ha azzerato la revoca';
  end if;
  if v_row.auto_renew then
    raise exception 'DID_CHANGE_RENEWAL_STATUS: auto_renew non aggiornato';
  end if;
  if public.has_premium_for('cccccccc-0000-0000-0000-000000000001') then
    raise exception 'premium restituito a un utente revocato';
  end if;
end $$;

-- ============================================================
-- 4. REFUND_REVERSED: è l'unico evento (con SUBSCRIBED/riacquisto) che può
--    togliere la revoca. p_preserve_revoked = false e revoked_at torna null.
-- ============================================================
do $$
declare v_row public.entitlements;
begin
  v_row := public.upsert_entitlement(
    '3000000100000001', 'cccccccc-0000-0000-0000-000000000001',
    'com.enzocorsiero.kite.pro.yearly', 'Sandbox',
    now() - interval '2 hours', now() + interval '365 days', null, true,
    '3000000100000001', now() + interval '1 second',
    false);
  if v_row.revoked_at is not null then
    raise exception 'REFUND_REVERSED: revoca non tolta';
  end if;
  if not public.has_premium_for('cccccccc-0000-0000-0000-000000000001') then
    raise exception 'REFUND_REVERSED: premium non ripristinato';
  end if;
end $$;

-- ============================================================
-- 5. Anche con p_preserve_revoked la revoca si può SEMPRE scrivere: la
--    stickiness protegge dal null, non blocca un rimborso nuovo.
-- ============================================================
do $$
declare v_row public.entitlements;
begin
  v_row := public.upsert_entitlement(
    '3000000100000001', 'cccccccc-0000-0000-0000-000000000001',
    'com.enzocorsiero.kite.pro.yearly', 'Sandbox',
    now() - interval '2 hours', now() + interval '365 days',
    now(), false,
    '3000000100000001', now() + interval '2 seconds',
    true);
  if v_row.revoked_at is null then
    raise exception 'REFUND dopo REFUND_REVERSED: revoked_at non scritto';
  end if;
end $$;

-- ============================================================
-- 6. Riacquisto sulla stessa catena (SUBSCRIBED, o verify_purchase del
--    client): p_preserve_revoked = false e chi ripaga riprende il premium —
--    la revoca non deve diventare eterna. Vale anche per un altro account,
--    perché la riga revocata è morta e il passaggio di proprietà è lecito.
-- ============================================================
do $$
declare v_row public.entitlements;
begin
  v_row := public.upsert_entitlement(
    '3000000100000001', 'cccccccc-0000-0000-0000-000000000002',
    'com.enzocorsiero.kite.pro.monthly', 'Sandbox',
    now(), now() + interval '30 days', null, true,
    '3000000100000002', now() + interval '3 seconds');
  if v_row.revoked_at is not null then
    raise exception 'riacquisto: revoca appiccicata a chi ha ripagato';
  end if;
  if v_row.user_id <> 'cccccccc-0000-0000-0000-000000000002' then
    raise exception 'riacquisto: proprietario non trasferito (user_id=%)', v_row.user_id;
  end if;
  if not public.has_premium_for('cccccccc-0000-0000-0000-000000000002') then
    raise exception 'riacquisto: premium non attivo';
  end if;
end $$;

-- ============================================================
-- 7. Monotonia e guard anti-hijack invariati rispetto a 20260910120000.
-- ============================================================
do $$
declare v_row public.entitlements;
begin
  -- Evento più vecchio di quello registrato: nessuna scrittura, stato attuale
  -- restituito invariato.
  v_row := public.upsert_entitlement(
    '3000000100000001', 'cccccccc-0000-0000-0000-000000000002',
    'com.enzocorsiero.kite.pro.yearly', 'Sandbox',
    now(), now() + interval '900 days', null, true,
    '3000000100000003', now() - interval '10 days',
    true);
  if v_row.product_id <> 'com.enzocorsiero.kite.pro.monthly' then
    raise exception 'monotonia: un evento vecchio ha sovrascritto lo stato recente';
  end if;
end $$;

do $$
declare v_row public.entitlements;
begin
  -- Abbonamento vivo di B: A non se lo può prendere.
  v_row := public.upsert_entitlement(
    '3000000100000001', 'cccccccc-0000-0000-0000-000000000001',
    'com.enzocorsiero.kite.pro.monthly', 'Sandbox',
    now(), now() + interval '30 days', null, true,
    '3000000100000004', now() + interval '10 seconds',
    true);
  raise exception 'guard anti-hijack: abbonamento vivo trasferito a un altro utente';
exception
  when insufficient_privilege then null;  -- errcode 42501 atteso
end $$;

-- ============================================================
-- 8. Privilegi: la nuova firma resta service_role-only.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"cccccccc-0000-0000-0000-000000000001","role":"authenticated"}', true);

do $$
begin
  perform public.upsert_entitlement(
    '3000000100000001', 'cccccccc-0000-0000-0000-000000000001',
    'com.enzocorsiero.kite.pro.yearly', 'Sandbox',
    now(), now() + interval '365 days', null, true,
    '3000000100000005', now() + interval '20 seconds',
    true);
  raise exception 'upsert_entitlement(11 arg): eseguibile da authenticated';
exception
  when insufficient_privilege then null;
end $$;

set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
do $$
begin
  perform public.upsert_entitlement(
    '3000000100000001', 'cccccccc-0000-0000-0000-000000000001',
    'com.enzocorsiero.kite.pro.yearly', 'Sandbox',
    now(), now() + interval '365 days', null, true,
    '3000000100000006', now() + interval '30 seconds');
  raise exception 'upsert_entitlement(default): eseguibile da anon';
exception
  when insufficient_privilege then null;
end $$;

rollback;
