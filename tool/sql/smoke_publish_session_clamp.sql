-- Smoke per 20260908100000_publish_session_clock_clamp.sql.
-- tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_publish_session_clamp.sql
--
-- Stessa tecnica degli altri smoke: transazione + rollback sul DB live,
-- utente finto dentro la transazione, `set local role authenticated` +
-- set_config per impersonare. Dentro una transazione `now()` è costante
-- (istante di inizio), quindi i confronti sono deterministici.
--
-- Verifica l'invariante su cui il client si appoggia per risolvere un
-- rifiuto della LWW senza consultare il proprio orologio (review E8.1 round
-- 2, rilievo 2): **ogni** writer di `sessions.client_updated_at` clampa a
-- `now() + 5 min`, quindi una scrittura successiva dello stesso dispositivo
-- non può mai essere rifiutata dalla propria scrittura precedente.

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('d1d1d1d1-d1d1-4d1d-8d1d-d1d1d1d1d1d1', 'user-clamp@smoke.test');

insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('e1e1e1e1-e1e1-4e1e-8e1e-e1e1e1e1e1e1', 'Smoke Spot Clamp', 45.4, 9.2, 'IT', 'community', 'smoke');

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"d1d1d1d1-d1d1-4d1d-8d1d-d1d1d1d1d1d1","role":"authenticated"}', true);

-- ============================================================
-- 1. Publish con l'orologio del telefono avanti di un anno: i due timestamp
--    di servizio vengono clampati, `started_at` resta il dato misurato.
-- ============================================================
do $$
declare
  v_res text;
  v_cua timestamptz;
  v_pub timestamptz;
  v_started timestamptz;
begin
  v_res := public.publish_session(
    jsonb_build_object(
      'id', 'sess-clamp-000001',
      'user_id', 'd1d1d1d1-d1d1-4d1d-8d1d-d1d1d1d1d1d1',
      'sport', 'kite',
      'spot_id', 'e1e1e1e1-e1e1-4e1e-8e1e-e1e1e1e1e1e1',
      'started_at', to_char(now() - interval '2 hours', 'YYYY-MM-DD"T"HH24:MI:SSOF'),
      'duration_s', 3600,
      'visibility', 'public',
      'notes', null, 'feeling', 4, 'conditions', null,
      'published_at', to_char(now() + interval '365 days', 'YYYY-MM-DD"T"HH24:MI:SSOF'),
      'client_updated_at', to_char(now() + interval '365 days', 'YYYY-MM-DD"T"HH24:MI:SSOF')
    ),
    '{"metrics":{"v":1},"track_ref":"d1d1/sess-clamp-000001.json.gz"}'::jsonb,
    '[]'::jsonb, array[]::text[]
  );
  if v_res is distinct from 'inserted' then
    raise exception 'publish_session: risposta % invece di inserted', v_res;
  end if;

  select client_updated_at, published_at, started_at
    into v_cua, v_pub, v_started
    from public.sessions where id = 'sess-clamp-000001';

  if v_cua > now() + interval '5 minutes' then
    raise exception 'publish_session: client_updated_at non clampato (%)', v_cua;
  end if;
  if v_pub > now() + interval '5 minutes' then
    raise exception 'publish_session: published_at non clampato (%)', v_pub;
  end if;
  if v_started > now() then
    raise exception 'publish_session: started_at alterato (%)', v_started;
  end if;
  raise notice 'ok: 1 — client_updated_at e published_at clampati, started_at intatto';
end $$;

-- ============================================================
-- 2. Metà client dell'invariante: il timestamp che il dispositivo manda è
--    sempre maggiore di quello che ha mandato l'ultima volta per QUESTA
--    sessione (`SyncService._stampAfter`), non il proprio orologio nudo. La
--    riga locale conserva il valore spedito, non quello clampato, quindi la
--    catena resta monotona anche dopo che l'orologio è stato corretto.
--    Con le due metà — clamp su ogni writer + monotonia per sessione — una
--    scrittura del dispositivo non può mai essere rifiutata dalla propria
--    scrittura precedente.
-- ============================================================
do $$
declare
  v_rows integer;
  v_stored timestamptz;
