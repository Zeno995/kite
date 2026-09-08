-- Smoke test per 20260908130000_follow_lists_rpc.sql (E8.5b).
-- Gira come ruolo "postgres" via
--   tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_follow_lists.sql
-- Stessa tecnica di tool/sql/smoke_follows_privacy.sql: transazione +
-- rollback, utenti finti dentro la transazione, `set local role` +
-- set_config('request.jwt.claims', …) per impersonare authenticated/anon.
--
-- Cast: A è il rider di cui si guardano le liste; B, C, E lo seguono;
-- D è il terzo osservatore, quello che dopo E8.5 vedeva una lista vuota
-- accanto a un contatore vero.

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('a1111111-1111-4111-8111-111111111111', 'user-a-fl@smoke.test'),
  ('b2222222-2222-4222-8222-222222222222', 'user-b-fl@smoke.test'),
  ('c3333333-3333-4333-8333-333333333333', 'user-c-fl@smoke.test'),
  ('d4444444-4444-4444-8444-444444444444', 'user-d-fl@smoke.test'),
  ('e5555555-5555-4555-8555-555555555555', 'user-e-fl@smoke.test');

update public.profiles set username = 'rider_b' where id = 'b2222222-2222-4222-8222-222222222222';
update public.profiles set username = 'rider_c' where id = 'c3333333-3333-4333-8333-333333333333';
update public.profiles set username = 'rider_e' where id = 'e5555555-5555-4555-8555-555555555555';

-- created_at espliciti: dentro una sola transazione now() è identico per
-- tutte le righe e il cursore keyset non avrebbe nulla da separare.
insert into public.follows (follower_id, followee_id, created_at) values
  ('b2222222-2222-4222-8222-222222222222', 'a1111111-1111-4111-8111-111111111111', timestamptz '2026-09-01 10:00:00+00'),
  ('c3333333-3333-4333-8333-333333333333', 'a1111111-1111-4111-8111-111111111111', timestamptz '2026-09-02 10:00:00+00'),
  ('e5555555-5555-4555-8555-555555555555', 'a1111111-1111-4111-8111-111111111111', timestamptz '2026-09-03 10:00:00+00'),
  ('a1111111-1111-4111-8111-111111111111', 'b2222222-2222-4222-8222-222222222222', timestamptz '2026-09-04 10:00:00+00');

-- ============================================================
-- 1. La lista NON è vuota per un terzo osservatore (la regressione che
--    E8.5 aveva aperto: `follows_select` mostra a D solo le proprie righe).
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d4444444-4444-4444-8444-444444444444","role":"authenticated"}', true);

do $$
declare
  v_ids uuid[];
  v_names text[];
begin
  select array_agg(id order by followed_at desc), array_agg(username order by followed_at desc)
    into v_ids, v_names
    from public.follow_followers('a1111111-1111-4111-8111-111111111111'::uuid, 10, null);
  if v_ids is null or array_length(v_ids, 1) <> 3 then
    raise exception 'follow_followers: attese 3 righe per un terzo osservatore, trovate %', coalesce(array_length(v_ids, 1), 0);
  end if;
  -- Ordine stabile: dal più recente al più vecchio (E, C, B).
  if v_ids <> array['e5555555-5555-4555-8555-555555555555',
                    'c3333333-3333-4333-8333-333333333333',
                    'b2222222-2222-4222-8222-222222222222']::uuid[] then
    raise exception 'follow_followers: ordine inatteso %', v_ids;
  end if;
  if v_names <> array['rider_e','rider_c','rider_b'] then
    raise exception 'follow_followers: username inattesi %', v_names;
  end if;
end $$;

-- La tabella `follows` resta chiusa: la lista passa solo dalla RPC.
do $$
declare n int;
begin
  select count(*) into n from public.follows
   where followee_id = 'a1111111-1111-4111-8111-111111111111';
  if n <> 0 then
    raise exception 'follows_select: il terzo osservatore legge ancora il grafo (% righe)', n;
  end if;
end $$;

-- Chi A segue, stessa storia.
do $$
declare v_ids uuid[];
begin
  select array_agg(id) into v_ids
    from public.follow_following('a1111111-1111-4111-8111-111111111111'::uuid, 10, null);
  if v_ids <> array['b2222222-2222-4222-8222-222222222222']::uuid[] then
    raise exception 'follow_following: attesa la sola B, trovate %', v_ids;
  end if;
end $$;

-- ============================================================
-- 2. Il limite chiesto dal client è rispettato, e il cursore continua la
--    lista senza sovrapposizioni né buchi.
-- ============================================================
do $$
declare
  v_page1 uuid[];
  v_page2 uuid[];
  v_cursor timestamptz;
