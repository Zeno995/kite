// Logica pura per la Edge Function `weather`: nessuna I/O (fetch/DB) qui,
// solo trasformazioni testabili in isolamento con `deno test`. index.ts
// orchestra fetch verso Open-Meteo e lettura/scrittura della cache.

export interface NormalizedHourly {
  time: string;
  windKn: number;
  gustKn: number;
  dirDeg: number;
}

export interface NormalizedPayload {
  fetchedAt: string;
  source: 'open-meteo';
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
}

export interface OpenMeteoResponse {
  utc_offset_seconds: number;
  hourly: OpenMeteoHourly;
}

/**
 * `timezone=auto` in Open-Meteo restituisce orari locali dello spot SENZA
 * offset nell'ISO (es. "2026-08-04T14:00"). Interpretando la stringa naive
 * come se fosse UTC otteniamo lo stesso valore di orologio del locale;
 * sottraendo l'offset (locale = UTC + offset => UTC = locale - offset)
 * arriviamo all'istante UTC corretto, cosi' il client fa i conti in modo
 * uniforme senza conoscere il fuso dello spot.
 */
function localNaiveToUtcIso(localTime: string, utcOffsetSeconds: number): string {
  const asIfUtc = new Date(`${localTime}:00Z`);
  const utcMs = asIfUtc.getTime() - utcOffsetSeconds * 1000;
  return new Date(utcMs).toISOString();
}

/** Mappa la risposta Open-Meteo nel formato normalizzato del contratto. */
export function mapOpenMeteoResponse(
  data: OpenMeteoResponse,
  fetchedAt: string = new Date().toISOString(),
): NormalizedPayload {
  const { time, wind_speed_10m, wind_gusts_10m, wind_direction_10m } = data.hourly;
  const hourly: NormalizedHourly[] = time.map((t, i) => ({
    time: localNaiveToUtcIso(t, data.utc_offset_seconds),
    windKn: wind_speed_10m[i],
    gustKn: wind_gusts_10m[i],
    dirDeg: wind_direction_10m[i],
  }));
  return { fetchedAt, source: 'open-meteo', hourly };
}
