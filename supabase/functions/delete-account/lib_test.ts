import { assertEquals, assertThrows, assert } from 'jsr:@std/assert@1';
import {
  appleClientSecretClaims,
  base64Url,
  bearerToken,
  chunk,
  deletionTargets,
  folderPrefixes,
  objectPaths,
  pemToPkcs8,
  revokeForm,
  signAppleClientSecret,
  tokenExchangeForm,
} from './lib.ts';

// --- bearerToken ---

Deno.test('bearerToken estrae il JWT da un header Bearer', () => {
  assertEquals(bearerToken('Bearer abc.def.ghi'), 'abc.def.ghi');
  assertEquals(bearerToken('bearer abc.def.ghi'), 'abc.def.ghi');
});

Deno.test('bearerToken rifiuta header assenti o di altro schema', () => {
  assertEquals(bearerToken(null), null);
  assertEquals(bearerToken(''), null);
  assertEquals(bearerToken('Basic abc'), null);
  assertEquals(bearerToken('Bearer'), null);
  assertEquals(bearerToken('Bearer    '), null);
});

// --- deletionTargets / objectPaths / chunk ---

Deno.test('deletionTargets copre entrambi i bucket con il prefisso dell utente', () => {
  const uid = '11111111-2222-3333-4444-555555555555';
  assertEquals(deletionTargets(uid), [
    { bucket: 'tracks', prefix: `${uid}/` },
    { bucket: 'avatars', prefix: `${uid}/` },
  ]);
});

Deno.test('objectPaths antepone il prefisso e ignora le voci senza nome', () => {
  assertEquals(
    objectPaths('uid/', [{ name: 'a.json.gz' }, { name: '' }, { name: 'b.json.gz' }]),
    ['uid/a.json.gz', 'uid/b.json.gz'],
  );
});

Deno.test('objectPaths scarta le cartelle: remove su un prefisso e un no-op', () => {
  assertEquals(
    objectPaths('uid/', [
      { name: 'a.json.gz', id: 'obj-1' },
      { name: 'sub', id: null },
      { name: 'b.json.gz', id: 'obj-2' },
    ]),
    ['uid/a.json.gz', 'uid/b.json.gz'],
  );
});

Deno.test('folderPrefixes elenca i sotto-prefissi da visitare', () => {
  assertEquals(
    folderPrefixes('uid/', [
      { name: 'a.json.gz', id: 'obj-1' },
      { name: 'sub', id: null },
      { name: 'altra', id: null },
      { name: '', id: null },
    ]),
    ['uid/sub/', 'uid/altra/'],
  );
  assertEquals(folderPrefixes('uid/', [{ name: 'a.json.gz', id: 'obj-1' }]), []);
});

Deno.test('chunk spezza le rimozioni in lotti', () => {
  assertEquals(chunk([1, 2, 3, 4, 5], 2), [[1, 2], [3, 4], [5]]);
  assertEquals(chunk([], 10), []);
  assertThrows(() => chunk([1], 0));
});

// --- PEM / base64url ---

Deno.test('pemToPkcs8 accetta anche il PEM con \\n letterali (secret da CLI)', () => {
  const der = new Uint8Array([1, 2, 3, 4, 5]);
  const body = base64Url(der).replace(/-/g, '+').replace(/_/g, '/') + '===';
  const pem = `-----BEGIN PRIVATE KEY-----\\n${body.slice(0, 4)}\\n${body.slice(4)}\\n-----END PRIVATE KEY-----`;
  const decoded = pemToPkcs8(pem);
  assertEquals(Array.from(decoded).slice(0, 5), [1, 2, 3, 4, 5]);
});

Deno.test('pemToPkcs8 rifiuta una stringa vuota', () => {
  assertThrows(() => pemToPkcs8('-----BEGIN PRIVATE KEY-----\n-----END PRIVATE KEY-----'));
});

Deno.test('base64Url non produce padding né caratteri non URL-safe', () => {
  const encoded = base64Url(new Uint8Array([251, 255, 190, 0]));
  assertEquals(encoded.includes('='), false);
  assertEquals(encoded.includes('+'), false);
  assertEquals(encoded.includes('/'), false);
});

// --- client secret Apple ---

