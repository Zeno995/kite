// Copertura dell'orchestrazione della Edge Function `weather` (N6): fino a
// ieri viveva dentro la closure di `Deno.serve` con `createClient` e `fetch`
// globali, quindi `deno test` non la vedeva. Qui ogni I/O passa da
// `WeatherDeps`, così cache hit/miss, 502, upsert best-effort, CORS e metodo
// sono asseribili senza rete e senza database.
import { assertEquals, assertStringIncludes } from 'jsr:@std/assert@1';
import {
  handleWeather,
  type CachedRow,
  type CacheStore,
  type RateLimiter,
  type WeatherDeps,
} from './handler.ts';
import { CACHE_TTL_MS, type NormalizedPayload } from './lib.ts';

const NOW = new Date('2026-08-04T12:00:00.000Z');

/** Payload normalizzato nella forma prodotta da E1.8. */
function payload(fetchedAt: string): NormalizedPayload {
  return {
    fetchedAt,
    source: 'open-meteo',
    timezone: 'Europe/Rome',
    utcOffsetSeconds: 7200,
    hourly: [
      {
        time: '2026-08-04T12:00:00.000Z',
        localTime: '2026-08-04T14:00',
        windKn: 14.2,
        gustKn: 19.8,
        dirDeg: 305,
        tempC: 28.4,
      },
    ],
  };
}

class FakeCacheStore implements CacheStore {
  constructor(public row: CachedRow | null = null) {}

  readonly readCalls: string[] = [];
  readonly writes: Array<{ key: string; payload: NormalizedPayload }> = [];
  failRead = false;
  failWrite = false;

  read(key: string): Promise<CachedRow | null> {
    this.readCalls.push(key);
    if (this.failRead) return Promise.reject(new Error('select boom'));
    return Promise.resolve(this.row);
  }

  write(key: string, value: NormalizedPayload): Promise<void> {
    if (this.failWrite) return Promise.reject(new Error('upsert boom'));
    this.writes.push({ key, payload: value });
    return Promise.resolve();
  }
}

class FakeRateLimiter implements RateLimiter {
  constructor(public allow = true) {}

  readonly keys: string[] = [];
  fail = false;

  hit(bucketKey: string): Promise<boolean> {
    this.keys.push(bucketKey);
    if (this.fail) return Promise.reject(new Error('rpc boom'));
    return Promise.resolve(this.allow);
  }
}

interface Harness {
  deps: WeatherDeps;
  store: FakeCacheStore;
  fetched: URL[];
  logs: Array<{ message: string; detail: Record<string, unknown> }>;
  rateLimiter: FakeRateLimiter;
}

function harness(
  respond: (url: URL) => Promise<Response>,
  store: FakeCacheStore = new FakeCacheStore(),
  now: Date = NOW,
  rateLimiter: FakeRateLimiter = new FakeRateLimiter(),
): Harness {
  const fetched: URL[] = [];
  const logs: Array<{ message: string; detail: Record<string, unknown> }> = [];
  return {
    store,
    fetched,
    logs,
    rateLimiter,
    deps: {
      db: store,
      rateLimiter,
      fetchUpstream: (url: URL) => {
        fetched.push(url);
        return respond(url);
      },
      now: () => now,
      log: (message, detail) => logs.push({ message, detail }),
    },
  };
}

const OPEN_METEO_BODY = {
  utc_offset_seconds: 7200,
  timezone: 'Europe/Rome',
  hourly: {
    time: ['2026-08-04T14:00'],
    wind_speed_10m: [14.2],
    wind_gusts_10m: [19.8],
    wind_direction_10m: [305],
    temperature_2m: [28.4],
  },
};

const okUpstream = (): Promise<Response> =>
  Promise.resolve(new Response(JSON.stringify(OPEN_METEO_BODY), { status: 200 }));

const never = (): Promise<Response> => {
  throw new Error('fetchUpstream non doveva essere chiamata');
};

function get(query = 'lat=37.66&lon=12.47'): Request {
  return new Request(`https://edge.test/weather?${query}`);
}

// --- metodo e CORS (N105) ---

Deno.test('OPTIONS: preflight risponde 200 con gli header CORS, non 400', async () => {
  const h = harness(never);
  const res = await handleWeather(new Request('https://edge.test/weather', { method: 'OPTIONS' }), h.deps);

  assertEquals(res.status, 200);
  assertEquals(res.headers.get('Access-Control-Allow-Origin'), '*');
  assertStringIncludes(res.headers.get('Access-Control-Allow-Headers') ?? '', 'authorization');
  assertEquals(h.fetched.length, 0);
});

