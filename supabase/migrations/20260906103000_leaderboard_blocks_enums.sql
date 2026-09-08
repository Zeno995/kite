-- get_leaderboard / get_my_rank: enum validati, p_limit clampato, valori non
-- finiti scartati e blocchi rispettati (A25, N330).
--
-- 1. A25 — un `value` NaN ordina come il più grande di tutti in Postgres:
--    una sola riga avvelenata metteva il suo autore al rank 1 su ogni
--    periodo e faceva esplodere il cast lato client, lasciando la
--    Classifica vuota per TUTTI. I CHECK di session_metrics
--    (20260828090000 + 20260906102000) lo impediscono all'ingresso; questo
--    è il secondo strato, per le righe entrate prima della loro
--    validazione. Nella stessa passata: gli enum non erano validati
--    (`get_leaderboard('anno', …)` restituiva 0 righe invece di un errore,
--    indistinguibile da "classifica vuota") e p_limit era passato nudo al
--    LIMIT.
-- 2. N330 — nessuna delle due funzioni guardava blocked_users: bloccante e
--    bloccato restavano reciprocamente visibili in Classifica. Le funzioni
--    sono security definer, quindi vedono blocked_users in ENTRAMBE le
--    direzioni (la RLS di blocked_users nasconde al bloccato le righe in
--    cui è vittima). Con auth.uid() null (anon) il `not exists` è sempre
--    vero e il filtro resta neutro.
--
-- Nota sui rank: `rank` viene dalla matview e non viene ricalcolato dopo il
-- filtro, quindi la classifica di chi ha bloccato qualcuno può avere buchi
-- (1, 3, 4). È voluto: rinumerare mostrerebbe a due utenti due classifiche
-- diverse con gli stessi numeri, e il "rank" è una posizione reale, non un
-- indice di riga.

create or replace function public.get_leaderboard(
  p_period text, p_sport text, p_metric text, p_spot uuid default null, p_limit int default 50
) returns table (
  rank bigint, user_id uuid, username citext, display_name text, avatar_url text, value double precision
) language plpgsql stable security definer set search_path = public as $$
begin
  if p_period is null or p_period not in ('week', 'month', 'all') then
    raise exception 'get_leaderboard: periodo non valido (%)', p_period using errcode = '22023';
  end if;
  if p_sport is null or p_sport not in ('kite', 'wing') then
    raise exception 'get_leaderboard: sport non valido (%)', p_sport using errcode = '22023';
  end if;
  if p_metric is null or p_metric not in
     ('max_jump_m', 'max_speed_kn', 'distance_m', 'total_airtime_s', 'foil_time_s') then
    raise exception 'get_leaderboard: metrica non valida (%)', p_metric using errcode = '22023';
  end if;

  return query
    select lb.rank, lb.user_id, p.username, p.display_name, p.avatar_url, lb.value
      from public.leaderboard_mv lb
      join public.profiles p on p.id = lb.user_id
     where lb.period = p_period
       and lb.sport = p_sport
       and lb.metric = p_metric
       and lb.spot_key = coalesce(p_spot, '00000000-0000-0000-0000-000000000000'::uuid)
       and lb.value = lb.value                                  -- falso per NaN
       and lb.value <> 'Infinity'::double precision
       and lb.value <> '-Infinity'::double precision
       and not exists (
         select 1 from public.blocked_users b
          where (b.blocker_id = auth.uid() and b.blocked_id = lb.user_id)
             or (b.blocker_id = lb.user_id and b.blocked_id = auth.uid())
       )
     order by lb.rank
     limit least(greatest(coalesce(p_limit, 50), 1), 200);
end $$;
grant execute on function public.get_leaderboard(text, text, text, uuid, int) to authenticated, anon;

-- get_my_rank: stessi enum, stesso filtro sui valori non finiti. I blocchi
-- non c'entrano (è la propria riga), ma un NaN sulla propria riga
-- produrrebbe una card "You · rank 1" falsa.
create or replace function public.get_my_rank(
  p_period text, p_sport text, p_metric text, p_spot uuid default null
) returns table (rank bigint, value double precision)
language plpgsql stable security definer set search_path = public as $$
begin
  if p_period is null or p_period not in ('week', 'month', 'all') then
    raise exception 'get_my_rank: periodo non valido (%)', p_period using errcode = '22023';
  end if;
  if p_sport is null or p_sport not in ('kite', 'wing') then
    raise exception 'get_my_rank: sport non valido (%)', p_sport using errcode = '22023';
  end if;
  if p_metric is null or p_metric not in
     ('max_jump_m', 'max_speed_kn', 'distance_m', 'total_airtime_s', 'foil_time_s') then
    raise exception 'get_my_rank: metrica non valida (%)', p_metric using errcode = '22023';
  end if;

  return query
    select lb.rank, lb.value
      from public.leaderboard_mv lb
     where lb.period = p_period
       and lb.sport = p_sport
       and lb.metric = p_metric
       and lb.spot_key = coalesce(p_spot, '00000000-0000-0000-0000-000000000000'::uuid)
       and lb.user_id = auth.uid()
       and lb.value = lb.value
       and lb.value <> 'Infinity'::double precision
       and lb.value <> '-Infinity'::double precision;
end $$;
grant execute on function public.get_my_rank(text, text, text, uuid) to authenticated, anon;
