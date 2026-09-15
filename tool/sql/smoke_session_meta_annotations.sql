-- Smoke per public.update_session_meta a 7 argomenti
-- (migration 20260906090000_session_meta_annotations.sql).
--
-- Gira come ruolo "postgres" via
--   tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_session_meta_annotations.sql
--
-- Verifica che la RPC scriva davvero spot_id e conditions (la riparazione
-- della sessione pubblicata prima che l'arricchimento finisse), che il LWW
-- su client_updated_at continui a valere, che un altro utente non possa
-- toccare la riga e che la vecchia firma a 5 argomenti — quella che chiamano
-- le build gia' in mano ai tester — sia ancora eseguibile accanto alla nuova.
-- Tutto dentro una transazione che finisce in ROLLBACK.
--
-- Atteso: nessun errore, solo NOTICE "ok: …" e il ROLLBACK finale.

\set ON_ERROR_STOP on

begin;

-- ============================================================
-- 0. Catalogo: la nuova firma esiste ed è security definer, la vecchia a 5
--    argomenti non esiste più, anon non esegue nulla.
-- ============================================================
do $$
declare
  v_new oid := to_regprocedure('public.update_session_meta(text,text,smallint,text,text,jsonb,timestamptz)');
  v_old oid := to_regprocedure('public.update_session_meta(text,text,smallint,text,timestamptz)');
  v_secdef boolean;
begin
  if v_new is null then
    raise exception 'update_session_meta: firma a 7 argomenti assente';
  end if;
  select p.prosecdef into v_secdef from pg_proc p where p.oid = v_new;
  if not v_secdef then
    raise exception 'update_session_meta: NON security definer';
  end if;
  -- Overload additivo: la vecchia firma resta eseguibile per le build gia'
  -- distribuite (toglierla le manderebbe in dead-letter con 42883).
  if v_old is null then
    raise exception 'update_session_meta: la vecchia firma a 5 argomenti e'' sparita';
  end if;
  if not has_function_privilege('authenticated', v_old, 'execute') then
    raise exception 'update_session_meta: authenticated non puo'' piu'' eseguire la vecchia firma';
  end if;

  if has_function_privilege('anon', v_new, 'execute') then
    raise exception 'update_session_meta: anon puo'' eseguirla';
  end if;
  if not has_function_privilege('authenticated', v_new, 'execute') then
    raise exception 'update_session_meta: authenticated NON puo'' eseguirla';
  end if;
  raise notice 'ok: catalogo (7 arg security definer, 5 arg ancora viva, anon=f)';
end $$;

-- ============================================================
-- Setup (ruolo postgres): utenti A e B, spot, sessione di A pubblicata
-- senza spot e senza condizioni — esattamente lo stato che l'arricchimento
-- in ritardo deve riparare.
-- ============================================================
insert into auth.users (id, email) values
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'user-a-meta@smoke.test'),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'user-b-meta@smoke.test');

insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('cccccccc-cccc-4ccc-8ccc-cccccccccccc', 'Smoke Spot Meta', 43.0, 10.0, 'IT', 'community', 'smoke');

insert into public.sessions (
  id, user_id, sport, spot_id, started_at, duration_s, visibility, notes, feeling,
  conditions, published_at, client_updated_at
) values (
  'sess-meta-a-0001', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'kite', null,
  '2026-08-01T10:00:00Z', 1200, 'public', null, null,
  null, now(), '2026-08-01T12:00:00Z'
);

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","role":"authenticated"}', true);

-- ============================================================
-- 1. L'arricchimento in ritardo ripara la riga: spot_id e conditions
--    arrivano, note/feeling/visibility restano quelle mandate.
-- ============================================================
do $$
declare
  v_n integer;
begin
  perform public.update_session_meta(
    'sess-meta-a-0001', null, null::smallint, 'public',
    'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
    '{"v":1,"windKn":18,"gustKn":24,"dirDeg":200,"tempC":29,
      "observedAt":"2026-08-01T10:00:00.000Z","source":"open-meteo"}'::jsonb,
    '2026-08-01T13:00:00Z'::timestamptz
  );

  select count(*) into v_n from public.sessions
   where id = 'sess-meta-a-0001'
     and spot_id = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc'
     and (conditions->>'windKn')::int = 18
     and (conditions->>'gustKn')::int = 24
     and (conditions->>'dirDeg')::int = 200
     and conditions->>'source' = 'open-meteo'
     and visibility = 'public'
     and client_updated_at = '2026-08-01T13:00:00Z'::timestamptz;
  if v_n <> 1 then
    raise exception 'update_session_meta: spot/conditions non scritti (n=%)', v_n;
  end if;
  raise notice 'ok: 1 — spot_id e conditions riparati sulla riga gia'' pubblicata';
end $$;

-- ============================================================
-- 2. LWW: una chiamata con client_updated_at piu' vecchio non azzera nulla.
-- ============================================================
do $$
declare
  v_n integer;
begin
  perform public.update_session_meta(
    'sess-meta-a-0001', 'note stantie', 2::smallint, 'private',
    null, null, '2026-08-01T12:30:00Z'::timestamptz
  );

  select count(*) into v_n from public.sessions
   where id = 'sess-meta-a-0001'
     and spot_id = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc'
     and conditions is not null
     and notes is null
     and visibility = 'public'
     and client_updated_at = '2026-08-01T13:00:00Z'::timestamptz;
  if v_n <> 1 then
    raise exception 'update_session_meta: una chiamata stantia ha vinto (n=%)', v_n;
  end if;
  raise notice 'ok: 2 — LWW su client_updated_at ancora valido';
end $$;

-- ============================================================
-- 3. B non tocca la sessione di A, nemmeno con un client_updated_at futuro.
-- ============================================================
select set_config('request.jwt.claims',
  '{"sub":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb","role":"authenticated"}', true);

do $$
declare
  v_n integer;
begin
  perform public.update_session_meta(
    'sess-meta-a-0001', 'dirottata', 1::smallint, 'private',
    null, null, '2027-01-01T00:00:00Z'::timestamptz
  );

  select count(*) into v_n from public.sessions
   where id = 'sess-meta-a-0001'
     and spot_id = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc'
     and notes is null
     and visibility = 'public';
  if v_n <> 1 then
    raise exception 'update_session_meta: un altro utente ha modificato la riga (n=%)', v_n;
  end if;
  raise notice 'ok: 3 — un altro utente non tocca la sessione';
end $$;

-- ============================================================
-- 4. La vecchia firma a 5 argomenti (build gia' distribuite) funziona
--    ancora e non azzera lo spot ne' le condizioni gia' scritte.
-- ============================================================
select set_config('request.jwt.claims',
  '{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","role":"authenticated"}', true);

do $$
declare
  v_n integer;
begin
  perform public.update_session_meta(
    'sess-meta-a-0001', 'nota da build vecchia', 5::smallint, 'followers',
    '2026-08-01T14:00:00Z'::timestamptz
  );

  select count(*) into v_n from public.sessions
   where id = 'sess-meta-a-0001'
     and notes = 'nota da build vecchia'
     and feeling = 5
     and visibility = 'followers'
     and spot_id = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc'
     and conditions is not null;
  if v_n <> 1 then
    raise exception 'update_session_meta: la vecchia firma non funziona piu'' o azzera spot/conditions (n=%)', v_n;
  end if;
  raise notice 'ok: 4 — vecchia firma a 5 argomenti ancora compatibile';
end $$;

rollback;