Deno.test('POST viene rifiutato con 405, non trattato come una GET', async () => {
  const h = harness(never);
  const res = await handleWeather(
    new Request('https://edge.test/weather?lat=37.66&lon=12.47', { method: 'POST' }),
    h.deps,
  );

  assertEquals(res.status, 405);
  assertEquals((await res.json()).error, 'method');
  assertEquals(h.store.readCalls.length, 0);
});

Deno.test('anche una risposta di errore porta gli header CORS', async () => {
  const h = harness(never);
  const res = await handleWeather(get('lat=37.66'), h.deps);

  assertEquals(res.status, 400);
  assertEquals(res.headers.get('Access-Control-Allow-Origin'), '*');
  assertEquals((await res.json()).error, 'missing lat/lon');
});

// --- cache hit / miss (N6) ---

Deno.test('cache fresca: 200 cached:true e nessuna fetch upstream', async () => {
  const fresh = new Date(NOW.getTime() - (CACHE_TTL_MS - 1000)).toISOString();
  const store = new FakeCacheStore({ payload: payload(fresh), fetchedAt: fresh });
  const h = harness(never, store);

  const res = await handleWeather(get(), h.deps);
  const body = await res.json();

  assertEquals(res.status, 200);
  assertEquals(body.cached, true);
  assertEquals(body.hourly.length, 1);
  assertEquals(h.store.readCalls, ['37.65:12.45']);
  assertEquals(h.fetched.length, 0);
});

Deno.test('cache scaduta: fetch upstream, upsert e 200 cached:false', async () => {
  const stale = new Date(NOW.getTime() - (CACHE_TTL_MS + 60_000)).toISOString();
  const store = new FakeCacheStore({ payload: payload(stale), fetchedAt: stale });
  const h = harness(okUpstream, store);

  const res = await handleWeather(get(), h.deps);
  const body = await res.json();

  assertEquals(res.status, 200);
  assertEquals(body.cached, false);
  assertEquals(body.hourly[0].localTime, '2026-08-04T14:00');
  assertEquals(h.fetched.length, 1);
  assertEquals(h.store.writes.length, 1);
  assertEquals(h.store.writes[0].key, '37.65:12.45');
});

Deno.test('una lettura di cache rotta viene loggata e non blocca la risposta', async () => {
  const store = new FakeCacheStore();
  store.failRead = true;
  const h = harness(okUpstream, store);

  const res = await handleWeather(get(), h.deps);

  assertEquals(res.status, 200);
  assertEquals(h.fetched.length, 1);
  assertEquals(h.logs.map((l) => l.message), ['weather_cache select failed']);
});

Deno.test('un upsert rotto viene loggato ma il dato appena preso si serve comunque', async () => {
  const store = new FakeCacheStore();
  store.failWrite = true;
  const h = harness(okUpstream, store);

  const res = await handleWeather(get(), h.deps);

  assertEquals(res.status, 200);
  assertEquals((await res.json()).cached, false);
  assertEquals(h.logs.map((l) => l.message), ['weather_cache upsert failed']);
});

// --- fallimenti upstream: log + reason (N207) ---

Deno.test('upstream 500: 502 con reason "status" e una riga di log con lo status', async () => {
  const h = harness(() => Promise.resolve(new Response('boom', { status: 500 })));

  const res = await handleWeather(get(), h.deps);
  const body = await res.json();

  assertEquals(res.status, 502);
  assertEquals(body.error, 'upstream');
  assertEquals(body.reason, 'status');
  assertEquals(h.logs.length, 1);
  assertEquals(h.logs[0].message, 'weather upstream failed');
  assertEquals(h.logs[0].detail.status, 500);
  assertEquals(h.logs[0].detail.key, '37.65:12.45');
});

Deno.test('fetch che lancia: 502 reason "fetch" con il messaggio nel log', async () => {
  const h = harness(() => Promise.reject(new Error('connection reset')));

  const res = await handleWeather(get(), h.deps);

  assertEquals(res.status, 502);
  assertEquals((await res.json()).reason, 'fetch');
  assertStringIncludes(String(h.logs[0].detail.message), 'connection reset');
});

Deno.test('body non-JSON: 502 reason "json"', async () => {
  const h = harness(() => Promise.resolve(new Response('<html>502</html>', { status: 200 })));

  const res = await handleWeather(get(), h.deps);

  assertEquals(res.status, 502);
  assertEquals((await res.json()).reason, 'json');
  assertEquals(h.logs[0].detail.reason, 'json');
});

