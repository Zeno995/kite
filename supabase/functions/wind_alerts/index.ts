// Edge Function `wind_alerts` (E10.8): chiamata dal cron orario, confronta
// la previsione di ogni spot con le soglie degli alert e accoda le
// notifiche. Non invia nulla direttamente: l'invio e' della function `push`
// (E10.7), che viene svegliata alla fine.
//
// Stesso guscio di sicurezza di `push`: header `x-push-secret`, mai
// esposta ai client.
import { createClient } from 'jsr:@supabase/supabase-js@2';
import {
  cacheKey,
  isFresh,
  mapOpenMeteoResponse,
  roundCoord,
  type OpenMeteoResponse,
} from '../weather/lib.ts';
import {
  buildAlertMessage,
  dedupKey,
  findWindow,
  type AlertRow,
  type ForecastHour,
} from './lib.ts';

const OPEN_METEO_URL = 'https://api.open-meteo.com/v1/forecast';

function jsonResponse(body: unknown, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

Deno.serve(async (req: Request) => {
  const cronSecret = Deno.env.get('PUSH_CRON_SECRET');
  if (!cronSecret || req.headers.get('x-push-secret') !== cronSecret) {
    return jsonResponse({ error: 'forbidden' }, 403);
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!supabaseUrl || !serviceRoleKey) {
    console.error('wind_alerts: SUPABASE_URL/SERVICE_ROLE_KEY mancanti');
    return jsonResponse({ error: 'server misconfigured' }, 500);
  }
  const supabase = createClient(supabaseUrl, serviceRoleKey);

  const { data: due, error: dueError } = await supabase.rpc('wind_alerts_due');
  if (dueError) {
    console.error('wind_alerts: wind_alerts_due fallita', dueError);
    return jsonResponse({ error: 'due failed' }, 500);
  }
  const alerts = (due ?? []) as AlertRow[];
  if (alerts.length === 0) return jsonResponse({ checked: 0, queued: 0 }, 200);

  // Una sola lettura di previsione per coordinate: piu' alert sullo stesso
  // spot condividono la risposta (e la cache di `weather_cache`).
  const forecastByKey = new Map<string, ForecastHour[]>();

  async function hoursFor(lat: number, lon: number): Promise<ForecastHour[]> {
    const key = cacheKey(lat, lon);
    const cachedInMemory = forecastByKey.get(key);
    if (cachedInMemory) return cachedInMemory;

    const { data: cached, error: selectError } = await supabase
      .from('weather_cache')
      .select('payload, fetched_at')
      .eq('cache_key', key)
      .maybeSingle();
    if (selectError) console.error('wind_alerts: lettura weather_cache fallita', selectError);

    if (cached && isFresh(cached.fetched_at)) {
      const hours = (cached.payload as { hourly: ForecastHour[] }).hourly ?? [];
      forecastByKey.set(key, hours);
      return hours;
    }

    const url = new URL(OPEN_METEO_URL);
    // Le stesse coordinate arrotondate che la function `weather` manda a
    // Open-Meteo: `weather_cache` e' condivisa, la riga sotto una chiave
    // arrotondata deve descrivere il punto arrotondato.
    url.searchParams.set('latitude', roundCoord(lat).toFixed(2));
    url.searchParams.set('longitude', roundCoord(lon).toFixed(2));
    url.searchParams.set('hourly', 'wind_speed_10m,wind_gusts_10m,wind_direction_10m,temperature_2m');
    url.searchParams.set('wind_speed_unit', 'kn');
    url.searchParams.set('forecast_days', '3');
    url.searchParams.set('timezone', 'auto');

    let raw: OpenMeteoResponse;
    try {
      // Timeout come nella function `weather` (A80): un upstream che non
      // manda byte non deve tenere il job appeso sugli alert successivi.
      const upstream = await fetch(url.toString(), { signal: AbortSignal.timeout(5000) });
      if (!upstream.ok) throw new Error(`status ${upstream.status}`);
      raw = await upstream.json();
    } catch (e) {
      console.error('wind_alerts: Open-Meteo non risponde', lat, lon, e);
      forecastByKey.set(key, []);
      return [];
    }

    let normalized;
    try {
      normalized = mapOpenMeteoResponse(raw);
    } catch (e) {
      console.error('wind_alerts: payload Open-Meteo inatteso', e);
      forecastByKey.set(key, []);
      return [];
    }

    const { error: upsertError } = await supabase.from('weather_cache').upsert(
      { cache_key: key, payload: normalized, fetched_at: normalized.fetchedAt },
      { onConflict: 'cache_key' },
    );
    if (upsertError) console.error('wind_alerts: upsert weather_cache fallito', upsertError);

    const hours = normalized.hourly as ForecastHour[];
    forecastByKey.set(key, hours);
    return hours;
  }

  const nowIso = new Date().toISOString();
  let queued = 0;

  for (const alert of alerts) {
    const hours = await hoursFor(alert.lat, alert.lon);
    if (hours.length === 0) continue;

    const match = findWindow(hours, alert, nowIso);
    if (match === null) continue;

    const message = buildAlertMessage(alert.spot_name, match);
    const { error: enqueueError } = await supabase.rpc('notifications_enqueue', {
      p_user: alert.user_id,
      p_kind: 'wind_alert',
      p_title: message.title,
      p_body: message.body,
      p_payload: { spotId: alert.spot_id, alertId: alert.alert_id },
      p_dedup_key: dedupKey(alert.alert_id, match),
    });
    if (enqueueError) {
      console.error('wind_alerts: enqueue fallito', alert.alert_id, enqueueError);
      continue;
    }
    queued++;

    const { error: markError } = await supabase.rpc('wind_alert_mark_notified', {
      p_alert: alert.alert_id,
    });
    if (markError) console.error('wind_alerts: mark_notified fallito', alert.alert_id, markError);
  }

  if (queued > 0) {
    try {
      const pushResponse = await fetch(`${supabaseUrl}/functions/v1/push`, {
        method: 'POST',
        headers: { 'x-push-secret': cronSecret, 'Content-Type': 'application/json' },
        body: '{}',
      });
      if (!pushResponse.ok) {
        console.error('wind_alerts: la function push ha risposto', pushResponse.status);
      }
    } catch (e) {
      // Le notifiche restano in outbox: il prossimo giro le riprende.
      console.error('wind_alerts: impossibile svegliare la function push', e);
    }
  }

  return jsonResponse({ checked: alerts.length, queued }, 200);
});
