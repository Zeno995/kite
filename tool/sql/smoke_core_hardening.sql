-- Smoke test per la migration 20260804121955_core_hardening.sql.
-- Gira come ruolo "postgres" via `tool/db.sh psql -f tool/sql/smoke_core_hardening.sql`.
-- Stessa tecnica di smoke_core.sql/smoke_social_hardening.sql: transazione+
-- rollback, utenti finti in auth.users dentro la transazione, `set local
-- role` + `set_config('request.jwt.claims', ...)` per impersonare
-- authenticated/anon, blocchi do/exception per i casi che DEVONO fallire.

\set ON_ERROR_STOP on

begin;

-- ============================================================
-- Setup (ruolo postgres): 2 utenti finti + spot.
-- ============================================================
insert into auth.users (id, email) values
  ('11111111-1111-1111-1111-111111111111', 'user-a-hard@smoke.test'),
  ('22222222-2222-2222-2222-222222222222', 'user-b-hard@smoke.test');

do $$
begin
  if not exists (select 1 from public.profiles where id = '11111111-1111-1111-1111-111111111111') then
    raise exception 'trigger on_auth_user_created: profilo user A non creato';
  end if;
  if not exists (select 1 from public.profiles where id = '22222222-2222-2222-2222-222222222222') then
    raise exception 'trigger on_auth_user_created: profilo user B non creato';
  end if;
end $$;

insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('33333333-3333-3333-3333-333333333333', 'Smoke Spot Hardening', 45.4, 9.2, 'IT', 'community', 'smoke');

-- Sessione propria di A, per i test 1/2/4.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);

insert into public.sessions
  (id, user_id, sport, spot_id, started_at, duration_s, visibility, notes, client_updated_at)
values
  ('sess-hard-a-0001', '11111111-1111-1111-1111-111111111111', 'kite',
   '33333333-3333-3333-3333-333333333333', now(), 1200, 'private', 'nota iniziale', now());

-- ============================================================
-- FINDING 1 — sessions non ha piu'' policy UPDATE: un UPDATE diretto
-- dell'owner non deve piu'' matchare righe (0 righe, nessun errore: RLS
-- senza policy per il comando filtra silenziosamente, non solleva).
-- ============================================================
do $$
declare
  v_rows int;
begin
  update public.sessions set duration_s = 9999 where id = 'sess-hard-a-0001';
  get diagnostics v_rows = row_count;
  if v_rows <> 0 then
    raise exception 'sessions: UPDATE diretto owner avrebbe dovuto matchare 0 righe (niente policy update), matchate %', v_rows;
  end if;
end $$;

do $$
declare
  v_dur int;
begin
  select duration_s into v_dur from public.sessions where id = 'sess-hard-a-0001';
  if v_dur is distinct from 1200 then
    raise exception 'sessions: duration_s alterato nonostante rowcount 0 atteso (era 1200, ora %)', v_dur;
  end if;
end $$;

-- update_session_meta resta l'unica via per i metadati: LWW ok-update.
select public.update_session_meta('sess-hard-a-0001', 'nuova nota', 4::smallint, 'public', now());

do $$
declare
  v_notes text;
  v_visibility text;
begin
  select notes, visibility into v_notes, v_visibility from public.sessions where id = 'sess-hard-a-0001';
  if v_notes is distinct from 'nuova nota' or v_visibility is distinct from 'public' then
    raise exception 'update_session_meta: update LWW valido non applicato (notes=%, visibility=%)', v_notes, v_visibility;
  end if;
end $$;

-- LWW stale update: no-op.
select public.update_session_meta('sess-hard-a-0001', 'nota vecchia', 1::smallint, 'private', now() - interval '1 hour');

do $$
declare
  v_notes text;
begin
  select notes into v_notes from public.sessions where id = 'sess-hard-a-0001';
  if v_notes is distinct from 'nuova nota' then
    raise exception 'update_session_meta: update stale non doveva applicarsi, notes ora = %', v_notes;
  end if;
