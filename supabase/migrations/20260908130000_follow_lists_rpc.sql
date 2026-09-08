-- Liste follower / seguiti via RPC mediata (E8.5b).
--
-- 20260906104000_follows_privacy_comments_realtime.sql ha ristretto
-- `follows_select` alle sole righe in cui il chiamante è coinvolto: giusto
-- (il grafo sociale completo non deve essere scaricabile in blocco), ma
-- rompe `FollowListScreen` (rotta /riders/:id/:kind), che mostra follower e
-- seguiti di QUALUNQUE rider. Le due select con embed su `follows` tornano
-- zero righe senza errore, e la schermata stampa "Nessuno, per ora." accanto
-- a un contatore `follow_counts` che mostra il numero vero: un numero che
-- mente.
--
-- La restrizione resta. L'accesso alle liste passa da due funzioni
-- `security definer` — stesso schema di sicurezza di `follow_counts` — che:
--   * espongono solo le colonne che una riga di lista rider usa davvero
--     (`RiderRow`: id, username, display_name, avatar_url) più il timestamp
--     che fa da cursore, mai le coppie follower/followee in blocco;
--   * impongono il tetto di pagina lato server (il client può chiedere di
--     meno, mai di più);
--   * escludono i bloccati in entrambe le direzioni, con lo stesso paio di
--     predicati della policy `follows_own` di 20260828090000: chi mi ha
--     bloccato passa da `public.is_blocked_by` (la RLS di `blocked_users`
--     nasconde al bloccato le righe in cui è vittima), chi ho bloccato io da
--     un exists diretto;
--   * ordinano in modo stabile (`created_at desc, id desc`) e accettano un
--     cursore `timestamptz` per la pagina successiva.
--
-- Nota: nessun `drop`/`alter` sulla migration di E8.5, già applicata al
-- database live — questo file aggiunge soltanto.

-- Tetto di pagina: 200 righe, lo stesso valore che il client domanda
-- (`kFollowListPageSize` in lib/data/community/profile_repository.dart).
-- `p_limit` null ⇒ 50; qualunque valore fuori da [1, 200] viene clampato.

create or replace function public.follow_followers(
  p_user_id uuid, p_limit int, p_cursor timestamptz
)
returns table (
  id uuid, username text, display_name text, avatar_url text, followed_at timestamptz
)
language sql stable security definer set search_path = public as $$
  select p.id, p.username, p.display_name, p.avatar_url, f.created_at
    from public.follows f
    join public.profiles p on p.id = f.follower_id
   where f.followee_id = p_user_id
     and (p_cursor is null or f.created_at < p_cursor)
     and not public.is_blocked_by(p.id)
     and not exists (
       select 1 from public.blocked_users b
        where b.blocker_id = auth.uid() and b.blocked_id = p.id
     )
   order by f.created_at desc, p.id desc
   limit least(greatest(coalesce(p_limit, 50), 1), 200);
$$;

create or replace function public.follow_following(
  p_user_id uuid, p_limit int, p_cursor timestamptz
)
returns table (
  id uuid, username text, display_name text, avatar_url text, followed_at timestamptz
)
language sql stable security definer set search_path = public as $$
  select p.id, p.username, p.display_name, p.avatar_url, f.created_at
    from public.follows f
    join public.profiles p on p.id = f.followee_id
   where f.follower_id = p_user_id
     and (p_cursor is null or f.created_at < p_cursor)
     and not public.is_blocked_by(p.id)
     and not exists (
       select 1 from public.blocked_users b
        where b.blocker_id = auth.uid() and b.blocked_id = p.id
     )
   order by f.created_at desc, p.id desc
   limit least(greatest(coalesce(p_limit, 50), 1), 200);
$$;

-- Stessa scelta fatta per i contatori in 20260906104000: le liste sono
-- pubbliche quanto i numeri che le annunciano, quindi anche un guest le
-- vede (per `anon` auth.uid() è null e i due predicati sui blocchi non
-- escludono nessuno — non c'è nessun blocco di cui tenere conto).
revoke execute on function public.follow_followers(uuid, int, timestamptz) from public;
revoke execute on function public.follow_following(uuid, int, timestamptz) from public;
grant execute on function public.follow_followers(uuid, int, timestamptz) to authenticated, anon;
grant execute on function public.follow_following(uuid, int, timestamptz) to authenticated, anon;

-- La paginazione keyset ordina per `created_at`: senza indice sarebbe un
-- sort su tutti i follower del rider. `follows_followee_idx` copre solo
-- `followee_id`; questi due lo estendono alla colonna d'ordine.
create index if not exists follows_followee_created_idx
  on public.follows (followee_id, created_at desc);
create index if not exists follows_follower_created_idx
  on public.follows (follower_id, created_at desc);
