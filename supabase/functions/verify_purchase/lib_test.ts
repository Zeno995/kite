import { assertEquals } from 'jsr:@std/assert@1';
import {
  classifyVerificationError,
  decodeJwsPayloadUnsafe,
  entitlementFromTransaction,
  environmentFromEnv,
  environmentFromJws,
  isActiveAt,
  KITE_PRODUCT_IDS,
  RETRYABLE_VERIFICATION_FAILURE,
  type AppleTransaction,
} from './lib.ts';

const NOW = Date.parse('2026-09-10T12:00:00Z');

function jwsWith(payload: Record<string, unknown>): string {
  const b64url = (s: string) =>
    btoa(s).replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', '');
  return `${b64url('{"alg":"ES256"}')}.${b64url(JSON.stringify(payload))}.c2ln`;
}

function tx(overrides: Partial<AppleTransaction> = {}): AppleTransaction {
  return {
    transactionId: '2000000100000001',
    originalTransactionId: '2000000100000001',
    productId: 'com.enzocorsiero.kite.pro.yearly',
    bundleId: 'com.enzocorsiero.kite',
    environment: 'Sandbox',
    purchaseDate: Date.parse('2026-09-10T11:00:00Z'),
    expiresDate: Date.parse('2027-09-10T11:00:00Z'),
    signedDate: Date.parse('2026-09-10T11:00:01Z'),
    ...overrides,
  };
}

Deno.test('allowlist: solo i due prodotti Kite Pro', () => {
  assertEquals(
    [...KITE_PRODUCT_IDS].sort(),
    ['com.enzocorsiero.kite.pro.monthly', 'com.enzocorsiero.kite.pro.yearly'],
  );
});

Deno.test('decodeJwsPayloadUnsafe legge il payload senza verificarlo', () => {
  const payload = decodeJwsPayloadUnsafe(jwsWith({ environment: 'Sandbox', productId: 'x' }));
  assertEquals(payload?.environment, 'Sandbox');
});

Deno.test('decodeJwsPayloadUnsafe: input non JWS → null (mai throw)', () => {
  assertEquals(decodeJwsPayloadUnsafe('non-un-jws'), null);
  assertEquals(decodeJwsPayloadUnsafe('a.b'), null);
  assertEquals(decodeJwsPayloadUnsafe('a.###.c'), null);
  assertEquals(decodeJwsPayloadUnsafe(''), null);
});

Deno.test('environmentFromJws: default Production quando il claim manca o è ignoto', () => {
  assertEquals(environmentFromJws(jwsWith({ environment: 'Sandbox' })), 'Sandbox');
  assertEquals(environmentFromJws(jwsWith({ environment: 'Production' })), 'Production');
  assertEquals(environmentFromJws(jwsWith({})), 'Production');
  assertEquals(environmentFromJws('spazzatura'), 'Production');
});

Deno.test('entitlementFromTransaction: abbonamento valido → riga da scrivere', () => {
  const result = entitlementFromTransaction(tx(), 'u-1', NOW);
  assertEquals(result.ok, true);
  if (!result.ok) return;
  assertEquals(result.value.originalTransactionId, '2000000100000001');
  assertEquals(result.value.userId, 'u-1');
  assertEquals(result.value.productId, 'com.enzocorsiero.kite.pro.yearly');
  assertEquals(result.value.environment, 'Sandbox');
  assertEquals(result.value.expiresAt, '2027-09-10T11:00:00.000Z');
  assertEquals(result.value.revokedAt, null);
  assertEquals(isActiveAt(result.value, NOW), true);
});

Deno.test('entitlementFromTransaction rifiuta un prodotto fuori allowlist', () => {
  const result = entitlementFromTransaction(tx({ productId: 'com.altro.app.pro' }), 'u-1', NOW);
  assertEquals(result, { ok: false, error: 'unknown_product' });
});

Deno.test('entitlementFromTransaction rifiuta una transazione senza originalTransactionId', () => {
  const result = entitlementFromTransaction(tx({ originalTransactionId: '' }), 'u-1', NOW);
  assertEquals(result, { ok: false, error: 'invalid_transaction' });
});

