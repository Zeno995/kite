import { assertEquals, assertThrows } from 'jsr:@std/assert@1';
import {
  CACHE_TTL_MS,
  cacheKey,
  isFresh,
  jwtSubject,
  localNaiveToUtcIso,
  mapOpenMeteoResponse,
  type OpenMeteoResponse,
  roundCoord,
  STALE_TTL_MS,
  tzOffsetSeconds,
  validateCoords,
} from './lib.ts';

// --- roundCoord / cacheKey ---

Deno.test('roundCoord arrotonda al passo di 0.05', () => {
  // toFixed(2) sul risultato: 0.05 non ha rappresentazione binaria esatta
  // (es. -249 * 0.05 = -12.450000000000001), lo stesso motivo per cui
  // cacheKey normalizza via formatCoord prima di comporre la chiave.
  assertEquals(roundCoord(37.66).toFixed(2), '37.65');
  assertEquals(roundCoord(37.6749).toFixed(2), '37.65');
  assertEquals(roundCoord(37.6751).toFixed(2), '37.70');
  assertEquals(roundCoord(-12.474).toFixed(2), '-12.45');
});

Deno.test('cacheKey e stabile per punti che arrotondano allo stesso valore', () => {
  assertEquals(cacheKey(37.66, 12.47), cacheKey(37.6499, 12.4501));
  assertEquals(cacheKey(37.66, 12.47), '37.65:12.45');
});

Deno.test('cacheKey distingue punti oltre la griglia 0.05', () => {
  const a = cacheKey(37.66, 12.47);
  const b = cacheKey(37.72, 12.47);
  assertEquals(a === b, false);
});

Deno.test('cacheKey gestisce coordinate negative', () => {
  assertEquals(cacheKey(-33.86, 151.2), '-33.85:151.20');
});

// --- validateCoords ---

Deno.test('validateCoords accetta lat/lon validi', () => {
  const result = validateCoords('37.66', '12.47');
  assertEquals(result, { ok: true, value: { lat: 37.66, lon: 12.47 } });
});

Deno.test('validateCoords rifiuta lat fuori range', () => {
  const result = validateCoords('999', '12.47');
  assertEquals(result.ok, false);
});

Deno.test('validateCoords rifiuta lon fuori range', () => {
  const result = validateCoords('37.66', '999');
  assertEquals(result.ok, false);
});

Deno.test('validateCoords rifiuta parametri mancanti', () => {
  assertEquals(validateCoords(null, '12.47').ok, false);
  assertEquals(validateCoords('37.66', null).ok, false);
  assertEquals(validateCoords(null, null).ok, false);
});

Deno.test('validateCoords rifiuta valori non numerici', () => {
  assertEquals(validateCoords('abc', '12.47').ok, false);
  assertEquals(validateCoords('37.66', 'xyz').ok, false);
});

Deno.test('validateCoords accetta i bordi esatti del range', () => {
  assertEquals(validateCoords('90', '180').ok, true);
  assertEquals(validateCoords('-90', '-180').ok, true);
});

// --- isFresh ---

Deno.test('isFresh true appena sotto il TTL', () => {
  const now = new Date('2026-08-04T12:00:00Z');
  const fetchedAt = new Date(now.getTime() - (CACHE_TTL_MS - 1000)).toISOString();
  assertEquals(isFresh(fetchedAt, now), true);
});

Deno.test('isFresh false appena sopra il TTL', () => {
  const now = new Date('2026-08-04T12:00:00Z');
  const fetchedAt = new Date(now.getTime() - (CACHE_TTL_MS + 1000)).toISOString();
  assertEquals(isFresh(fetchedAt, now), false);
});

Deno.test('isFresh false su timestamp non valido', () => {
  assertEquals(isFresh('not-a-date'), false);
});

