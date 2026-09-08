-- Liste follower / seguiti: keyset composito e contatori coerenti con la
-- lista (E8.5b, fix round 1 — rilievi 2 e 3 della review).
--
-- 20260908130000_follow_lists_rpc.sql (già applicata al database live) resta
-- intatta: questo file la corregge con drop/create, mai con un edit sul file
-- vecchio.
--
-- RILIEVO 3 — il cursore `timestamptz` salta righe a pari `created_at`.
--   Le due funzioni ordinano per `(created_at desc, id desc)` ma filtravano
--   con il solo `f.created_at < p_cursor`: se il confine di pagina cade
--   dentro un gruppo di follow con lo stesso timestamp (una insert in blocco,
--   un import, due follow nella stessa transazione), le righe restanti del
--   gruppo sparivano dalla pagina successiva — silenziosamente, che è
--   esattamente la classe di difetto che E8.5b chiude.
--   Il keyset diventa composito: `(created_at, id) < (p_cursor, p_cursor_id)`.
--   La firma imposta dal brief resta chiamabile alla lettera — il quarto
--   parametro ha un `default null`, quindi `follow_followers(uuid, int,
--   timestamptz)` continua a risolvere su questa stessa funzione (nessun
--   overload: due funzioni con lo stesso nome e tre argomenti nominati
--   uguali renderebbero la chiamata ambigua per PostgREST).
--   Con `p_cursor_id` null il filtro resta quello di prima (`< p_cursor`):
--   senza l'id del confine non esiste modo di riprendere *dentro* un gruppo,
--   e il comportamento è documentato qui e nel client, che l'id lo manda
--   sempre.
--
-- RILIEVO 2 — contatore e lista divergevano per chi ha blocchi.
--   `follow_counts` (20260906104000) conta tutte le righe; le liste
--   escludono i bloccati nelle due direzioni. Un utente che ha bloccato X,
--   sul profilo di A seguito anche da X, leggeva "3 follower" e contava 2
--   righe: di nuovo un numero che mente. `follow_counts` non si tocca (è di
--   una migration già pushata, e altre letture potrebbero dipenderne):
--   accanto nasce `follow_counts_visible`, con gli stessi identici predicati
--   delle liste — stessa join su `profiles` compresa, così una follow il cui
--   profilo è sparito non conta una riga che la lista non mostrerà mai. Il
--   client passa da questa.

-- ============================================================
-- 1. Keyset composito
-- ============================================================
drop function if exists public.follow_followers(uuid, int, timestamptz);
drop function if exists public.follow_following(uuid, int, timestamptz);

create or replace function public.follow_followers(
  p_user_id uuid, p_limit int, p_cursor timestamptz, p_cursor_id uuid default null
)
returns table (
  id uuid, username text, display_name text, avatar_url text, followed_at timestamptz
)
language sql stable security definer set search_path = public as $$
  select p.id, p.username, p.display_name, p.avatar_url, f.created_at
    from public.follows f
    join public.profiles p on p.id = f.follower_id
   where f.followee_id = p_user_id
     and (
       p_cursor is null
       or (p_cursor_id is null and f.created_at < p_cursor)
       or (p_cursor_id is not null and (f.created_at, f.follower_id) < (p_cursor, p_cursor_id))
     )
     and not public.is_blocked_by(p.id)
     and not exists (
       select 1 from public.blocked_users b
        where b.blocker_id = auth.uid() and b.blocked_id = p.id
     )
   order by f.created_at desc, f.follower_id desc
   limit least(greatest(coalesce(p_limit, 50), 1), 200);
$$;

create or replace function public.follow_following(
  p_user_id uuid, p_limit int, p_cursor timestamptz, p_cursor_id uuid default null
)
returns table (
  id uuid, username text, display_name text, avatar_url text, followed_at timestamptz
)
language sql stable security definer set search_path = public as $$
  select p.id, p.username, p.display_name, p.avatar_url, f.created_at
    from public.follows f
    join public.profiles p on p.id = f.followee_id
   where f.follower_id = p_user_id
     and (
       p_cursor is null
       or (p_cursor_id is null and f.created_at < p_cursor)
       or (p_cursor_id is not null and (f.created_at, f.followee_id) < (p_cursor, p_cursor_id))
     )
     and not public.is_blocked_by(p.id)
     and not exists (
       select 1 from public.blocked_users b
        where b.blocker_id = auth.uid() and b.blocked_id = p.id
     )
   order by f.created_at desc, f.followee_id desc
   limit least(greatest(coalesce(p_limit, 50), 1), 200);
$$;

-- Il drop porta via anche i grant: si rifanno, identici a 20260908130000
-- (le liste sono pubbliche quanto i contatori che le annunciano; per anon
-- `auth.uid()` è null e i due predicati sui blocchi non escludono nessuno).
revoke execute on function public.follow_followers(uuid, int, timestamptz, uuid) from public;
revoke execute on function public.follow_following(uuid, int, timestamptz, uuid) from public;
grant execute on function public.follow_followers(uuid, int, timestamptz, uuid) to authenticated, anon;
grant execute on function public.follow_following(uuid, int, timestamptz, uuid) to authenticated, anon;

-- ============================================================
-- 2. Contatori coerenti con le liste
-- ============================================================
create or replace function public.follow_counts_visible(p_user uuid)
returns table (followers integer, following integer)
language sql stable security definer set search_path = public as $$
  select
    (select count(*)::integer
       from public.follows f
       join public.profiles p on p.id = f.follower_id
      where f.followee_id = p_user
        and not public.is_blocked_by(p.id)
        and not exists (
          select 1 from public.blocked_users b
           where b.blocker_id = auth.uid() and b.blocked_id = p.id
        )),
    (select count(*)::integer
       from public.follows f
       join public.profiles p on p.id = f.followee_id
      where f.follower_id = p_user
        and not public.is_blocked_by(p.id)
        and not exists (
          select 1 from public.blocked_users b
           where b.blocker_id = auth.uid() and b.blocked_id = p.id
        ));
$$;
revoke execute on function public.follow_counts_visible(uuid) from public;
grant execute on function public.follow_counts_visible(uuid) to authenticated, anon;

-- ============================================================
-- 3. Indici allineati al keyset composito
-- ============================================================
-- L'ordine è `(created_at desc, <l'altra colonna della coppia> desc)`: gli
-- indici di 20260908130000 si fermavano a `created_at` e lasciavano al
-- planner un sort sul tie-break. Questi due li contengono come prefisso, e i
-- vecchi diventano peso morto sulle insert.
create index if not exists follows_followee_keyset_idx
  on public.follows (followee_id, created_at desc, follower_id desc);
create index if not exists follows_follower_keyset_idx
  on public.follows (follower_id, created_at desc, followee_id desc);
drop index if exists public.follows_followee_created_idx;
drop index if exists public.follows_follower_created_idx;
