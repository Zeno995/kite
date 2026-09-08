-- Smoke test per 20260906103000_leaderboard_blocks_enums.sql +
-- 20260906103001_leaderboard_nan_filter_fix.sql (A25, N330).
-- Gira come ruolo "postgres" via
--   tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_leaderboard_blocks.sql
--
-- Stessa struttura di tool/sql/smoke_leaderboard.sql e per la stessa
-- ragione: `refresh materialized view concurrently` non è ammesso dentro un
-- blocco di transazione esplicito, quindi il seed è reale (id riconoscibili
-- 'smoke-lbb-*' / uuid 'ffffffff-…'), con DELETE di pulizia sia in testa
-- (ripara un run precedente interrotto) sia in coda, e le sole verifiche che
-- richiedono l'impersonazione stanno in transazioni brevi con rollback.

\set ON_ERROR_STOP on

-- ============================================================
-- Cleanup pre-run.
-- ============================================================
delete from auth.users where id in (
  'ffffffff-1111-4111-8111-111111111111',
  'ffffffff-2222-4222-8222-222222222222'
);
delete from public.spots where id = 'ffffffff-3333-4333-8333-333333333333';

-- ============================================================
-- Seed: due utenti, uno spot, una sessione pubblica a testa.
-- A (max_jump_m 15.0) davanti a B (12.0).
-- ============================================================
insert into auth.users (id, email) values
  ('ffffffff-1111-4111-8111-111111111111', 'user-a-lbb@smoke.test'),
  ('ffffffff-2222-4222-8222-222222222222', 'user-b-lbb@smoke.test');

insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('ffffffff-3333-4333-8333-333333333333', 'Smoke Spot LB Blocks', 45.4, 9.2, 'IT', 'community', 'smoke');

insert into public.sessions (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values
  ('smoke-lbb-sess-0001', 'ffffffff-1111-4111-8111-111111111111', 'kite',
   'ffffffff-3333-4333-8333-333333333333', now(), 1800, 'public', now()),
  ('smoke-lbb-sess-0002', 'ffffffff-2222-4222-8222-222222222222', 'kite',
   'ffffffff-3333-4333-8333-333333333333', now(), 1800, 'public', now());

insert into public.session_metrics (session_id, max_jump_m, metrics)
values
  ('smoke-lbb-sess-0001', 15.0, '{}'::jsonb),
  ('smoke-lbb-sess-0002', 12.0, '{}'::jsonb);

refresh materialized view concurrently public.leaderboard_mv;

-- ============================================================
-- 1. Enum fuori dominio: 22023 (invalid_parameter_value), non una pagina
--    vuota che il client interpreterebbe come "nessuno in classifica".
-- ============================================================
do $$
begin
  perform * from public.get_leaderboard('anno', 'kite', 'max_jump_m', null, 50);
  raise exception 'get_leaderboard: periodo ''anno'' accettato';
exception when invalid_parameter_value then
  null;
end $$;

do $$
begin
  perform * from public.get_leaderboard('all', 'surf', 'max_jump_m', null, 50);
  raise exception 'get_leaderboard: sport ''surf'' accettato';
exception when invalid_parameter_value then
  null;
end $$;

do $$
begin
  perform * from public.get_leaderboard('all', 'kite', 'drop_privileges', null, 50);
  raise exception 'get_leaderboard: metrica arbitraria accettata';
exception when invalid_parameter_value then
  null;
end $$;

do $$
begin
  perform * from public.get_my_rank('all', 'kite', 'nope', null);
  raise exception 'get_my_rank: metrica arbitraria accettata';
exception when invalid_parameter_value then
  null;
end $$;

-- p_limit fuori scala viene clampato, non propagato.
do $$
declare n int;
begin
  select count(*) into n from public.get_leaderboard(
    'all', 'kite', 'max_jump_m', 'ffffffff-3333-4333-8333-333333333333'::uuid, 100000);
  if n <> 2 then
    raise exception 'get_leaderboard: attese 2 righe sullo spot smoke con p_limit enorme, trovate %', n;
  end if;
end $$;

-- ============================================================
-- 2. Senza blocchi: A e B si vedono a vicenda (baseline).
-- ============================================================
begin;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"ffffffff-1111-4111-8111-111111111111","role":"authenticated"}', true);

do $$
declare n int;
begin
  select count(*) into n from public.get_leaderboard(
    'all', 'kite', 'max_jump_m', 'ffffffff-3333-4333-8333-333333333333'::uuid, 50);
  if n <> 2 then
    raise exception 'baseline: A dovrebbe vedere 2 righe, trovate %', n;
  end if;
end $$;

reset role;
rollback;

-- ============================================================
-- 3. N330 — A blocca B: la riga di B sparisce dalla classifica di A, e
--    quella di A sparisce dalla classifica di B (direzione opposta, che
--    il bloccato non può nemmeno vedere nella propria RLS).
-- ============================================================
begin;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"ffffffff-1111-4111-8111-111111111111","role":"authenticated"}', true);

