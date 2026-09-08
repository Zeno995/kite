-- Correzione del filtro sui NaN introdotto da 20260906103000 (A25).
--
-- 20260906103000 scartava i valori non finiti con `lb.value = lb.value`,
-- che in IEEE 754 è falso per NaN — ma NON in Postgres: per rendere float8
-- ordinabile e indicizzabile, Postgres definisce NaN uguale a sé stesso e
-- maggiore di ogni altro valore (`select 'NaN'::float8 = 'NaN'::float8` → t).
-- Quel predicato era quindi sempre vero e la riga avvelenata restava in
-- classifica, al rank 1 di ogni periodo. Il confronto corretto sotto
-- Postgres è `lb.value <> 'NaN'::double precision`, falso solo per NaN e
-- vero per qualunque valore reale (`'Infinity' <> 'NaN'` → t, quindi gli
-- infiniti restano coperti dalle due righe successive).
--
-- File nuovo e non modifica di 20260906103000, che è già stato applicato sul
-- DB live: una migration pushata non si riscrive, si corregge con la
-- successiva. Il resto delle due funzioni (validazione enum, clamp di
-- p_limit, filtro blocked_users di N330) è invariato rispetto a
-- 20260906103000 ed è ripetuto qui solo perché `create or replace function`
-- richiede il corpo intero.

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
       and lb.value <> 'NaN'::double precision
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
       and lb.value <> 'NaN'::double precision
       and lb.value <> 'Infinity'::double precision
       and lb.value <> '-Infinity'::double precision;
end $$;
grant execute on function public.get_my_rank(text, text, text, uuid) to authenticated, anon;
