-- Smoke test per la migration <ts>_leaderboard.sql.
-- Gira come ruolo "postgres" via `tool/db.sh psql -f tool/sql/smoke_leaderboard.sql`.
--
-- Diverso dagli altri smoke (core/social): qui NON si puo' avvolgere tutto
-- in una singola transazione con rollback finale, perche'
-- `refresh materialized view concurrently` non e' ammesso dentro un blocco
-- di transazione esplicito (stesso vincolo di CREATE INDEX CONCURRENTLY).
-- Tecnica adottata: dati seed con id riconoscibili dedicati ('smoke-lb-*'
-- per le sessioni, uuid 'eeeeeeee-...' per utenti/spot finti), DELETE di
-- pulizia SIA in testa (idempotente, ripara eventuali residui di un run
-- precedente interrotto a meta' da un'asserzione fallita) SIA in coda.
-- Le verifiche che richiedono l'impersonazione authenticated/anon (stesso
-- pattern set_config('request.jwt.claims', ...) di smoke_core/social) sono
-- racchiuse in blocchi begin/commit brevi che non includono mai il refresh.
--
-- \set ON_ERROR_STOP fa uscire psql con exit code != 0 su qualunque
-- statement o `raise exception` non catturato.

\set ON_ERROR_STOP on

-- ============================================================
-- Cleanup pre-run (idempotente, fuori da ogni transazione esplicita).
-- Il delete su auth.users cascata fino a session_metrics:
-- auth.users -> profiles -> sessions -> session_metrics (on delete cascade
-- a ogni livello, vedi <ts>_core.sql).
-- ============================================================
delete from auth.users where id in (
  'eeeeeeee-1111-1111-1111-111111111111',
  'eeeeeeee-2222-2222-2222-222222222222'
);
delete from public.spots where id = 'eeeeeeee-3333-3333-3333-333333333333';

-- ============================================================
-- Seed: 2 utenti finti + 1 spot finto + 3 sessioni public (2 di user1,
-- 1 di user2), tutte sport='kite', con max_jump_m diversi per verificare
-- sia l'aggregazione (MAX per utente) sia l'ordinamento del ranking.
-- user1: sessioni a 10.0 e 15.0 -> best = 15.0.
-- user2: sessione a 12.0 -> best = 12.0.
-- Atteso: user1 prima di user2 in get_leaderboard/get_my_rank.
-- ============================================================
insert into auth.users (id, email) values
  ('eeeeeeee-1111-1111-1111-111111111111', 'user-lb1@smoke.test'),
  ('eeeeeeee-2222-2222-2222-222222222222', 'user-lb2@smoke.test');

insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('eeeeeeee-3333-3333-3333-333333333333', 'Smoke Spot Leaderboard', 45.4, 9.2, 'IT', 'community', 'smoke');