end $$;

-- ============================================================
-- CHECK — idempotenza publish: insert ... on conflict do nothing doppio
-- della stessa sessione. Prima volta 1 riga, seconda volta 0 righe, mai
-- un errore.
-- ============================================================
do $$
declare
  v_rows int;
begin
  insert into public.sessions
    (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
  values
    ('sess-hard-a-0002', '11111111-1111-1111-1111-111111111111', 'wing',
     '33333333-3333-3333-3333-333333333333', now(), 600, 'private', now())
  on conflict (id) do nothing;
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then
    raise exception 'idempotenza publish: primo insert atteso 1 riga, ottenute %', v_rows;
  end if;
end $$;

do $$
declare
  v_rows int;
begin
  insert into public.sessions
    (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
  values
    ('sess-hard-a-0002', '11111111-1111-1111-1111-111111111111', 'wing',
     '33333333-3333-3333-3333-333333333333', now(), 600, 'private', now())
  on conflict (id) do nothing;
  get diagnostics v_rows = row_count;
  if v_rows <> 0 then
    raise exception 'idempotenza publish: secondo insert (retry) atteso 0 righe, ottenute %', v_rows;
  end if;
end $$;

-- ============================================================
-- FINDING 3 — session_gear_own_write ora verifica anche la proprieta''
-- del gear; aggiunta anche session_gear_own_delete.
-- ============================================================
insert into public.gear (id, user_id, kind, name) values
  ('gear-hard-a-001', '11111111-1111-1111-1111-111111111111', 'kite', 'A kite');

reset role;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}', true);

insert into public.gear (id, user_id, kind, name) values
  ('gear-hard-b-001', '22222222-2222-2222-2222-222222222222', 'kite', 'B kite');

reset role;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);

-- A prova ad agganciare il gear di B alla propria sessione: deve fallire.
do $$
begin
  insert into public.session_gear (session_id, gear_id) values
    ('sess-hard-a-0001', 'gear-hard-b-001');
  raise exception 'session_gear_own_write: aggancio gear altrui avrebbe dovuto fallire per RLS ma e'' passato';
exception
  when insufficient_privilege then
    raise notice 'OK: session_gear_own_write blocca gear non posseduto (insufficient_privilege)';
end $$;

-- A aggancia il proprio gear alla propria sessione: deve riuscire.
insert into public.session_gear (session_id, gear_id) values
  ('sess-hard-a-0001', 'gear-hard-a-001');

do $$
declare
  n int;
begin
  select count(*) into n from public.session_gear
   where session_id = 'sess-hard-a-0001' and gear_id = 'gear-hard-a-001';
  if n <> 1 then
    raise exception 'session_gear_own_write: aggancio gear proprio non trovato dopo insert';
  end if;
end $$;

-- A elimina il proprio session_gear: deve riuscire.
delete from public.session_gear
 where session_id = 'sess-hard-a-0001' and gear_id = 'gear-hard-a-001';

do $$
declare
  n int;
begin
  select count(*) into n from public.session_gear
   where session_id = 'sess-hard-a-0001' and gear_id = 'gear-hard-a-001';
  if n <> 0 then
    raise exception 'session_gear_own_delete: riga ancora presente dopo delete';
  end if;
end $$;

reset role;

-- ============================================================
-- FINDING 2 — update_session_meta non e'' piu'' eseguibile da anon.
-- ============================================================
set local role anon;

do $$
begin
  perform public.update_session_meta('sess-hard-a-0001', 'x', 1::smallint, 'private', now());
  raise exception 'update_session_meta: chiamata anon avrebbe dovuto fallire per permessi ma e'' passata';
exception
  when insufficient_privilege then
    raise notice 'OK: update_session_meta nega EXECUTE ad anon (insufficient_privilege)';
end $$;

reset role;

rollback;

\echo 'SMOKE CORE HARDENING: tutti i controlli superati.'
