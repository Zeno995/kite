-- Smoke test per la migration <ts>_core.sql.
-- Gira come ruolo "postgres" via `tool/db.sh psql -f tool/sql/smoke_core.sql`.
-- Tutto dentro una transazione con rollback finale: nessun dato residuo.
-- \set ON_ERROR_STOP fa uscire psql con exit code != 0 su qualunque
-- statement fallito non catturato; i test "deve fallire" sono avvolti in
-- blocchi do $$ ... exception ... $$ che sollevano loro stessi se
-- l'operazione attesa come fallimento invece riesce.

\set ON_ERROR_STOP on

begin;

-- ============================================================
-- Setup (ruolo postgres): utenti finti in auth.users.
-- Il trigger on_auth_user_created deve creare automaticamente le righe
-- corrispondenti in public.profiles (FK profiles.id -> auth.users.id).
-- ============================================================
insert into auth.users (id, email) values
  ('11111111-1111-1111-1111-111111111111', 'user-a@smoke.test'),
  ('22222222-2222-2222-2222-222222222222', 'user-b@smoke.test');

do $$
begin
  if not exists (select 1 from public.profiles where id = '11111111-1111-1111-1111-111111111111') then
    raise exception 'trigger on_auth_user_created: profilo user A non creato';
  end if;
  if not exists (select 1 from public.profiles where id = '22222222-2222-2222-2222-222222222222') then
    raise exception 'trigger on_auth_user_created: profilo user B non creato';
  end if;
end $$;

-- Spot di test (come postgres, owner della tabella: bypassa RLS).
insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('33333333-3333-3333-3333-333333333333', 'Smoke Spot', 45.4, 9.2, 'IT', 'community', 'smoke');

-- ============================================================
-- anon
-- ============================================================
set local role anon;

do $$
declare
  n int;
begin
  select count(*) into n from public.spots where id = '33333333-3333-3333-3333-333333333333';
  if n <> 1 then
    raise exception 'anon SELECT spots: atteso 1 riga, trovate %', n;
  end if;
end $$;

-- nearby_spots: security definer, grant a anon; il raggio deve contare (A110).
do $$
declare
  n int;
begin
  select count(*) into n from public.nearby_spots(45.4, 9.2, 100000, 25)
  where id = '33333333-3333-3333-3333-333333333333';
  if n <> 1 then
    raise exception 'anon nearby_spots: spot di test non trovato nel raggio atteso';
  end if;

  -- Lo stesso spot, cercato da ~180 km di distanza con raggio 5 km: fuori.
  select count(*) into n from public.nearby_spots(47.0, 9.2, 5000, 25)
  where id = '33333333-3333-3333-3333-333333333333';
  if n <> 0 then
    raise exception 'anon nearby_spots: p_radius_m ignorato, spot lontano restituito';
  end if;
end $$;

-- INSERT sessions come anon: deve fallire per RLS (nessuna policy insert per anon).
do $$
begin
  insert into public.sessions
    (id, user_id, sport, spot_id, started_at, duration_s, client_updated_at)
  values
    ('anon-should-fail-001', '11111111-1111-1111-1111-111111111111', 'kite',
     '33333333-3333-3333-3333-333333333333', now(), 100, now());
  raise exception 'anon INSERT sessions: avrebbe dovuto fallire per RLS ma e'' passato';
exception
  when insufficient_privilege then
    raise notice 'OK: anon INSERT sessions bloccato da RLS (insufficient_privilege)';
end $$;

reset role;

-- ============================================================
-- authenticated come user A
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);

-- Sessione propria: deve riuscire.
insert into public.sessions
  (id, user_id, sport, spot_id, started_at, duration_s, visibility, notes, client_updated_at)
values
  ('sess-user-a-000001', '11111111-1111-1111-1111-111111111111', 'kite',
   '33333333-3333-3333-3333-333333333333', now(), 1800, 'private', 'nota iniziale', now());

do $$
declare
  n int;
begin
  select count(*) into n from public.sessions where id = 'sess-user-a-000001';
  if n <> 1 then
    raise exception 'authenticated (A) INSERT sessione propria: non trovata dopo insert';
  end if;
end $$;

-- update_session_meta: LWW ok-update (client_updated_at piu'' recente).
select public.update_session_meta('sess-user-a-000001', 'nuova nota', 4::smallint, 'public', now());

do $$
declare
  v_notes text;
  v_visibility text;
begin
  select notes, visibility into v_notes, v_visibility from public.sessions where id = 'sess-user-a-000001';
  if v_notes is distinct from 'nuova nota' or v_visibility is distinct from 'public' then
    raise exception 'update_session_meta: update LWW valido non applicato (notes=%, visibility=%)', v_notes, v_visibility;
  end if;
end $$;

-- update_session_meta: LWW stale update deve essere no-op (client_updated_at piu'' vecchio).
select public.update_session_meta('sess-user-a-000001', 'nota vecchia', 1::smallint, 'private', now() - interval '1 hour');

do $$
declare
  v_notes text;
begin
  select notes into v_notes from public.sessions where id = 'sess-user-a-000001';
  if v_notes is distinct from 'nuova nota' then
    raise exception 'update_session_meta: update stale non doveva applicarsi, notes ora = %', v_notes;
  end if;
end $$;

-- Sessione con user_id di B: deve fallire per RLS (with check user_id = auth.uid()).
do $$
begin
  insert into public.sessions
    (id, user_id, sport, spot_id, started_at, duration_s, client_updated_at)
  values
    ('sess-cross-user-01', '22222222-2222-2222-2222-222222222222', 'kite',
     '33333333-3333-3333-3333-333333333333', now(), 100, now());
  raise exception 'authenticated (A) INSERT sessione di B: avrebbe dovuto fallire per RLS ma e'' passato';
exception
  when insufficient_privilege then
    raise notice 'OK: authenticated (A) INSERT sessione di B bloccato da RLS (insufficient_privilege)';
end $$;

reset role;

-- ============================================================
-- Setup (ruolo postgres): sessione privata di user B.
-- ============================================================
insert into public.sessions
  (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values
  ('sess-user-b-000001', '22222222-2222-2222-2222-222222222222', 'wing',
   '33333333-3333-3333-3333-333333333333', now(), 900, 'private', now());

-- ============================================================
-- authenticated come user A: select sessione privata di B deve essere vuota.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);

do $$
declare
  n int;
begin
  select count(*) into n from public.sessions where id = 'sess-user-b-000001';
  if n <> 0 then
    raise exception 'authenticated (A) SELECT sessione privata di B: attese 0 righe, trovate %', n;
  end if;
end $$;

reset role;

rollback;

\echo 'SMOKE CORE: tutti i controlli superati.'
