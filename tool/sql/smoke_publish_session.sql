-- Smoke per public.publish_session (migration 20260905120000 + 20260905140000).
--
-- Gira come ruolo "postgres" via
--   tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_publish_session.sql
--
-- Prima verificava solo il catalogo (pg_proc + has_function_privilege): la RPC,
-- cioè la metà server del task, non veniva MAI eseguita da nulla e `create
-- function` non valida i riferimenti di catalogo nel corpo plpgsql. Ora la
-- funzione viene chiamata davvero, con due utenti finti, dentro una
-- transazione che finisce in rollback — stessa tecnica di
-- smoke_integrity_hardening.sql: utenti in auth.users, `set local role
-- authenticated` + set_config('request.jwt.claims', …) per impersonare, blocchi
-- do/exception per i casi che DEVONO fallire.
--
-- Atteso: nessun output di errore, solo NOTICE "ok: …" e il ROLLBACK finale.

\set ON_ERROR_STOP on

begin;

-- ============================================================
-- 0. Catalogo: la funzione esiste, è security definer, anon non può eseguirla.
-- ============================================================
do $$
declare
  v_secdef boolean;
begin
  select p.prosecdef into v_secdef
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname = 'publish_session';
  if v_secdef is null then
    raise exception 'publish_session: funzione assente da public';
  end if;
  if not v_secdef then
    raise exception 'publish_session: NON security definer';
  end if;
  if has_function_privilege('anon', 'public.publish_session(jsonb,jsonb,jsonb,text[])', 'execute') then
    raise exception 'publish_session: anon può eseguirla';
  end if;
  if not has_function_privilege('authenticated', 'public.publish_session(jsonb,jsonb,jsonb,text[])', 'execute') then
    raise exception 'publish_session: authenticated NON può eseguirla';
  end if;
  raise notice 'ok: catalogo (security definer, anon=f, authenticated=t)';
end $$;

-- ============================================================
-- Setup (ruolo postgres): utenti A e B + spot.
-- ============================================================
insert into auth.users (id, email) values
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'user-a-pub@smoke.test'),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'user-b-pub@smoke.test');

insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('cccccccc-cccc-4ccc-8ccc-cccccccccccc', 'Smoke Spot Publish', 45.4, 9.2, 'IT', 'community', 'smoke');

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","role":"authenticated"}', true);

-- ============================================================
-- 1. A pubblica: una sola chiamata scrive sessione + metriche + gear + link
--    (N150) e risponde 'inserted' (N149).
-- ============================================================
do $$
declare
  v_res text;
  v_n integer;
begin
  v_res := public.publish_session(
    '{"id":"sess-pub-a-0001","user_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa",
      "sport":"kite","spot_id":"cccccccc-cccc-4ccc-8ccc-cccccccccccc",
      "started_at":"2026-08-01T10:00:00.000Z","duration_s":1200,"visibility":"public",
      "notes":null,"feeling":4,"conditions":null,"published_at":null,
      "client_updated_at":"2026-08-01T12:00:00.000Z"}'::jsonb,
    '{"metrics_version":2,"distance_m":12000,"max_speed_kn":28.5,"avg_speed_kn":16.2,
      "jump_count":3,"max_jump_m":9.4,"total_airtime_s":30.1,"foil_time_s":0,
      "metrics":{"v":2},"track_ref":"aaaaaaaa/sess-pub-a-0001.json.gz","track_version":1}'::jsonb,
    '[{"id":"gear-a-kite-90","kind":"kite","name":"North Reach 9.0","size_label":"9.0"}]'::jsonb,
    array['gear-a-kite-90']
  );
  if v_res is distinct from 'inserted' then
    raise exception 'publish_session: primo insert ha risposto % invece di inserted', v_res;
  end if;

  select count(*) into v_n from public.sessions
   where id = 'sess-pub-a-0001'
     and user_id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
     and sport = 'kite'
     and spot_id = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc'
     and duration_s = 1200
     and visibility = 'public'
     and feeling = 4
     and started_at = '2026-08-01T10:00:00Z'::timestamptz
     and client_updated_at = '2026-08-01T12:00:00Z'::timestamptz
     and published_at is not null;
  if v_n <> 1 then
    raise exception 'publish_session: riga sessions non scritta come atteso (n=%)', v_n;
  end if;

  select count(*) into v_n from public.session_metrics
   where session_id = 'sess-pub-a-0001'
     and metrics_version = 2
     and distance_m = 12000
     and max_speed_kn = 28.5
     and avg_speed_kn = 16.2
     and jump_count = 3
     and max_jump_m = 9.4
     and total_airtime_s = 30.1
     and foil_time_s = 0
     and metrics = '{"v":2}'::jsonb
     and track_ref = 'aaaaaaaa/sess-pub-a-0001.json.gz'
     and track_version = 1;
  if v_n <> 1 then
    raise exception 'publish_session: riga session_metrics non scritta come atteso (n=%)', v_n;
  end if;

  select count(*) into v_n from public.gear
   where id = 'gear-a-kite-90'
     and user_id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
     and kind = 'kite' and name = 'North Reach 9.0' and size_label = '9.0';
  if v_n <> 1 then
    raise exception 'publish_session: gear non scritto (n=%)', v_n;
  end if;

  select count(*) into v_n from public.session_gear
   where session_id = 'sess-pub-a-0001' and gear_id = 'gear-a-kite-90';
  if v_n <> 1 then
    raise exception 'publish_session: link session_gear mancante (n=%)', v_n;
  end if;
  raise notice 'ok: 1 — pubblicazione atomica (sessione+metriche+gear+link)';
