-- Gate premium server-side su `spot_stats` (review E10.6, round 1).
--
-- Perche': "Spot intelligence" e' un benefit venduto con Kite Pro (34,99
-- EUR/anno), ma in 20260911090000 il gate stava solo nel client
-- (`premiumEntitlementProvider` dentro `_IntelligenceSection`) e per giunta
-- DOPO la fetch: la RPC era `grant execute ... to authenticated, anon` e
-- rispondeva a chiunque. Il payload completo (fascia oraria, mese, record,
-- conteggi) finiva quindi sul device di ogni utente gratis e bastava un
-- proxy — o un client modificato — per leggerlo senza abbonamento. Un gate
-- client-side non e' un gate.
--
-- Cosa cambia: solo il corpo di `public.spot_stats`. Firma, tipo di ritorno
-- e grant restano identici (la funzione deve restare invocabile: e' il
-- server a decidere se rispondere). La migration precedente NON viene
-- toccata: file nuovo, come da regola del progetto.
--
-- Senza premium la funzione restituisce ZERO righe, non una riga
-- `suppressed = true`: `suppressed` ha gia' un significato preciso e
-- diverso ("qui ci sono meno di 5 rider pubblici, non ti do numeri per
-- privacy"). Riusarlo per "non sei abbonato" farebbe dire alla UI una cosa
-- falsa. Zero righe = `SpotStatsRepository.stats()` -> `null` -> la sezione
-- non compare, che e' esattamente cio' che il client gia' fa quando non ha
-- l'entitlement.
--
-- `spot_sessions_today` NON e' toccata: la lista di chi c'e' oggi e'
-- community e resta gratis (BRIEF: mai paywall sulla community).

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
  -- Gate premium. `has_premium_for` e' security definer e revocata ad
  -- anon/authenticated: la chiamiamo da qui, dove giriamo come owner.
  -- `auth.uid()` e' null per anon -> nessuna riga, come per un utente
  -- autenticato senza abbonamento.
  if not public.has_premium_for(auth.uid()) then
    return;
  end if;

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