Deno.test('campo Open-Meteo rinominato: 502 reason "mapping", mai un payload inventato', async () => {
  const h = harness(() =>
    Promise.resolve(
      new Response(
        JSON.stringify({ utc_offset_seconds: 7200, timezone: 'Europe/Rome', hourly: {} }),
        { status: 200 },
      ),
    ),
  );

  const res = await handleWeather(get(), h.deps);

  assertEquals(res.status, 502);
  assertEquals((await res.json()).reason, 'mapping');
  assertEquals(h.store.writes.length, 0);
});

// --- coordinate inoltrate upstream (N251) ---

Deno.test('upstream riceve le coordinate arrotondate a 0.05°, non quelle grezze', async () => {
  const h = harness(okUpstream);

  await handleWeather(get('lat=37.66123&lon=12.47987'), h.deps);

  assertEquals(h.fetched.length, 1);
  assertEquals(h.fetched[0].searchParams.get('latitude'), '37.65');
  assertEquals(h.fetched[0].searchParams.get('longitude'), '12.50');
  assertEquals(h.store.readCalls, ['37.65:12.50']);
});

Deno.test('due punti nella stessa cella producono la stessa URL upstream', async () => {
  const a = harness(okUpstream);
  const b = harness(okUpstream);

  await handleWeather(get('lat=37.66&lon=12.47'), a.deps);
  await handleWeather(get('lat=37.6499&lon=12.4501'), b.deps);

  assertEquals(a.fetched[0].toString(), b.fetched[0].toString());
});

// --- payload upstream malformato non finisce in cache (A81) ---

Deno.test('serie disallineate: 502 reason "mapping" e cache non scritta', async () => {
  const h = harness(() =>
    Promise.resolve(
      new Response(
        JSON.stringify({
          utc_offset_seconds: 7200,
          timezone: 'Europe/Rome',
          hourly: {
            time: ['2026-08-04T14:00', '2026-08-04T15:00'],
            wind_speed_10m: [14.2],
            wind_gusts_10m: [19.8, 20.1],
            wind_direction_10m: [305, 310],
          },
        }),
        { status: 200 },
      ),
    ),
  );

  const res = await handleWeather(get(), h.deps);

  assertEquals(res.status, 502);
  assertEquals((await res.json()).reason, 'mapping');
  assertEquals(h.store.writes.length, 0);
  assertStringIncludes(String(h.logs[0].detail.message), 'wind_speed_10m');
});

// --- fallback sulla cache stantia invece del 502 (A79) ---

Deno.test('upstream giù + cache di 31 minuti: 200 stale invece di 502', async () => {
  const at = new Date(NOW.getTime() - 31 * 60_000).toISOString();
  const store = new FakeCacheStore({ payload: payload(at), fetchedAt: at });
  const h = harness(() => Promise.resolve(new Response('nope', { status: 503 })), store);

  const res = await handleWeather(get(), h.deps);
  const body = await res.json();

  assertEquals(res.status, 200);
  assertEquals(body.cached, true);
  assertEquals(body.stale, true);
  assertEquals(body.fetchedAt, at);
  assertEquals(body.hourly.length, 1);
  // Il fallback non nasconde la causa: resta la riga di log.
  assertEquals(h.logs[0].detail.reason, 'status');
  assertEquals(h.logs[0].detail.servedStale, true);
});

Deno.test('la fetch che va in timeout ricade sulla cache stantia', async () => {
  const at = new Date(NOW.getTime() - 45 * 60_000).toISOString();
  const store = new FakeCacheStore({ payload: payload(at), fetchedAt: at });
  const h = harness(() => Promise.reject(new DOMException('Signal timed out.', 'TimeoutError')), store);

  const res = await handleWeather(get(), h.deps);

  assertEquals(res.status, 200);
  assertEquals((await res.json()).stale, true);
});

Deno.test('cache più vecchia di 6 ore: si torna al 502, mai un forecast di ieri', async () => {
  const at = new Date(NOW.getTime() - 7 * 60 * 60 * 1000).toISOString();
  const store = new FakeCacheStore({ payload: payload(at), fetchedAt: at });
  const h = harness(() => Promise.resolve(new Response('nope', { status: 503 })), store);

  const res = await handleWeather(get(), h.deps);

  assertEquals(res.status, 502);
  assertEquals((await res.json()).reason, 'status');
});

Deno.test('senza nulla in cache resta il 502', async () => {
  const h = harness(() => Promise.resolve(new Response('nope', { status: 503 })));

  const res = await handleWeather(get(), h.deps);

  assertEquals(res.status, 502);
  assertEquals(h.logs[0].detail.servedStale, false);
});