end $$;

-- ============================================================
-- 2. Retry idempotente: stessa chiamata → 'exists', nessun duplicato, nessuna
--    sovrascrittura dei valori già pubblicati (immutabilità post-publish).
-- ============================================================
do $$
declare
  v_res text;
  v_n integer;
  v_dist double precision;
begin
  v_res := public.publish_session(
    '{"id":"sess-pub-a-0001","user_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa",
      "sport":"kite","spot_id":"cccccccc-cccc-4ccc-8ccc-cccccccccccc",
      "started_at":"2026-08-01T10:00:00.000Z","duration_s":9999,"visibility":"private",
      "notes":null,"feeling":1,"conditions":null,"published_at":null,
      "client_updated_at":"2026-08-01T13:00:00.000Z"}'::jsonb,
    '{"metrics_version":2,"distance_m":999,"max_speed_kn":1,"avg_speed_kn":1,
      "jump_count":0,"max_jump_m":null,"total_airtime_s":0,"foil_time_s":0,
      "metrics":{"v":2},"track_ref":"aaaaaaaa/sess-pub-a-0001.json.gz","track_version":1}'::jsonb,
    '[{"id":"gear-a-kite-90","kind":"kite","name":"North Reach 9.0","size_label":"9.0"}]'::jsonb,
    array['gear-a-kite-90']
  );
  if v_res is distinct from 'exists' then
    raise exception 'publish_session: retry ha risposto % invece di exists', v_res;
  end if;

  select duration_s into v_n from public.sessions where id = 'sess-pub-a-0001';
  if v_n <> 1200 then
    raise exception 'publish_session: retry ha sovrascritto duration_s (%)', v_n;
  end if;
  select distance_m into v_dist from public.session_metrics where session_id = 'sess-pub-a-0001';
  if v_dist <> 12000 then
    raise exception 'publish_session: retry ha sovrascritto distance_m (%)', v_dist;
  end if;
  select count(*) into v_n from public.session_gear where session_id = 'sess-pub-a-0001';
  if v_n <> 1 then
    raise exception 'publish_session: retry ha duplicato i link (n=%)', v_n;
  end if;
  raise notice 'ok: 2 — retry idempotente (exists, nessuna sovrascrittura)';
end $$;

-- ============================================================
-- 3. user_id nel payload diverso dal chiamante → 42501.
-- ============================================================
do $$
begin
  perform public.publish_session(
    '{"id":"sess-pub-x-0001","user_id":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb",
      "sport":"kite","spot_id":null,"started_at":"2026-08-01T10:00:00.000Z","duration_s":60,
      "visibility":"private","notes":null,"feeling":null,"conditions":null,
      "published_at":null,"client_updated_at":"2026-08-01T12:00:00.000Z"}'::jsonb,
    '{"metrics":{"v":1}}'::jsonb, '[]'::jsonb, array[]::text[]
  );
  raise exception 'publish_session: user_id di un altro utente accettato';
exception when insufficient_privilege then
  raise notice 'ok: 3 — user_id mismatch rifiutato (42501)';
end $$;

-- ============================================================
-- 4. B pubblica un id di sessione già di A → 42501, e nulla viene toccato.
-- ============================================================
select set_config('request.jwt.claims',
  '{"sub":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb","role":"authenticated"}', true);

do $$
declare
  v_owner uuid;
begin
  begin
    perform public.publish_session(
      '{"id":"sess-pub-a-0001","user_id":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb",
        "sport":"wing","spot_id":null,"started_at":"2026-08-02T10:00:00.000Z","duration_s":60,
        "visibility":"public","notes":null,"feeling":null,"conditions":null,
        "published_at":null,"client_updated_at":"2026-08-02T12:00:00.000Z"}'::jsonb,
      '{"metrics":{"v":1}}'::jsonb, '[]'::jsonb, array[]::text[]
    );
    raise exception 'publish_session: B ha pubblicato su un id di A';
  exception when insufficient_privilege then
    null;
  end;
  select user_id into v_owner from public.sessions where id = 'sess-pub-a-0001';
  if v_owner <> 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa' then
    raise exception 'publish_session: owner della sessione cambiato (%)', v_owner;
  end if;
  raise notice 'ok: 4 — id sessione di un altro utente rifiutato (42501)';
end $$;

-- ============================================================
-- 5. Rilievo 1 della review: un id gear già di A NON fa perdere i link in
--    silenzio — la RPC solleva P0001 e la sessione di B non viene pubblicata.
-- ============================================================
do $$
declare
  v_n integer;
