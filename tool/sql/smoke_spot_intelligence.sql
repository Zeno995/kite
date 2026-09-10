-- Smoke test per 20260911090000_spot_intelligence.sql.
-- Gira come ruolo "postgres": tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_spot_intelligence.sql
-- Stessa tecnica di smoke_spot_groups.sql: transazione + rollback, utenti
-- finti dentro la transazione (il trigger handle_new_user crea i profiles),
-- `set local role` per impersonare, blocchi do/exception per cio' che DEVE
-- fallire.

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('11111111-0000-0000-0000-000000000001', 'si-1@smoke.test'),
  ('11111111-0000-0000-0000-000000000002', 'si-2@smoke.test'),
  ('11111111-0000-0000-0000-000000000003', 'si-3@smoke.test'),
  ('11111111-0000-0000-0000-000000000004', 'si-4@smoke.test'),
  ('11111111-0000-0000-0000-000000000005', 'si-5@smoke.test');

insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('22222222-0000-0000-0000-000000000001', 'Smoke Spot Intelligence', 37.86, 12.46, 'IT', 'community', 'smoke');

-- 4 rider, una sessione pubblica ciascuno: sotto la soglia k=5.
insert into public.sessions (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
select
  'si-session-' || i,
  ('11111111-0000-0000-0000-00000000000' || i)::uuid,
  'wing',
  '22222222-0000-0000-0000-000000000001',
  now() - interval '2 hours',
  3600,
  'public',
  now()
from generate_series(1, 4) as i;

insert into public.session_metrics (session_id, metrics, max_jump_m, max_speed_kn)
select 'si-session-' || i, '{}'::jsonb, 5.0 + i, 20.0 + i from generate_series(1, 4) as i;

-- ============================================================
-- 1. Sotto soglia: suppressed = true, nessun numero.
-- ============================================================
do $$
declare r record;
begin
  select * into r from public.spot_stats('22222222-0000-0000-0000-000000000001');
  if r is null then raise exception 'spot_stats: attesa una riga anche sotto soglia'; end if;
  if not r.suppressed then raise exception 'spot_stats: con 4 rider doveva sopprimere'; end if;
  if r.riders_count is not null or r.record_jump_m is not null then
    raise exception 'spot_stats: soppressa ma con numeri dentro (%, %)', r.riders_count, r.record_jump_m;
  end if;
  raise notice 'OK: spot_stats sopprime sotto i 5 rider';
end $$;

-- ============================================================
-- 2. Quinto rider: la soglia e' raggiunta, i numeri escono.
-- ============================================================
insert into public.sessions (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values ('si-session-5', '11111111-0000-0000-0000-000000000005', 'wing',
        '22222222-0000-0000-0000-000000000001', now() - interval '3 hours', 3600, 'public', now());
insert into public.session_metrics (session_id, metrics, max_jump_m, max_speed_kn)
values ('si-session-5', '{}'::jsonb, 9.5, 31.2);

do $$
declare r record;
begin
  select * into r from public.spot_stats('22222222-0000-0000-0000-000000000001');
  if r.suppressed then raise exception 'spot_stats: con 5 rider non doveva sopprimere'; end if;
  if r.riders_count <> 5 then raise exception 'spot_stats: attesi 5 rider, trovati %', r.riders_count; end if;
  if r.sessions_count <> 5 then raise exception 'spot_stats: attese 5 sessioni, trovate %', r.sessions_count; end if;
  if r.sessions_30d <> 5 then raise exception 'spot_stats: attese 5 sessioni in 30gg, trovate %', r.sessions_30d; end if;
  if r.record_jump_m <> 9.5 then raise exception 'spot_stats: record salto atteso 9.5, trovato %', r.record_jump_m; end if;
  if r.record_speed_kn <> 31.2 then raise exception 'spot_stats: record velocita'' atteso 31.2, trovato %', r.record_speed_kn; end if;
  if r.best_hour_end <> least(r.best_hour_start + 3, 24) then
    raise exception 'spot_stats: la fascia migliore deve essere di 3 ore troncate a 24 (% -> %)',
      r.best_hour_start, r.best_hour_end;
  end if;
  raise notice 'OK: spot_stats restituisce gli aggregati sopra soglia';
end $$;

-- ============================================================
-- 3. Le sessioni private non entrano in nessun conteggio.
-- ============================================================
insert into public.sessions (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values ('si-private', '11111111-0000-0000-0000-000000000001', 'wing',
        '22222222-0000-0000-0000-000000000001', now() - interval '1 hour', 3600, 'private', now());

do $$
declare r record;
begin
  select * into r from public.spot_stats('22222222-0000-0000-0000-000000000001');
  if r.sessions_count <> 5 then
    raise exception 'spot_stats: una sessione privata e'' finita negli aggregati (% sessioni)', r.sessions_count;
  end if;
  raise notice 'OK: spot_stats ignora le sessioni private';
end $$;

-- ============================================================
-- 4. spot_sessions_today: solo pubbliche, finestra clampata a 48h.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-0000-0000-0000-000000000002","role":"authenticated"}', true);

do $$
declare n integer;
begin
  select count(*) into n from public.spot_sessions_today(
    '22222222-0000-0000-0000-000000000001', now() - interval '12 hours');
  if n <> 5 then raise exception 'spot_sessions_today: attese 5 sessioni pubbliche, trovate %', n; end if;

  -- p_since assurdo (un anno fa): il clamp a 48h non deve farlo passare.
  select count(*) into n from public.spot_sessions_today(
    '22222222-0000-0000-0000-000000000001', now() - interval '365 days');
  if n <> 5 then raise exception 'spot_sessions_today: il clamp a 48h non ha funzionato (% righe)', n; end if;
  raise notice 'OK: spot_sessions_today filtra pubbliche e clampa la finestra';
end $$;

-- ============================================================
-- 5. Un utente bloccato sparisce dalla lista di oggi.
-- ============================================================
insert into public.blocked_users (blocker_id, blocked_id)
values ('11111111-0000-0000-0000-000000000002', '11111111-0000-0000-0000-000000000001');

do $$
declare n integer;
begin
  select count(*) into n from public.spot_sessions_today(
    '22222222-0000-0000-0000-000000000001', now() - interval '12 hours');
  if n <> 4 then raise exception 'spot_sessions_today: atteso 4 dopo il blocco, trovate %', n; end if;
  raise notice 'OK: spot_sessions_today esclude gli utenti bloccati';
end $$;

reset role;

rollback;

\echo 'SMOKE SPOT INTELLIGENCE: tutti i controlli superati.'
