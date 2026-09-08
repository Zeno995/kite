-- Smoke test per 20260906106000_social_moderation.sql (A84, N30, A113, N329).
-- tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_social_moderation.sql
--
-- Tutto in una transazione con rollback finale (convenzione E0.2). Il
-- `refresh materialized view` qui è quello NON concurrently: è l'unico
-- ammesso dentro un blocco di transazione esplicito, e serve per
-- fotografare la leaderboard senza aspettare il cron delle :17. Prende un
-- ACCESS EXCLUSIVE breve sulla matview, rilasciato dal rollback.
--
-- A83 (conteggi follow leggibili dal guest) non è qui: è già chiuso da
-- E8.5/E8.5b e verificato da anon in tool/sql/smoke_follows_privacy.sql
-- (`follow_counts`) e tool/sql/smoke_follow_lists.sql (`follow_counts_visible`,
-- la RPC da cui passa il client). Ripeterlo qui sarebbe una terza copia
-- dello stesso assert.

\set ON_ERROR_STOP on

begin;

-- ============================================================
-- Setup (ruolo postgres): 2 utenti, 1 spot, 1 sessione public con metriche.
-- I profili nascono dal trigger on_auth_user_created.
-- ============================================================
insert into auth.users (id, email) values
  ('a7a7a7a7-a7a7-4a7a-8a7a-a7a7a7a7a7a7', 'user-a-mod@smoke.test'),
  ('b7b7b7b7-b7b7-4b7b-8b7b-b7b7b7b7b7b7', 'user-b-mod@smoke.test');

insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('c7c7c7c7-c7c7-4c7c-8c7c-c7c7c7c7c7c7', 'Smoke Spot Mod', 45.4, 9.2, 'IT', 'community', 'smoke');

insert into public.sessions
  (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values
  ('smoke-mod-sess-0001', 'a7a7a7a7-a7a7-4a7a-8a7a-a7a7a7a7a7a7', 'kite',
   'c7c7c7c7-c7c7-4c7c-8c7c-c7c7c7c7c7c7', now(), 1800, 'public', now());

insert into public.session_metrics (session_id, max_jump_m, metrics)
values ('smoke-mod-sess-0001', 9.5, '{}'::jsonb);

-- ============================================================
-- A84 + N30: username. 'badminton_pro' passa, 'admin123' e
-- 'moderatore_kite' no.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a7a7a7a7-a7a7-4a7a-8a7a-a7a7a7a7a7a7","role":"authenticated"}', true);

update public.profiles set username = 'badminton_pro'
 where id = 'a7a7a7a7-a7a7-4a7a-8a7a-a7a7a7a7a7a7';

do $$
begin
  update public.profiles set username = 'admin123'
   where id = 'a7a7a7a7-a7a7-4a7a-8a7a-a7a7a7a7a7a7';
  raise exception 'username_clean: admin123 accettato';
exception when check_violation then null;
end $$;

do $$
begin
  update public.profiles set username = 'moderatore_kite'
   where id = 'a7a7a7a7-a7a7-4a7a-8a7a-a7a7a7a7a7a7';
  raise exception 'username_clean: moderatore_kite accettato (N30, lista solo EN)';
exception when check_violation then null;
end $$;

do $$
begin
  update public.profiles set username = 'kite_supporto'
   where id = 'a7a7a7a7-a7a7-4a7a-8a7a-a7a7a7a7a7a7';
  raise exception 'username_clean: kite_supporto accettato (token dopo underscore)';
exception when check_violation then null;
end $$;

-- Lo username valido è sopravvissuto a tutti i tentativi rifiutati.
do $$
declare v_username text;
begin
  select username::text into v_username from public.profiles
   where id = 'a7a7a7a7-a7a7-4a7a-8a7a-a7a7a7a7a7a7';
  if v_username is distinct from 'badminton_pro' then
    raise exception 'username atteso badminton_pro, trovato %', v_username;
  end if;
end $$;

reset role;

-- ============================================================
-- A84: commenti. 'great support from the crew' passa, l'insulto no.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"b7b7b7b7-b7b7-4b7b-8b7b-b7b7b7b7b7b7","role":"authenticated"}', true);

