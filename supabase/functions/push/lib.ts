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

export type ApnsEnvironment = 'sandbox' | 'production';

export interface ApnsConfig {
  keyId: string;
  teamId: string;
  bundleId: string;
  privateKeyPem: string;
  /// Ambiente di ripiego, usato solo quando un device token non dichiara il
  /// proprio: l'host giusto lo decide la riga di `device_tokens`, non questa
  /// variabile d'ambiente globale. Vedi [apnsHostFor].
  environment: ApnsEnvironment;
}

/// Una riga di `device_tokens` per quel che serve alla consegna.
export interface DeviceTokenRow {
  token: string;
  environment: string | null;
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

/// Host APNs per l'ambiente **dichiarato dal dispositivo** al momento della
/// registrazione (`device_tokens.environment`, scritto da AppDelegate.swift
/// in base agli entitlements con cui il build e' firmato).
///
/// Perche' non una variabile d'ambiente globale: un token registrato da un
/// build Release/TestFlight (`production`) mandato all'host sandbox riceve
/// `400 BadDeviceToken`, che [isTokenGone] classifica come token morto e
/// `device_tokens_drop` cancella per sempre. Il dispositivo uscirebbe dai
/// destinatari in silenzio. Lo stesso accade a specchio con i build di
/// sviluppo verso l'host di produzione. L'unico che sa in quale ambiente
/// vive un token e' il dispositivo che l'ha generato.
///
/// `fallback` copre soltanto una riga con ambiente assente o non
/// riconosciuto (oggi impossibile: la colonna e' `not null` con `check`).
export function apnsHostFor(
  environment: string | null | undefined,
  fallback: ApnsEnvironment,
): string {
  const env = environment === 'sandbox' || environment === 'production' ? environment : fallback;
  return env === 'production' ? APNS_HOST_PRODUCTION : APNS_HOST_SANDBOX;
}

/// URL di consegna per un singolo dispositivo: host dall'ambiente della sua
/// riga, path dal suo token.
export function apnsUrlForDevice(row: DeviceTokenRow, fallback: ApnsEnvironment): string {
  return apnsUrl(apnsHostFor(row.environment, fallback), row.token);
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
