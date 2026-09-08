-- Smoke test per 20260908130000_follow_lists_rpc.sql e per il suo fix
-- 20260908160000_follow_lists_keyset_and_visible_counts.sql (E8.5b).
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
-- (Il caso opposto — tutte le righe con lo STESSO created_at — è la
-- sezione 7.)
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
-- 2. Il limite chiesto dal client è rispettato, e il cursore composito
--    `(followed_at, id)` — quello che manda il client — continua la lista
--    senza sovrapposizioni né buchi.
-- ============================================================
do $$
declare
  v_page1 uuid[];
  v_page2 uuid[];
  v_cursor timestamptz;
  v_cursor_id uuid;
begin
  select array_agg(id order by followed_at desc, id desc)
    into v_page1
    from public.follow_followers('a1111111-1111-4111-8111-111111111111'::uuid, 2, null);
  if array_length(v_page1, 1) <> 2 then
    raise exception 'follow_followers: p_limit=2 ha restituito % righe', array_length(v_page1, 1);
  end if;

  -- Il cursore è l'ULTIMA riga della pagina, timestamp + id.
  select followed_at, id into v_cursor, v_cursor_id
    from public.follow_followers('a1111111-1111-4111-8111-111111111111'::uuid, 2, null)
   order by followed_at asc, id asc
   limit 1;

  select array_agg(id order by followed_at desc, id desc) into v_page2
    from public.follow_followers('a1111111-1111-4111-8111-111111111111'::uuid, 2, v_cursor, v_cursor_id);
  if v_page2 <> array['b2222222-2222-4222-8222-222222222222']::uuid[] then
    raise exception 'follow_followers: la pagina 2 dal cursore (%, %) vale %', v_cursor, v_cursor_id, v_page2;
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

-- La firma a tre argomenti imposta dal brief resta chiamabile alla lettera
-- (il quarto parametro ha `default null`): è quella usata in tutta la
-- sezione 1.
do $$
declare n int;
begin
  select count(*) into n
    from pg_proc pr join pg_namespace ns on ns.oid = pr.pronamespace
   where ns.nspname = 'public' and pr.proname in ('follow_followers','follow_following');
  if n <> 2 then
    raise exception 'attese 2 funzioni (nessun overload ambiguo per PostgREST), trovate %', n;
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

-- ============================================================
-- 5. Il contatore che il client mostra conta ESATTAMENTE le righe che la
--    lista mostra (fix round 1, rilievo 2). `follow_counts` (E8.5, non
--    toccata) continua a contarle tutte: la divergenza è il motivo per cui
--    il client passa da `follow_counts_visible`.
-- ============================================================
do $$
declare
  v_visible int;
  v_rows int;
  v_all int;
begin
  select followers into v_visible
    from public.follow_counts_visible('a1111111-1111-4111-8111-111111111111'::uuid);
  select count(*) into v_rows
    from public.follow_followers('a1111111-1111-4111-8111-111111111111'::uuid, 200, null);
  if v_visible <> v_rows then
    raise exception 'follow_counts_visible dice % follower, la lista ne mostra %', v_visible, v_rows;
  end if;
  if v_visible <> 1 then
    raise exception 'follow_counts_visible: atteso 1 follower per D (C e E bloccati), trovato %', v_visible;
  end if;

  select followers into v_all
    from public.follow_counts('a1111111-1111-4111-8111-111111111111'::uuid);
  if v_all <> 3 then
    raise exception 'follow_counts (intatta) doveva restare a 3, vale %', v_all;
  end if;

  -- FOLLOWING: A segue B, che non è bloccato da nessuno dei due.
  select following into v_visible
    from public.follow_counts_visible('a1111111-1111-4111-8111-111111111111'::uuid);
  select count(*) into v_rows
    from public.follow_following('a1111111-1111-4111-8111-111111111111'::uuid, 200, null);
  if v_visible <> v_rows or v_visible <> 1 then
    raise exception 'follow_counts_visible(following) = %, lista = %', v_visible, v_rows;
  end if;
end $$;

-- Per un guest non c'è nessun blocco di cui tenere conto: lista e contatore
-- restano interi (auth.uid() è null, i due predicati non escludono nessuno).
reset role;
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
do $$
declare n int; c int;
begin
  select count(*) into n from public.follow_followers('a1111111-1111-4111-8111-111111111111'::uuid, 10, null);
  select followers into c from public.follow_counts_visible('a1111111-1111-4111-8111-111111111111'::uuid);
  if n <> 3 or c <> 3 then
    raise exception 'da anon dopo i blocchi: lista % righe, contatore %', n, c;
  end if;
end $$;
reset role;

-- ============================================================
-- 6. Il tetto è lato server: 202 follower visibili, il client ne chiede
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

