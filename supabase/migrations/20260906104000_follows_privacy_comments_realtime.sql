-- Grafo delle follow, rimozione del follower, DELETE dei commenti in
-- realtime (N249, A26, N109).

-- ============================================================
-- 1. N249 — `follows_select using (true)` rendeva l'intero grafo sociale
--    (chi segue chi, per tutti gli iscritti) scaricabile con un GET
--    /rest/v1/follows?select=follower_id,followee_id da qualunque utente
--    autenticato. Nessuna schermata dell'app mostra quell'informazione: il
--    client usa `follows` solo per i contatori e per sapere se segue già
--    qualcuno. Restringere alla propria riga non rompe né l'una né l'altra
--    cosa, e non rompe `sessions_followers_select` (la sua subquery cerca
--    proprio la riga con follower_id = auth.uid(), che resta visibile).
-- ============================================================
drop policy if exists follows_select on public.follows;
create policy follows_select on public.follows for select to authenticated
  using (follower_id = auth.uid() or followee_id = auth.uid());

-- I contatori restano pubblici, ma passano da una funzione che non espone
-- le coppie. Security definer per bypassare la policy qui sopra; eseguibile
-- anche da anon, così un guest vede i numeri veri invece di 0.
create or replace function public.follow_counts(p_user uuid)
returns table (followers integer, following integer)
language sql stable security definer set search_path = public as $$
  select
    (select count(*)::integer from public.follows f where f.followee_id = p_user),
    (select count(*)::integer from public.follows f where f.follower_id = p_user);
$$;
revoke execute on function public.follow_counts(uuid) from public;
grant execute on function public.follow_counts(uuid) to authenticated, anon;

-- ============================================================
-- 2. A26 — `follows_del using (follower_id = auth.uid())`: solo chi segue
--    poteva sciogliere la relazione. Chi veniva seguito no, nemmeno da chi
--    aveva appena molestato: doveva bloccare (che dal 20260828090000
--    recide la follow) o restare seguito. Il followee ottiene la stessa
--    facoltà del follower.
-- ============================================================
drop policy if exists follows_del on public.follows;
create policy follows_del on public.follows for delete to authenticated
  using (follower_id = auth.uid() or followee_id = auth.uid());

-- ============================================================
-- 3. N109 — `comments` è nella publication supabase_realtime dal
--    20260804172633, ma con replica identity DEFAULT l'old record di una
--    DELETE contiene solo la PK (`id`). Il client si iscrive filtrando per
--    `session_id` (post_realtime.dart:70-84), quindi Realtime non riesce a far
--    matchare il filtro e l'evento non viene MAI consegnato: la nota nella
--    migration del 2026-08-04 ("il client re-fetcha su qualunque evento")
--    non regge, perché non arriva alcun evento su cui re-fetchare. Con FULL
--    l'old record porta tutte le colonne, session_id compreso. Tabella
--    piccola (commenti ≤500 caratteri), costo WAL trascurabile.
--    `reactions` non ha il problema: la sua PK include già session_id.
-- ============================================================
alter table public.comments replica identity full;
