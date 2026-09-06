// Edge Function `weather`: proxy Open-Meteo con cache su `weather_cache`
// (TTL 30 min, chiave lat/lon arrotondati a 0.05°). Solo orchestrazione
// qui: validazione, mapping e decisione TTL vivono in lib.ts (testati via
// `deno test`). verify_jwt resta ON di default (contratto T7): il client
// chiama con la sessione/anon key.
import { createClient } from 'jsr:@supabase/supabase-js@2';
import {
  cacheKey,
  isFresh,
  mapOpenMeteoResponse,
  validateCoords,
  type NormalizedPayload,
  type OpenMeteoResponse,
} from './lib.ts';

const OPEN_METEO_URL = 'https://api.open-meteo.com/v1/forecast';

function jsonResponse(body: unknown, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

Deno.serve(async (req: Request) => {
  const url = new URL(req.url);
  const validation = validateCoords(url.searchParams.get('lat'), url.searchParams.get('lon'));
  if (!validation.ok) {
    return jsonResponse({ error: validation.error }, 400);
  }
  const { lat, lon } = validation.value;
  const key = cacheKey(lat, lon);

  // Env iniettate automaticamente dalla piattaforma Supabase per ogni
  // Edge Function: service_role, MAI esposta al client Flutter (usata
  // solo qui, lato server, per bypassare RLS su weather_cache).
  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!supabaseUrl || !serviceRoleKey) {
    return jsonResponse({ error: 'server misconfigured' }, 500);
  }
  const supabase = createClient(supabaseUrl, serviceRoleKey);

  const { data: cached, error: selectError } = await supabase
    .from('weather_cache')
    .select('payload, fetched_at')
    .eq('cache_key', key)
    .maybeSingle();

  if (selectError) {
    // Cache best-effort, stesso spirito dell'upsert qui sotto: una lettura
    // rotta non deve bloccare la risposta (si continua verso Open-Meteo),
    // ma prima la logghiamo — altrimenti la cache si disattiva di fatto in
    // silenzio, zero segnale nei log (fix minor #6).
    console.error('weather_cache select failed', selectError);
  }

  if (cached && isFresh(cached.fetched_at)) {
    return jsonResponse({ ...(cached.payload as NormalizedPayload), cached: true }, 200);
  }

  const forecastUrl = new URL(OPEN_METEO_URL);
  forecastUrl.searchParams.set('latitude', String(lat));
  forecastUrl.searchParams.set('longitude', String(lon));
  forecastUrl.searchParams.set(
    'hourly',
    'wind_speed_10m,wind_gusts_10m,wind_direction_10m,temperature_2m',
  );
  forecastUrl.searchParams.set('wind_speed_unit', 'kn');
  forecastUrl.searchParams.set('forecast_days', '3');
  forecastUrl.searchParams.set('timezone', 'auto');

  let upstream: Response;
  try {
    upstream = await fetch(forecastUrl.toString());
  } catch {
    return jsonResponse({ error: 'upstream' }, 502);
  }
  if (!upstream.ok) {
    return jsonResponse({ error: 'upstream' }, 502);
  }

  let raw: OpenMeteoResponse;
  try {
    raw = await upstream.json();
  } catch {
    return jsonResponse({ error: 'upstream' }, 502);
  }

  let normalized: NormalizedPayload;
  try {
    normalized = mapOpenMeteoResponse(raw);
  } catch {
    // Risposta upstream inattesa/malformata: mai un payload inventato.
    return jsonResponse({ error: 'upstream' }, 502);
  }

  const { error: upsertError } = await supabase
    .from('weather_cache')
    .upsert(
      { cache_key: key, payload: normalized, fetched_at: normalized.fetchedAt },
      { onConflict: 'cache_key' },
    );
  if (upsertError) {
    // Cache best-effort: se la scrittura fallisce serviamo comunque il
    // dato appena ottenuto da Open-Meteo, non e' un errore per il client.
    console.error('weather_cache upsert failed', upsertError);
  }

  return jsonResponse({ ...normalized, cached: false }, 200);
});