begin
  select public.update_session_meta('sess-clamp-000001', 'nota dopo il publish',
                                    5::smallint, 'followers',
                                    now() + interval '365 days' + interval '1 second')
    into v_rows;
  if v_rows <> 1 then
    raise exception 'update_session_meta: attesa 1 riga dopo il clamp, ottenute %', v_rows;
  end if;
  if (select notes from public.sessions where id = 'sess-clamp-000001')
       is distinct from 'nota dopo il publish' then
    raise exception 'update_session_meta: la nota non è stata scritta';
  end if;
  select client_updated_at into v_stored from public.sessions where id = 'sess-clamp-000001';
  if v_stored > now() + interval '5 minutes' then
    raise exception 'update_session_meta: client_updated_at non clampato (%)', v_stored;
  end if;
  raise notice 'ok: 2 — la modifica successiva dello stesso dispositivo passa, e resta clampata';
end $$;

-- ============================================================
-- 2b. Perché la metà client è load-bearing: un dispositivo che mandasse il
--     proprio orologio nudo (qui `now()`, cioè corretto ma più indietro del
--     valore già memorizzato) verrebbe ancora rifiutato — il `least` clampa
--     verso il basso ma non alza mai un timestamp troppo vecchio. Il caso è
--     qui perché non si perda: se un giorno `_stampAfter` sparisse, questo
--     controllo resterebbe verde e il rilievo tornerebbe.
-- ============================================================
do $$
declare v_rows integer;
begin
  select public.update_session_meta('sess-clamp-000001', 'orologio nudo',
                                    null, 'private', now())
    into v_rows;
  if v_rows <> 0 then
    raise exception 'update_session_meta: attese 0 righe con un timestamp piu vecchio, ottenute %', v_rows;
  end if;
  if (select notes from public.sessions where id = 'sess-clamp-000001')
       is distinct from 'nota dopo il publish' then
    raise exception 'update_session_meta: una scrittura stantia ha sovrascritto la nota';
  end if;
  raise notice 'ok: 2b — un timestamp piu vecchio di quello memorizzato resta rifiutato';
end $$;

-- ============================================================
-- 3. Nessuna regressione sui valori plausibili: un client_updated_at nel
--    passato viene memorizzato tale e quale.
-- ============================================================
do $$
declare v_cua timestamptz;
begin
  perform public.publish_session(
    jsonb_build_object(
      'id', 'sess-clamp-000002',
      'user_id', 'd1d1d1d1-d1d1-4d1d-8d1d-d1d1d1d1d1d1',
      'sport', 'wing',
      'spot_id', null,
      'started_at', to_char(now() - interval '5 hours', 'YYYY-MM-DD"T"HH24:MI:SSOF'),
      'duration_s', 1800,
      'visibility', 'private',
      'notes', null, 'feeling', null, 'conditions', null,
      'published_at', to_char(now() - interval '4 hours', 'YYYY-MM-DD"T"HH24:MI:SSOF'),
      'client_updated_at', to_char(now() - interval '4 hours', 'YYYY-MM-DD"T"HH24:MI:SSOF')
    ),
    '{"metrics":{"v":1}}'::jsonb, '[]'::jsonb, array[]::text[]
  );
  select client_updated_at into v_cua from public.sessions where id = 'sess-clamp-000002';
  if v_cua > now() - interval '3 hours 59 minutes' then
    raise exception 'publish_session: client_updated_at nel passato alterato (%)', v_cua;
  end if;
  raise notice 'ok: 3 — un timestamp plausibile passa intatto';
end $$;

reset role;
rollback;

\echo 'SMOKE PUBLISH SESSION CLAMP: tutti i controlli superati.'
