-- Smoke test per 20260906150000_sessions_integrity.sql.
-- tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_sessions_integrity.sql
--
-- Stessa tecnica di tool/sql/smoke_integrity_hardening.sql: transazione +
-- rollback sul DB live, utente finto dentro la transazione, `set local role`
-- + set_config per impersonare authenticated, blocchi do/exception per i
-- casi che DEVONO fallire.
--
-- Nota sul tempo: dentro una transazione `now()` è costante (istante di
-- inizio), quindi i confronti fra i client_updated_at scritti qui sotto sono
-- deterministici.

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1', 'user-a-sess@smoke.test');

insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('c1c1c1c1-c1c1-4c1c-8c1c-c1c1c1c1c1c1', 'Smoke Spot Sessions', 45.4, 9.2, 'IT', 'community', 'smoke');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1","role":"authenticated"}', true);

-- 1. Sessione datata nel futuro: rifiutata.
do $$
begin
  insert into public.sessions (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
  values ('sess-fut-0000001', 'a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1', 'kite',
          'c1c1c1c1-c1c1-4c1c-8c1c-c1c1c1c1c1c1', timestamptz '2099-01-01', 1200, 'public', now());
  raise exception 'sessions_started_at_plausible: sessione 2099 accettata';
exception when check_violation then null;
end $$;

-- 2. Durata oltre le 24 h: rifiutata.
do $$
begin
  insert into public.sessions (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
  values ('sess-dur-0000001', 'a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1', 'kite',
          'c1c1c1c1-c1c1-4c1c-8c1c-c1c1c1c1c1c1', now() - interval '2 hours', 99999999, 'public', now());
  raise exception 'sessions_duration_plausible: 99999999 s accettati';
exception when check_violation then null;
end $$;

-- 3. conditions oltre 2 KB: rifiutata.
do $$
begin
  insert into public.sessions (id, user_id, sport, spot_id, started_at, duration_s, visibility, conditions, client_updated_at)
  values ('sess-cnd-0000001', 'a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1', 'kite',
          'c1c1c1c1-c1c1-4c1c-8c1c-c1c1c1c1c1c1', now() - interval '2 hours', 3600, 'public',
          jsonb_build_object('blob', repeat('x', 4000)), now());
  raise exception 'sessions_conditions_size: blob da 4 KB accettato';
exception when check_violation then null;
end $$;

-- 4. Sessione plausibile con conditions reali: accettata.
insert into public.sessions (id, user_id, sport, spot_id, started_at, duration_s, visibility, conditions, client_updated_at)
values ('sess-ok-00000001', 'a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1', 'kite',
        'c1c1c1c1-c1c1-4c1c-8c1c-c1c1c1c1c1c1', now() - interval '2 hours', 3600, 'public',
        '{"v":1,"source":"open-meteo","wind_kt":18,"gust_kt":24,"dir_deg":135}'::jsonb,
        now() - interval '2 hours');

-- 5. metrics jsonb oltre 64 KB: rifiutato.
do $$
begin
  insert into public.session_metrics (session_id, metrics)
  values ('sess-ok-00000001', jsonb_build_object('blob', repeat('y', 70000)));
  raise exception 'session_metrics_metrics_size: blob da 70 KB accettato';
exception when check_violation then null;
end $$;

insert into public.session_metrics (session_id, max_jump_m, metrics)
values ('sess-ok-00000001', 8.2, '{"v":1}'::jsonb);

-- ============================================================
-- update_session_meta, firma storica a 5 argomenti (build TestFlight).
-- ============================================================

-- 6. Restituisce 1 e clampa un client_updated_at futuro.
do $$
declare
  v_rows integer;
  v_stored timestamptz;
begin
  select public.update_session_meta('sess-ok-00000001', 'nota', 4::smallint, 'followers',
                                    now() + interval '400 days')
    into v_rows;
  if v_rows <> 1 then raise exception 'update_session_meta/5: attese 1 riga, ottenute %', v_rows; end if;
  select client_updated_at into v_stored from public.sessions where id = 'sess-ok-00000001';
  if v_stored > now() + interval '10 minutes' then
    raise exception 'update_session_meta/5: client_updated_at non clampato (%)', v_stored;
  end if;
end $$;

-- 7. Una seconda chiamata con timestamp più vecchio non aggiorna nulla e lo dice.
do $$
declare v_rows integer;
begin
  select public.update_session_meta('sess-ok-00000001', 'vecchia', null, 'private',
                                    now() - interval '1 day')
    into v_rows;
  if v_rows <> 0 then raise exception 'update_session_meta/5: LWW non ha rifiutato (righe %)', v_rows; end if;
  if (select visibility from public.sessions where id = 'sess-ok-00000001') <> 'followers' then
    raise exception 'update_session_meta/5: visibilità sovrascritta da una scrittura stantia';
  end if;
end $$;

-- 8. Visibilità fuori dominio: errore esplicito, non un no-op silenzioso.
do $$
begin
  perform public.update_session_meta('sess-ok-00000001', null, null, 'pubblica', now());
  raise exception 'update_session_meta/5: visibilità "pubblica" accettata';
exception when invalid_parameter_value then null;
end $$;

-- ============================================================
-- update_session_meta, firma a 7 argomenti — quella che l'app chiama
-- (porta anche spot_id e conditions).
-- ============================================================

-- 9. Restituisce 1, scrive spot e condizioni, clampa il clock futuro.
do $$
declare
  v_rows integer;
  v_stored timestamptz;
begin
  select public.update_session_meta('sess-ok-00000001', 'nota 7', 3::smallint, 'public',
                                    'c1c1c1c1-c1c1-4c1c-8c1c-c1c1c1c1c1c1',
                                    '{"v":1,"source":"open-meteo","wind_kt":20}'::jsonb,
                                    now() + interval '400 days')
    into v_rows;
  if v_rows <> 1 then raise exception 'update_session_meta/7: attese 1 riga, ottenute %', v_rows; end if;
  select client_updated_at into v_stored from public.sessions where id = 'sess-ok-00000001';
  if v_stored > now() + interval '10 minutes' then
    raise exception 'update_session_meta/7: client_updated_at non clampato (%)', v_stored;
  end if;
  if (select conditions->>'wind_kt' from public.sessions where id = 'sess-ok-00000001') <> '20' then
    raise exception 'update_session_meta/7: conditions non scritte';
  end if;
end $$;

-- 10. Scrittura stantia: 0 righe, e niente sovrascrittura di spot/condizioni.
do $$
declare v_rows integer;
begin
  select public.update_session_meta('sess-ok-00000001', null, null, 'private', null, null,
                                    now() - interval '1 day')
    into v_rows;
  if v_rows <> 0 then raise exception 'update_session_meta/7: LWW non ha rifiutato (righe %)', v_rows; end if;
  if (select visibility from public.sessions where id = 'sess-ok-00000001') <> 'public' then
    raise exception 'update_session_meta/7: visibilità sovrascritta da una scrittura stantia';
  end if;
  if (select conditions from public.sessions where id = 'sess-ok-00000001') is null then
    raise exception 'update_session_meta/7: condizioni azzerate da una scrittura stantia';
  end if;
end $$;

-- 11. Visibilità fuori dominio anche qui.
do $$
begin
  perform public.update_session_meta('sess-ok-00000001', null, null, 'pubblica', null, null, now());
  raise exception 'update_session_meta/7: visibilità "pubblica" accettata';
exception when invalid_parameter_value then null;
end $$;

-- 12. La rilettura di controllo del client dopo un rifiuto della LWW
--     (`SyncApi.fetchSessionMeta`, review E8.1 round 1): un semplice select
--     sulle colonne dei metadati, che la policy `sessions_select_own` deve
--     lasciar passare sulla propria sessione anche quando è `private`.
--     Senza questa lettura il client non può distinguere "il server ha un
--     valore clampato mio" da "un altro dispositivo ha scritto dopo di me",
--     e le due cause si curano in modi opposti.
--     La visibilità si cambia solo via RPC: su `sessions` non esiste (ed è
--     voluto) alcuna policy di UPDATE, quindi un update diretto sarebbe un
--     no-op silenzioso e il controllo qui sotto girerebbe a vuoto.
do $$
declare
  v_rows integer;
  v_vis text;
  v_ts timestamptz;
begin
  select public.update_session_meta('sess-ok-00000001', null, null, 'private', null, null,
                                    now() + interval '1 hour')
    into v_rows;
  if v_rows <> 1 then raise exception 'update_session_meta/7: passaggio a private rifiutato'; end if;

  select visibility, client_updated_at into v_vis, v_ts
    from public.sessions where id = 'sess-ok-00000001';
  if v_vis <> 'private' or v_ts is null then
    raise exception 'fetchSessionMeta: la propria sessione privata non è leggibile (vis %, ts %)', v_vis, v_ts;
  end if;
end $$;

-- 13. E la stessa lettura, fatta da un altro utente, non torna nulla.
do $$
declare v_count integer;
begin
  perform set_config('request.jwt.claims',
                     '{"sub":"b2b2b2b2-b2b2-4b2b-8b2b-b2b2b2b2b2b2","role":"authenticated"}', true);
  select count(*) into v_count from public.sessions where id = 'sess-ok-00000001';
  if v_count <> 0 then
    raise exception 'fetchSessionMeta: sessione privata altrui visibile (righe %)', v_count;
  end if;
  perform set_config('request.jwt.claims',
                     '{"sub":"a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1","role":"authenticated"}', true);
end $$;

reset role;
rollback;

\echo 'SMOKE SESSIONS INTEGRITY: tutti i controlli superati.'
