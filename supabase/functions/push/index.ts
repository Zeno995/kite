// Edge Function `push` (E10.7): svuota `notification_outbox` verso APNs.
// Non è esposta ai client: chiede l'header `x-push-secret` uguale al
// secret PUSH_CRON_SECRET, così solo il cron di E10.8 (o un altro job
// server) può invocarla anche se qualcuno conoscesse l'URL.
import { createClient } from 'jsr:@supabase/supabase-js@2';
import {
  apnsUrlForDevice,
  buildApnsJwt,
  buildApnsPayload,
  isTokenGone,
  type ApnsConfig,
  type DeviceTokenRow,
} from './lib.ts';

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
  const keyId = Deno.env.get('APNS_KEY_ID');
  const teamId = Deno.env.get('APNS_TEAM_ID');
  const bundleId = Deno.env.get('APNS_BUNDLE_ID');
  const privateKeyPem = Deno.env.get('APNS_PRIVATE_KEY');
  // Ambiente di ripiego soltanto: l'host di ogni consegna lo decide
  // `device_tokens.environment`, dichiarato dal dispositivo (vedi
  // `apnsHostFor` in lib.ts).
  const environment = Deno.env.get('APNS_ENVIRONMENT') === 'production' ? 'production' : 'sandbox';
  if (!supabaseUrl || !serviceRoleKey || !keyId || !teamId || !bundleId || !privateKeyPem) {
    console.error('push: secret mancanti (APNS_* o SUPABASE_*)');
    return jsonResponse({ error: 'server misconfigured' }, 500);
  }

  const cfg: ApnsConfig = { keyId, teamId, bundleId, privateKeyPem, environment };
  const supabase = createClient(supabaseUrl, serviceRoleKey);

  const { data: batch, error: claimError } = await supabase.rpc('notifications_claim_batch', {
    p_limit: 50,
  });
  if (claimError) {
    console.error('push: claim batch fallito', claimError);
    return jsonResponse({ error: 'claim failed' }, 500);
  }
  const rows = (batch ?? []) as Array<{
    id: string;
    user_id: string;
    title: string;
    body: string;
    kind: string;
    payload: Record<string, unknown>;
  }>;
  if (rows.length === 0) {
    return jsonResponse({ sent: 0, failed: 0, withoutRecipients: 0, droppedTokens: 0 }, 200);
  }

  let jwt: string;
  try {
    jwt = await buildApnsJwt(cfg, Date.now());
  } catch (e) {
    console.error('push: chiave APNs non valida', e);
    return jsonResponse({ error: 'server misconfigured' }, 500);
  }

  const sentIds: string[] = [];
  const deadTokens: string[] = [];
  let failed = 0;
  let withoutRecipients = 0;

  for (const row of rows) {
    const { data: tokens, error: tokenError } = await supabase
      .from('device_tokens')
      .select('token, environment')
      .eq('user_id', row.user_id);
    if (tokenError) {
      console.error('push: lettura token fallita', row.id, tokenError);
      await supabase.rpc('notifications_mark_failed', { p_id: row.id, p_error: 'token read failed' });
      failed++;
      continue;
    }
    const devices = (tokens ?? []) as DeviceTokenRow[];
    if (devices.length === 0) {
      // Nessun dispositivo registrato: la notifica non è stata spedita, e
      // dirlo è l'unica risposta onesta. Non finisce in `sentIds`, così
      // `sent_at` resta null e il numero in `{"sent": N}` conta consegne
      // vere. Il retry non è infinito: `notifications_claim_batch` abbandona
      // la riga dopo MAX_ATTEMPTS tentativi, e nel frattempo un dispositivo
      // registrato poco dopo l'accodamento la riceve comunque.
      console.error('push: nessun device token per', row.user_id);
      await supabase.rpc('notifications_mark_failed', {
        p_id: row.id,
        p_error: 'no device token',
      });
      withoutRecipients++;
      continue;
    }

    const payload = buildApnsPayload({
      title: row.title,
      body: row.body,
      data: { ...row.payload, kind: row.kind },
    });

    let anyDelivered = false;
    let lastError = 'unknown';
    for (const device of devices) {
      const token = device.token;
      let response: Response;
      try {
        response = await fetch(apnsUrlForDevice(device, environment), {
          method: 'POST',
          headers: {
            'authorization': `bearer ${jwt}`,
            'apns-topic': bundleId,
            'apns-push-type': 'alert',
            'apns-priority': '10',
            'content-type': 'application/json',
          },
          body: payload,
        });
      } catch (e) {
        lastError = `network: ${e}`;
        console.error('push: fetch APNs fallita', token, e);
        continue;
      }
      if (response.ok) {
        // Il body di APNs va comunque consumato: una Response non letta
        // tiene aperta la connessione per tutta l'invocazione.
        await response.body?.cancel();
        anyDelivered = true;
        continue;
      }
      let reason: string | null = null;
      try {
        reason = ((await response.json()) as { reason?: string }).reason ?? null;
      } catch {
        reason = null;
      }
      lastError = `${response.status} ${reason ?? ''}`.trim();
      console.error('push: APNs ha rifiutato', token, lastError);
      if (isTokenGone(response.status, reason)) deadTokens.push(token);
    }

    if (anyDelivered) {
      sentIds.push(row.id);
    } else {
      failed++;
      await supabase.rpc('notifications_mark_failed', { p_id: row.id, p_error: lastError });
    }
  }

  if (sentIds.length > 0) {
    const { error } = await supabase.rpc('notifications_mark_sent', { p_ids: sentIds });
    if (error) console.error('push: mark_sent fallito', error);
  }
  if (deadTokens.length > 0) {
    const { error } = await supabase.rpc('device_tokens_drop', { p_tokens: deadTokens });
    if (error) console.error('push: device_tokens_drop fallito', error);
  }

  return jsonResponse(
    {
      sent: sentIds.length,
      failed,
      withoutRecipients,
      droppedTokens: deadTokens.length,
    },
    200,
  );
});