begin
  begin
    perform public.publish_session(
      '{"id":"sess-pub-b-0001","user_id":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb",
        "sport":"kite","spot_id":null,"started_at":"2026-08-02T10:00:00.000Z","duration_s":600,
        "visibility":"public","notes":null,"feeling":null,"conditions":null,
        "published_at":null,"client_updated_at":"2026-08-02T12:00:00.000Z"}'::jsonb,
      '{"metrics":{"v":1}}'::jsonb,
      '[{"id":"gear-a-kite-90","kind":"kite","name":"North Reach 9.0","size_label":"9.0"}]'::jsonb,
      array['gear-a-kite-90']
    );
    raise exception 'publish_session: gear di un altro utente accettato in silenzio';
  exception when raise_exception then
    if sqlerrm like 'publish_session:%' then
      raise;
    end if;
  end;

  select count(*) into v_n from public.sessions where id = 'sess-pub-b-0001';
  if v_n <> 0 then
    raise exception 'publish_session: sessione di B pubblicata nonostante il gear altrui';
  end if;
  if exists (select 1 from public.gear where id = 'gear-a-kite-90'
              and user_id <> 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa') then
    raise exception 'publish_session: il gear di A ha cambiato proprietario';
  end if;
  raise notice 'ok: 5 — gear di un altro utente → P0001, niente perdita silenziosa';
end $$;

-- ============================================================
-- 6. Un id in p_gear_ids che non esiste a nome del chiamante è anch'esso un
--    errore (link altrimenti scartato in silenzio).
-- ============================================================
do $$
begin
  perform public.publish_session(
    '{"id":"sess-pub-b-0002","user_id":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb",
      "sport":"kite","spot_id":null,"started_at":"2026-08-02T10:00:00.000Z","duration_s":600,
      "visibility":"public","notes":null,"feeling":null,"conditions":null,
      "published_at":null,"client_updated_at":"2026-08-02T12:00:00.000Z"}'::jsonb,
    '{"metrics":{"v":1}}'::jsonb, '[]'::jsonb, array['gear-b-inesistente']
  );
  raise exception 'publish_session: gear_id sconosciuto accettato in silenzio';
exception when raise_exception then
  if sqlerrm like 'publish_session:%' then
    raise;
  end if;
  raise notice 'ok: 6 — gear_id sconosciuto → P0001';
end $$;

-- ============================================================
-- 7. B pubblica con il proprio gear: percorso normale, link presenti.
-- ============================================================
do $$
declare
  v_res text;
  v_n integer;
begin
  v_res := public.publish_session(
    '{"id":"sess-pub-b-0003","user_id":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb",
      "sport":"wing","spot_id":"cccccccc-cccc-4ccc-8ccc-cccccccccccc",
      "started_at":"2026-08-02T10:00:00.000Z","duration_s":600,"visibility":"public",
      "notes":"smoke","feeling":null,"conditions":null,"published_at":null,
      "client_updated_at":"2026-08-02T12:00:00.000Z"}'::jsonb,
    '{"metrics_version":1,"distance_m":800,"max_speed_kn":12,"avg_speed_kn":8,
      "jump_count":0,"max_jump_m":null,"total_airtime_s":0,"foil_time_s":null,
      "metrics":{"v":1},"track_ref":"bbbbbbbb/sess-pub-b-0003.json.gz","track_version":1}'::jsonb,
    '[{"id":"gear-b-wing-60","kind":"wing","name":"Duotone Slick 6.0","size_label":"6.0"},
      {"id":"gear-b-foil-1120","kind":"foil","name":"Armstrong HA 1120","size_label":"1120"}]'::jsonb,
    array['gear-b-wing-60','gear-b-foil-1120']
  );
  if v_res is distinct from 'inserted' then
    raise exception 'publish_session: B ha ricevuto % invece di inserted', v_res;
  end if;
  select count(*) into v_n from public.session_gear where session_id = 'sess-pub-b-0003';
  if v_n <> 2 then
    raise exception 'publish_session: link di B attesi 2, trovati %', v_n;
  end if;
  select count(*) into v_n from public.gear
   where user_id = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
  if v_n <> 2 then
    raise exception 'publish_session: gear di B attesi 2, trovati %', v_n;
  end if;
  raise notice 'ok: 7 — secondo utente, gear proprio: link scritti';
end $$;

-- ============================================================
-- 8. Senza sessione autenticata (anon, nessun claim) → 42501.
-- ============================================================
reset role;
set local role anon;
select set_config('request.jwt.claims', '', true);
do $$
begin
  perform public.publish_session(
    '{"id":"sess-pub-anon-01","user_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa",
      "sport":"kite","spot_id":null,"started_at":"2026-08-01T10:00:00.000Z","duration_s":60,
      "visibility":"private","notes":null,"feeling":null,"conditions":null,
      "published_at":null,"client_updated_at":"2026-08-01T12:00:00.000Z"}'::jsonb,
    '{"metrics":{"v":1}}'::jsonb, '[]'::jsonb, array[]::text[]
  );
  raise exception 'publish_session: eseguita senza autenticazione';
exception when insufficient_privilege then
  raise notice 'ok: 8 — senza auth rifiutata (42501, execute revocato ad anon)';
end $$;

reset role;
rollback;