begin
  select array_agg(id order by followed_at desc), min(followed_at)
    into v_page1, v_cursor
    from public.follow_followers('a1111111-1111-4111-8111-111111111111'::uuid, 2, null);
  if array_length(v_page1, 1) <> 2 then
    raise exception 'follow_followers: p_limit=2 ha restituito % righe', array_length(v_page1, 1);
  end if;

  select array_agg(id order by followed_at desc) into v_page2
    from public.follow_followers('a1111111-1111-4111-8111-111111111111'::uuid, 2, v_cursor);
  if v_page2 <> array['b2222222-2222-4222-8222-222222222222']::uuid[] then
    raise exception 'follow_followers: la pagina 2 dal cursore % vale %', v_cursor, v_page2;
  end if;
  if v_page1 && v_page2 then
    raise exception 'follow_followers: pagine sovrapposte, % e %', v_page1, v_page2;
  end if;
end $$;

-- Un p_limit assurdo non fa saltare la funzione: viene clampato a 1.
do $$
declare n int;
begin
  select count(*) into n from public.follow_followers('a1111111-1111-4111-8111-111111111111'::uuid, 0, null);
  if n <> 1 then
    raise exception 'follow_followers: p_limit=0 doveva essere clampato a 1, righe %', n;
  end if;
end $$;

-- ============================================================
-- 3. Il guest vede la lista, come vede i contatori (grant ad anon).
-- ============================================================
reset role;
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
do $$
declare n int;
begin
  select count(*) into n from public.follow_followers('a1111111-1111-4111-8111-111111111111'::uuid, 10, null);
  if n <> 3 then
    raise exception 'follow_followers da anon: attese 3 righe, trovate %', n;
  end if;
end $$;
reset role;

-- ============================================================
-- 4. I bloccati spariscono dalla lista, in entrambe le direzioni.
--    E ha bloccato D (D non lo saprebbe leggendo blocked_users: la sua RLS
--    gli nasconde le righe in cui è vittima — per questo serve
--    public.is_blocked_by); D ha bloccato C.
-- ============================================================
insert into public.blocked_users (blocker_id, blocked_id) values
  ('e5555555-5555-4555-8555-555555555555', 'd4444444-4444-4444-8444-444444444444'),
  ('d4444444-4444-4444-8444-444444444444', 'c3333333-3333-4333-8333-333333333333');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d4444444-4444-4444-8444-444444444444","role":"authenticated"}', true);
do $$
declare v_ids uuid[];
begin
  select array_agg(id) into v_ids
    from public.follow_followers('a1111111-1111-4111-8111-111111111111'::uuid, 10, null);
  if v_ids <> array['b2222222-2222-4222-8222-222222222222']::uuid[] then
    raise exception 'follow_followers: attesa la sola B (C e E sono bloccati), trovate %', v_ids;
  end if;
end $$;

-- Per un guest non c'è nessun blocco di cui tenere conto: la lista resta
-- intera (auth.uid() è null, i due predicati non escludono nessuno).
reset role;
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
do $$
declare n int;
begin
  select count(*) into n from public.follow_followers('a1111111-1111-4111-8111-111111111111'::uuid, 10, null);
  if n <> 3 then
    raise exception 'follow_followers da anon dopo i blocchi: attese 3 righe, trovate %', n;
  end if;
end $$;
reset role;

-- ============================================================
-- 5. Il tetto è lato server: 202 follower visibili, il client ne chiede
--    1000, ne riceve 200.
-- ============================================================
insert into auth.users (id, email)
select ('f6666666-6666-4666-8666-' || lpad(g::text, 12, '0'))::uuid, 'bulk-' || g || '-fl@smoke.test'
  from generate_series(1, 201) g;
insert into public.follows (follower_id, followee_id, created_at)
select ('f6666666-6666-4666-8666-' || lpad(g::text, 12, '0'))::uuid,
       'a1111111-1111-4111-8111-111111111111'::uuid,
       timestamptz '2026-08-01 10:00:00+00' + (g || ' seconds')::interval
  from generate_series(1, 201) g;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d4444444-4444-4444-8444-444444444444","role":"authenticated"}', true);
do $$
declare n int;
begin
  select count(*) into n from public.follow_followers('a1111111-1111-4111-8111-111111111111'::uuid, 1000, null);
  if n <> 200 then
    raise exception 'follow_followers: il tetto server-side doveva fermarsi a 200, righe %', n;
  end if;
end $$;
reset role;

rollback;

\echo 'SMOKE FOLLOW LISTS: tutti i controlli superati.'