insert into public.blocked_users (blocker_id, blocked_id)
values ('ffffffff-1111-4111-8111-111111111111', 'ffffffff-2222-4222-8222-222222222222');

do $$
declare n int;
begin
  select count(*) into n from public.get_leaderboard(
    'all', 'kite', 'max_jump_m', 'ffffffff-3333-4333-8333-333333333333'::uuid, 50)
   where user_id = 'ffffffff-2222-4222-8222-222222222222';
  if n <> 0 then
    raise exception 'get_leaderboard: A vede ancora il bloccato B (% righe)', n;
  end if;
end $$;

-- A resta in classifica per se stesso.
do $$
declare n int;
begin
  select count(*) into n from public.get_my_rank(
    'all', 'kite', 'max_jump_m', 'ffffffff-3333-4333-8333-333333333333'::uuid);
  if n <> 1 then
    raise exception 'get_my_rank: A dovrebbe restare classificato dopo aver bloccato, righe %', n;
  end if;
end $$;

select set_config('request.jwt.claims', '{"sub":"ffffffff-2222-4222-8222-222222222222","role":"authenticated"}', true);

do $$
declare n int;
begin
  select count(*) into n from public.get_leaderboard(
    'all', 'kite', 'max_jump_m', 'ffffffff-3333-4333-8333-333333333333'::uuid, 50)
   where user_id = 'ffffffff-1111-4111-8111-111111111111';
  if n <> 0 then
    raise exception 'get_leaderboard: B vede ancora chi lo ha bloccato (% righe)', n;
  end if;
end $$;

reset role;
rollback;

-- ============================================================
-- 4. Anon: auth.uid() null → il filtro sui blocchi è neutro, si vedono
--    entrambe le righe.
-- ============================================================
begin;
set local role anon;

do $$
declare n int;
begin
  select count(*) into n from public.get_leaderboard(
    'all', 'kite', 'max_jump_m', 'ffffffff-3333-4333-8333-333333333333'::uuid, 50);
  if n <> 2 then
    raise exception 'get_leaderboard (anon): attese 2 righe, trovate %', n;
  end if;
end $$;

reset role;
rollback;

-- ============================================================
-- 5. A25 — una riga con value non finito non entra in classifica. Il CHECK
--    di session_metrics la rifiuterebbe: è esattamente la riga storica da
--    cui difendersi, quindi va tolto il vincolo per fabbricarla. TUTTO
--    dentro una transazione con rollback (drop del vincolo compreso: se
--    un'asserzione fallisce a metà, il DB live non resta senza CHECK), e
--    con `refresh materialized view` NON concurrently, che è l'unica forma
--    ammessa dentro un blocco di transazione esplicito.
-- ============================================================
begin;

alter table public.session_metrics drop constraint session_metrics_max_jump_plausible;
update public.session_metrics set max_jump_m = 'NaN'::double precision
 where session_id = 'smoke-lbb-sess-0002';
refresh materialized view public.leaderboard_mv;

set local role anon;

do $$
declare n int;
begin
  select count(*) into n from public.get_leaderboard(
    'all', 'kite', 'max_jump_m', 'ffffffff-3333-4333-8333-333333333333'::uuid, 50)
   where user_id = 'ffffffff-2222-4222-8222-222222222222';
  if n <> 0 then
    raise exception 'get_leaderboard: riga con value NaN esposta al client (% righe)', n;
  end if;
end $$;

-- E l'altra riga, sana, è ancora lì: il filtro scarta la riga, non la pagina.
do $$
declare n int;
begin
  select count(*) into n from public.get_leaderboard(
    'all', 'kite', 'max_jump_m', 'ffffffff-3333-4333-8333-333333333333'::uuid, 50)
   where user_id = 'ffffffff-1111-4111-8111-111111111111';
  if n <> 1 then
    raise exception 'get_leaderboard: la riga sana è sparita insieme a quella NaN (% righe)', n;
  end if;
end $$;

reset role;
rollback;

-- Il rollback ha ripristinato sia il CHECK sia il contenuto della matview.
do $$
begin
  if not exists (
    select 1 from pg_constraint
     where conname = 'session_metrics_max_jump_plausible'
       and conrelid = 'public.session_metrics'::regclass
  ) then
    raise exception 'session_metrics_max_jump_plausible: il vincolo non è stato ripristinato dal rollback';
  end if;
end $$;

-- ============================================================
-- Cleanup finale + refresh per togliere le righe smoke dalla matview.
-- ============================================================
delete from auth.users where id in (
  'ffffffff-1111-4111-8111-111111111111',
  'ffffffff-2222-4222-8222-222222222222'
);
delete from public.spots where id = 'ffffffff-3333-4333-8333-333333333333';

refresh materialized view concurrently public.leaderboard_mv;

\echo 'SMOKE LEADERBOARD BLOCKS: tutti i controlli superati.'
