// Orchestrazione della Edge Function `weather`, estratta da index.ts per
// poterla provare con `deno test` (N6): qui dentro non c'è `createClient`,
// non c'è `fetch` globale, non c'è `Deno.env` — ogni I/O passa da
// `WeatherDeps`. index.ts costruisce le dipendenze reali e non fa altro.
import {
  cacheKey,
  isFresh,
  jwtSubject,
  mapOpenMeteoResponse,
  roundCoord,
  STALE_TTL_MS,
  validateCoords,
  type NormalizedPayload,
  type OpenMeteoResponse,
} from './lib.ts';

export const OPEN_METEO_URL = 'https://api.open-meteo.com/v1/forecast';

// L'app nativa non ha bisogno di CORS, ma un preflight da browser (pagina di
// debug, test manuale, futuro target web) arriva come OPTIONS senza lat/lon e
// oggi si prendeva un 400 da `validateCoords` (N105). Gli header stanno su
// OGNI risposta, errori compresi: un 502 senza CORS in un browser diventa un
// generico "network error" senza status leggibile.
export const corsHeaders: Record<string, string> = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info',
  'Access-Control-Allow-Methods': 'GET, OPTIONS',
  'Access-Control-Max-Age': '86400',
};

/** Riga di `weather_cache` già normalizzata in camelCase dall'adapter. */
export interface CachedRow {
  payload: unknown;
  fetchedAt: string;
}

/**
 * Accesso a `weather_cache`. Entrambi i metodi possono lanciare: la cache è
 * best-effort e il handler logga e prosegue, ma un fallimento silenzioso la
 * disattiverebbe di fatto senza lasciare traccia.
 */
export interface CacheStore {
  read(key: string): Promise<CachedRow | null>;
  write(key: string, payload: NormalizedPayload): Promise<void>;
}

/**
 * Log strutturato iniettabile. In produzione è `console.error` (i log della
 * Edge Function finiscono nella dashboard Supabase); nei test è un array su
 * cui asserire, così «il 502 dice perché» smette di essere una promessa e
 * diventa un test (N207).
 */
export type WeatherLog = (message: string, detail: Record<string, unknown>) => void;

/** Richieste ammesse per identità in un'ora. */
export const WEATHER_RATE_LIMIT_PER_HOUR = 60;

/** Contatore condiviso: le Edge Function sono stateless, la memoria di
 * processo non può contare fra worker diversi. `true` = richiesta ammessa. */
export interface RateLimiter {
  hit(bucketKey: string): Promise<boolean>;
}

export interface WeatherDeps {
  db: CacheStore;
  rateLimiter: RateLimiter;
  fetchUpstream: (url: URL) => Promise<Response>;
  now: () => Date;
  log: WeatherLog;
}

/**
 * IP osservato dal proxy davanti alla function, non quello dichiarato dal
 * chiamante.
 *
 * `x-forwarded-for` è una lista che i proxy **accodano**: un client che manda
 * già `x-forwarded-for: 1.2.3.4` fa arrivare `1.2.3.4, <ip reale>`. Il PRIMO
 * elemento è quindi testo scritto dall'attaccante — leggerlo gli lascerebbe
 * scegliere il proprio bucket e ruotarlo a ogni richiesta, cioè proprio il
 * buco che il rate limit deve chiudere (A78). Si legge l'ULTIMO elemento,
 * l'unico che ha aggiunto il nostro proxy, e prima ancora `cf-connecting-ip`:
 * Cloudflare sta davanti alle Edge Function Supabase e riscrive sempre
 * quell'header con l'IP che osserva, quindi il client non può falsificarlo.
 */
function clientIp(req: Request): string {
  const platform = (req.headers.get('cf-connecting-ip') ?? '').trim();
  if (platform) return platform;
  const chain = (req.headers.get('x-forwarded-for') ?? '')
    .split(',')
    .map((hop) => hop.trim())
    .filter((hop) => hop.length > 0);
  return chain.length > 0 ? chain[chain.length - 1] : '';
}

/**
 * Chiave del rate limit: l'utente quando c'è una sessione, altrimenti l'IP
 * del client visto dal proxy (vedi `clientIp`).
 */
export function requestIdentity(req: Request): string {
  const auth = req.headers.get('Authorization') ?? '';
  const token = auth.startsWith('Bearer ') ? auth.slice(7).trim() : '';
  const sub = jwtSubject(token);
  if (sub) return `uid:${sub}`;
  const ip = clientIp(req);
  return ip ? `ip:${ip}` : 'ip:unknown';
}

export function jsonResponse(
  body: unknown,
  status: number,
  extraHeaders: Record<string, string> = {},
): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json', ...extraHeaders },
  });
}

