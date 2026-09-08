-- Smoke test per 20260828090000_integrity_hardening + 20260905090000_integrity_validate.
-- Gira come ruolo "postgres" via `tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_integrity_hardening.sql`.
-- Stessa tecnica di smoke_core_hardening.sql: transazione + rollback, utenti finti in
-- auth.users dentro la transazione, `set local role` + set_config per impersonare
-- authenticated, blocchi do/exception per i casi che DEVONO fallire.

\set ON_ERROR_STOP on

begin;

-- ============================================================
-- 0. N122 — la dichiarazione dei CHECK deve essere ri-eseguibile.
--    20260828090000 mescola due stili: `drop … if exists` per trigger e
--    policy (ri-eseguibile) e otto `alter table … add constraint` nudi
--    (Postgres non ha ADD CONSTRAINT IF NOT EXISTS), che alla seconda
--    esecuzione si fermano con 42710 lasciando policy e trigger alla
--    versione vecchia. Da qui in avanti la dichiarazione ri-eseguibile di
--    quei vincoli è 20260906102000: applicarla due volte di fila deve
--    essere un no-op. Gira come postgres, prima di ogni `set local role`.
-- ============================================================
\ir ../../supabase/migrations/20260906102000_session_metrics_checks_idempotent.sql
\ir ../../supabase/migrations/20260906102000_session_metrics_checks_idempotent.sql

-- ============================================================
-- 0b. Gli 8 CHECK di plausibilita' esistono e sono VALID.
--    E' il deliverable di 20260905090000_integrity_validate: i CHECK creati
--    NOT VALID da 20260828090000 sono gia' attivi su ogni INSERT, quindi i casi
--    1-3 qui sotto sarebbero verdi anche senza il VALIDATE. Solo questo blocco
--    fallisce se un giorno i vincoli tornano NOT VALID — inclusi i CHECK
--    appena ri-dichiarati dalla sezione 0, che 20260906102000 aggiunge
--    NOT VALID: se il loop avesse davvero dovuto aggiungerne uno, qui si
--    fermerebbe. L'assert è più largo degli 8 nomi (copre ogni CHECK di
--    session_metrics, `session_metrics_metrics_size` compreso).
-- ============================================================
do $$
declare
  attesi text[] := array[
    'session_metrics_distance_plausible',
    'session_metrics_max_speed_plausible',
    'session_metrics_avg_speed_plausible',
    'session_metrics_avg_le_max',
    'session_metrics_jump_count_plausible',
    'session_metrics_max_jump_plausible',
    'session_metrics_airtime_plausible',
    'session_metrics_foil_time_plausible'
  ];
  mancanti text;
  non_validi text;
begin
  select string_agg(nome, ', ' order by nome) into mancanti
    from unnest(attesi) as nome
   where not exists (
     select 1 from pg_constraint
      where conrelid = 'public.session_metrics'::regclass
        and contype = 'c'
        and conname = nome);
  if mancanti is not null then
    raise exception 'integrity_validate: CHECK mancanti su session_metrics: %', mancanti;
  end if;

  select string_agg(conname, ', ' order by conname) into non_validi
    from pg_constraint
   where conrelid = 'public.session_metrics'::regclass
     and contype = 'c'
     and not convalidated;
  if non_validi is not null then
    raise exception 'integrity_validate: CHECK ancora NOT VALID su session_metrics: %', non_validi;
  end if;
end $$;