insert into public.sessions (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values
  ('smoke-lb-sess-0001', 'eeeeeeee-1111-1111-1111-111111111111', 'kite',
   'eeeeeeee-3333-3333-3333-333333333333', now(), 1800, 'public', now()),
  ('smoke-lb-sess-0002', 'eeeeeeee-1111-1111-1111-111111111111', 'kite',
   'eeeeeeee-3333-3333-3333-333333333333', now(), 1800, 'public', now()),
  ('smoke-lb-sess-0003', 'eeeeeeee-2222-2222-2222-222222222222', 'kite',
   'eeeeeeee-3333-3333-3333-333333333333', now(), 1800, 'public', now());

insert into public.session_metrics (session_id, max_jump_m, metrics)
values
  ('smoke-lb-sess-0001', 10.0, '{}'::jsonb),
  ('smoke-lb-sess-0002', 15.0, '{}'::jsonb),
  ('smoke-lb-sess-0003', 12.0, '{}'::jsonb);

-- ============================================================
-- cron.job: verifica che la schedule sia registrata.
-- ============================================================
do $$
declare n int;
begin
  select count(*) into n from cron.job where jobname = 'refresh-leaderboard';
  if n <> 1 then
    raise exception 'cron.job: attesa 1 riga per refresh-leaderboard, trovate %', n;
  end if;
end $$;

-- ============================================================
-- Refresh: statement top-level, fuori da transazione esplicita
-- (CONCURRENTLY non e' ammesso dentro begin/commit).
-- ============================================================
refresh materialized view concurrently public.leaderboard_mv;

-- ============================================================
-- get_leaderboard('all','kite','max_jump_m') (p_spot default null -> vista
-- globale): user1 (15.0) deve precedere user2 (12.0). Il confronto e' per
-- rank relativo, non per posizione assoluta, cosi'' il test resta valido
-- anche se sul progetto reale esistono altre sessioni public gia'' in
-- classifica.
-- ============================================================
do $$
declare
  v_rank1 bigint; v_value1 double precision;
  v_rank2 bigint; v_value2 double precision;
begin
  select rank, value into v_rank1, v_value1
    from public.get_leaderboard('all', 'kite', 'max_jump_m', null, 1000)
   where user_id = 'eeeeeeee-1111-1111-1111-111111111111';
  select rank, value into v_rank2, v_value2
    from public.get_leaderboard('all', 'kite', 'max_jump_m', null, 1000)
   where user_id = 'eeeeeeee-2222-2222-2222-222222222222';

  if v_rank1 is null then
    raise exception 'get_leaderboard: user1 assente dalla classifica globale';
  end if;
  if v_rank2 is null then
    raise exception 'get_leaderboard: user2 assente dalla classifica globale';
  end if;
  if v_value1 is distinct from 15.0 then
    raise exception 'get_leaderboard: user1 value attesa 15.0 (MAX delle sue 2 sessioni), trovata %', v_value1;
  end if;
  if v_value2 is distinct from 12.0 then
    raise exception 'get_leaderboard: user2 value attesa 12.0, trovata %', v_value2;
  end if;
  if v_rank1 >= v_rank2 then
    raise exception 'get_leaderboard: ordinamento errato, rank user1(%) dovrebbe essere < rank user2(%)', v_rank1, v_rank2;
  end if;
end $$;

-- Vista per-spot (p_spot = spot finto): stessa aspettativa di ordinamento,
-- qui pero'' i soli utenti smoke sono presenti (spot dedicato al test) quindi
-- si puo'' controllare anche il conteggio esatto delle righe.
do $$
declare n int;
begin
  select count(*) into n from public.get_leaderboard(
    'all', 'kite', 'max_jump_m', 'eeeeeeee-3333-3333-3333-333333333333'::uuid, 50);
  if n <> 2 then
    raise exception 'get_leaderboard (per-spot): attese 2 righe, trovate %', n;
  end if;
end $$;

-- ============================================================
-- get_my_rank: come user1 autenticato deve tornare la propria riga
-- (rank 1, value 15.0 sullo spot finto, dove e'' l'unico oltre a user2).
-- Transazione breve solo per l'impersonazione, senza refresh dentro.
-- ============================================================
begin;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"eeeeeeee-1111-1111-1111-111111111111","role":"authenticated"}', true);

do $$
declare
  n int; v_rank bigint; v_value double precision;
begin
  select count(*) into n from public.get_my_rank(
    'all', 'kite', 'max_jump_m', 'eeeeeeee-3333-3333-3333-333333333333'::uuid);
  if n <> 1 then
    raise exception 'get_my_rank (user1): attesa 1 riga, trovate %', n;
  end if;

  select rank, value into v_rank, v_value from public.get_my_rank(
    'all', 'kite', 'max_jump_m', 'eeeeeeee-3333-3333-3333-333333333333'::uuid);
  if v_rank <> 1 then
    raise exception 'get_my_rank (user1): rank atteso 1 sullo spot finto, trovato %', v_rank;
  end if;
  if v_value is distinct from 15.0 then
    raise exception 'get_my_rank (user1): value attesa 15.0, trovata %', v_value;
  end if;
end $$;

reset role;
rollback;

-- ============================================================
-- get_my_rank da anon: auth.uid() null -> 0 righe, non errore.
-- ============================================================
begin;
set local role anon;

do $$
declare n int;
begin
  select count(*) into n from public.get_my_rank(
    'all', 'kite', 'max_jump_m', 'eeeeeeee-3333-3333-3333-333333333333'::uuid);
  if n <> 0 then
    raise exception 'get_my_rank (anon): attese 0 righe, trovate %', n;
  end if;
end $$;

reset role;
rollback;

-- ============================================================
-- Cleanup finale + refresh per rimuovere le righe smoke dalla matview.
-- ============================================================
delete from auth.users where id in (
  'eeeeeeee-1111-1111-1111-111111111111',
  'eeeeeeee-2222-2222-2222-222222222222'
);
delete from public.spots where id = 'eeeeeeee-3333-3333-3333-333333333333';

refresh materialized view concurrently public.leaderboard_mv;

\echo 'SMOKE LEADERBOARD: tutti i controlli superati.'