Deno.test('isFresh con ttl esplicito: la finestra "stale" è 6 ore', () => {
  const now = new Date('2026-08-04T12:00:00Z');
  const twoHoursAgo = new Date(now.getTime() - 2 * 60 * 60 * 1000).toISOString();
  const sevenHoursAgo = new Date(now.getTime() - 7 * 60 * 60 * 1000).toISOString();

  assertEquals(isFresh(twoHoursAgo, now), false, 'fuori dal TTL di 30 min');
  assertEquals(isFresh(twoHoursAgo, now, STALE_TTL_MS), true, 'ancora servibile come stale');
  assertEquals(isFresh(sevenHoursAgo, now, STALE_TTL_MS), false);
});

Deno.test('STALE_TTL_MS è più largo del TTL di freschezza', () => {
  assertEquals(STALE_TTL_MS > CACHE_TTL_MS, true);
  assertEquals(STALE_TTL_MS, 6 * 60 * 60 * 1000);
});

// --- mapOpenMeteoResponse ---

Deno.test('mapOpenMeteoResponse: ISO UTC + localTime naive + offset/timezone nel payload', () => {
  // Lo Stagnone (Sicilia), agosto: UTC+2 => offset 7200s.
  const raw = {
    utc_offset_seconds: 7200,
    timezone: 'Europe/Rome',
    hourly: {
      time: ['2026-08-04T14:00', '2026-08-04T15:00'],
      wind_speed_10m: [14.2, 15.0],
      wind_gusts_10m: [19.8, 20.1],
      wind_direction_10m: [305, 310],
      temperature_2m: [28.4, 27.9],
    },
  };
  const result = mapOpenMeteoResponse(raw, '2026-08-04T10:00:00.000Z');
  assertEquals(result, {
    fetchedAt: '2026-08-04T10:00:00.000Z',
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
      {
        time: '2026-08-04T13:00:00.000Z',
        localTime: '2026-08-04T15:00',
        windKn: 15.0,
        gustKn: 20.1,
        dirDeg: 310,
        tempC: 27.9,
      },
    ],
  });
});

Deno.test('mapOpenMeteoResponse scarta le ore con un campo mancante invece di inventarlo', () => {
  const raw = {
    utc_offset_seconds: 0,
    timezone: 'GMT',
    hourly: {
      time: ['2026-08-04T09:00', '2026-08-04T10:00', '2026-08-04T11:00'],
      wind_speed_10m: [10, null, 12],
      wind_gusts_10m: [12, 14, 15],
      wind_direction_10m: [90, 95, 100],
      temperature_2m: [20, 21, 22],
    },
  } as unknown as OpenMeteoResponse;
  const result = mapOpenMeteoResponse(raw, '2026-08-04T10:00:00.000Z');
  assertEquals(result.hourly.length, 2);
  assertEquals(result.hourly.map((h) => h.localTime), ['2026-08-04T09:00', '2026-08-04T11:00']);
});

Deno.test('mapOpenMeteoResponse: temperature_2m assente => tempC null, il resto resta valido', () => {
  const raw = {
    utc_offset_seconds: 0,
    timezone: 'GMT',
    hourly: {
      time: ['2026-08-04T09:00'],
      wind_speed_10m: [10],
      wind_gusts_10m: [12],
      wind_direction_10m: [90],
    },
  } as unknown as OpenMeteoResponse;
  const result = mapOpenMeteoResponse(raw, '2026-08-04T10:00:00.000Z');
  assertEquals(result.hourly[0].tempC, null);
  assertEquals(result.hourly[0].windKn, 10);
});

Deno.test('mapOpenMeteoResponse gestisce offset negativo', () => {
  // Un punto fittizio a UTC-5. Bogotá non ha ora legale: l'offset scalare e
  // quello ricavato dalla tz IANA coincidono tutto l'anno.
  const raw = {
    utc_offset_seconds: -18000,
    timezone: 'America/Bogota',
    hourly: {
      time: ['2026-08-04T09:00'],
      wind_speed_10m: [10],
      wind_gusts_10m: [12],
      wind_direction_10m: [90],
    },
  };
  const result = mapOpenMeteoResponse(raw, '2026-08-04T14:00:00.000Z');
  assertEquals(result.hourly[0].time, '2026-08-04T14:00:00.000Z');
});