insert into public.comments (session_id, user_id, body) values
  ('smoke-mod-sess-0001', 'b7b7b7b7-b7b7-4b7b-8b7b-b7b7b7b7b7b7',
   'great support from the crew, admin del gruppo gentilissimo');

do $$
begin
  insert into public.comments (session_id, user_id, body) values
    ('smoke-mod-sess-0001', 'b7b7b7b7-b7b7-4b7b-8b7b-b7b7b7b7b7b7', 'sei un coglione');
  raise exception 'comments_clean: insulto accettato';
exception when check_violation then null;
end $$;

-- Confine di parola: la parola bannata dentro un'altra parola non conta.
insert into public.comments (session_id, user_id, body) values
  ('smoke-mod-sess-0001', 'b7b7b7b7-b7b7-4b7b-8b7b-b7b7b7b7b7b7', 'scoglionera di onde piccole');

reset role;

-- ============================================================
-- A113: la seconda segnalazione identica è un duplicato, non una riga nuova.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"b7b7b7b7-b7b7-4b7b-8b7b-b7b7b7b7b7b7","role":"authenticated"}', true);

insert into public.reports (reporter_id, target_kind, target_id, reason) values
  ('b7b7b7b7-b7b7-4b7b-8b7b-b7b7b7b7b7b7', 'profile',
   'a7a7a7a7-a7a7-4a7a-8a7a-a7a7a7a7a7a7', 'abuse');

do $$
begin
  insert into public.reports (reporter_id, target_kind, target_id, reason) values
    ('b7b7b7b7-b7b7-4b7b-8b7b-b7b7b7b7b7b7', 'profile',
     'a7a7a7a7-a7a7-4a7a-8a7a-a7a7a7a7a7a7', 'spam');
  raise exception 'reports_uniq: secondo report identico accettato';
exception when unique_violation then null;
end $$;

reset role;

-- ============================================================
-- N329: la leaderboard segue la visibilità corrente, non quella dell'ultimo
-- refresh.
-- ============================================================
refresh materialized view public.leaderboard_mv;

-- Prima il caso positivo: senza questo, le due asserzioni negative qui sotto
-- passerebbero anche con una funzione rotta che non restituisce mai nulla.
set local role anon;
select set_config('request.jwt.claims', '', true);
do $$
declare n int;
begin
  select count(*) into n from public.get_leaderboard('all', 'kite', 'max_jump_m', null, 500)
   where user_id = 'a7a7a7a7-a7a7-4a7a-8a7a-a7a7a7a7a7a7';
  if n <> 1 then
    raise exception 'get_leaderboard: sessione public assente dalla classifica (% righe)', n;
  end if;
end $$;
reset role;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a7a7a7a7-a7a7-4a7a-8a7a-a7a7a7a7a7a7","role":"authenticated"}', true);
do $$
declare n int;
begin
  select count(*) into n from public.get_my_rank('all', 'kite', 'max_jump_m', null);
  if n <> 1 then
    raise exception 'get_my_rank: rank assente per una sessione public (% righe)', n;
  end if;
end $$;
reset role;

-- La sessione torna privata: nessun refresh, la riga deve sparire subito.
update public.sessions set visibility = 'private' where id = 'smoke-mod-sess-0001';

set local role anon;
select set_config('request.jwt.claims', '', true);
do $$
declare n int;
begin
  select count(*) into n from public.get_leaderboard('all', 'kite', 'max_jump_m', null, 500)
   where user_id = 'a7a7a7a7-a7a7-4a7a-8a7a-a7a7a7a7a7a7';
  if n <> 0 then
    raise exception 'get_leaderboard: sessione tornata privata ancora in classifica (% righe)', n;
  end if;
end $$;
reset role;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a7a7a7a7-a7a7-4a7a-8a7a-a7a7a7a7a7a7","role":"authenticated"}', true);
do $$
declare n int;
begin
  select count(*) into n from public.get_my_rank('all', 'kite', 'max_jump_m', null);
  if n <> 0 then
    raise exception 'get_my_rank: rank ancora restituito per una sessione privata (% righe)', n;
  end if;
end $$;
reset role;

rollback;

\echo 'SMOKE SOCIAL MODERATION: tutti i controlli superati.'