Deno.test('appleClientSecretClaims usa iss=team, sub=clientId, aud Apple e scadenza', () => {
  const claims = appleClientSecretClaims({
    teamId: 'TEAM123456',
    clientId: 'com.enzocorsiero.kite',
    keyId: 'KEY1234567',
    privateKeyPem: 'unused',
    nowS: 1_800_000_000,
    ttlS: 300,
  });
  assertEquals(claims.iss, 'TEAM123456');
  assertEquals(claims.sub, 'com.enzocorsiero.kite');
  assertEquals(claims.aud, 'https://appleid.apple.com');
  assertEquals(claims.iat, 1_800_000_000);
  assertEquals(claims.exp, 1_800_000_300);
});

Deno.test('appleClientSecretClaims rifiuta una scadenza oltre i 6 mesi ammessi da Apple', () => {
  assertThrows(() =>
    appleClientSecretClaims({
      teamId: 'TEAM123456',
      clientId: 'com.enzocorsiero.kite',
      keyId: 'KEY1234567',
      privateKeyPem: 'unused',
      ttlS: 16_000_000,
    })
  );
});

/// Chiave ES256 generata al volo: il test firma davvero e verifica la firma
/// con la chiave pubblica corrispondente — se `signAppleClientSecret`
/// sbagliasse header, encoding o formato della firma, Apple risponderebbe
/// `invalid_client` e qui la verifica fallisce.
Deno.test('signAppleClientSecret produce un JWT ES256 verificabile', async () => {
  const pair = await crypto.subtle.generateKey(
    { name: 'ECDSA', namedCurve: 'P-256' },
    true,
    ['sign', 'verify'],
  );
  const pkcs8 = new Uint8Array(await crypto.subtle.exportKey('pkcs8', pair.privateKey));
  let binary = '';
  for (const b of pkcs8) binary += String.fromCharCode(b);
  const pem = `-----BEGIN PRIVATE KEY-----\n${btoa(binary)}\n-----END PRIVATE KEY-----\n`;

  const jwt = await signAppleClientSecret({
    teamId: 'TEAM123456',
    clientId: 'com.enzocorsiero.kite',
    keyId: 'KEY1234567',
    privateKeyPem: pem,
    nowS: 1_800_000_000,
  });

  const [headerB64, payloadB64, signatureB64] = jwt.split('.');
  const decode = (part: string) =>
    JSON.parse(atob(part.replace(/-/g, '+').replace(/_/g, '/')));
  assertEquals(decode(headerB64), { alg: 'ES256', kid: 'KEY1234567', typ: 'JWT' });
  assertEquals(decode(payloadB64).sub, 'com.enzocorsiero.kite');

  const rawSignature = Uint8Array.from(
    atob(signatureB64.replace(/-/g, '+').replace(/_/g, '/')),
    (c) => c.charCodeAt(0),
  );
  // ES256 = firma raw r||s di 64 byte, non DER: è l'errore classico.
  assertEquals(rawSignature.length, 64);
  const ok = await crypto.subtle.verify(
    { name: 'ECDSA', hash: 'SHA-256' },
    pair.publicKey,
    rawSignature,
    new TextEncoder().encode(`${headerB64}.${payloadB64}`),
  );
  assert(ok, 'firma ES256 non verificabile');
});

// --- form Apple ---

Deno.test('tokenExchangeForm chiede uno scambio authorization_code', () => {
  const form = tokenExchangeForm({
    clientId: 'com.enzocorsiero.kite',
    clientSecret: 'secret.jwt',
    code: 'c001',
  });
  assertEquals(form.get('grant_type'), 'authorization_code');
  assertEquals(form.get('client_id'), 'com.enzocorsiero.kite');
  assertEquals(form.get('client_secret'), 'secret.jwt');
  assertEquals(form.get('code'), 'c001');
});

Deno.test('revokeForm dichiara il tipo di token revocato', () => {
  const form = revokeForm({
    clientId: 'com.enzocorsiero.kite',
    clientSecret: 'secret.jwt',
    token: 'r001',
    tokenTypeHint: 'refresh_token',
  });
  assertEquals(form.get('token'), 'r001');
  assertEquals(form.get('token_type_hint'), 'refresh_token');
  assertEquals(form.get('client_id'), 'com.enzocorsiero.kite');
});
