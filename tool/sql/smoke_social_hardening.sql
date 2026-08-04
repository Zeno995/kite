-- Smoke test per la migration 20260804120041_social_hardening.sql.
-- Gira come ruolo "postgres" via `tool/db.sh psql -f tool/sql/smoke_social_hardening.sql`.
-- Stessa tecnica di smoke_core.sql/smoke_social.sql: transazione+rollback,
-- utenti finti in auth.users dentro la transazione, `set local role` +
-- `set_config('request.jwt.claims', ...)` per impersonare
-- authenticated/anon, blocchi do/exception per i casi che DEVONO fallire
-- (RLS -> insufficient_privilege 42501, permessi funzione -> anch'essa
-- insufficient_privilege 42501).

\set ON_ERROR_STOP on

begin;

-- ============================================================
-- Setup (ruolo postgres): 3 utenti finti + spot + sessioni pubbliche.
-- ============================================================
insert into auth.users (id, email) values
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'user-a-hard@smoke.test'),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'user-b-hard@smoke.test'),
  ('cccccccc-cccc-cccc-cccc-cccccccccccc', 'user-c-hard@smoke.test');

insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('dddddddd-dddd-dddd-dddd-dddddddddddd', 'Smoke Spot Hardening', 45.4, 9.2, 'IT', 'community', 'smoke');

-- Sessione pubblica di A (bersaglio del blocco: A blocchera'' B).
insert into public.sessions
  (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values
  ('sess-a-public-hard01', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'kite',
   'dddddddd-dddd-dddd-dddd-dddddddddddd', now(), 1200, 'public', now());

-- Sessione pubblica di C (terzo, nessun blocco coinvolto).
insert into public.sessions
  (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values
  ('sess-c-public-hard01', 'cccccccc-cccc-cccc-cccc-cccccccccccc', 'wing',
   'dddddddd-dddd-dddd-dddd-dddddddddddd', now(), 1500, 'public', now());

-- Gruppo di A (per il test privilege-escalation su group_members).
insert into public.spot_groups (id, spot_id, name, created_by) values
  ('eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee', 'dddddddd-dddd-dddd-dddd-dddddddddddd',
   'Hardening Group', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa');

-- ============================================================
-- FINDING 1 — members_join non deve piu'' permettere auto-promozione admin.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"cccccccc-cccc-cccc-cccc-cccccccccccc","role":"authenticated"}', true);

-- C prova a unirsi come 'admin': deve fallire per RLS (with check role = 'member').
do $$
begin
  insert into public.group_members (group_id, user_id, role) values
    ('eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee', 'cccccccc-cccc-cccc-cccc-cccccccccccc', 'admin');
  raise exception 'members_join: insert con role=admin avrebbe dovuto fallire per RLS ma e'' passato';
exception
  when insufficient_privilege then
    raise notice 'OK: members_join blocca role=admin (insufficient_privilege)';
end $$;

-- C si unisce come 'member' (default): deve riuscire.
insert into public.group_members (group_id, user_id) values
  ('eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee', 'cccccccc-cccc-cccc-cccc-cccccccccccc');

do $$
declare v_role text;
begin
  select role into v_role from public.group_members
   where group_id = 'eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee'
     and user_id = 'cccccccc-cccc-cccc-cccc-cccccccccccc';
  if v_role is distinct from 'member' then
    raise exception 'members_join: role atteso member, trovato %', v_role;
  end if;
end $$;

reset role;

-- ============================================================
-- FINDING 2 — block-bypass: bloccato non puo'' piu'' commentare/reagire
-- sulle sessioni del blocker, ma resta libero su sessioni di terzi.
-- ============================================================
-- A blocca B.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","role":"authenticated"}', true);

insert into public.blocked_users (blocker_id, blocked_id) values
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb');

reset role;

-- B come bloccato: commento sulla sessione pubblica di A deve fallire.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb","role":"authenticated"}', true);

do $$
begin
  insert into public.comments (session_id, user_id, body) values
    ('sess-a-public-hard01', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'commento da bloccato');
  raise exception 'comments_own: B bloccato da A avrebbe dovuto fallire a commentare la sessione di A ma e'' passato';
exception
  when insufficient_privilege then
    raise notice 'OK: comments_own blocca il bloccato sulla sessione del blocker (insufficient_privilege)';
end $$;

-- B commenta la sessione pubblica di C (nessun blocco coinvolto): deve riuscire.
insert into public.comments (session_id, user_id, body) values
  ('sess-c-public-hard01', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'commento libero su C');

-- Stesso giro per le reactions.
do $$
begin
  insert into public.reactions (session_id, user_id) values
    ('sess-a-public-hard01', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb');
  raise exception 'reactions_own: B bloccato da A avrebbe dovuto fallire a reagire sulla sessione di A ma e'' passato';
exception
  when insufficient_privilege then
    raise notice 'OK: reactions_own blocca il bloccato sulla sessione del blocker (insufficient_privilege)';
end $$;

insert into public.reactions (session_id, user_id) values
  ('sess-c-public-hard01', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb');

reset role;

-- ============================================================
-- FINDING 3 — contains_banned_word non e'' piu'' un oracolo per anon,
-- ma il CHECK sui commenti continua a funzionare per authenticated.
-- ============================================================
set local role anon;

do $$
declare v boolean;
begin
  select public.contains_banned_word('x') into v;
  raise exception 'contains_banned_word: chiamata anon avrebbe dovuto fallire per permessi ma e'' passata';
exception
  when insufficient_privilege then
    raise notice 'OK: contains_banned_word nega EXECUTE ad anon (insufficient_privilege)';
end $$;

reset role;

-- Insert commento pulito da authenticated: il CHECK comments_clean deve
-- ancora funzionare (authenticated mantiene EXECUTE sulla funzione).
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"cccccccc-cccc-cccc-cccc-cccccccccccc","role":"authenticated"}', true);

insert into public.comments (session_id, user_id, body) values
  ('sess-c-public-hard01', 'cccccccc-cccc-cccc-cccc-cccccccccccc', 'commento pulito post-hardening');

do $$
begin
  insert into public.comments (session_id, user_id, body) values
    ('sess-c-public-hard01', 'cccccccc-cccc-cccc-cccc-cccccccccccc', 'scrivi all''admin per aiuto');
  raise exception 'comments_clean: parola bannata avrebbe dovuto fallire per CHECK ma e'' passato (regressione hardening)';
exception
  when check_violation then
    raise notice 'OK: comments_clean ancora attivo per authenticated dopo il revoke (check_violation)';
end $$;

reset role;

rollback;

\echo 'SMOKE SOCIAL HARDENING: tutti i controlli superati.'
