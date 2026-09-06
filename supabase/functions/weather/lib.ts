// Logica pura per la Edge Function `weather`: nessuna I/O (fetch/DB) qui,
// solo trasformazioni testabili in isolamento con `deno test`. index.ts
// orchestra fetch verso Open-Meteo e lettura/scrittura della cache.

export interface NormalizedHourly {
  /** Istante assoluto in ISO UTC — usato solo per il confronto con "adesso". */
  time: string;
  /**
   * Ora di orologio **allo spot**, naive e senza offset, esattamente come
   * Open-Meteo la restituisce con `timezone=auto` (es. "2026-08-04T14:00").
   * È questa (non `time` riconvertita nel fuso del telefono) a dare etichette
   * e bucket giornalieri corretti per uno spot fuori dal fuso dell'utente
   * (audit 11/90); essendo per-riga è anche DST-aware.
   */
  localTime: string;
  windKn: number;
  gustKn: number;
  dirDeg: number;
  /** `null` quando l'upstream non fornisce la temperatura per quell'ora. */
  tempC: number | null;
}

export interface NormalizedPayload {
  fetchedAt: string;
  source: 'open-meteo';
  /** IANA, es. "America/Fortaleza" — informativo, il client usa l'offset. */
  timezone: string;
  utcOffsetSeconds: number;
  hourly: NormalizedHourly[];
}

export const CACHE_TTL_MS = 30 * 60 * 1000; // 30 minuti

/** Arrotonda una coordinata al passo di 0.05° (~5km). */
export function roundCoord(value: number): number {
  return Math.round(value / 0.05) * 0.05;
}

// toFixed(2) dopo l'arrotondamento: 0.05 non ha rappresentazione binaria
// esatta, senza normalizzare la stessa coordinata puo' produrre stringhe
// diverse (es. "37.650000000000006") e quindi cache-key diverse per lo
// stesso punto arrotondato.
function formatCoord(value: number): string {
  return roundCoord(value).toFixed(2);
}

/** Chiave di cache stabile: lat/lon arrotondati a 0.05° (~5km). */
export function cacheKey(lat: number, lon: number): string {
  return `${formatCoord(lat)}:${formatCoord(lon)}`;
}

export interface ValidatedCoords {
  lat: number;
  lon: number;
}

export type ValidationResult =
  | { ok: true; value: ValidatedCoords }
  | { ok: false; error: string };

/** Valida i parametri query lat/lon: presenti, numerici, in range. */
export function validateCoords(
  latParam: string | null,
  lonParam: string | null,
): ValidationResult {
  if (!latParam || !lonParam) {
    return { ok: false, error: 'missing lat/lon' };
  }
  const lat = Number(latParam);
  const lon = Number(lonParam);
  if (!Number.isFinite(lat) || !Number.isFinite(lon)) {
    return { ok: false, error: 'lat/lon non numerici' };
  }
  if (lat < -90 || lat > 90) {
    return { ok: false, error: 'lat fuori range (-90..90)' };
  }
  if (lon < -180 || lon > 180) {
    return { ok: false, error: 'lon fuori range (-180..180)' };
  }
  return { ok: true, value: { lat, lon } };
}

/** true se il payload in cache e' ancora entro il TTL (30 min). */
export function isFresh(fetchedAtIso: string, now: Date = new Date()): boolean {
  const fetchedAt = new Date(fetchedAtIso).getTime();
  if (Number.isNaN(fetchedAt)) return false;
  return now.getTime() - fetchedAt < CACHE_TTL_MS;
}

// --- Mapping risposta Open-Meteo -> payload normalizzato ---

export interface OpenMeteoHourly {
  time: string[];
  wind_speed_10m: number[];
  wind_gusts_10m: number[];
  wind_direction_10m: number[];
  temperature_2m?: number[];
}

export interface OpenMeteoResponse {
  utc_offset_seconds: number;
  timezone: string;
  hourly: OpenMeteoHourly;
}

/**
 * `timezone=auto` in Open-Meteo restituisce orari locali dello spot SENZA
 * offset nell'ISO (es. "2026-08-04T14:00"). Interpretando la stringa naive
 * come se fosse UTC otteniamo lo stesso valore di orologio del locale;
 * sottraendo l'offset (locale = UTC + offset => UTC = locale - offset)
 * arriviamo all'istante UTC corretto. La stringa naive viene comunque
 * propagata come `localTime`: il client ne ha bisogno per etichettare e
 * raggruppare le ore nel fuso dello spot.
 */
function localNaiveToUtcIso(localTime: string, utcOffsetSeconds: number): string {
  const asIfUtc = new Date(`${localTime}:00Z`);
  const utcMs = asIfUtc.getTime() - utcOffsetSeconds * 1000;
  return new Date(utcMs).toISOString();
}

function finiteOrNull(value: unknown): number | null {
  return typeof value === 'number' && Number.isFinite(value) ? value : null;
}

/**
 * Mappa la risposta Open-Meteo nel formato normalizzato del contratto. Le ore
 * con un campo vento mancante/non numerico vengono **scartate**, non riempite
 * con uno zero: una singola lacuna upstream non deve né inventare un dato né
 * far cadere l'intero forecast (audit 38, lato client e lato server).
 */
export function mapOpenMeteoResponse(
  data: OpenMeteoResponse,
  fetchedAt: string = new Date().toISOString(),
): NormalizedPayload {
  const { time, wind_speed_10m, wind_gusts_10m, wind_direction_10m, temperature_2m } = data.hourly;
  const hourly: NormalizedHourly[] = [];
  for (let i = 0; i < time.length; i++) {
    const localTime = time[i];
    const windKn = finiteOrNull(wind_speed_10m?.[i]);
    const gustKn = finiteOrNull(wind_gusts_10m?.[i]);
    const dirDeg = finiteOrNull(wind_direction_10m?.[i]);
    if (typeof localTime !== 'string' || windKn === null || gustKn === null || dirDeg === null) {
      continue;
    }
    hourly.push({
      time: localNaiveToUtcIso(localTime, data.utc_offset_seconds),
      localTime,
      windKn,
      gustKn,
      dirDeg,
      tempC: finiteOrNull(temperature_2m?.[i]),
    });
  }
  return {
    fetchedAt,
    source: 'open-meteo',
    timezone: data.timezone,
    utcOffsetSeconds: data.utc_offset_seconds,
    hourly,
  };
}