Deno.test('entitlementFromTransaction: revoca (rimborso) → revokedAt valorizzato e premium spento', () => {
  const revoked = entitlementFromTransaction(
    tx({ revocationDate: Date.parse('2026-09-10T11:30:00Z'), revocationReason: 1 }),
    'u-1',
    NOW,
  );
  assertEquals(revoked.ok, true);
  if (!revoked.ok) return;
  assertEquals(revoked.value.revokedAt, '2026-09-10T11:30:00.000Z');
  assertEquals(isActiveAt(revoked.value, NOW), false);
});

Deno.test('isActiveAt: scaduto ieri → false, senza scadenza → true', () => {
  const expired = entitlementFromTransaction(
    tx({ expiresDate: Date.parse('2026-09-09T11:00:00Z') }),
    'u-1',
    NOW,
  );
  assertEquals(expired.ok, true);
  if (expired.ok) assertEquals(isActiveAt(expired.value, NOW), false);

  const lifetime = entitlementFromTransaction(tx({ expiresDate: undefined }), 'u-1', NOW);
  assertEquals(lifetime.ok, true);
  if (lifetime.ok) {
    assertEquals(lifetime.value.expiresAt, null);
    assertEquals(isActiveAt(lifetime.value, NOW), true);
  }
});

Deno.test('entitlementFromTransaction: signedDate assente → si usa purchaseDate, mai now()', () => {
  const result = entitlementFromTransaction(tx({ signedDate: undefined }), 'u-1', NOW);
  assertEquals(result.ok, true);
  if (result.ok) assertEquals(result.value.latestSignedDate, '2026-09-10T11:00:00.000Z');
});

Deno.test('environmentFromEnv: solo i due valori attesi, tutto il resto è null', () => {
  assertEquals(environmentFromEnv('Sandbox'), 'Sandbox');
  assertEquals(environmentFromEnv('Production'), 'Production');
  assertEquals(environmentFromEnv(' production \n'), 'Production');
  assertEquals(environmentFromEnv('SANDBOX'), 'Sandbox');
  assertEquals(environmentFromEnv(''), null);
  assertEquals(environmentFromEnv('   '), null);
  assertEquals(environmentFromEnv('Staging'), null);
  assertEquals(environmentFromEnv(undefined), null);
  assertEquals(environmentFromEnv(null), null);
});

Deno.test('environmentFromEnv non si fa scegliere l\'ambiente dal JWS del client', () => {
  // Deploy di produzione + JWS che dichiara Sandbox: l'ambiente resta quello
  // del server, quindi il verificatore Production rifiuterà quel JWS.
  const jws = `${btoa('{"alg":"ES256"}')}.${btoa('{"environment":"Sandbox"}')}.c2ln`;
  assertEquals(environmentFromJws(jws), 'Sandbox');
  assertEquals(environmentFromEnv('Production'), 'Production');
});

Deno.test('classifyVerificationError: OCSP/rete → apple_unavailable (ritentabile)', () => {
  assertEquals(RETRYABLE_VERIFICATION_FAILURE, 2);
  // Forma di VerificationException: { status } numerico.
  assertEquals(
    classifyVerificationError({ status: RETRYABLE_VERIFICATION_FAILURE }),
    'apple_unavailable',
  );
  // Errore di rete sfuggito alla libreria (nessuno status).
  assertEquals(
    classifyVerificationError(new TypeError('error sending request for url (http://ocsp.apple.com)')),
    'apple_unavailable',
  );
  assertEquals(classifyVerificationError(new Error('connect ETIMEDOUT 17.0.0.1:80')), 'apple_unavailable');
  assertEquals(classifyVerificationError(new Error('socket hang up')), 'apple_unavailable');
});

Deno.test('classifyVerificationError: firma/catena/bundle/ambiente → invalid_transaction', () => {
  for (const status of [1, 3, 4, 5, 6, 7]) {
    assertEquals(classifyVerificationError({ status }), 'invalid_transaction');
  }
  assertEquals(classifyVerificationError(new Error('invalid signature')), 'invalid_transaction');
  assertEquals(classifyVerificationError('boom'), 'invalid_transaction');
  assertEquals(classifyVerificationError(null), 'invalid_transaction');
  assertEquals(classifyVerificationError(undefined), 'invalid_transaction');
});
