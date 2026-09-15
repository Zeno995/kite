-- Smoke test per 20260915090000_app_store_notifications.sql.
-- tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_app_store_notifications.sql

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('bbbbbbbb-0000-0000-0000-000000000001', 'asn-a@smoke.test');

set local role service_role;

-- Un abbonamento già verificato da verify_purchase (E10.12): è la riga che
-- dà un proprietario alle notifiche che arriveranno dopo.
do $$
declare v_row public.entitlements;
begin
  v_row := public.upsert_entitlement(
    '2000000100000001', 'bbbbbbbb-0000-0000-0000-000000000001',
    'com.enzocorsiero.kite.pro.yearly', 'Sandbox',
    now() - interval '1 hour', now() + interval '365 days', null, true,
    '2000000100000001', now() - interval '1 hour');
  if v_row.user_id is null then
    raise exception 'setup: entitlement non creato';
  end if;
end $$;

-- ============================================================
-- 1. entitlement_owner risolve l'utente da originalTransactionId.
-- ============================================================
do $$
begin
  if public.entitlement_owner('2000000100000001')
     <> 'bbbbbbbb-0000-0000-0000-000000000001' then
    raise exception 'entitlement_owner: proprietario sbagliato';
  end if;
  if public.entitlement_owner('non-esiste') is not null then
    raise exception 'entitlement_owner: catena sconosciuta non restituisce null';
  end if;
end $$;

-- ============================================================
-- 2. claim: prima consegna = true; riconsegna prima di mark = ancora true
--    (Apple riprova perché avevamo risposto 5xx: la notifica NON deve
--    essere persa); dopo mark = false.
-- ============================================================
do $$
begin
  if not public.claim_app_store_notification(
       'uuid-1', 'DID_RENEW', null, '2000000100000001', now()) then
    raise exception 'claim: prima consegna rifiutata';
  end if;

  if not public.claim_app_store_notification(
       'uuid-1', 'DID_RENEW', null, '2000000100000001', now()) then
    raise exception 'claim: riconsegna non ancora applicata rifiutata (notifica persa)';
  end if;

  perform public.mark_app_store_notification_applied('uuid-1');

  if public.claim_app_store_notification(
       'uuid-1', 'DID_RENEW', null, '2000000100000001', now()) then
    raise exception 'claim: notifica già applicata riaccettata (doppia applicazione)';
  end if;
end $$;

-- La riga di log resta una sola, con i metadati della prima consegna.
do $$
declare v_n int; v_type text;
begin
  select count(*), min(notification_type) into v_n, v_type
    from public.app_store_notifications where notification_uuid = 'uuid-1';
  if v_n <> 1 then
    raise exception 'app_store_notifications: % righe per lo stesso uuid', v_n;
  end if;
  if v_type <> 'DID_RENEW' then
    raise exception 'app_store_notifications: notification_type non salvato';
  end if;
end $$;

-- mark su un uuid mai visto non deve creare righe fantasma.
do $$
declare v_n int;
begin
  perform public.mark_app_store_notification_applied('uuid-mai-vista');
  select count(*) into v_n from public.app_store_notifications
    where notification_uuid = 'uuid-mai-vista';
  if v_n <> 0 then
    raise exception 'mark_app_store_notification_applied ha inventato una riga';
  end if;
end $$;

-- ============================================================
-- 3. Il client non tocca nulla: né lettura né esecuzione.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"bbbbbbbb-0000-0000-0000-000000000001","role":"authenticated"}', true);

do $$
declare v_n int;
begin
  select count(*) into v_n from public.app_store_notifications;
  if v_n <> 0 then
    raise exception 'app_store_notifications: un utente autenticato vede % righe', v_n;
  end if;
end $$;

do $$
begin
  perform public.claim_app_store_notification('uuid-2', 'REFUND', null, '2000000100000001', now());
  raise exception 'claim_app_store_notification: eseguibile da authenticated';
exception
  when insufficient_privilege then null;
end $$;

do $$
begin
  perform public.entitlement_owner('2000000100000001');
  raise exception 'entitlement_owner: eseguibile da authenticated (svela a chi appartiene un abbonamento)';
exception
  when insufficient_privilege then null;
end $$;

do $$
begin
  perform public.mark_app_store_notification_applied('uuid-1');
  raise exception 'mark_app_store_notification_applied: eseguibile da authenticated';
exception
  when insufficient_privilege then null;
end $$;

set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
do $$
declare v_n int;
begin
  select count(*) into v_n from public.app_store_notifications;
  if v_n <> 0 then
    raise exception 'app_store_notifications: anon vede % righe', v_n;
  end if;
end $$;

rollback;
