// Logica pura dell'invio APNs (E10.7): costruzione del JWT ES256 con la
// chiave .p8, URL, payload e classificazione degli errori. Nessuna rete e
// nessun client Supabase qui dentro — sta tutto in index.ts — così
// `deno test` copre la parte che sbaglia più facilmente.
//
// La firma ES256 e la decodifica del PEM non sono riscritte qui: vivono in
// `_shared/es256.ts` insieme al client secret Apple di `delete-account`
// (E9.3), che ha lo stesso identico problema (una chiave .p8, un JWT
// ES256). `pemToPkcs8` è ri-esportata perché fa parte del contratto di
// questo modulo.

import { pemToPkcs8, signEs256Jwt } from '../_shared/es256.ts';

export { pemToPkcs8 };

export const APNS_HOST_PRODUCTION = 'https://api.push.apple.com';
export const APNS_HOST_SANDBOX = 'https://api.sandbox.push.apple.com';

/// Oltre questi tentativi la riga di outbox viene abbandonata (stesso
/// valore del predicato `attempts < 5` della migration).
export const MAX_ATTEMPTS = 5;

export interface ApnsConfig {
  keyId: string;
  teamId: string;
  bundleId: string;
  privateKeyPem: string;
  environment: 'sandbox' | 'production';
}

/// JWT di autorizzazione APNs. Apple accetta lo stesso token per un'ora e
/// rifiuta chi lo rigenera più di una volta ogni 20 minuti: index.ts ne
/// costruisce uno per invocazione, che con un cron orario è esattamente
/// dentro la finestra.
export function buildApnsJwt(cfg: ApnsConfig, nowMs: number): Promise<string> {
  return signEs256Jwt({
    header: { alg: 'ES256', kid: cfg.keyId },
    claims: { iss: cfg.teamId, iat: Math.floor(nowMs / 1000) },
    privateKeyPem: cfg.privateKeyPem,
  });
}

export function apnsUrl(host: string, deviceToken: string): string {
  return `${host}/3/device/${deviceToken}`;
}

export function buildApnsPayload(
  n: { title: string; body: string; data: Record<string, unknown> },
): string {
  return JSON.stringify({
    aps: {
      alert: { title: n.title, body: n.body },
      sound: 'default',
    },
    ...n.data,
  });
}

/// `true` = il token non esiste più (app disinstallata, token di un'altra
/// app/ambiente): va cancellato, non ritentato. Ogni altro errore è
/// transitorio o di configurazione e viene solo loggato.
export function isTokenGone(status: number, reason: string | null): boolean {
  if (status === 410) return true;
  return status === 400 && (reason === 'BadDeviceToken' || reason === 'Unregistered');
}
