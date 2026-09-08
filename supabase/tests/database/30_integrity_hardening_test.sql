-- pgTAP — promozione di `tool/sql/smoke_integrity_hardening.sql` (N102, N122).
--
-- Perché questo file esiste: gli 8 CHECK di plausibilità di
-- `session_metrics` e il trigger `blocked_users_sever_follows`
-- (20260828090000_integrity_hardening + 20260905090000_integrity_validate +
-- 20260906102000_session_metrics_checks_idempotent) erano coperti solo da
-- uno smoke `tool/sql/` eseguibile a mano. Qui la stessa sostanza gira in
-- CI (`supabase test db`, database vergine) e sul progetto reale
-- (`tool/db.sh test`), sempre in transazione chiusa da `rollback`.
--
-- Differenze deliberate rispetto allo smoke:
--   - lo smoke apre con due `\ir` della migration idempotente per provare
--     N122; `\ir` risolve rispetto alla directory dello script e in CI il
--     container di `supabase test db` monta solo `supabase/tests`, quindi
--     qui non è riproducibile. L'invariante osservabile di N122 —
--     «dopo un'applicazione completa esistono tutti e 8 i CHECK e nessuno
--     è NOT VALID» — è asserita ai punti 1 e 2, e il job CI `db` la valuta
--     dopo un `supabase db reset` che riapplica ogni migration da zero:
--     se la ri-dichiarazione guardata si rompesse, il reset fallirebbe;
--   - i cinque casi negativi che passano da un `update` girano come
--     postgres, dopo `reset role`, per lo stesso motivo documentato nel
--     brief e nello smoke: `session_metrics` non ha policy UPDATE, quindi
--     sotto RLS quegli update toccherebbero 0 righe e sarebbero verdi a
--     vuoto. Provano il VINCOLO, non il percorso RLS — che resta coperto
--     esplicitamente dall'asserzione 8.

begin;
create extension if not exists pgtap;
select plan(19);

-- ============================================================
-- 1-3. Vincoli e trigger dichiarati (N102, N122)
-- ============================================================
select is_empty(
  $$select nome from unnest(array[
      'session_metrics_distance_plausible',
      'session_metrics_max_speed_plausible',
      'session_metrics_avg_speed_plausible',
      'session_metrics_avg_le_max',
      'session_metrics_jump_count_plausible',
      'session_metrics_max_jump_plausible',
      'session_metrics_airtime_plausible',
      'session_metrics_foil_time_plausible'
    ]) as nome
    where not exists (
      select 1 from pg_constraint
       where conrelid = 'public.session_metrics'::regclass
         and contype = 'c' and conname = nome)$$,
  'gli 8 CHECK di plausibilità di session_metrics esistono tutti (N102/N122)'
);

select is_empty(
  $$select conname::text from pg_constraint
     where conrelid = 'public.session_metrics'::regclass
       and contype = 'c' and not convalidated$$,
  'nessun CHECK di session_metrics è rimasto NOT VALID (20260905090000)'
);

select has_trigger(
  'public', 'blocked_users', 'blocked_users_sever_follows',
  'il trigger che recide le follow al blocco è installato'
);

