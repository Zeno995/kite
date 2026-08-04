-- Leaderboard: matview aggregata sulle sessioni public + funzioni di
-- accesso (le matview non hanno RLS: leaderboard_mv e' revocata da
-- anon/authenticated, l'unico accesso e' via get_leaderboard/get_my_rank,
-- entrambe security definer).

create extension if not exists pg_cron;

-- ============================================================
-- Matview
-- ============================================================
-- Nota tecnica: il contratto chiede un indice unique su
-- (period, sport, coalesce(spot_id, '00000...'::uuid), metric, user_id).
-- Postgres pero' non ammette REFRESH MATERIALIZED VIEW CONCURRENTLY se
-- l'unico indice unique disponibile e' un indice su espressione (deve
-- usare solo nomi di colonna, niente WHERE, niente espressioni). Per
-- rispettare sia la semantica "spot specifico o globale" richiesta sia il
-- refresh concurrently richiesto dal contratto, la view materializza la
-- coalesce in una colonna vera (spot_key) e l'indice unique e' su quella
-- colonna, non sull'espressione.
create materialized view public.leaderboard_mv as
with base as (
  select
    s.user_id,
    s.sport,
    s.spot_id,
    s.started_at,
    m.max_jump_m,
    m.max_speed_kn,
    m.distance_m,
    m.total_airtime_s,
    m.foil_time_s
  from public.sessions s
  join public.session_metrics m on m.session_id = s.id
  where s.visibility = 'public'
),
periods as (
  select 'week'::text as period, user_id, sport, spot_id,
         max_jump_m, max_speed_kn, distance_m, total_airtime_s, foil_time_s
    from base
   where started_at >= date_trunc('week', now())
  union all
  select 'month'::text, user_id, sport, spot_id,
         max_jump_m, max_speed_kn, distance_m, total_airtime_s, foil_time_s
    from base
   where started_at >= date_trunc('month', now())
  union all
  select 'all'::text, user_id, sport, spot_id,
         max_jump_m, max_speed_kn, distance_m, total_airtime_s, foil_time_s
    from base
),
-- Righe sia per spot specifico sia globali (spot_id null): union della
-- riga originale con una copia "azzerata" sullo spot.
scoped as (
  select period, user_id, sport, spot_id,
         max_jump_m, max_speed_kn, distance_m, total_airtime_s, foil_time_s
    from periods
  union all
  select period, user_id, sport, null::uuid as spot_id,
         max_jump_m, max_speed_kn, distance_m, total_airtime_s, foil_time_s
    from periods
),
-- Best (max) per utente/periodo/sport/spot: una sessione pubblicata piu''
-- volte per lo stesso utente non deve produrre righe duplicate (serve
-- all'unicita'' richiesta dall'indice per il refresh concurrently).
aggregated as (
  select period, sport, spot_id, user_id,
         max(max_jump_m) as max_jump_m,
         max(max_speed_kn) as max_speed_kn,
         max(distance_m) as distance_m,
         max(total_airtime_s) as total_airtime_s,
         max(foil_time_s) as foil_time_s
    from scoped
   group by period, sport, spot_id, user_id
),
metrics as (
  select period, sport, spot_id, user_id, 'max_jump_m'::text as metric, max_jump_m as value
    from aggregated where max_jump_m is not null
  union all
  select period, sport, spot_id, user_id, 'max_speed_kn', max_speed_kn
    from aggregated where max_speed_kn is not null
  union all
  select period, sport, spot_id, user_id, 'distance_m', distance_m
    from aggregated where distance_m is not null
  union all
  select period, sport, spot_id, user_id, 'total_airtime_s', total_airtime_s
    from aggregated where total_airtime_s is not null
  union all
  select period, sport, spot_id, user_id, 'foil_time_s', foil_time_s
    from aggregated where foil_time_s is not null
)
select
  period,
  sport,
  spot_id,
  coalesce(spot_id, '00000000-0000-0000-0000-000000000000'::uuid) as spot_key,
  metric,
  user_id,
  value,
  rank() over (
    partition by period, sport, coalesce(spot_id, '00000000-0000-0000-0000-000000000000'::uuid), metric
    order by value desc
  ) as rank
from metrics;

create unique index leaderboard_mv_period_sport_spot_metric_user_uidx
  on public.leaderboard_mv (period, sport, spot_key, metric, user_id);

-- Le matview non supportano RLS: unico accesso via get_leaderboard/get_my_rank.
revoke select on public.leaderboard_mv from anon, authenticated;

select cron.schedule('refresh-leaderboard', '17 * * * *',
  $$refresh materialized view concurrently public.leaderboard_mv$$);

-- ============================================================
-- Funzioni di accesso (security definer, la matview resta chiusa a client)
-- ============================================================
create or replace function public.get_leaderboard(
  p_period text, p_sport text, p_metric text, p_spot uuid default null, p_limit int default 50
) returns table (
  rank bigint, user_id uuid, username citext, display_name text, avatar_url text, value double precision
) language sql stable security definer set search_path = public as $$
  select lb.rank, lb.user_id, p.username, p.display_name, p.avatar_url, lb.value
  from public.leaderboard_mv lb
  join public.profiles p on p.id = lb.user_id
  where lb.period = p_period
    and lb.sport = p_sport
    and lb.metric = p_metric
    and lb.spot_key = coalesce(p_spot, '00000000-0000-0000-0000-000000000000'::uuid)
  order by lb.rank
  limit p_limit;
$$;
grant execute on function public.get_leaderboard to authenticated, anon;

-- get_my_rank: auth.uid() null (anon) -> lb.user_id = null non combacia mai,
-- quindi 0 righe senza bisogno di un IF esplicito.
create or replace function public.get_my_rank(
  p_period text, p_sport text, p_metric text, p_spot uuid default null
) returns table (rank bigint, value double precision)
language sql stable security definer set search_path = public as $$
  select lb.rank, lb.value
  from public.leaderboard_mv lb
  where lb.period = p_period
    and lb.sport = p_sport
    and lb.metric = p_metric
    and lb.spot_key = coalesce(p_spot, '00000000-0000-0000-0000-000000000000'::uuid)
    and lb.user_id = auth.uid();
$$;
grant execute on function public.get_my_rank to authenticated, anon;
