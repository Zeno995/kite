-- Spot intelligence (fase 3, E10.6): statistiche aggregate di uno spot e
-- lista delle sessioni pubbliche di oggi.
--
-- Privacy: gli aggregati girano solo su sessioni `visibility = 'public'` e
-- solo se allo spot ci sono almeno 5 rider distinti. Sotto quella soglia la
-- funzione restituisce una riga con tutti i campi a null e `suppressed`
-- true: un aggregato su due o tre persone e' di fatto un dato personale
-- ("l'unico che ci va di mattina"). La soglia sta qui, non nel client:
-- un'app modificata non puo' abbassarla.
--
-- Fuso orario: `spots` non ha una colonna timezone. `p_utc_offset_seconds`
-- lascia al chiamante la possibilita' di passare l'offset vero dello spot
-- (Open-Meteo lo restituisce nel payload della function `weather`); quando
-- e' null si ricade su una stima dalla longitudine (15 gradi = 1 ora, senza
-- ora legale). La fascia oraria e' larga 3 ore proprio per assorbire quella
-- approssimazione, ed e' etichettata in UI come "quando si va in acqua qui",
-- mai come previsione.

create or replace function public.spot_stats(
  p_spot uuid,
  p_utc_offset_seconds integer default null
) returns table (
  riders_count integer,
  sessions_count integer,
  sessions_30d integer,
  best_hour_start smallint,
  best_hour_end smallint,
  best_month smallint,
  record_jump_m double precision,
  record_speed_kn double precision,
  suppressed boolean
) language plpgsql stable security definer set search_path = public as $$
declare
  k_min_riders constant integer := 5;
  v_offset integer;
  v_riders integer;
  v_sessions integer;
  v_30d integer;
  v_hour smallint;
  v_month smallint;
  v_jump double precision;
  v_speed double precision;
begin
  select coalesce(p_utc_offset_seconds, (round(s.lon / 15.0) * 3600)::integer)
    into v_offset
  from public.spots s
  where s.id = p_spot;

  if v_offset is null then
    -- Spot inesistente: nessun dato, ma nemmeno un errore (la pagina spot
    -- gestisce gia' il "non trovato" altrove).
    return query select null::integer, null::integer, null::integer,
                        null::smallint, null::smallint, null::smallint,
                        null::double precision, null::double precision, true;
    return;
  end if;

  select count(distinct s.user_id)::integer,
         count(*)::integer,
         count(*) filter (where s.started_at >= now() - interval '30 days')::integer
    into v_riders, v_sessions, v_30d
  from public.sessions s
  where s.spot_id = p_spot and s.visibility = 'public';

  if coalesce(v_riders, 0) < k_min_riders then
    return query select null::integer, null::integer, null::integer,
                        null::smallint, null::smallint, null::smallint,
                        null::double precision, null::double precision, true;
    return;
  end if;

  -- Ora di partenza piu' frequente, in ora locale dello spot. `at time zone
  -- 'UTC'` prima della somma: senza, `extract` userebbe il TimeZone della
  -- sessione psql/PostgREST e il risultato dipenderebbe da chi chiama.
  -- La fascia e' [h, h+3) troncata a 24.
  select extract(hour from (s.started_at at time zone 'UTC') + make_interval(secs => v_offset))::smallint
    into v_hour
  from public.sessions s
  where s.spot_id = p_spot and s.visibility = 'public'
  group by 1
  order by count(*) desc, 1
  limit 1;

  select extract(month from (s.started_at at time zone 'UTC') + make_interval(secs => v_offset))::smallint
    into v_month
  from public.sessions s
  where s.spot_id = p_spot and s.visibility = 'public'
  group by 1
  order by count(*) desc, 1
  limit 1;

  select max(m.max_jump_m), max(m.max_speed_kn)
    into v_jump, v_speed
  from public.sessions s
  join public.session_metrics m on m.session_id = s.id
  where s.spot_id = p_spot and s.visibility = 'public';

  return query select v_riders, v_sessions, v_30d,
                      v_hour,
                      least(v_hour + 3, 24)::smallint,
                      v_month,
                      v_jump, v_speed, false;
end $$;

revoke execute on function public.spot_stats(uuid, integer) from public;
grant execute on function public.spot_stats(uuid, integer) to authenticated, anon;

-- Sessioni pubbliche di oggi allo spot. `p_since` e' la mezzanotte locale
-- del chiamante (il fuso del client), clampata a 48 ore: un client
-- modificato non puo' usarla per farsi dare l'intero storico. Esclude i
-- blocchi in entrambe le direzioni, come il feed.
create or replace function public.spot_sessions_today(
  p_spot uuid,
  p_since timestamptz
) returns table (
  session_id text,
  user_id uuid,
  display_name text,
  username citext,
  avatar_url text,
  sport text,
  started_at timestamptz,
  duration_s integer,
  max_jump_m double precision,
  foil_time_s double precision
) language sql stable security definer set search_path = public as $$
  select s.id, s.user_id, p.display_name, p.username, p.avatar_url,
         s.sport, s.started_at, s.duration_s, m.max_jump_m, m.foil_time_s
  from public.sessions s
  join public.profiles p on p.id = s.user_id
  left join public.session_metrics m on m.session_id = s.id
  where s.spot_id = p_spot
    and s.visibility = 'public'
    and s.started_at >= greatest(p_since, now() - interval '48 hours')
    and s.started_at <= now()
    and not exists (
      select 1 from public.blocked_users b
      where (b.blocker_id = auth.uid() and b.blocked_id = s.user_id)
         or (b.blocker_id = s.user_id and b.blocked_id = auth.uid())
    )
  order by s.started_at desc
  limit 20;
$$;

revoke execute on function public.spot_sessions_today(uuid, timestamptz) from public;
grant execute on function public.spot_sessions_today(uuid, timestamptz) to authenticated, anon;