-- ============================================================
-- Setup: utenti A, B, D + spot + sessione "followers" di A.
-- ============================================================
insert into auth.users (id, email) values
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'pgtap-int-a@test.local'),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'pgtap-int-b@test.local'),
  ('dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'pgtap-int-d@test.local');

insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('cccccccc-cccc-4ccc-8ccc-cccccccccccc', 'pgTAP Spot Integrity', 45.4, 9.2,
        'IT', 'community', 'pgtap');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","role":"authenticated"}', true);

insert into public.sessions
  (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values
  ('pgtap-int-a-000001', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'kite',
   'cccccccc-cccc-4ccc-8ccc-cccccccccccc', now() - interval '1 hour', 1200, 'followers', now());

-- ============================================================
-- 4-7. I CHECK sull'INSERT, come authenticated (percorso reale del client)
-- ============================================================
select throws_ok(
  $$insert into public.session_metrics (session_id, max_jump_m, metrics)
    values ('pgtap-int-a-000001', 'NaN'::double precision, '{}'::jsonb)$$,
  '23514', null, 'NaN su max_jump_m rifiutato: è il valore che schiaccerebbe leaderboard_mv'
);

select throws_ok(
  $$insert into public.session_metrics (session_id, max_speed_kn, metrics)
    values ('pgtap-int-a-000001', 999, '{}'::jsonb)$$,
  '23514', null, '999 kn di picco rifiutati'
);

select throws_ok(
  $$insert into public.session_metrics (session_id, avg_speed_kn, max_speed_kn, metrics)
    values ('pgtap-int-a-000001', 30, 20, '{}'::jsonb)$$,
  '23514', null, 'media 30 kn con picco 20 kn rifiutata (session_metrics_avg_le_max)'
);

select lives_ok(
  $$insert into public.session_metrics
      (session_id, distance_m, max_speed_kn, avg_speed_kn, jump_count,
       max_jump_m, total_airtime_s, foil_time_s, metrics)
    values ('pgtap-int-a-000001', 12000, 28.5, 16.2, 12, 9.4, 30.1, 0, '{}'::jsonb)$$,
  'una riga di metriche plausibili passa: i CHECK non bloccano l''uso normale'
);

-- ============================================================
-- 8. Il percorso RLS, asserito e non lasciato implicito: session_metrics ha
--    solo metrics_own_write (INSERT) e metrics_visible (SELECT). Un update,
--    anche del proprietario, tocca 0 righe. È il motivo del reset role che
--    segue: senza, i cinque casi 9-13 sarebbero verdi a vuoto.
-- ============================================================
select results_eq(
  $$with u as (update public.session_metrics set distance_m = 12000
                where session_id = 'pgtap-int-a-000001' returning 1)
    select count(*)::bigint from u$$,
  $$values (0::bigint)$$,
  'nessuna policy UPDATE su session_metrics: 0 righe toccate anche dal proprietario'
);

reset role;

-- ============================================================
-- 9-13. I cinque CHECK che solo un UPDATE può raggiungere (la riga della
--       sezione 7 esiste già: un secondo insert morirebbe sulla PK).
--       Come postgres: qui si prova il vincolo, non la RLS.
-- ============================================================
select throws_ok(
  $$update public.session_metrics set distance_m = -1
     where session_id = 'pgtap-int-a-000001'$$,
  '23514', null, 'distanza negativa rifiutata'
);

select throws_ok(
  $$update public.session_metrics set avg_speed_kn = 120, max_speed_kn = 130
     where session_id = 'pgtap-int-a-000001'$$,
  '23514', null, '120 kn di media rifiutati'
);

select throws_ok(
  $$update public.session_metrics set jump_count = -3
     where session_id = 'pgtap-int-a-000001'$$,
  '23514', null, 'jump_count negativo rifiutato'
);

select throws_ok(
  $$update public.session_metrics set total_airtime_s = 90000
     where session_id = 'pgtap-int-a-000001'$$,
  '23514', null, 'airtime oltre le 24 h rifiutato'
);

select throws_ok(
  $$update public.session_metrics set foil_time_s = 'NaN'::double precision
     where session_id = 'pgtap-int-a-000001'$$,
  '23514', null, 'NaN su foil_time_s rifiutato'
);

select is(
  (select distance_m from public.session_metrics where session_id = 'pgtap-int-a-000001'),
  12000::double precision,
  'la riga plausibile è intatta: nessuno dei cinque update è passato'
);

-- ============================================================
-- 15-17. Il blocco recide la follow B→A e chiude la sessione "followers".
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb","role":"authenticated"}', true);
insert into public.follows (follower_id, followee_id)
values ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');

select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","role":"authenticated"}', true);
insert into public.blocked_users (blocker_id, blocked_id)
values ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');

reset role;
select is(
  (select count(*)::int from public.follows
    where follower_id = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
      and followee_id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
  0, 'sever_follows_on_block: la follow B→A non sopravvive al blocco'
);

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb","role":"authenticated"}', true);

select throws_ok(
  $$insert into public.follows (follower_id, followee_id)
    values ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa')$$,
  '42501', null, 'follows_own: il bloccato non ricrea la follow'
);

select is(
  (select count(*)::int from public.sessions where id = 'pgtap-int-a-000001'),
  0, 'sessions_followers_select: la sessione "followers" di A è invisibile al bloccato'
);

-- ============================================================
-- 18-19. A26 — direzione opposta: è il blocker a seguire chi blocca.
-- ============================================================
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","role":"authenticated"}', true);

insert into public.follows (follower_id, followee_id)
values ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'dddddddd-dddd-4ddd-8ddd-dddddddddddd');
insert into public.blocked_users (blocker_id, blocked_id)
values ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'dddddddd-dddd-4ddd-8ddd-dddddddddddd');

select throws_ok(
  $$insert into public.follows (follower_id, followee_id)
    values ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'dddddddd-dddd-4ddd-8ddd-dddddddddddd')$$,
  '42501', null, 'follows_own: A non può seguire D che ha appena bloccato'
);

reset role;

select is(
  (select count(*)::int from public.follows
    where follower_id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
      and followee_id = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd'),
  0, 'sever_follows_on_block: anche la follow A→D è recisa dal blocco di A su D'
);

select * from finish();
rollback;
