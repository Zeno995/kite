-- Quota Open-Meteo e crescita di weather_cache (audit 2026-08-28 #78, #104).
--
-- 1. `weather_cache` non aveva né indice su fetched_at né alcuna cancellazione:
--    il TTL di 30 minuti era solo logico (governa il re-fetch, non la riga).
--    Con la griglia a 0.05° una riga per cella resta lì per sempre, ~6 KB
--    l'una (72 ore di forecast), su un free tier.
-- 2. La function accetta qualunque lat/lon nel range planetario: senza un
--    contatore per chiamante, chi estrae la anon key dal binario può ciclare
--    coordinate casuali e bruciare la quota Open-Meteo giornaliera. Esaurita
--    quella, tutti vedono "Meteo non disponibile".
--
-- Il rate limit vive in una tabella perché le Edge Function sono stateless e
-- ogni richiesta può cadere su un worker diverso: nessuna memoria di processo
-- può contare. `weather_rate_hit` fa insert-or-increment atomico e restituisce
-- l'ammissibilità in un solo round-trip.

-- ============================================================
-- 1. Pulizia fisica della cache
-- ============================================================
create index weather_cache_fetched_at_idx on public.weather_cache (fetched_at);

-- 24 ore, non 30 minuti: la function serve la cache "stantia" fino a 6 ore
-- quando Open-Meteo è giù, e un margine ulteriore evita di cancellare righe
-- utili durante un blackout upstream prolungato.
select cron.schedule(
  'purge-weather-cache',
  '30 3 * * *',
  $$delete from public.weather_cache where fetched_at < now() - interval '24 hours'$$
);

-- ============================================================
-- 2. Rate limit per identità (uid del JWT, altrimenti IP)
-- ============================================================
create table public.weather_rate_limit (
  bucket_key text not null,
  window_start timestamptz not null,
  hits integer not null default 0,
  primary key (bucket_key, window_start)
);

-- Nessuna policy: come weather_cache, la tabella è scritta solo dal client
-- service_role dentro la Edge Function. anon/authenticated restano fuori per
-- RLS deny-by-default.
alter table public.weather_rate_limit enable row level security;

-- security definer perché la chiamante è la Edge Function: gira come
-- service_role, ma fissare search_path e revocare l'esecuzione a chiunque
-- altro tiene la superficie chiusa anche se domani la function cambiasse
-- ruolo. Ritorna true = richiesta ammessa.
create or replace function public.weather_rate_hit(
  p_key text,
  p_limit integer,
  p_window_seconds integer default 3600
) returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_window timestamptz;
  v_hits integer;
begin
  if p_key is null or p_limit is null or p_limit < 1 or p_window_seconds is null or p_window_seconds < 1 then
    raise exception 'weather_rate_hit: parametri non validi';
  end if;

  -- Finestra fissa allineata all'ora (o al passo richiesto): due chiamate
  -- nello stesso intervallo incrementano la stessa riga.
  v_window := to_timestamp(
    floor(extract(epoch from now()) / p_window_seconds) * p_window_seconds
  );

  insert into public.weather_rate_limit as w (bucket_key, window_start, hits)
  values (p_key, v_window, 1)
  on conflict (bucket_key, window_start)
    do update set hits = w.hits + 1
  returning w.hits into v_hits;

  return v_hits <= p_limit;
end;
$$;

-- `revoke from public` non basta: le default privileges di Supabase su
-- schema public concedono EXECUTE anche ad anon e authenticated a ogni
-- `create function` (pg_default_acl, objtype `f`). Vanno revocati per nome,
-- come già fanno is_blocked_by/join_spot_group.
revoke all on function public.weather_rate_hit(text, integer, integer) from public, anon, authenticated;
grant execute on function public.weather_rate_hit(text, integer, integer) to service_role;

select cron.schedule(
  'purge-weather-rate-limit',
  '5 * * * *',
  $$delete from public.weather_rate_limit where window_start < now() - interval '2 hours'$$
);
