// Edge Function `weather`: proxy Open-Meteo con cache su `weather_cache`
// (TTL 30 min, chiave lat/lon arrotondati a 0.05°). Qui vivono SOLO le
// dipendenze reali — client Supabase service_role, fetch, orologio, log:
// tutta l'orchestrazione sta in handler.ts, provata con `deno test` (N6).
// `verify_jwt = true` è dichiarato esplicitamente in supabase/config.toml.
import { createClient, type SupabaseClient } from 'jsr:@supabase/supabase-js@2';

import {
  handleWeather,
  jsonResponse,
  WEATHER_RATE_LIMIT_PER_HOUR,
  type CachedRow,
  type CacheStore,
  type RateLimiter,
} from './handler.ts';
import type { NormalizedPayload } from './lib.ts';

// Adapter su `weather_cache`: traduce le colonne snake_case nel `CachedRow`
// del handler e trasforma l'errore PostgREST in un throw, che il handler
// logga e assorbe (cache best-effort).
function cacheStore(client: SupabaseClient): CacheStore {
  return {
    async read(key: string): Promise<CachedRow | null> {
      const { data, error } = await client
        .from('weather_cache')
        .select('payload, fetched_at')
        .eq('cache_key', key)
        .maybeSingle();
      if (error) throw new Error(error.message);
      if (!data) return null;
      return { payload: data.payload, fetchedAt: data.fetched_at as string };
    },
    async write(key: string, payload: NormalizedPayload): Promise<void> {
      const { error } = await client
        .from('weather_cache')
        .upsert(
          { cache_key: key, payload, fetched_at: payload.fetchedAt },
          { onConflict: 'cache_key' },
        );
      if (error) throw new Error(error.message);
    },
  };
}

// Contatore condiviso su `weather_rate_limit`: insert-or-increment atomico in
// una sola RPC, così due worker concorrenti non si sovrascrivono a vicenda.
function rateLimiter(client: SupabaseClient): RateLimiter {
  return {
    async hit(bucketKey: string): Promise<boolean> {
      const { data, error } = await client.rpc('weather_rate_hit', {
        p_key: bucketKey,
        p_limit: WEATHER_RATE_LIMIT_PER_HOUR,
        p_window_seconds: 3600,
      });
      if (error) throw new Error(error.message);
      return data === true;
    },
  };
}

Deno.serve((req: Request) => {
  // Env iniettate automaticamente dalla piattaforma Supabase per ogni Edge
  // Function: service_role, MAI esposta al client Flutter (serve solo qui,
  // lato server, per bypassare RLS su weather_cache).
  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!supabaseUrl || !serviceRoleKey) {
    return Promise.resolve(jsonResponse({ error: 'server misconfigured' }, 500));
  }
  const client = createClient(supabaseUrl, serviceRoleKey);
  return handleWeather(req, {
    db: cacheStore(client),
    rateLimiter: rateLimiter(client),
    // 5 s: oltre, una connessione aperta che non manda byte terrebbe occupato
    // un worker della Edge Function e lascerebbe il client appeso (A80).
    // L'AbortError finisce nel catch del handler, che ricade sulla cache
    // stantia se ce n'è una.
    fetchUpstream: (url: URL) => fetch(url.toString(), { signal: AbortSignal.timeout(5000) }),
    now: () => new Date(),
    log: (message, detail) => console.error(message, JSON.stringify(detail)),
  });
});
