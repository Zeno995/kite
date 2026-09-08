-- Smoke test per 20260906103000_leaderboard_blocks_enums.sql +
-- 20260906103001_leaderboard_nan_filter_fix.sql (A25, N330).
--
-- ⚠️  SOLO SU UN'ISTANZA USA-E-GETTA. Questo file semina utenti, uno spot e
-- sessioni finti e — per fabbricare la riga con `value` NaN da cui A25
-- difende — droppa temporaneamente il CHECK
-- `session_metrics_max_jump_plausible` e fa un `refresh materialized view`
-- NON concurrently (ACCESS EXCLUSIVE sulla matview). Su un database con
-- utenti veri sarebbero, nell'ordine: rider e spot inventati visibili in
-- Classifica e nella ricerca spot senza banner ANTEPRIMA (violazione della
-- data honesty), un vincolo di integrità assente per tutta la durata del
-- run e ogni lettura di classifica bloccata. Il blocco di guardia qui sotto
-- rende il rifiuto automatico, non una raccomandazione.
--
-- Come eseguirlo:
--   supabase start                # oppure supabase db reset
--   psql "postgresql://postgres:postgres@127.0.0.1:54322/postgres" \
--        -v ON_ERROR_STOP=1 -v smoke_disposable=yes \
--        -f tool/sql/smoke_leaderboard_blocks.sql
-- In CI è il job "db" di E8.9 (migration applicate da zero) a eseguirlo.
-- Senza `-v smoke_disposable=yes` il file si ferma prima di scrivere
-- qualunque cosa: la variabile è la dichiarazione esplicita di "questo
-- database è sacrificabile".
--
-- Sul DB live gira invece tool/sql/smoke_leaderboard_enums.sql, che copre
-- la parte di A25 verificabile in sola lettura (enum fuori dominio → 22023,
-- p_limit clampato, funzioni installate nella versione giusta).
--
-- Struttura: il seed è committato (e non avvolto in una transazione)
-- perché `refresh materialized view concurrently` non è ammesso dentro un
-- blocco di transazione esplicito; gli id sono riconoscibili
-- ('smoke-lbb-*' / uuid 'ffffffff-…') e il DELETE di pulizia sta sia in
-- testa (ripara un run precedente interrotto) sia in coda. Le sole
-- verifiche che richiedono l'impersonazione stanno in transazioni brevi
-- con rollback.

\set ON_ERROR_STOP on

-- ============================================================
-- 0. Guardia a tre strati, tutti obbligatori. Nessuno da solo basta:
--    a) opt-in esplicito `-v smoke_disposable=yes` — dichiarazione di
--       intenzione dell'operatore, che `tool/db.sh psql -f …` non passa;
--    b) l'host NON è un progetto Supabase gestito (`*.supabase.co` /
--       `*.supabase.com`) — il livello che regge anche se qualcuno copia
--       la riga di comando con l'opt-in dentro;
--    c) nessun dato reale nel database (un utente che non sia
--       un'identità smoke, o una sessione senza id 'smoke-%').
--    (c) da solo NON protegge: il progetto live oggi è a zero utenti e
--    zero sessioni, quindi passerebbe — verificato, ed è il motivo per cui
--    (a) e (b) esistono.
-- ============================================================
\if :{?smoke_disposable}
\else
  \set smoke_disposable no
\endif

-- psql non interpola le variabili dentro il dollar-quoting di un blocco DO:
-- passano di qui, via GUC di sessione.
select set_config('kite.smoke_optin', :'smoke_disposable', false);
select set_config('kite.smoke_host', :'HOST', false);

do $$
declare
  v_optin text := coalesce(current_setting('kite.smoke_optin', true), '');
  v_host  text := coalesce(current_setting('kite.smoke_host', true), '');
  n_users bigint;
  n_sessions bigint;
begin
  if v_optin <> 'yes' then
    raise exception
      'smoke_leaderboard_blocks: RIFIUTATO — manca l''opt-in. Questo smoke semina rider e spot finti e droppa temporaneamente il CHECK session_metrics_max_jump_plausible: gira solo su un''istanza usa-e-getta, con -v smoke_disposable=yes. Sul DB live usare tool/sql/smoke_leaderboard_enums.sql.';
  end if;

  if v_host ilike '%.supabase.co' or v_host ilike '%.supabase.com' then
    raise exception
      'smoke_leaderboard_blocks: RIFIUTATO — host % è un progetto Supabase gestito, non un''istanza usa-e-getta.', v_host;
  end if;

  select count(*) into n_users
    from auth.users
   where coalesce(email, '') not like '%@smoke.test';
  select count(*) into n_sessions
    from public.sessions
   where id not like 'smoke-%';

  if n_users > 0 or n_sessions > 0 then
    raise exception
      'smoke_leaderboard_blocks: RIFIUTATO — il database contiene dati reali (% utenti, % sessioni).',
      n_users, n_sessions;
  end if;
end $$;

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
-- 1. p_limit fuori scala viene clampato, non propagato. Qui la forma è
--    esatta (2 righe) perché lo spot smoke ha solo i due rider finti;
--    smoke_leaderboard_enums.sql ne verifica la versione debole ("mai più
--    di 200") sul live, dove i dati non sono controllati.
--    La validazione degli enum sta tutta in quel file: non richiede dati.
-- ============================================================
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

-- Il blocco è il dato di partenza, non l'asserzione: lo inserisce postgres
-- prima di impersonare, così lo smoke non dipende dai GRANT impliciti su
-- public.blocked_users — che sul progetto live esistono (creato quando
-- l'auto-esposizione delle nuove tabelle era il default) ma su un'istanza
-- creata da zero con `auto_expose_new_tables` non impostato NON esistono,
-- e `insert ... as authenticated` fallirebbe con 42501.
insert into public.blocked_users (blocker_id, blocked_id)
values ('ffffffff-1111-4111-8111-111111111111', 'ffffffff-2222-4222-8222-222222222222');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"ffffffff-1111-4111-8111-111111111111","role":"authenticated"}', true);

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
--    cui difendersi, quindi va tolto il vincolo per fabbricarla. È IL
--    motivo per cui l'intero file gira solo su un'istanza usa-e-getta (la
--    guardia in testa). Il tutto resta comunque dentro una transazione con
--    rollback — così anche sull'istanza usa-e-getta il resto della suite
--    riparte da uno stato sano — e con `refresh materialized view` NON
--    concurrently, l'unica forma ammessa dentro un blocco di transazione
--    esplicito.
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
