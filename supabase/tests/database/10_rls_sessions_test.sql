-- pgTAP — visibilità delle sessioni e immutabilità post-publish (N1).
-- Tre utenti: A autore, B follower, C estraneo.

begin;
create extension if not exists pgtap;
select plan(12);

insert into auth.users (id, email) values
  ('11111111-1111-4111-8111-111111111111', 'pgtap-a@test.local'),
  ('22222222-2222-4222-8222-222222222222', 'pgtap-b@test.local'),
  ('33333333-3333-4333-8333-333333333333', 'pgtap-c@test.local');

insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('44444444-4444-4444-8444-444444444444', 'pgTAP Spot', 45.4, 9.2, 'IT', 'community', 'pgtap');

insert into public.sessions
  (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values
  ('pgtap-sess-private01', '11111111-1111-4111-8111-111111111111', 'kite',
   '44444444-4444-4444-8444-444444444444', now() - interval '2 hours', 1800, 'private',
   timestamptz '2026-03-01 08:00:00Z'),
  ('pgtap-sess-followr01', '11111111-1111-4111-8111-111111111111', 'kite',
   '44444444-4444-4444-8444-444444444444', now() - interval '3 hours', 1800, 'followers',
   timestamptz '2026-03-01 08:00:00Z'),
  ('pgtap-sess-public001', '11111111-1111-4111-8111-111111111111', 'wing',
   '44444444-4444-4444-8444-444444444444', now() - interval '4 hours', 1800, 'public',
   timestamptz '2026-03-01 08:00:00Z');

insert into public.session_metrics (session_id, metrics, track_ref) values
  ('pgtap-sess-private01', '{}'::jsonb, '11111111-1111-4111-8111-111111111111/pgtap-sess-private01.json.gz'),
  ('pgtap-sess-public001', '{}'::jsonb, '11111111-1111-4111-8111-111111111111/pgtap-sess-public001.json.gz');

insert into storage.objects (bucket_id, name, owner_id) values
  ('tracks', '11111111-1111-4111-8111-111111111111/pgtap-sess-private01.json.gz',
   '11111111-1111-4111-8111-111111111111'),
  ('tracks', '11111111-1111-4111-8111-111111111111/pgtap-sess-public001.json.gz',
   '11111111-1111-4111-8111-111111111111');

insert into public.follows (follower_id, followee_id) values
  ('22222222-2222-4222-8222-222222222222', '11111111-1111-4111-8111-111111111111');

-- ============================================================
-- anon
-- ============================================================
-- `set_config('request.jwt.claims', …, true)` è transaction-local e `reset
-- role` NON lo azzera. Qui nessuna claim è ancora stata impostata, ma il
-- clear esplicito (più l'assert che segue) impedisce che un riordino futuro
-- delle sezioni faccia girare questo blocco con l'identità di un altro
-- utente senza che nessuno se ne accorga.
select set_config('request.jwt.claims', '', true);
set local role anon;

select ok(auth.uid() is null, 'la sezione anon gira davvero da guest (auth.uid() nullo)');

select is(
  (select count(*)::int from public.sessions where id like 'pgtap-sess-%'),
  1, 'anon vede solo la sessione public'
);

select is(
  (select count(*)::int from public.session_metrics where session_id = 'pgtap-sess-private01'),
  0, 'anon non vede le metriche di una sessione privata'
);

select is(
  (select count(*)::int from storage.objects
    where name = '11111111-1111-4111-8111-111111111111/pgtap-sess-public001.json.gz'),
  1, 'anon scarica la traccia di una sessione public (N44)'
);

select is(
  (select count(*)::int from storage.objects
    where name = '11111111-1111-4111-8111-111111111111/pgtap-sess-private01.json.gz'),
  0, 'anon non scarica la traccia di una sessione privata'
);

reset role;

-- ============================================================
-- C (estraneo) e B (follower)
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"33333333-3333-4333-8333-333333333333","role":"authenticated"}', true);

select is(
  (select count(*)::int from public.sessions where id like 'pgtap-sess-%'),
  1, 'un autenticato non-follower vede solo la public'
);

reset role;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"22222222-2222-4222-8222-222222222222","role":"authenticated"}', true);

select is(
  (select count(*)::int from public.sessions where id like 'pgtap-sess-%'),
  2, 'il follower vede public + followers'
);

-- Il follower non può comunque toccare la sessione altrui. Attenzione: una
-- riga filtrata dalla USING di una policy (o da una policy che non esiste
-- affatto, come qui) non alza 42501 — sparisce e basta. Si conta quindi
-- quante righe l'UPDATE ha davvero toccato: zero.
select results_eq(
  $$with u as (update public.sessions set notes = 'mia ora'
                where id = 'pgtap-sess-public001' returning 1)
    select count(*)::bigint from u$$,
  $$values (0::bigint)$$,
  'un terzo non modifica la sessione altrui: 0 righe toccate'
);

reset role;

-- ============================================================
-- A (autore): niente UPDATE diretto nemmeno sulla propria, LWW via RPC
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-4111-8111-111111111111","role":"authenticated"}', true);

select results_eq(
  $$with u as (update public.sessions set duration_s = 99999
                where id = 'pgtap-sess-public001' returning 1)
    select count(*)::bigint from u$$,
  $$values (0::bigint)$$,
  'nemmeno l''autore fa UPDATE diretto: la sessione è immutabile dopo il publish'
);

select is(
  public.update_session_meta('pgtap-sess-public001', 'nota nuova', 4::smallint, 'followers',
                             timestamptz '2026-03-01 09:00:00Z'),
  1, 'update_session_meta con client_updated_at più recente aggiorna una riga'
);

select is(
  public.update_session_meta('pgtap-sess-public001', 'nota vecchia', 1::smallint, 'public',
                             timestamptz '2026-03-01 07:00:00Z'),
  0, 'update_session_meta con timestamp più vecchio non tocca nulla (LWW)'
);

select is(
  (select visibility from public.sessions where id = 'pgtap-sess-public001'),
  'followers', 'ha vinto la scrittura più recente'
);

reset role;

select * from finish();
rollback;
