-- Smoke test per 20260906104000_follows_privacy_comments_realtime.sql
-- (N249, A26, N109).
-- Gira come ruolo "postgres" via
--   tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_follows_privacy.sql
-- Stessa tecnica di tool/sql/smoke_social_hardening.sql: transazione +
-- rollback, utenti finti dentro la transazione, `set local role` +
-- set_config('request.jwt.claims', …) per impersonare authenticated/anon.

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('11111111-1111-4111-8111-111111111111', 'user-a-fp@smoke.test'),
  ('22222222-2222-4222-8222-222222222222', 'user-b-fp@smoke.test'),
  ('33333333-3333-4333-8333-333333333333', 'user-c-fp@smoke.test');

-- A segue B (come A, l'unica direzione che follows_own ammette).
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-4111-8111-111111111111","role":"authenticated"}', true);
insert into public.follows (follower_id, followee_id)
values ('11111111-1111-4111-8111-111111111111', '22222222-2222-4222-8222-222222222222');

-- ============================================================
-- 1. N249 — C, autenticato ma estraneo, non vede la riga A→B.
-- ============================================================
select set_config('request.jwt.claims', '{"sub":"33333333-3333-4333-8333-333333333333","role":"authenticated"}', true);
do $$
declare n int;
begin
  select count(*) into n from public.follows
   where follower_id = '11111111-1111-4111-8111-111111111111'
     and followee_id = '22222222-2222-4222-8222-222222222222';
  if n <> 0 then
    raise exception 'follows_select: un terzo utente legge ancora il grafo (% righe)', n;
  end if;
end $$;

-- A e B, che sono le due parti in causa, la vedono ancora (serve a
-- isFollowing lato client e alla policy sessions_followers_select).
select set_config('request.jwt.claims', '{"sub":"11111111-1111-4111-8111-111111111111","role":"authenticated"}', true);
do $$
declare n int;
begin
  select count(*) into n from public.follows
   where follower_id = '11111111-1111-4111-8111-111111111111';
  if n <> 1 then
    raise exception 'follows_select: A non vede più la propria follow (% righe)', n;
  end if;
end $$;

select set_config('request.jwt.claims', '{"sub":"22222222-2222-4222-8222-222222222222","role":"authenticated"}', true);
do $$
declare n int;
begin
  select count(*) into n from public.follows
   where followee_id = '22222222-2222-4222-8222-222222222222';
  if n <> 1 then
    raise exception 'follows_select: B non vede chi lo segue (% righe)', n;
  end if;
end $$;

-- ============================================================
-- 2. N249 — i contatori restano pubblici via RPC, anche per un guest.
-- ============================================================
reset role;
set local role anon;
do $$
declare f int; g int;
begin
  select followers, following into f, g
    from public.follow_counts('22222222-2222-4222-8222-222222222222'::uuid);
  if f <> 1 or g <> 0 then
    raise exception 'follow_counts(B): attesi 1 follower / 0 following, trovati % / %', f, g;
  end if;
  select followers, following into f, g
    from public.follow_counts('11111111-1111-4111-8111-111111111111'::uuid);
  if f <> 0 or g <> 1 then
    raise exception 'follow_counts(A): attesi 0 follower / 1 following, trovati % / %', f, g;
  end if;
end $$;
reset role;

-- ============================================================
-- 3. A26 — il followee può togliersi un follower (prima poteva solo il
--    follower stesso).
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"22222222-2222-4222-8222-222222222222","role":"authenticated"}', true);
do $$
declare n int;
begin
  delete from public.follows
   where follower_id = '11111111-1111-4111-8111-111111111111'
     and followee_id = '22222222-2222-4222-8222-222222222222';
  get diagnostics n = row_count;
  if n <> 1 then
    raise exception 'follows_del: il followee non ha potuto rimuovere il proprio follower (% righe)', n;
  end if;
end $$;

-- Ma un estraneo continua a non poter cancellare le follow altrui: la
-- policy non lo autorizza, quindi la DELETE non tocca nessuna riga.
select set_config('request.jwt.claims', '{"sub":"11111111-1111-4111-8111-111111111111","role":"authenticated"}', true);
insert into public.follows (follower_id, followee_id)
values ('11111111-1111-4111-8111-111111111111', '22222222-2222-4222-8222-222222222222');

select set_config('request.jwt.claims', '{"sub":"33333333-3333-4333-8333-333333333333","role":"authenticated"}', true);
do $$
declare n int;
begin
  delete from public.follows
   where follower_id = '11111111-1111-4111-8111-111111111111'
     and followee_id = '22222222-2222-4222-8222-222222222222';
  get diagnostics n = row_count;
  if n <> 0 then
    raise exception 'follows_del: un estraneo ha cancellato una follow altrui (% righe)', n;
  end if;
end $$;

reset role;

-- ============================================================
-- 4. N109 — comments ha replica identity FULL, altrimenti Realtime scarta
--    le DELETE filtrate per session_id (la PK è solo `id`).
-- ============================================================
do $$
declare v "char";
begin
  select relreplident into v from pg_class where oid = 'public.comments'::regclass;
  if v <> 'f' then
    raise exception 'comments: replica identity attesa f (full), trovata %', v;
  end if;
end $$;

rollback;

\echo 'SMOKE FOLLOWS PRIVACY: tutti i controlli superati.'
