-- Smoke test per 20260913090000_device_token_reassign.sql.
-- tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_device_token_reassign.sql

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('33333333-0000-0000-0000-000000000011', 'reassign-a@smoke.test'),
  ('33333333-0000-0000-0000-000000000012', 'reassign-b@smoke.test');

-- ============================================================
-- 1. A registra il telefono tramite la RPC.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"33333333-0000-0000-0000-000000000011","role":"authenticated"}', true);

select public.device_tokens_register(
  '33333333-0000-0000-0000-000000000011', 'phone-token-1', 'ios', 'sandbox');

do $$
declare v_owner uuid;
begin
  select user_id into v_owner from public.device_tokens where token = 'phone-token-1';
  if v_owner <> '33333333-0000-0000-0000-000000000011' then
    raise exception 'register: il token non e'' di A (%)', v_owner;
  end if;
  raise notice 'OK: device_tokens_register registra il proprio dispositivo';
end $$;

-- ============================================================
-- 2. Il bug che questa migration chiude: l'upsert diretto di B sulla riga
--    di A viene respinto da RLS (42501). E' la ragione per cui serve la RPC.
-- ============================================================
select set_config('request.jwt.claims', '{"sub":"33333333-0000-0000-0000-000000000012","role":"authenticated"}', true);
do $$
begin
  insert into public.device_tokens (token, user_id, platform, environment)
  values ('phone-token-1', '33333333-0000-0000-0000-000000000012', 'ios', 'sandbox')
  on conflict (token) do update set user_id = excluded.user_id;
  raise exception 'device_tokens: l''upsert diretto di B ha riscritto la riga di A';
exception
  when insufficient_privilege then
    raise notice 'OK: upsert diretto su una riga altrui negato da RLS (serve la RPC)';
end $$;

-- ============================================================
-- 3. Stesso telefono, nuovo account: la RPC riassegna, una riga sola.
-- ============================================================
select public.device_tokens_register(
  '33333333-0000-0000-0000-000000000012', 'phone-token-1', 'ios', 'production');

do $$
declare v_owner uuid; v_env text; n integer;
begin
  select count(*) into n from public.device_tokens where token = 'phone-token-1';
  if n <> 1 then raise exception 'register: % righe per lo stesso token', n; end if;

  select user_id, environment into v_owner, v_env
    from public.device_tokens where token = 'phone-token-1';
  if v_owner <> '33333333-0000-0000-0000-000000000012' then
    raise exception 'register: il token e'' rimasto a % dopo il cambio account', v_owner;
  end if;
  if v_env <> 'production' then
    raise exception 'register: environment non aggiornato (%)', v_env;
  end if;
  raise notice 'OK: il token passa al nuovo account e la riga di A sparisce';
end $$;

-- ============================================================
-- 4. Nessuno registra per conto di altri, nemmeno passando dalla RPC.
-- ============================================================
do $$
begin
  perform public.device_tokens_register(
    '33333333-0000-0000-0000-000000000011', 'phone-token-2', 'ios', 'sandbox');
  raise exception 'device_tokens_register: B ha registrato un token per A';
exception
  when insufficient_privilege then
    raise notice 'OK: device_tokens_register rifiuta p_user diverso da auth.uid()';
end $$;

-- ============================================================
-- 5. Senza sessione (anon) la RPC non e' nemmeno eseguibile.
-- ============================================================
reset role;
set local role anon;
select set_config('request.jwt.claims', null, true);
do $$
begin
  perform public.device_tokens_register(
    '33333333-0000-0000-0000-000000000011', 'phone-token-3', 'ios', 'sandbox');
  raise exception 'device_tokens_register: anon ha potuto chiamarla';
exception
  when insufficient_privilege then
    raise notice 'OK: device_tokens_register nega EXECUTE ad anon';
end $$;
reset role;

rollback;

\echo 'SMOKE DEVICE TOKEN REASSIGN: tutti i controlli superati.'