-- Il contatore non mente sul resto: 202 righe visibili a D (B + i 201 bulk),
-- e la lista paginata le raggiunge tutte scorrendo col cursore composito.
do $$
declare
  v_count int;
  v_seen uuid[] := '{}';
  v_page uuid[];
  v_cursor timestamptz;
  v_cursor_id uuid;
  v_pages int := 0;
begin
  select followers into v_count
    from public.follow_counts_visible('a1111111-1111-4111-8111-111111111111'::uuid);
  if v_count <> 202 then
    raise exception 'follow_counts_visible: attesi 202 follower visibili a D, trovati %', v_count;
  end if;

  loop
    v_pages := v_pages + 1;
    select array_agg(id order by followed_at desc, id desc) into v_page
      from public.follow_followers('a1111111-1111-4111-8111-111111111111'::uuid, 50, v_cursor, v_cursor_id);
    exit when v_page is null;
    if v_seen && v_page then
      raise exception 'paginazione: pagina % sovrapposta alle precedenti', v_pages;
    end if;
    v_seen := v_seen || v_page;
    select followed_at, id into v_cursor, v_cursor_id
      from public.follow_followers('a1111111-1111-4111-8111-111111111111'::uuid, 50, v_cursor, v_cursor_id)
     order by followed_at asc, id asc
     limit 1;
    exit when v_pages > 20;
  end loop;

  if array_length(v_seen, 1) <> v_count then
    raise exception 'paginazione: il contatore dice %, scorrendo le pagine se ne raccolgono %', v_count, array_length(v_seen, 1);
  end if;
end $$;
reset role;

-- ============================================================
-- 7. Righe a pari `created_at`: il cursore composito non ne salta nessuna
--    (fix round 1, rilievo 3). Rider G con tre follower inseriti tutti allo
--    stesso timestamp — il caso normale di un import o di due follow nella
--    stessa transazione.
-- ============================================================
insert into auth.users (id, email) values
  ('a7777777-7777-4777-8777-777777777777', 'user-g-fl@smoke.test'),
  ('a8888888-8881-4888-8888-888888888888', 'user-h1-fl@smoke.test'),
  ('a8888888-8882-4888-8888-888888888888', 'user-h2-fl@smoke.test'),
  ('a8888888-8883-4888-8888-888888888888', 'user-h3-fl@smoke.test');

insert into public.follows (follower_id, followee_id, created_at) values
  ('a8888888-8881-4888-8888-888888888888', 'a7777777-7777-4777-8777-777777777777', timestamptz '2026-09-05 12:00:00+00'),
  ('a8888888-8882-4888-8888-888888888888', 'a7777777-7777-4777-8777-777777777777', timestamptz '2026-09-05 12:00:00+00'),
  ('a8888888-8883-4888-8888-888888888888', 'a7777777-7777-4777-8777-777777777777', timestamptz '2026-09-05 12:00:00+00');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d4444444-4444-4444-8444-444444444444","role":"authenticated"}', true);
do $$
declare
  v_page1 uuid[];
  v_page2 uuid[];
  v_lost uuid[];
  v_cursor timestamptz;
  v_cursor_id uuid;
begin
  select array_agg(id order by followed_at desc, id desc) into v_page1
    from public.follow_followers('a7777777-7777-4777-8777-777777777777'::uuid, 2, null);
  select followed_at, id into v_cursor, v_cursor_id
    from public.follow_followers('a7777777-7777-4777-8777-777777777777'::uuid, 2, null)
   order by followed_at asc, id asc
   limit 1;

  -- Con l'id nel cursore la terza riga c'è.
  select array_agg(id) into v_page2
    from public.follow_followers('a7777777-7777-4777-8777-777777777777'::uuid, 2, v_cursor, v_cursor_id);
  if v_page2 <> array['a8888888-8881-4888-8888-888888888888']::uuid[] then
    raise exception 'keyset composito: la pagina 2 del gruppo a pari timestamp vale %', v_page2;
  end if;
  if v_page1 && v_page2 then
    raise exception 'keyset composito: pagine sovrapposte, % e %', v_page1, v_page2;
  end if;
  if array_length(v_page1, 1) + array_length(v_page2, 1) <> 3 then
    raise exception 'keyset composito: raccolte % righe su 3', array_length(v_page1, 1) + array_length(v_page2, 1);
  end if;

  -- Senza id — la vecchia forma del cursore — la riga si perdeva: resta il
  -- comportamento documentato di `p_cursor_id null`, e il client manda
  -- sempre l'id proprio per questo.
  select array_agg(id) into v_lost
    from public.follow_followers('a7777777-7777-4777-8777-777777777777'::uuid, 2, v_cursor);
  if v_lost is not null then
    raise exception 'cursore senza id: attesa pagina vuota (il gruppo intero viene saltato), trovate %', v_lost;
  end if;
end $$;
reset role;

rollback;

\echo 'SMOKE FOLLOW LISTS: tutti i controlli superati.'
