-- Smoke test per 20260912100000_notifications.sql.
-- tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_notifications.sql

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('33333333-0000-0000-0000-000000000001', 'push-a@smoke.test'),
  ('33333333-0000-0000-0000-000000000002', 'push-b@smoke.test');

-- ============================================================
-- 1. device_tokens: ognuno vede e scrive solo i propri.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"33333333-0000-0000-0000-000000000001","role":"authenticated"}', true);

insert into public.device_tokens (token, user_id, platform, environment)
values ('token-alpha', '33333333-0000-0000-0000-000000000001', 'ios', 'sandbox');

do $$
begin
  insert into public.device_tokens (token, user_id, platform, environment)
  values ('token-b-forged', '33333333-0000-0000-0000-000000000002', 'ios', 'sandbox');
  raise exception 'device_tokens: A ha potuto registrare un token per B';
exception
  when insufficient_privilege then
    raise notice 'OK: device_tokens nega la scrittura per conto di altri';
end $$;

select set_config('request.jwt.claims', '{"sub":"33333333-0000-0000-0000-000000000002","role":"authenticated"}', true);
do $$
declare n integer;
begin
  select count(*) into n from public.device_tokens;
  if n <> 0 then raise exception 'device_tokens: B vede % token di A', n; end if;
  raise notice 'OK: device_tokens invisibili agli altri utenti';
end $$;

-- ============================================================
-- 2. notification_outbox: nessuna policy, il client non vede nulla.
-- ============================================================
reset role;
select public.notifications_enqueue(
  '33333333-0000-0000-0000-000000000001', 'wind_alert', 'Vento a Lo Stagnone',
  '22 kt da SSE dalle 15:00', '{"spotId":"x"}'::jsonb, 'dedup-1');

set local role authenticated;
do $$
declare n integer;
begin
  select count(*) into n from public.notification_outbox;
  if n <> 0 then raise exception 'notification_outbox: un client autenticato vede % righe', n; end if;
  raise notice 'OK: notification_outbox chiusa ai client';
end $$;
reset role;

-- ============================================================
-- 3. enqueue idempotente sul dedup_key.
-- ============================================================
do $$
declare v_first uuid; v_second uuid; n integer;
begin
  select id into v_first from public.notification_outbox where dedup_key = 'dedup-1';
  v_second := public.notifications_enqueue(
    '33333333-0000-0000-0000-000000000001', 'wind_alert', 'Doppione', 'Doppione',
    '{}'::jsonb, 'dedup-1');
  if v_second <> v_first then raise exception 'notifications_enqueue: dedup_key non idempotente'; end if;
  select count(*) into n from public.notification_outbox where dedup_key = 'dedup-1';
  if n <> 1 then raise exception 'notifications_enqueue: % righe per lo stesso dedup_key', n; end if;
  raise notice 'OK: notifications_enqueue idempotente sul dedup_key';
end $$;

-- ============================================================
-- 4. claim_batch: prende, incrementa attempts, non riprende subito.
-- ============================================================
do $$
declare n integer; v_attempts integer;
begin
  select count(*) into n from public.notifications_claim_batch(10);
  if n <> 1 then raise exception 'claim_batch: attesa 1 riga, trovate %', n; end if;

  select attempts into v_attempts from public.notification_outbox where dedup_key = 'dedup-1';
  if v_attempts <> 1 then raise exception 'claim_batch: attempts atteso 1, trovato %', v_attempts; end if;

  select count(*) into n from public.notifications_claim_batch(10);
  if n <> 0 then raise exception 'claim_batch: ha ripreso subito una riga gia'' reclamata (%)', n; end if;
  raise notice 'OK: claim_batch reclama una volta sola';
end $$;

-- ============================================================
-- 5. mark_sent chiude la riga; device_tokens_drop cancella i token morti.
-- ============================================================
do $$
declare v_id uuid; n integer;
begin
  select id into v_id from public.notification_outbox where dedup_key = 'dedup-1';
  perform public.notifications_mark_sent(array[v_id]);
  select count(*) into n from public.notification_outbox where id = v_id and sent_at is not null;
  if n <> 1 then raise exception 'mark_sent: sent_at non impostato'; end if;

  perform public.device_tokens_drop(array['token-alpha']);
  select count(*) into n from public.device_tokens where token = 'token-alpha';
  if n <> 0 then raise exception 'device_tokens_drop: token ancora presente'; end if;
  raise notice 'OK: mark_sent e device_tokens_drop';
end $$;

-- ============================================================
-- 6. EXECUTE negato ai client su tutte le funzioni di servizio.
-- ============================================================
set local role authenticated;
do $$
begin
  perform public.notifications_claim_batch(1);
  raise exception 'notifications_claim_batch: un authenticated ha potuto chiamarla';
exception
  when insufficient_privilege then
    raise notice 'OK: notifications_claim_batch nega EXECUTE ad authenticated';
end $$;
reset role;

rollback;

\echo 'SMOKE NOTIFICATIONS: tutti i controlli superati.'
