-- Smoke test per 20260828090000_integrity_hardening + 20260905090000_integrity_validate.
-- Gira come ruolo "postgres" via `tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_integrity_hardening.sql`.
-- Stessa tecnica di smoke_core_hardening.sql: transazione + rollback, utenti finti in
-- auth.users dentro la transazione, `set local role` + set_config per impersonare
-- authenticated, blocchi do/exception per i casi che DEVONO fallire.

\set ON_ERROR_STOP on

begin;

-- ============================================================
-- 0. Gli 8 CHECK di plausibilita' esistono e sono VALID.
--    E' il deliverable di 20260905090000_integrity_validate: i CHECK creati
--    NOT VALID da 20260828090000 sono gia' attivi su ogni INSERT, quindi i casi
--    1-3 qui sotto sarebbero verdi anche senza il VALIDATE. Solo questo blocco
--    fallisce se un giorno i vincoli tornano NOT VALID.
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
-- Setup (ruolo postgres): utenti A e B + spot.
-- ============================================================
insert into auth.users (id, email) values
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'user-a-int@smoke.test'),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'user-b-int@smoke.test');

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
rollback;
