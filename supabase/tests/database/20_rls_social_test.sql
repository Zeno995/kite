-- pgTAP — moderazione, conteggi social, report, gruppi, leaderboard e
-- nearby_spots (N1, e regressione su A83/A84/N30/A113/A110/N329).

begin;
create extension if not exists pgtap;
select plan(18);

insert into auth.users (id, email) values
  ('55555555-5555-4555-8555-555555555555', 'pgtap-s1@test.local'),
  ('66666666-6666-4666-8666-666666666666', 'pgtap-s2@test.local');

insert into public.spots (id, name, lat, lon, country, source, attribution) values
  ('77777777-7777-4777-8777-777777777777', 'pgTAP Vicino', 45.4, 9.2, 'IT', 'community', 'pgtap'),
  ('88888888-8888-4888-8888-888888888888', 'pgTAP Lontano', 46.3, 9.2, 'IT', 'community', 'pgtap');

insert into public.sessions
  (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values
  ('pgtap-soc-public001', '55555555-5555-4555-8555-555555555555', 'kite',
   '77777777-7777-4777-8777-777777777777', now() - interval '1 hour', 1800, 'public', now());

insert into public.session_metrics (session_id, max_jump_m, metrics)
values ('pgtap-soc-public001', 7.25, '{}'::jsonb);

insert into public.follows (follower_id, followee_id) values
  ('66666666-6666-4666-8666-666666666666', '55555555-5555-4555-8555-555555555555');

-- ============================================================
-- A83: conteggi al guest, tabella follows comunque chiusa
-- ============================================================
-- `set_config('request.jwt.claims', …, true)` è transaction-local e `reset
-- role` NON lo azzera: senza questo clear una sezione «anon» eredita il
-- `sub` dell'utente impersonato prima e `auth.uid()` continua a rispondere,
-- così le asserzioni girerebbero sul percorso autenticato invece che su
-- quello del guest. Ogni sezione anon di questo file azzera le claim e lo
-- verifica con l'assert subito sotto.
select set_config('request.jwt.claims', '', true);
set local role anon;

select ok(auth.uid() is null, 'la sezione A83 gira davvero da guest (auth.uid() nullo)');

-- `integer`, non `bigint`: `follow_counts` esiste da E8.5
-- (20260906104000_follows_privacy_comments_realtime.sql) con
-- `returns table (followers integer, following integer)`, e E8.7 non l'ha
-- ricreata — `create or replace function` non può cambiare il tipo di
-- ritorno e un overload renderebbe la chiamata ambigua per PostgREST. Con
-- `1::bigint` questo results_eq fallirebbe per tipo, non per valore.
select results_eq(
  $$select followers, following from public.follow_counts('55555555-5555-4555-8555-555555555555')$$,
  $$values (1::integer, 0::integer)$$,
  'il guest legge i conteggi veri via follow_counts (A83)'
);

-- CASE, non un semplice count: se ad anon manca proprio il GRANT su
-- follows, la sottoquery alzerebbe 42501 invece di dire "0 righe".
select ok(
  case when has_table_privilege('anon', 'public.follows', 'select')
       then (select count(*) from public.follows) = 0
       else true end,
  'il grafo delle follow resta illeggibile ad anon'
);

reset role;

-- ============================================================
-- A84 + N30: username e commenti
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"55555555-5555-4555-8555-555555555555","role":"authenticated"}', true);

select lives_ok(
  $$update public.profiles set username = 'badminton_pro'
     where id = '55555555-5555-4555-8555-555555555555'$$,
  'uno username legittimo che contiene "admin" dentro una parola è ammesso (A84)'
);

select throws_ok(
  $$update public.profiles set username = 'admin123'
     where id = '55555555-5555-4555-8555-555555555555'$$,
  '23514', null, 'admin123 resta bloccato'
);

select throws_ok(
  $$update public.profiles set username = 'moderatore_kite'
     where id = '55555555-5555-4555-8555-555555555555'$$,
  '23514', null, 'la lista copre anche l''italiano (N30)'
);

select lives_ok(
  $$insert into public.comments (session_id, user_id, body)
    values ('pgtap-soc-public001', '55555555-5555-4555-8555-555555555555',
            'great support from the crew')$$,
  'un commento innocuo non è più "linguaggio non consentito" (A84)'
);

select throws_ok(
  $$insert into public.comments (session_id, user_id, body)
    values ('pgtap-soc-public001', '55555555-5555-4555-8555-555555555555', 'sei un coglione')$$,
  '23514', null, 'l''insulto resta bloccato'
);

