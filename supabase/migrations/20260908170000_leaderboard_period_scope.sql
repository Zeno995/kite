-- E8.7 (round di fix 1) — il ricontrollo di visibilità di get_leaderboard /
-- get_my_rank deve valere nello STESSO scope della riga di classifica (N329).
--
-- Cos'era rotto in 20260906106000_social_moderation.sql:205-211 e :244-250.
-- L'`exists` introdotto lì chiedeva soltanto «l'utente ha ancora almeno una
-- sessione public di questo sport (e di questo spot)», senza alcun predicato
-- sul periodo, mentre `leaderboard_mv` costruisce le righe 'week' e 'month'
-- filtrando `started_at >= date_trunc('week'|'month', now())`
-- (20260804115519_leaderboard.sql:36-49) e le costruisce solo da sessioni
-- che hanno una riga in `session_metrics` con quella metrica non nulla
-- (:20-31 e :165-179).
--
-- Conseguenza: un utente con una sessione public del mese scorso e una di
-- questa settimana che mette privata la seconda restava in classifica 'week'
-- con il valore della sessione appena nascosta — visibile anche ad anon —
-- fino al refresh delle :17, perché l'`exists` trovava la vecchia public.
-- Stessa cosa per una public priva di metriche, che validava una riga
-- costruita da una privata che le metriche ce l'aveva.
--
-- Il `case` sulla metrica e il join su `session_metrics` rendono l'`exists`
-- la stessa condizione di esistenza della riga nella matview: se oggi la
-- matview non produrrebbe più quella riga, la funzione non la restituisce.
--
-- Residuo dichiarato (invariato): il *valore* resta quello dell'ultimo
-- refresh finché l'utente ha ancora una public in quello scope — footnote UI
-- già prevista, docs/notes/fase1b-vincoli-da-review.md:50.
--
-- Nota sul fuso: `date_trunc(..., now())` dipende dal TimeZone di sessione,
-- esattamente come nel corpo della matview; il cron del refresh e PostgREST
-- girano entrambi in UTC, quindi le due espressioni coincidono.
--
-- I corpi sono riscritti per intero (unico modo con `create or replace
-- function`) e riportano tutto ciò che c'era in 20260906103000 /
-- 20260906103001 / 20260906106000: validazione dei tre enum con errcode
-- 22023, clamp di p_limit, scarto dei valori non finiti, filtro
-- `blocked_users` bidirezionale (N330). L'indice
-- `sessions_user_sport_public_idx` di 20260906106000 resta valido: il nuovo
-- predicato aggiunge solo un filtro su `started_at` e il lookup per PK su
-- `session_metrics`.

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
       and exists (
         select 1
           from public.sessions s
           join public.session_metrics sm on sm.session_id = s.id
          where s.user_id = lb.user_id
            and s.sport = lb.sport
            and s.visibility = 'public'
            and (lb.spot_id is null or s.spot_id = lb.spot_id)
            and (lb.period = 'all'
                 or (lb.period = 'week' and s.started_at >= date_trunc('week', now()))
                 or (lb.period = 'month' and s.started_at >= date_trunc('month', now())))
            and case lb.metric
                  when 'max_jump_m' then sm.max_jump_m is not null
                  when 'max_speed_kn' then sm.max_speed_kn is not null
                  when 'distance_m' then sm.distance_m is not null
                  when 'total_airtime_s' then sm.total_airtime_s is not null
                  when 'foil_time_s' then sm.foil_time_s is not null
                  else false
                end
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
       and lb.value <> '-Infinity'::double precision
       and exists (
         select 1
           from public.sessions s
           join public.session_metrics sm on sm.session_id = s.id
          where s.user_id = lb.user_id
            and s.sport = lb.sport
            and s.visibility = 'public'
            and (lb.spot_id is null or s.spot_id = lb.spot_id)
            and (lb.period = 'all'
                 or (lb.period = 'week' and s.started_at >= date_trunc('week', now()))
                 or (lb.period = 'month' and s.started_at >= date_trunc('month', now())))
            and case lb.metric
                  when 'max_jump_m' then sm.max_jump_m is not null
                  when 'max_speed_kn' then sm.max_speed_kn is not null
                  when 'distance_m' then sm.distance_m is not null
                  when 'total_airtime_s' then sm.total_airtime_s is not null
                  when 'foil_time_s' then sm.foil_time_s is not null
                  else false
                end
       );
end $$;
grant execute on function public.get_my_rank(text, text, text, uuid) to authenticated, anon;
