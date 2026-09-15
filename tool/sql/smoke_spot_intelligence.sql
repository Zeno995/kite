-- Smoke test per 20260911090000_spot_intelligence.sql e per il gate premium
-- di 20260912090000_spot_stats_premium_gate.sql.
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

-- `spot_stats` e' premium a DB: senza entitlement non restituisce righe.
-- Le sezioni 1-3 impersonano quindi un utente Pro (l'utente 1); la sezione
-- 3b prova il caso opposto.
insert into public.entitlements (
  original_transaction_id, user_id, product_id, environment,
  purchased_at, expires_at, latest_transaction_id, latest_signed_date)
values ('si-txn-pro', '11111111-0000-0000-0000-000000000001', 'kite.pro.yearly',
        'Sandbox', now() - interval '1 day', now() + interval '365 days',
        'si-txn-pro', now());

select set_config('request.jwt.claims', '{"sub":"11111111-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- ============================================================
-- 1. Sotto soglia: suppressed = true, nessun numero.
-- ============================================================
set local role authenticated;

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
-- Gli insert tornano a girare come postgres: `authenticated` ha RLS addosso
-- e non puo' scrivere sessioni di altri utenti.
reset role;

insert into public.sessions (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values ('si-session-5', '11111111-0000-0000-0000-000000000005', 'wing',
        '22222222-0000-0000-0000-000000000001', now() - interval '3 hours', 3600, 'public', now());
insert into public.session_metrics (session_id, metrics, max_jump_m, max_speed_kn)
values ('si-session-5', '{}'::jsonb, 9.5, 31.2);

set local role authenticated;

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
reset role;

insert into public.sessions (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values ('si-private', '11111111-0000-0000-0000-000000000001', 'wing',
        '22222222-0000-0000-0000-000000000001', now() - interval '1 hour', 3600, 'private', now());

set local role authenticated;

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
-- 3b. Gate premium: senza entitlement, spot_stats non risponde.
-- ============================================================
-- L'utente 2 non ha alcuna riga in `entitlements`. Stessa RPC, stesso spot
-- sopra soglia: deve tornare zero righe, non i numeri.
select set_config('request.jwt.claims', '{"sub":"11111111-0000-0000-0000-000000000002","role":"authenticated"}', true);

do $$
declare n integer;
begin
  select count(*) into n from public.spot_stats('22222222-0000-0000-0000-000000000001');
  if n <> 0 then
    raise exception 'spot_stats: un utente senza premium ha ricevuto % righe', n;
  end if;
  raise notice 'OK: spot_stats non risponde senza entitlement premium';
end $$;

-- ============================================================
-- 4. spot_sessions_today: solo pubbliche, finestra clampata a 48h.
-- ============================================================
-- Una sessione pubblica vecchia di 5 giorni. Serve a rendere vero il
-- controllo sul clamp: tutte le altre fixture sono a 1-3 ore da adesso,
-- quindi senza questa riga `p_since = now() - 365 days` darebbe le stesse 5
-- righe con o senza il `greatest(..., now() - interval '48 hours')` dentro
-- la funzione, e il controllo passerebbe anche col clamp cancellato.
-- Entra qui e non prima per non alterare i conteggi delle sezioni 1-3.
reset role;

insert into public.sessions (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values ('si-session-old', '11111111-0000-0000-0000-000000000003', 'wing',
        '22222222-0000-0000-0000-000000000001', now() - interval '5 days', 3600, 'public', now());

-- Nessun gate premium qui: la lista di chi c'e' oggi e' community, gratis.
-- Ruolo e claim restano quelli dell'utente 2 (non premium): e' anche la
-- prova che questa RPC risponde comunque.
set local role authenticated;

do $$
declare n integer;
begin
  select count(*) into n from public.spot_sessions_today(
    '22222222-0000-0000-0000-000000000001', now() - interval '12 hours');
  if n <> 5 then raise exception 'spot_sessions_today: attese 5 sessioni pubbliche, trovate %', n; end if;

  -- p_since assurdo (un anno fa): il clamp a 48h non deve farlo passare.
  -- `si-session-old` e' pubblica, dello stesso spot e di 5 giorni fa: e' la riga che
  -- entrerebbe se il `greatest(p_since, now() - interval '48 hours')`
  -- sparisse dalla funzione. Senza di lei questo controllo non proverebbe
  -- nulla (tutte le altre fixture stanno dentro le 48h comunque).
  select count(*) into n from public.spot_sessions_today(
    '22222222-0000-0000-0000-000000000001', now() - interval '365 days');
  if n <> 5 then raise exception 'spot_sessions_today: il clamp a 48h non ha funzionato (% righe)', n; end if;
  if exists (
    select 1 from public.spot_sessions_today(
      '22222222-0000-0000-0000-000000000001', now() - interval '365 days') t
    where t.session_id = 'si-session-old'
  ) then
    raise exception 'spot_sessions_today: si-session-old (5 giorni fa) e'' passata: clamp a 48h assente';
  end if;
  raise notice 'OK: spot_sessions_today filtra pubbliche e clampa la finestra a 48h';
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