// --- rate limit (A78) ---

function authed(sub: string, query = 'lat=37.66&lon=12.47'): Request {
  const b64 = (o: unknown) =>
    btoa(JSON.stringify(o)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  const token = `${b64({ alg: 'HS256' })}.${b64({ sub })}.sig`;
  return new Request(`https://edge.test/weather?${query}`, {
    headers: { Authorization: `Bearer ${token}` },
  });
}

Deno.test('la chiave del rate limit è l uid quando il JWT ha un sub', async () => {
  const h = harness(okUpstream);

  await handleWeather(authed('rider-1'), h.deps);

  assertEquals(h.rateLimiter.keys, ['uid:rider-1']);
});

Deno.test('senza sub si usa l ultimo IP di x-forwarded-for, non quello scritto dal client', async () => {
  const h = harness(okUpstream);
  // Il client ha mandato `x-forwarded-for: 1.2.3.4`; il proxy ha accodato
  // l'IP che ha davvero osservato.
  const req = new Request('https://edge.test/weather?lat=37.66&lon=12.47', {
    headers: { 'x-forwarded-for': '1.2.3.4, 203.0.113.7' },
  });

  await handleWeather(req, h.deps);

  assertEquals(h.rateLimiter.keys, ['ip:203.0.113.7']);
});

Deno.test('falsificare x-forwarded-for non cambia bucket a ogni richiesta (A78)', async () => {
  const h = harness(okUpstream);

  for (const spoof of ['1.2.3.4', '5.6.7.8', '9.9.9.9']) {
    const req = new Request('https://edge.test/weather?lat=37.66&lon=12.47', {
      headers: { 'x-forwarded-for': `${spoof}, 203.0.113.7` },
    });
    await handleWeather(req, h.deps);
  }

  assertEquals(h.rateLimiter.keys, ['ip:203.0.113.7', 'ip:203.0.113.7', 'ip:203.0.113.7']);
});

Deno.test('cf-connecting-ip batte x-forwarded-for: è il proxy a scriverlo', async () => {
  const h = harness(okUpstream);
  const req = new Request('https://edge.test/weather?lat=37.66&lon=12.47', {
    headers: { 'x-forwarded-for': '1.2.3.4, 5.6.7.8', 'cf-connecting-ip': '203.0.113.9' },
  });

  await handleWeather(req, h.deps);

  assertEquals(h.rateLimiter.keys, ['ip:203.0.113.9']);
});

Deno.test('senza alcun header di IP il bucket è ip:unknown', async () => {
  const h = harness(okUpstream);
  const req = new Request('https://edge.test/weather?lat=37.66&lon=12.47', {
    headers: { 'x-forwarded-for': ' , ' },
  });

  await handleWeather(req, h.deps);

  assertEquals(h.rateLimiter.keys, ['ip:unknown']);
});

Deno.test('oltre il limite: 429 con Retry-After, nessuna fetch e nessuna lettura di cache', async () => {
  const h = harness(never, new FakeCacheStore(), NOW, new FakeRateLimiter(false));

  const res = await handleWeather(authed('rider-1'), h.deps);
  const body = await res.json();

  assertEquals(res.status, 429);
  assertEquals(body.error, 'rate limit');
  assertEquals(res.headers.get('Retry-After'), '3600');
  assertEquals(res.headers.get('Access-Control-Allow-Origin'), '*');
  assertEquals(h.fetched.length, 0);
  assertEquals(h.store.readCalls.length, 0);
  assertEquals(h.logs[0].message, 'weather rate limited');
  assertEquals(h.logs[0].detail.bucket, 'uid:rider-1');
});

Deno.test('un limiter rotto non blocca il meteo: fail-open con log', async () => {
  const limiter = new FakeRateLimiter();
  limiter.fail = true;
  const h = harness(okUpstream, new FakeCacheStore(), NOW, limiter);

  const res = await handleWeather(authed('rider-1'), h.deps);

  assertEquals(res.status, 200);
  assertEquals(h.logs.map((l) => l.message), ['weather rate limiter failed']);
});

Deno.test('OPTIONS e metodi non ammessi non consumano quota', async () => {
  const h = harness(never);

  await handleWeather(new Request('https://edge.test/weather', { method: 'OPTIONS' }), h.deps);
  await handleWeather(new Request('https://edge.test/weather', { method: 'DELETE' }), h.deps);

  assertEquals(h.rateLimiter.keys, []);
});
