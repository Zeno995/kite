import { assert, assertEquals, assertStringIncludes } from 'jsr:@std/assert@1';
import {
  APNS_HOST_PRODUCTION,
  APNS_HOST_SANDBOX,
  apnsHostFor,
  apnsUrl,
  apnsUrlForDevice,
  buildApnsJwt,
  buildApnsPayload,
  isTokenGone,
  pemToPkcs8,
  type ApnsConfig,
} from './lib.ts';

/// Chiave P-256 vera generata al volo: non serve nessun segreto reale per
/// verificare che il JWT sia firmato ES256 con i claim giusti.
async function generatePem(): Promise<string> {
  const pair = await crypto.subtle.generateKey(
    { name: 'ECDSA', namedCurve: 'P-256' },
    true,
    ['sign', 'verify'],
  );
  const pkcs8 = new Uint8Array(await crypto.subtle.exportKey('pkcs8', pair.privateKey));
  const b64 = btoa(String.fromCharCode(...pkcs8));
  const lines = b64.match(/.{1,64}/g)!.join('\n');
  return `-----BEGIN PRIVATE KEY-----\n${lines}\n-----END PRIVATE KEY-----\n`;
}

Deno.test('pemToPkcs8: toglie header/footer e a capo, decodifica il base64', async () => {
  const pem = await generatePem();
  const der = pemToPkcs8(pem);
  assert(der.length > 100, 'DER troppo corto per una chiave P-256');
  // 0x30 = SEQUENCE: primo byte di ogni struttura DER.
  assertEquals(der[0], 0x30);
});

Deno.test('buildApnsJwt: header ES256 + kid, claim iss/iat', async () => {
  const cfg: ApnsConfig = {
    keyId: 'ABC1234567',
    teamId: '25T7KR6CEZ',
    bundleId: 'com.enzocorsiero.kite',
    privateKeyPem: await generatePem(),
    environment: 'sandbox',
  };
  const jwt = await buildApnsJwt(cfg, Date.UTC(2026, 8, 5, 12, 0, 0));
  const [rawHeader, rawClaims, rawSig] = jwt.split('.');
  const decode = (s: string) =>
    JSON.parse(atob(s.replace(/-/g, '+').replace(/_/g, '/').padEnd(Math.ceil(s.length / 4) * 4, '=')));

  assertEquals(decode(rawHeader), { alg: 'ES256', kid: 'ABC1234567' });
  assertEquals(decode(rawClaims), { iss: '25T7KR6CEZ', iat: Math.floor(Date.UTC(2026, 8, 5, 12) / 1000) });
  // ES256 = r||s, 32 byte ciascuno -> 64 byte -> 86 caratteri base64url.
  assertEquals(rawSig.length, 86);
});

Deno.test('apnsUrl: host + path del device token', () => {
  assertEquals(
    apnsUrl(APNS_HOST_SANDBOX, 'deadbeef'),
    'https://api.sandbox.push.apple.com/3/device/deadbeef',
  );
  assertEquals(APNS_HOST_PRODUCTION, 'https://api.push.apple.com');
});

Deno.test("apnsHostFor: l'host segue l'ambiente dichiarato dal dispositivo", () => {
  assertEquals(apnsHostFor('production', 'sandbox'), APNS_HOST_PRODUCTION);
  assertEquals(apnsHostFor('sandbox', 'production'), APNS_HOST_SANDBOX);
});

Deno.test('apnsHostFor: ambiente assente o ignoto -> ripiego, mai un default muto', () => {
  assertEquals(apnsHostFor(null, 'production'), APNS_HOST_PRODUCTION);
  assertEquals(apnsHostFor(undefined, 'sandbox'), APNS_HOST_SANDBOX);
  assertEquals(apnsHostFor('staging', 'production'), APNS_HOST_PRODUCTION);
});

Deno.test('apnsUrlForDevice: due token dello stesso utente, due host diversi', () => {
  const fallback = 'sandbox' as const;
  assertEquals(
    apnsUrlForDevice({ token: 'tf', environment: 'production' }, fallback),
    'https://api.push.apple.com/3/device/tf',
  );
  assertEquals(
    apnsUrlForDevice({ token: 'dev', environment: 'sandbox' }, fallback),
    'https://api.sandbox.push.apple.com/3/device/dev',
  );
});

Deno.test('buildApnsPayload: alert + sound, i dati custom fuori da aps', () => {
  const payload = buildApnsPayload({
    title: 'Vento a Lo Stagnone',
    body: '22 kt da SSE dalle 15:00',
    data: { spotId: 'abc', kind: 'wind_alert' },
  });
  const parsed = JSON.parse(payload);
  assertEquals(parsed.aps.alert.title, 'Vento a Lo Stagnone');
  assertEquals(parsed.aps.alert.body, '22 kt da SSE dalle 15:00');
  assertEquals(parsed.aps.sound, 'default');
  assertEquals(parsed.spotId, 'abc');
  assert(!('spotId' in parsed.aps), 'i dati custom non vanno dentro aps');
  assertStringIncludes(payload, 'wind_alert');
});

Deno.test('isTokenGone: solo 410 e i due reason definitivi', () => {
  assert(isTokenGone(410, 'Unregistered'));
  assert(isTokenGone(400, 'BadDeviceToken'));
  assert(!isTokenGone(429, 'TooManyRequests'));
  assert(!isTokenGone(500, 'InternalServerError'));
  assert(!isTokenGone(400, 'PayloadTooLarge'));
});