-- ============================================================
-- A113: report deduplicati
-- ============================================================
select lives_ok(
  $$insert into public.reports (reporter_id, target_kind, target_id, reason)
    values ('55555555-5555-4555-8555-555555555555', 'profile',
            '66666666-6666-4666-8666-666666666666', 'abuse')$$,
  'la prima segnalazione entra'
);

select throws_ok(
  $$insert into public.reports (reporter_id, target_kind, target_id, reason)
    values ('55555555-5555-4555-8555-555555555555', 'profile',
            '66666666-6666-4666-8666-666666666666', 'spam')$$,
  '23505', null, 'la seconda segnalazione identica è un duplicato (A113)'
);

-- ============================================================
-- E8.2: un solo gruppo per spot anche a due chiamate
-- ============================================================
select ok(
  public.join_spot_group('77777777-7777-4777-8777-777777777777')
  = public.join_spot_group('77777777-7777-4777-8777-777777777777'),
  'join_spot_group è idempotente: due chiamate, lo stesso gruppo'
);

select is(
  (select count(*)::int from public.spot_groups
    where spot_id = '77777777-7777-4777-8777-777777777777'),
  1, 'un solo gruppo per spot (A27)'
);

reset role;

-- ============================================================
-- A110: nearby_spots rispetta il raggio
-- ============================================================
-- Clear obbligatorio: qui sopra la sezione A84/A113 ha impersonato
-- 55555555-… e `reset role` ha rimesso il ruolo, non le claim.
select set_config('request.jwt.claims', '', true);
set local role anon;

select ok(auth.uid() is null, 'la sezione A110 gira davvero da guest (auth.uid() nullo)');

select is(
  (select count(*)::int from public.nearby_spots(45.4, 9.2, 5000, 50)
    where id = '88888888-8888-4888-8888-888888888888'),
  0, 'uno spot a ~100 km non è "vicino" con raggio 5 km (A110)'
);

reset role;

-- ============================================================
-- N329: leaderboard sulla visibilità corrente
-- ============================================================
-- Seconda sessione public, ma del mese scorso: serve a distinguere un
-- ricontrollo di visibilità *nello scope della riga* da uno che guarda solo
-- «esiste ancora una public di questo sport» (20260908170000, round di fix 1
-- di E8.7). Senza di lei le asserzioni sotto passano anche con l'exists
-- rotto, perché non resterebbe nessuna public da trovare.
insert into public.sessions
  (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values
  ('pgtap-soc-public002', '55555555-5555-4555-8555-555555555555', 'kite',
   '77777777-7777-4777-8777-777777777777',
   date_trunc('month', now()) - interval '10 days', 1800, 'public', now());
insert into public.session_metrics (session_id, max_jump_m, metrics)
values ('pgtap-soc-public002', 3.0, '{}'::jsonb);

refresh materialized view public.leaderboard_mv;
update public.sessions set visibility = 'private' where id = 'pgtap-soc-public001';

-- Clear obbligatorio, come sopra: `get_leaderboard` filtra `blocked_users`
-- su `auth.uid()`, quindi con le claim residue queste tre asserzioni
-- proverebbero il percorso autenticato e una regressione che colpisse solo
-- il guest passerebbe verde.
select set_config('request.jwt.claims', '', true);
set local role anon;

select ok(auth.uid() is null, 'la sezione N329 gira davvero da guest (auth.uid() nullo)');

select is(
  (select count(*)::int from public.get_leaderboard('week', 'kite', 'max_jump_m', null, 500)
    where user_id = '55555555-5555-4555-8555-555555555555'),
  0, 'la sessione tornata privata sparisce subito dalla classifica week (N329)'
);

select is(
  (select count(*)::int from public.get_leaderboard('month', 'kite', 'max_jump_m', null, 500)
    where user_id = '55555555-5555-4555-8555-555555555555'),
  0, 'la sessione tornata privata sparisce subito dalla classifica month (N329)'
);

-- 'all': la riga resta, ed è corretto — l'utente ha ancora una sessione
-- public in quello scope. Resta stale solo il *valore* fino al refresh
-- (residuo dichiarato, docs/notes/fase1b-vincoli-da-review.md:50).
select is(
  (select count(*)::int from public.get_leaderboard('all', 'kite', 'max_jump_m', null, 500)
    where user_id = '55555555-5555-4555-8555-555555555555'),
  1, 'con una public superstite la riga all resta (residuo dichiarato di N329)'
);

reset role;

select * from finish();
rollback;
