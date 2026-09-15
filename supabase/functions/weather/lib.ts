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

export const CACHE_TTL_MS = 30 * 60 * 1000; // 30 minuti: oltre, si rinfresca
/**
 * Finestra entro cui un payload scaduto è ancora meglio di niente: se
 * Open-Meteo non risponde, un forecast orario di due ore fa resta utilizzabile
 * (il vento delle prossime ore è già dentro quelle 72 righe), un 502 no.
 * Oltre le 6 ore si preferisce dichiarare l'indisponibilità.
 */
export const STALE_TTL_MS = 6 * 60 * 60 * 1000;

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

/** true se il payload in cache è entro [ttlMs] (default: TTL di freschezza). */
export function isFresh(
  fetchedAtIso: string,
  now: Date = new Date(),
  ttlMs: number = CACHE_TTL_MS,
): boolean {
  const fetchedAt = new Date(fetchedAtIso).getTime();
  if (Number.isNaN(fetchedAt)) return false;
  return now.getTime() - fetchedAt < ttlMs;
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
 * Offset in secondi della timezone IANA `timeZone` **in quell'istante**.
 * `Intl.DateTimeFormat` con `timeZone` formatta l'istante nel fuso richiesto:
 * reinterpretando quei campi come se fossero UTC e sottraendo l'istante di
 * partenza si ottiene l'offset del momento, DST inclusa. `null` quando la tz
 * non è riconosciuta dal runtime: il chiamante ricade sull'offset scalare.
 */
export function tzOffsetSeconds(timeZone: string, utcMs: number): number | null {
  let parts: Intl.DateTimeFormatPart[];
  try {
    parts = new Intl.DateTimeFormat('en-US', {
      timeZone,
      hourCycle: 'h23',
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
      hour: '2-digit',
      minute: '2-digit',
      second: '2-digit',
    }).formatToParts(new Date(utcMs));
  } catch {
    // Unica eccezione alla regola "mai un catch muto": qui il fallimento è
    // l'informazione (tz sconosciuta) e il chiamante la gestisce.
    return null;
  }
  const field = (type: string): number => Number(parts.find((p) => p.type === type)?.value);
  const hour = field('hour') === 24 ? 0 : field('hour'); // alcuni runtime rendono mezzanotte come 24
  const asUtc = Date.UTC(
    field('year'),
    field('month') - 1,
    field('day'),
    hour,
    field('minute'),
    field('second'),
  );
  if (!Number.isFinite(asUtc)) return null;
  return Math.round((asUtc - utcMs) / 1000);
}

/**
 * `timezone=auto` in Open-Meteo restituisce orari locali dello spot SENZA
 * offset nell'ISO (es. "2026-10-25T14:00"). Interpretando la stringa naive
 * come se fosse UTC otteniamo lo stesso valore di orologio del locale;
 * sottraendo l'offset arriviamo all'istante UTC (locale = UTC + offset).
 *
 * L'offset però non può essere lo scalare `utc_offset_seconds`: vale al
 * momento della richiesta, mentre la finestra è di 3 giorni e può contenere
 * una transizione DST — dopo la quale ogni ora risulterebbe etichettata
 * un'ora prima del reale (A109). Con la tz IANA l'offset si ricalcola per
 * ogni riga. Due iterazioni bastano: l'offset dipende dall'istante che
 * stiamo cercando, quindi si parte dalla stima con l'offset noto e si itera
 * fino al punto fisso, raggiunto in ≤2 passi per qualunque transizione
 * reale. Nell'ora "doppia" del ritorno all'ora solare (02:00 esiste due
 * volte) si sceglie deterministicamente la prima occorrenza.
 */
export function localNaiveToUtcIso(
  localTime: string,
  utcOffsetSeconds: number,
  timeZone?: string,
): string {
  const asIfUtc = new Date(`${localTime}:00Z`).getTime();
  if (Number.isNaN(asIfUtc)) {
    throw new Error(`malformed hourly: time "${localTime}" non parsabile`);
  }
  const scalar = (): string => new Date(asIfUtc - utcOffsetSeconds * 1000).toISOString();
  if (!timeZone) return scalar();

  let guess = asIfUtc - utcOffsetSeconds * 1000;
  for (let i = 0; i < 2; i++) {
    const offset = tzOffsetSeconds(timeZone, guess);
    if (offset === null) return scalar();
    const next = asIfUtc - offset * 1000;
    if (next === guess) break;
    guess = next;
  }
  return new Date(guess).toISOString();
}

function finiteOrNull(value: unknown): number | null {
  return typeof value === 'number' && Number.isFinite(value) ? value : null;
}

/** Serie oraria valida = array della stessa lunghezza di `time`. */
function requireAlignedSeries(value: unknown, name: string, length: number): void {
  if (!Array.isArray(value)) {
    throw new Error(`malformed hourly: ${name} non è un array`);
  }
  if (value.length !== length) {
    throw new Error(`malformed hourly: ${name} ha ${value.length} valori, time ne ha ${length}`);
  }
}

/**
 * Mappa la risposta Open-Meteo nel formato normalizzato del contratto.
 *
 * Due livelli di difesa, entrambi necessari:
 * 1. **strutturale** — se una serie manca, non è un array o ha lunghezza
 *    diversa da `time`, si lancia. Indicizzare serie disallineate produrrebbe
 *    `undefined` assegnati a campi `number`: TypeScript non se ne accorge a
 *    runtime, il payload finirebbe in cache e per 30 minuti ogni client di
 *    quello spot vedrebbe «Meteo non disponibile» (A81).
 * 2. **per riga** — una singola ora con un valore non finito viene scartata,
 *    non riempita con uno zero (E1.8). Ma se dopo lo scarto non resta NULLA
 *    mentre `time` aveva righe, la risposta upstream è da buttare: meglio un
 *    502 (che il client ritenta) di un payload vuoto messo in cache.
 *
 * Il throw è il contratto su cui conta `handleWeather`: risponde 502 con
 * `reason: 'mapping'` e **non** scrive in cache.
 */
export function mapOpenMeteoResponse(
  data: OpenMeteoResponse,
  fetchedAt: string = new Date().toISOString(),
): NormalizedPayload {
  const block = (data as { hourly?: OpenMeteoHourly }).hourly;
  if (!block || typeof block !== 'object') {
    throw new Error('malformed hourly: blocco `hourly` assente');
  }
  const { time, wind_speed_10m, wind_gusts_10m, wind_direction_10m, temperature_2m } = block;
  if (!Array.isArray(time)) {
    throw new Error('malformed hourly: time non è un array');
  }
  requireAlignedSeries(wind_speed_10m, 'wind_speed_10m', time.length);
  requireAlignedSeries(wind_gusts_10m, 'wind_gusts_10m', time.length);
  requireAlignedSeries(wind_direction_10m, 'wind_direction_10m', time.length);
  // La temperatura è opzionale (l'abbiamo aggiunta noi alla query): se c'è
  // dev'essere allineata, se manca del tutto ogni `tempC` resta null.
  if (temperature_2m !== undefined) {
    requireAlignedSeries(temperature_2m, 'temperature_2m', time.length);
  }
  if (typeof data.timezone !== 'string' || !Number.isFinite(data.utc_offset_seconds)) {
    throw new Error('malformed hourly: timezone/utc_offset_seconds assenti o non validi');
  }

  const hourly: NormalizedHourly[] = [];
  for (let i = 0; i < time.length; i++) {
    const localTime = time[i];
    const windKn = finiteOrNull(wind_speed_10m[i]);
    const gustKn = finiteOrNull(wind_gusts_10m[i]);
    const dirDeg = finiteOrNull(wind_direction_10m[i]);
    if (typeof localTime !== 'string' || windKn === null || gustKn === null || dirDeg === null) {
      continue;
    }
    hourly.push({
      time: localNaiveToUtcIso(localTime, data.utc_offset_seconds, data.timezone),
      localTime,
      windKn,
      gustKn,
      dirDeg,
      tempC: finiteOrNull(temperature_2m?.[i]),
    });
  }
  if (hourly.length === 0 && time.length > 0) {
    throw new Error('malformed hourly: nessuna ora utilizzabile su ' + time.length);
  }
  return {
    fetchedAt,
    source: 'open-meteo',
    timezone: data.timezone,
    utcOffsetSeconds: data.utc_offset_seconds,
    hourly,
  };
}

/**
 * `sub` di un JWT già verificato dal gateway (verify_jwt = true in
 * config.toml): qui serve solo a distinguere i chiamanti per il rate limit,
 * quindi la firma non viene ricontrollata. La anon key non ha `sub` e
 * restituisce `null`: il chiamante ricade sull'IP.
 */
export function jwtSubject(token: string): string | null {
  const parts = token.split('.');
  if (parts.length !== 3 || parts[1].length === 0) return null;
  const b64 = parts[1].replace(/-/g, '+').replace(/_/g, '/');
  const padded = b64 + '='.repeat((4 - (b64.length % 4)) % 4);
  try {
    const payload = JSON.parse(atob(padded)) as { sub?: unknown };
    return typeof payload.sub === 'string' && payload.sub.length > 0 ? payload.sub : null;
  } catch {
    // Token illeggibile: nessuna identità, non un errore da propagare.
    return null;
  }
}
