-- Smoke test per la migration <ts>_social.sql.
-- Gira come ruolo "postgres" via `tool/db.sh psql -f tool/sql/smoke_social.sql`.
-- Tecnica identica a smoke_core.sql: transazione+rollback, utenti finti in
-- auth.users dentro la transazione, `set local role` + `set_config(
-- 'request.jwt.claims', ...)` per impersonare authenticated/anon, blocchi
-- do/exception per i casi che DEVONO fallire (RLS -> insufficient_privilege
-- 42501, CHECK -> check_violation 23514). I blocchi do $$ ... $$ senza
-- gestione d'eccezione sono semplici assert: se `raise exception` scatta,
-- \set ON_ERROR_STOP fa uscire psql con exit code != 0.

\set ON_ERROR_STOP on

begin;

-- ============================================================
-- Setup (ruolo postgres): 3 utenti finti + spot + sessioni.
-- ============================================================
insert into auth.users (id, email) values
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'user-a-social@smoke.test'),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'user-b-social@smoke.test'),
  ('cccccccc-cccc-cccc-cccc-cccccccccccc', 'user-c-social@smoke.test');

insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('dddddddd-dddd-dddd-dddd-dddddddddddd', 'Smoke Spot Social', 45.4, 9.2, 'IT', 'community', 'smoke');