Deno.test('mapOpenMeteoResponse gestisce hourly vuoto', () => {
  const raw = {
    utc_offset_seconds: 0,
    timezone: 'GMT',
    hourly: { time: [], wind_speed_10m: [], wind_gusts_10m: [], wind_direction_10m: [] },
  };
  const result = mapOpenMeteoResponse(raw, '2026-08-04T10:00:00.000Z');
  assertEquals(result.hourly, []);
});

Deno.test('mapOpenMeteoResponse: una serie non-array fa fallire tutto invece di produrre NaN (A81)', () => {
  const raw = {
    utc_offset_seconds: 7200,
    timezone: 'Europe/Rome',
    hourly: {
      time: ['2026-08-04T14:00'],
      wind_speed_10m: 14.2, // upstream cambia forma: scalare invece di array
      wind_gusts_10m: [19.8],
      wind_direction_10m: [305],
    },
  } as unknown as OpenMeteoResponse;

  assertThrows(
    () => mapOpenMeteoResponse(raw, '2026-08-04T10:00:00.000Z'),
    Error,
    'wind_speed_10m',
  );
});

Deno.test('mapOpenMeteoResponse: serie più corta di time => throw, mai indici disallineati (A81)', () => {
  const raw = {
    utc_offset_seconds: 7200,
    timezone: 'Europe/Rome',
    hourly: {
      time: ['2026-08-04T14:00', '2026-08-04T15:00', '2026-08-04T16:00'],
      wind_speed_10m: [14.2, 15.0, 15.4],
      wind_gusts_10m: [19.8, 20.1],
      wind_direction_10m: [305, 310, 312],
    },
  } as unknown as OpenMeteoResponse;

  assertThrows(
    () => mapOpenMeteoResponse(raw, '2026-08-04T10:00:00.000Z'),
    Error,
    'wind_gusts_10m',
  );
});

Deno.test('mapOpenMeteoResponse: se NESSUNA ora è utilizzabile lancia invece di restituire un payload vuoto (A81)', () => {
  const raw = {
    utc_offset_seconds: 7200,
    timezone: 'Europe/Rome',
    hourly: {
      time: ['2026-08-04T14:00', '2026-08-04T15:00'],
      wind_speed_10m: [null, null],
      wind_gusts_10m: [19.8, 20.1],
      wind_direction_10m: [305, 310],
    },
  } as unknown as OpenMeteoResponse;

  assertThrows(
    () => mapOpenMeteoResponse(raw, '2026-08-04T10:00:00.000Z'),
    Error,
    'nessuna ora utilizzabile',
  );
});

Deno.test('mapOpenMeteoResponse: timezone/offset assenti => throw (il client conta su di essi)', () => {
  const raw = {
    hourly: {
      time: ['2026-08-04T14:00'],
      wind_speed_10m: [14.2],
      wind_gusts_10m: [19.8],
      wind_direction_10m: [305],
    },
  } as unknown as OpenMeteoResponse;

  assertThrows(() => mapOpenMeteoResponse(raw, '2026-08-04T10:00:00.000Z'), Error, 'timezone');
});

// --- fuso dello spot e DST (A109) ---

Deno.test('tzOffsetSeconds segue la transizione DST e tollera una tz sconosciuta', () => {
  // Domenica 25 ottobre 2026: l'Europa torna all'ora solare alle 03:00
  // locali, cioè alle 01:00 UTC.
  assertEquals(tzOffsetSeconds('Europe/Rome', Date.parse('2026-10-25T00:00:00Z')), 7200);
  assertEquals(tzOffsetSeconds('Europe/Rome', Date.parse('2026-10-25T02:00:00Z')), 3600);
  assertEquals(tzOffsetSeconds('America/Fortaleza', Date.parse('2026-08-04T12:00:00Z')), -10800);
  assertEquals(tzOffsetSeconds('Not/AZone', Date.parse('2026-10-25T02:00:00Z')), null);
});