export function buildForecastUrl(lat: number, lon: number): URL {
  const url = new URL(OPEN_METEO_URL);
  // Stessa griglia della cache key (0.05° ≈ 5 km). Inoltrare le coordinate
  // grezze contraddiceva l'anonimizzazione dichiarata in cima al file e, di
  // fatto, imponeva a tutta la cella il punto esatto del primo chiamante
  // (N251). Oggi il client manda coordinate di spot pubblici, ma la fase 3
  // ("spot vicini", alert vento) manderà la posizione dell'utente.
  url.searchParams.set('latitude', roundCoord(lat).toFixed(2));
  url.searchParams.set('longitude', roundCoord(lon).toFixed(2));
  url.searchParams.set(
    'hourly',
    'wind_speed_10m,wind_gusts_10m,wind_direction_10m,temperature_2m',
  );
  url.searchParams.set('wind_speed_unit', 'kn');
  url.searchParams.set('forecast_days', '3');
  url.searchParams.set('timezone', 'auto');
  return url;
}

export async function handleWeather(req: Request, deps: WeatherDeps): Promise<Response> {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }
  if (req.method !== 'GET') {
    return jsonResponse({ error: 'method', reason: `${req.method} non supportato` }, 405);
  }

  const url = new URL(req.url);
  const validation = validateCoords(url.searchParams.get('lat'), url.searchParams.get('lon'));
  if (!validation.ok) {
    return jsonResponse({ error: validation.error }, 400);
  }
  const { lat, lon } = validation.value;
  const key = cacheKey(lat, lon);
  const now = deps.now();

  const bucket = requestIdentity(req);
  try {
    if (!(await deps.rateLimiter.hit(bucket))) {
      deps.log('weather rate limited', { bucket, key });
      return jsonResponse(
        { error: 'rate limit', reason: `max ${WEATHER_RATE_LIMIT_PER_HOUR} richieste/ora` },
        429,
        { 'Retry-After': '3600' },
      );
    }
  } catch (e) {
    // Fail-open deliberato: un contatore rotto non deve togliere il meteo a
    // tutti. Il log è l'unico segnale che la protezione è giù.
    deps.log('weather rate limiter failed', { bucket, message: String(e) });
  }

  let cached: CachedRow | null = null;
  try {
    cached = await deps.db.read(key);
  } catch (e) {
    deps.log('weather_cache select failed', { key, message: String(e) });
  }

  if (cached && isFresh(cached.fetchedAt, now)) {
    return jsonResponse({ ...(cached.payload as NormalizedPayload), cached: true }, 200);
  }

  // Ogni ramo di fallimento passa da qui: la causa finisce sia nei log del
  // progetto sia nel corpo della risposta come `reason`, così un 502 non è
  // più indistinguibile da un altro. Prima di rispondere 502 si riconsidera
  // la riga che abbiamo già in mano: scartare un forecast di mezz'ora fa per
  // restituire un errore è la scelta peggiore per l'utente (A79). La risposta
  // dichiara `stale: true` e porta il `fetchedAt` originale del payload — il
  // client mostra quanto è vecchio il dato, non lo spaccia per fresco.
  const failOrStale = (reason: string, detail: Record<string, unknown>): Response => {
    const servedStale = cached !== null && isFresh(cached.fetchedAt, now, STALE_TTL_MS);
    deps.log('weather upstream failed', { key, reason, servedStale, ...detail });
    if (servedStale && cached) {
      return jsonResponse(
        { ...(cached.payload as NormalizedPayload), cached: true, stale: true },
        200,
      );
    }
    return jsonResponse({ error: 'upstream', reason }, 502);
  };

  let upstream: Response;
  try {
    upstream = await deps.fetchUpstream(buildForecastUrl(lat, lon));
  } catch (e) {
    return failOrStale('fetch', { message: String(e) });
  }
  if (!upstream.ok) {
    return failOrStale('status', { status: upstream.status });
  }

  let raw: OpenMeteoResponse;
  try {
    raw = await upstream.json();
  } catch (e) {
    return failOrStale('json', { message: String(e) });
  }

  let normalized: NormalizedPayload;
  try {
    normalized = mapOpenMeteoResponse(raw);
  } catch (e) {
    // Risposta upstream inattesa/malformata: mai un payload inventato.
    return failOrStale('mapping', { message: String(e) });
  }

  try {
    await deps.db.write(key, normalized);
  } catch (e) {
    // Cache best-effort: il dato appena ottenuto si serve comunque.
    deps.log('weather_cache upsert failed', { key, message: String(e) });
  }

  return jsonResponse({ ...normalized, cached: false }, 200);
}