-- Sessione di B, visibility='followers' (test follow/unfollow).
insert into public.sessions
  (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values
  ('sess-followers-b0001', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'kite',
   'dddddddd-dddd-dddd-dddd-dddddddddddd', now(), 1200, 'followers', now());

-- Sessione pubblica di C (test commenti/blocked/reactions/reports).
insert into public.sessions
  (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values
  ('sess-public-blocktst', 'cccccccc-cccc-cccc-cccc-cccccccccccc', 'wing',
   'dddddddd-dddd-dddd-dddd-dddddddddddd', now(), 1800, 'public', now());

-- Sessione privata di A (test propagazione RLS di sessions nella exists() di reactions).
insert into public.sessions
  (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values
  ('sess-private-noreact', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'kite',
   'dddddddd-dddd-dddd-dddd-dddddddddddd', now(), 600, 'private', now());

-- ============================================================
-- FOLLOW / UNFOLLOW + visibilita' sessioni 'followers'
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","role":"authenticated"}', true);

-- self-follow: deve fallire per CHECK (follower_id <> followee_id).
do $$
begin
  insert into public.follows (follower_id, followee_id) values
    ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa');
  raise exception 'follows self-follow: avrebbe dovuto fallire per CHECK ma e'' passato';
exception
  when check_violation then
    raise notice 'OK: self-follow bloccato da CHECK (check_violation)';
end $$;

-- A segue B: deve riuscire.
insert into public.follows (follower_id, followee_id) values
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb');

-- A (follower) ora vede la sessione 'followers' di B.
do $$
declare n int;
begin
  select count(*) into n from public.sessions where id = 'sess-followers-b0001';
  if n <> 1 then
    raise exception 'follower A SELECT sessione followers di B: attesa 1 riga, trovate %', n;
  end if;
end $$;

reset role;

-- C (non-follower di B) NON vede la sessione 'followers'.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"cccccccc-cccc-cccc-cccc-cccccccccccc","role":"authenticated"}', true);

do $$
declare n int;
begin
  select count(*) into n from public.sessions where id = 'sess-followers-b0001';
  if n <> 0 then
    raise exception 'non-follower C SELECT sessione followers di B: attese 0 righe, trovate %', n;
  end if;
end $$;

reset role;

-- anon NON vede la sessione 'followers' (policy e'' "to authenticated" soltanto).
set local role anon;

do $$
declare n int;
begin
  select count(*) into n from public.sessions where id = 'sess-followers-b0001';
  if n <> 0 then
    raise exception 'anon SELECT sessione followers di B: attese 0 righe, trovate %', n;
  end if;
end $$;

reset role;

-- A si unfollow: la sessione torna invisibile ad A.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","role":"authenticated"}', true);

delete from public.follows
 where follower_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
   and followee_id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';

do $$
declare n int;
begin
  select count(*) into n from public.follows
   where follower_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
     and followee_id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';
  if n <> 0 then
    raise exception 'unfollow: riga follows ancora presente dopo delete';
  end if;

  select count(*) into n from public.sessions where id = 'sess-followers-b0001';
  if n <> 0 then
    raise exception 'A dopo unfollow: sessione followers di B ancora visibile, attese 0 righe, trovate %', n;
  end if;
end $$;

reset role;

-- ============================================================
-- COMMENTI: parola bannata -> CHECK violation; commento pulito -> ok.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb","role":"authenticated"}', true);

do $$
begin
  insert into public.comments (session_id, user_id, body) values
    ('sess-public-blocktst', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'scrivi all''admin per aiuto');
  raise exception 'comments_clean: parola bannata avrebbe dovuto fallire per CHECK ma e'' passato';
exception
  when check_violation then
    raise notice 'OK: comments_clean bloccato da CHECK (check_violation)';
end $$;

-- Commento pulito di B sulla sessione pubblica di C: deve riuscire (riusato nel test blocked).
insert into public.comments (id, session_id, user_id, body) values
  ('11111111-2222-3333-4444-555555555555', 'sess-public-blocktst',
   'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'bella sessione!');

reset role;

-- ============================================================
-- BLOCKED: A blocca B -> A non vede piu'' i commenti di B; C li vede ancora.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","role":"authenticated"}', true);

insert into public.blocked_users (blocker_id, blocked_id) values
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb');

do $$
declare n int;
begin
  select count(*) into n from public.comments where id = '11111111-2222-3333-4444-555555555555';
  if n <> 0 then
    raise exception 'A dopo aver bloccato B: commento di B ancora visibile, attese 0 righe, trovate %', n;
  end if;
end $$;

reset role;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"cccccccc-cccc-cccc-cccc-cccccccccccc","role":"authenticated"}', true);

do $$
declare n int;
begin
  select count(*) into n from public.comments where id = '11111111-2222-3333-4444-555555555555';
  if n <> 1 then
    raise exception 'C (non ha bloccato B): commento di B atteso visibile, trovate %', n;
  end if;
end $$;

reset role;

-- ============================================================
-- REACTIONS: insert propria ok, insert per un altro utente nega,
-- e propagazione RLS di sessions nella exists() (sessione privata invisibile).
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"cccccccc-cccc-cccc-cccc-cccccccccccc","role":"authenticated"}', true);

insert into public.reactions (session_id, user_id) values
  ('sess-public-blocktst', 'cccccccc-cccc-cccc-cccc-cccccccccccc');

do $$
begin
  insert into public.reactions (session_id, user_id) values
    ('sess-public-blocktst', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb');
  raise exception 'reactions_own: insert per conto di un altro utente avrebbe dovuto fallire ma e'' passato';
exception
  when insufficient_privilege then
    raise notice 'OK: reactions_own bloccato da RLS (insufficient_privilege)';
end $$;

reset role;

-- A reagisce sulla propria sessione privata (proprietario, la vede via sessions_own).
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","role":"authenticated"}', true);

insert into public.reactions (session_id, user_id) values
  ('sess-private-noreact', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa');

reset role;

-- B non vede quella reaction: la sessione privata resta invisibile dentro la
-- exists() della policy reactions_select (propagazione RLS confermata).
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb","role":"authenticated"}', true);

do $$
declare n int;
begin
  select count(*) into n from public.reactions where session_id = 'sess-private-noreact';
  if n <> 0 then
    raise exception 'reactions su sessione privata altrui: propagazione RLS fallita, attese 0 righe, trovate %', n;
  end if;
end $$;

reset role;

-- ============================================================
-- REPORTS: insert-only, select nega (anche per il reporter stesso).
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","role":"authenticated"}', true);

insert into public.reports (reporter_id, target_kind, target_id, reason) values
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'comment', '11111111-2222-3333-4444-555555555555', 'spam');

do $$
declare n int;
begin
  select count(*) into n from public.reports where reporter_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
  if n <> 0 then
    raise exception 'reports: select del reporter avrebbe dovuto restituire 0 righe (nessuna select policy), trovate %', n;
  end if;
end $$;

reset role;

-- ============================================================
-- GROUPS: create + join.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","role":"authenticated"}', true);

insert into public.spot_groups (id, spot_id, name, created_by) values
  ('66666666-6666-6666-6666-666666666666', 'dddddddd-dddd-dddd-dddd-dddddddddddd',
   'Smoke Group', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa');

-- A si aggiunge come 'member' (default): dopo l'hardening (fix round 1,
-- finding 1) members_join vincola role = 'member', l'auto-promozione ad
-- admin del creatore non e'' piu'' permessa via client autenticato — vedi
-- smoke_social_hardening.sql per il caso negativo esplicito e la nota sulla
-- RPC dedicata prevista in T12.
insert into public.group_members (group_id, user_id) values
  ('66666666-6666-6666-6666-666666666666', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa');

reset role;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"cccccccc-cccc-cccc-cccc-cccccccccccc","role":"authenticated"}', true);

insert into public.group_members (group_id, user_id) values
  ('66666666-6666-6666-6666-666666666666', 'cccccccc-cccc-cccc-cccc-cccccccccccc');

do $$
declare n int;
begin
  select count(*) into n from public.group_members where group_id = '66666666-6666-6666-6666-666666666666';
  if n <> 2 then
    raise exception 'group_members: attesi 2 membri, trovati %', n;
  end if;
end $$;

reset role;

-- ============================================================
-- BANNED_WORDS: select sempre negata (deny-all; contains_banned_word
-- e'' security definer e bypassa la RLS internamente).
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","role":"authenticated"}', true);

do $$
declare n int;
begin
  select count(*) into n from public.banned_words;
  if n <> 0 then
    raise exception 'banned_words: select avrebbe dovuto restituire 0 righe (policy using(false)), trovate %', n;
  end if;
end $$;

reset role;

-- ============================================================
-- PROFILES: username_clean CHECK (parola bannata nello username).
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","role":"authenticated"}', true);

do $$
begin
  update public.profiles set username = 'admin123' where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
  raise exception 'username_clean: username con parola bannata avrebbe dovuto fallire per CHECK ma e'' passato';
exception
  when check_violation then
    raise notice 'OK: username_clean bloccato da CHECK (check_violation)';
end $$;

reset role;

rollback;

\echo 'SMOKE SOCIAL: tutti i controlli superati.'