-- ============================================================
-- Setup (ruolo postgres): utenti A, B e D + spot.
-- ============================================================
insert into auth.users (id, email) values
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'user-a-int@smoke.test'),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'user-b-int@smoke.test'),
  ('dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'user-d-int@smoke.test');

insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('cccccccc-cccc-4ccc-8ccc-cccccccccccc', 'Smoke Spot Integrity', 45.4, 9.2, 'IT', 'community', 'smoke');

-- Sessione "followers" di A.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","role":"authenticated"}', true);

insert into public.sessions
  (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values
  ('sess-int-a-0001', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'kite',
   'cccccccc-cccc-4ccc-8ccc-cccccccccccc', now(), 1200, 'followers', now());

-- ============================================================
-- 1. NaN su max_jump_m rifiutato (è il valore che schiaccia leaderboard_mv)
-- ============================================================
do $$
begin
  insert into public.session_metrics (session_id, max_jump_m, metrics)
  values ('sess-int-a-0001', 'NaN'::double precision, '{}'::jsonb);
  raise exception 'session_metrics_max_jump_plausible: NaN accettato';
exception when check_violation then
  null;
end $$;

-- 2. 999 kn rifiutato
do $$
begin
  insert into public.session_metrics (session_id, max_speed_kn, metrics)
  values ('sess-int-a-0001', 999, '{}'::jsonb);
  raise exception 'session_metrics_max_speed_plausible: 999 kn accettato';
exception when check_violation then
  null;
end $$;

-- 3. media > picco rifiutata
do $$
begin
  insert into public.session_metrics (session_id, avg_speed_kn, max_speed_kn, metrics)
  values ('sess-int-a-0001', 30, 20, '{}'::jsonb);
  raise exception 'session_metrics_avg_le_max: media 30 con picco 20 accettata';
exception when check_violation then
  null;
end $$;

-- 4. Valori plausibili accettati (il CHECK non deve bloccare l'uso normale)
insert into public.session_metrics
  (session_id, distance_m, max_speed_kn, avg_speed_kn, jump_count, max_jump_m, total_airtime_s, foil_time_s, metrics)
values
  ('sess-int-a-0001', 12000, 28.5, 16.2, 12, 9.4, 30.1, 0, '{}'::jsonb);

-- ============================================================
-- 4b. N102 — i cinque CHECK che la prima versione di questo smoke non
--     toccava mai. Ogni update deve essere rifiutato con check_violation.
--     Sono `update` e non `insert` perché la riga della sezione 4 ora
--     esiste: un secondo insert fallirebbe sulla PK e non proverebbe
--     nulla sul CHECK. E girano come postgres, non come authenticated:
--     session_metrics ha solo le policy di insert e select (le sessioni
--     sono immutabili dopo la pubblicazione), quindi un update sotto RLS
--     toccherebbe 0 righe e passerebbe senza sfiorare il vincolo.
-- ============================================================
reset role;

do $$
begin
  update public.session_metrics set distance_m = -1 where session_id = 'sess-int-a-0001';
  raise exception 'session_metrics_distance_plausible: distanza negativa accettata';
exception when check_violation then
  null;
end $$;

do $$
begin
  update public.session_metrics set avg_speed_kn = 120, max_speed_kn = 130
   where session_id = 'sess-int-a-0001';
  raise exception 'session_metrics_avg_speed_plausible: 120 kn di media accettati';
exception when check_violation then
  null;
end $$;

do $$
begin
  update public.session_metrics set jump_count = -3 where session_id = 'sess-int-a-0001';
  raise exception 'session_metrics_jump_count_plausible: jump_count negativo accettato';
exception when check_violation then
  null;
end $$;

do $$
begin
  update public.session_metrics set total_airtime_s = 90000 where session_id = 'sess-int-a-0001';
  raise exception 'session_metrics_airtime_plausible: airtime oltre le 24 h accettato';
exception when check_violation then
  null;
end $$;

do $$
begin
  update public.session_metrics set foil_time_s = 'NaN'::double precision
   where session_id = 'sess-int-a-0001';
  raise exception 'session_metrics_foil_time_plausible: NaN su foil_time_s accettato';
exception when check_violation then
  null;
end $$;

-- La riga plausibile è rimasta intatta: nessun update di cui sopra è passato.
do $$
declare v double precision;
begin
  select distance_m into v from public.session_metrics where session_id = 'sess-int-a-0001';
  if v is distinct from 12000 then
    raise exception 'session_metrics: distance_m attesa 12000 dopo i CHECK, trovata %', v;
  end if;
end $$;

-- Si torna al contesto che la sezione 5 si aspetta: authenticated come A.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","role":"authenticated"}', true);

-- ============================================================
-- 5. Il blocco recide la follow: B segue A, poi A blocca B.
-- ============================================================
select set_config('request.jwt.claims', '{"sub":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb","role":"authenticated"}', true);
insert into public.follows (follower_id, followee_id)
values ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');

select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","role":"authenticated"}', true);
insert into public.blocked_users (blocker_id, blocked_id)
values ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');

reset role;
do $$
begin
  if exists (select 1 from public.follows
              where follower_id = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
                and followee_id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa') then
    raise exception 'sever_follows_on_block: la follow B→A è sopravvissuta al blocco';
  end if;
end $$;

-- 6. B (bloccato) non può ricreare la follow: RLS with check → 42501
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb","role":"authenticated"}', true);
do $$
begin
  insert into public.follows (follower_id, followee_id)
  values ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
  raise exception 'follows_own: follow ricreata nonostante il blocco';
exception when insufficient_privilege then
  null;
end $$;

-- 7. B non vede la sessione "followers" di A
do $$
begin
  if exists (select 1 from public.sessions where id = 'sess-int-a-0001') then
    raise exception 'sessions_followers_select: sessione followers di A visibile al bloccato';
  end if;
end $$;

reset role;

-- ============================================================
-- 5b. A26 — il trigger recide la follow anche nella direzione opposta a
--     quella già provata (là era il bloccato a seguire il blocker: qui è
--     il blocker a seguire chi sta per bloccare).
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","role":"authenticated"}', true);

insert into public.follows (follower_id, followee_id)
values ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'dddddddd-dddd-4ddd-8ddd-dddddddddddd');

insert into public.blocked_users (blocker_id, blocked_id)
values ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'dddddddd-dddd-4ddd-8ddd-dddddddddddd');

reset role;
do $$
begin
  if exists (select 1 from public.follows
              where follower_id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
                and followee_id = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd') then
    raise exception 'sever_follows_on_block: la follow A→D è sopravvissuta al blocco di A su D';
  end if;
end $$;

-- ============================================================
-- 6b. A26 — il secondo ramo di follows_own: non è il followee ad avermi
--     bloccato (quello passa da is_blocked_by, sezione 6), sono io ad aver
--     bloccato lui. Anche questo insert deve dare 42501.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","role":"authenticated"}', true);

do $$
begin
  insert into public.follows (follower_id, followee_id)
  values ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'dddddddd-dddd-4ddd-8ddd-dddddddddddd');
  raise exception 'follows_own: A ha potuto seguire D che aveva appena bloccato';
exception when insufficient_privilege then
  null;
end $$;

reset role;

rollback;

\echo 'SMOKE INTEGRITY HARDENING: tutti i controlli superati.'
