// Logica pura dell'alert vento (E10.8): dalla previsione oraria alla
// finestra che merita una notifica. Nessuna rete qui dentro (sta in
// index.ts), cosi' `deno test` copre soglie, direzioni, ore di silenzio e
// deduplica.

/// Una raffica isolata non e' una sessione: serve una corsa di almeno due
/// ore consecutive sopra soglia.
export const MIN_RUN_HOURS = 2;

/// Oltre 12 ore l'avviso non serve a organizzarsi oggi e la previsione e'
/// meno affidabile.
export const HORIZON_HOURS = 12;

export interface AlertRow {
  alert_id: string;
  user_id: string;
  spot_id: string;
  spot_name: string;
  lat: number;
  lon: number;
  min_kn: number;
  max_kn: number | null;
  dirs: string[];
  quiet_from: number;
  quiet_to: number;
}

/// Una riga oraria del payload della function `weather` (E1): `time` e' UTC
/// ISO, `localTime` e' l'ora locale *dello spot* senza offset.
export interface ForecastHour {
  time: string;
  localTime: string;
  windKn: number;
  gustKn: number;
  dirDeg: number;
}

export interface WindowMatch {
  startLocal: string;
  endLocal: string;
  startKn: number;
  peakKn: number;
  dirLabel: string;
}

const COMPASS = [
  'N', 'NNE', 'NE', 'ENE', 'E', 'ESE', 'SE', 'SSE',
  'S', 'SSW', 'SW', 'WSW', 'W', 'WNW', 'NW', 'NNW',
];

export function compassLabel(deg: number): string {
  const normalized = ((deg % 360) + 360) % 360;
  return COMPASS[Math.round(normalized / 22.5) % 16];
}

/// Lista vuota = qualunque direzione va bene (e' l'impostazione di partenza
/// dello sheet: chi non sceglie non vuole un filtro).
export function dirMatches(deg: number, dirs: string[]): boolean {
  if (dirs.length === 0) return true;
  return dirs.includes(compassLabel(deg));
}

/// Finestra di silenzio, eventualmente a cavallo della mezzanotte
/// (`22 -> 7`). Estremo iniziale incluso, finale escluso.
export function isQuietHour(localHour: number, quietFrom: number, quietTo: number): boolean {
  if (quietFrom === quietTo) return false;
  if (quietFrom < quietTo) return localHour >= quietFrom && localHour < quietTo;
  return localHour >= quietFrom || localHour < quietTo;
}

function localHourOf(localTime: string): number {
  return Number(localTime.slice(11, 13));
}

/// Prima corsa di almeno [MIN_RUN_HOURS] ore consecutive, dentro
/// l'orizzonte, che soddisfa soglia minima, tetto massimo e direzioni, e che
/// non inizia in un'ora di silenzio. `null` = niente da annunciare.
export function findWindow(
  hours: ForecastHour[],
  alert: AlertRow,
  nowIsoUtc: string,
): WindowMatch | null {
  const nowMs = Date.parse(nowIsoUtc);
  const horizonMs = nowMs + HORIZON_HOURS * 3600_000;

  const inRange = hours
    .filter((h) => {
      const t = Date.parse(h.time);
      return t >= nowMs && t <= horizonMs;
    })
    .sort((a, b) => Date.parse(a.time) - Date.parse(b.time));

  let run: ForecastHour[] = [];
  for (const h of inRange) {
    const ok = h.windKn >= alert.min_kn &&
      (alert.max_kn === null || h.windKn <= alert.max_kn) &&
      dirMatches(h.dirDeg, alert.dirs);
    if (!ok) {
      run = [];
      continue;
    }
    run.push(h);
    if (run.length < MIN_RUN_HOURS) continue;

    const first = run[0];
    if (isQuietHour(localHourOf(first.localTime), alert.quiet_from, alert.quiet_to)) {
      // La finestra parte quando l'utente non vuole essere disturbato: non
      // si sposta l'orario, si rinuncia (il job rigira fra un'ora).
      run = [];
      continue;
    }
    const last = run[run.length - 1];
    const endHour = (localHourOf(last.localTime) + 1) % 24;
    return {
      startLocal: first.localTime,
      endLocal: `${last.localTime.slice(0, 11)}${String(endHour).padStart(2, '0')}:00`,
      startKn: Math.round(first.windKn),
      peakKn: Math.round(run.reduce((max, h) => (h.windKn > max ? h.windKn : max), 0)),
      dirLabel: compassLabel(first.dirDeg),
    };
  }
  return null;
}

export function buildAlertMessage(
  spotName: string,
  m: WindowMatch,
): { title: string; body: string } {
  const from = m.startLocal.slice(11, 16);
  const to = m.endLocal.slice(11, 16);
  const range = m.startKn === m.peakKn ? `${m.peakKn} kt` : `${m.startKn}–${m.peakKn} kt`;
  return {
    title: `Vento a ${spotName}`,
    body: `${range} da ${m.dirLabel} dalle ${from} alle ${to}`,
  };
}

/// Stabile sull'inizio della finestra: se il job rigira e trova la stessa
/// finestra, `notifications_enqueue` non crea un secondo messaggio.
export function dedupKey(alertId: string, m: WindowMatch): string {
  return `${alertId}:${m.startLocal}`;
}