Deno.test('localNaiveToUtcIso usa la tz IANA quando c\'è, l\'offset scalare quando manca', () => {
  // 14:00 del 25/10 sono CET (+1): l'offset scalare +2, catturato al momento
  // della richiesta di sabato, darebbe un'ora in meno.
  assertEquals(localNaiveToUtcIso('2026-10-25T14:00', 7200, 'Europe/Rome'), '2026-10-25T13:00:00.000Z');
  assertEquals(localNaiveToUtcIso('2026-10-25T14:00', 7200), '2026-10-25T12:00:00.000Z');
  assertEquals(localNaiveToUtcIso('2026-10-25T14:00', 7200, 'Not/AZone'), '2026-10-25T12:00:00.000Z');
});

Deno.test('mapOpenMeteoResponse: la fine del DST non sposta le ore successive (A109)', () => {
  const raw = {
    // Offset catturato da Open-Meteo al momento della richiesta (sabato,
    // ancora ora legale): vale solo per le prime ore della finestra.
    utc_offset_seconds: 7200,
    timezone: 'Europe/Rome',
    hourly: {
      time: ['2026-10-25T01:00', '2026-10-25T14:00', '2026-10-26T09:00'],
      wind_speed_10m: [12, 18, 14],
      wind_gusts_10m: [15, 24, 19],
      wind_direction_10m: [270, 280, 290],
      temperature_2m: [16, 19, 15],
    },
  };
  const result = mapOpenMeteoResponse(raw, '2026-10-24T09:00:00.000Z');

  assertEquals(result.hourly.map((h) => h.time), [
    '2026-10-24T23:00:00.000Z', // 01:00 CEST (+2), prima della transizione
    '2026-10-25T13:00:00.000Z', // 14:00 CET  (+1), dopo la transizione
    '2026-10-26T08:00:00.000Z', // 09:00 CET  (+1)
  ]);
  // Le etichette locali restano quelle di Open-Meteo, già DST-aware.
  assertEquals(result.hourly.map((h) => h.localTime), [
    '2026-10-25T01:00',
    '2026-10-25T14:00',
    '2026-10-26T09:00',
  ]);
});

Deno.test('mapOpenMeteoResponse: fuori dalle transizioni il risultato è identico a prima', () => {
  const raw = {
    utc_offset_seconds: 7200,
    timezone: 'Europe/Rome',
    hourly: {
      time: ['2026-08-04T14:00', '2026-08-04T15:00'],
      wind_speed_10m: [14.2, 15.0],
      wind_gusts_10m: [19.8, 20.1],
      wind_direction_10m: [305, 310],
      temperature_2m: [28.4, 27.9],
    },
  };
  const result = mapOpenMeteoResponse(raw, '2026-08-04T10:00:00.000Z');

  assertEquals(result.hourly.map((h) => h.time), [
    '2026-08-04T12:00:00.000Z',
    '2026-08-04T13:00:00.000Z',
  ]);
});

// --- identità del chiamante (A78) ---

function jwt(payload: Record<string, unknown>): string {
  const b64 = (o: unknown) =>
    btoa(JSON.stringify(o)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  return `${b64({ alg: 'HS256', typ: 'JWT' })}.${b64(payload)}.firma-non-verificata`;
}

Deno.test('jwtSubject estrae il sub da un JWT ben formato', () => {
  assertEquals(jwtSubject(jwt({ sub: 'ab12', role: 'authenticated' })), 'ab12');
});

Deno.test('jwtSubject: anon key senza sub => null (si ricadrà sull IP)', () => {
  assertEquals(jwtSubject(jwt({ role: 'anon', iss: 'supabase' })), null);
});

Deno.test('jwtSubject non lancia su input spazzatura', () => {
  assertEquals(jwtSubject(''), null);
  assertEquals(jwtSubject('non-un-jwt'), null);
  assertEquals(jwtSubject('a.b.c'), null);
  assertEquals(jwtSubject(`${'x'.repeat(4)}.${'!'.repeat(5)}.y`), null);
});
