import { assertEquals } from 'jsr:@std/assert@1';
import {
  autoRenewFrom,
  ENTITLEMENT_NOTIFICATION_TYPES,
  entitlementFromNotification,
  isEntitlementAffecting,
  notificationEnvironmentFromJws,
  type AppleNotificationEnvelope,
  type AppleRenewalInfo,
} from './lib.ts';
import { isActiveAt, type AppleTransaction } from '../verify_purchase/lib.ts';

const NOW = Date.parse('2026-09-11T12:00:00Z');

function jwsWith(payload: Record<string, unknown>): string {
  const b64url = (s: string) =>
    btoa(s).replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', '');
  return `${b64url('{"alg":"ES256"}')}.${b64url(JSON.stringify(payload))}.c2ln`;
}

function envelope(
  overrides: Partial<AppleNotificationEnvelope> = {},
): AppleNotificationEnvelope {
  return {
    notificationType: 'DID_RENEW',
    notificationUUID: '9f1a0e4c-0000-4000-8000-000000000001',
    signedDate: Date.parse('2026-09-11T11:00:00Z'),
    environment: 'Sandbox',
    bundleId: 'com.enzocorsiero.kite',
    ...overrides,
  };
}

function tx(overrides: Partial<AppleTransaction> = {}): AppleTransaction {
  return {
    transactionId: '2000000100000009',
    originalTransactionId: '2000000100000001',
    productId: 'com.enzocorsiero.kite.pro.yearly',
    bundleId: 'com.enzocorsiero.kite',
    environment: 'Sandbox',
    purchaseDate: Date.parse('2026-09-11T10:00:00Z'),
    expiresDate: Date.parse('2027-09-11T10:00:00Z'),
    signedDate: Date.parse('2026-09-11T10:00:01Z'),
    ...overrides,
  };
}

function renewal(overrides: Partial<AppleRenewalInfo> = {}): AppleRenewalInfo {
  return {
    autoRenewStatus: 1,
    autoRenewProductId: 'com.enzocorsiero.kite.pro.yearly',
    originalTransactionId: '2000000100000001',
    ...overrides,
  };
}

Deno.test('allowlist notifiche: solo i tipi che cambiano davvero lo stato', () => {
  assertEquals([...ENTITLEMENT_NOTIFICATION_TYPES].sort(), [
    'DID_CHANGE_RENEWAL_PREF',
    'DID_CHANGE_RENEWAL_STATUS',
    'DID_FAIL_TO_RENEW',
    'DID_RENEW',
    'EXPIRED',
    'GRACE_PERIOD_EXPIRED',
    'OFFER_REDEEMED',
    'PRICE_INCREASE',
    'REFUND',
    'REFUND_REVERSED',
    'RENEWAL_EXTENDED',
    'REVOKE',
    'SUBSCRIBED',
  ]);
  assertEquals(isEntitlementAffecting('TEST'), false);
  assertEquals(isEntitlementAffecting('CONSUMPTION_REQUEST'), false);
  assertEquals(isEntitlementAffecting('REFUND_DECLINED'), false);
  assertEquals(isEntitlementAffecting('SUBSCRIBED'), true);
});

Deno.test('notificationEnvironmentFromJws legge data.environment, default Production', () => {
  assertEquals(
    notificationEnvironmentFromJws(jwsWith({ data: { environment: 'Sandbox' } })),
    'Sandbox',
  );
  assertEquals(
    notificationEnvironmentFromJws(jwsWith({ data: { environment: 'Production' } })),
    'Production',
  );
  // Il claim `environment` di primo livello NON è quello delle notifiche: se
  // lo leggessimo per errore, una notifica di produzione verrebbe verificata
  // con le regole sandbox.
  assertEquals(notificationEnvironmentFromJws(jwsWith({ environment: 'Sandbox' })), 'Production');
  assertEquals(notificationEnvironmentFromJws(jwsWith({})), 'Production');
  assertEquals(notificationEnvironmentFromJws('spazzatura'), 'Production');
});

Deno.test('autoRenewFrom: 1 → true, 0 → false, assente → null (non tocchiamo il valore in tabella)', () => {
  assertEquals(autoRenewFrom(renewal({ autoRenewStatus: 1 })), true);
  assertEquals(autoRenewFrom(renewal({ autoRenewStatus: 0 })), false);
  assertEquals(autoRenewFrom(renewal({ autoRenewStatus: undefined })), null);
  assertEquals(autoRenewFrom(null), null);
});

Deno.test('DID_RENEW: nuova scadenza, auto-rinnovo attivo, premium vivo', () => {
  const result = entitlementFromNotification({
    envelope: envelope(),
    transaction: tx(),
    renewal: renewal(),
    userId: 'u-1',
    nowMs: NOW,
  });
  assertEquals(result.ok, true);
  if (!result.ok) return;
  assertEquals(result.value.originalTransactionId, '2000000100000001');
  assertEquals(result.value.userId, 'u-1');
  assertEquals(result.value.expiresAt, '2027-09-11T10:00:00.000Z');
  assertEquals(result.value.revokedAt, null);
  assertEquals(result.value.autoRenew, true);
  assertEquals(isActiveAt(result.value, NOW), true);
});

Deno.test('ordine dei messaggi: latestSignedDate è quello della NOTIFICA, non della transazione', () => {
  // Due notifiche sulla stessa transazione portano la stessa signedDate di
  // transazione: senza questo, la seconda verrebbe scartata dall'upsert
  // monotono di E10.11 e il rimborso non toglierebbe il premium.
  const result = entitlementFromNotification({
    envelope: envelope({ signedDate: Date.parse('2026-09-11T11:30:00Z') }),
    transaction: tx({ signedDate: Date.parse('2026-09-11T10:00:01Z') }),
    renewal: renewal(),
    userId: 'u-1',
    nowMs: NOW,
  });
  assertEquals(result.ok, true);
  if (result.ok) assertEquals(result.value.latestSignedDate, '2026-09-11T11:30:00.000Z');
});

Deno.test('REFUND: revokedAt dalla revocationDate, premium spento subito', () => {
  const result = entitlementFromNotification({
    envelope: envelope({ notificationType: 'REFUND' }),
    transaction: tx({
      revocationDate: Date.parse('2026-09-11T11:15:00Z'),
      revocationReason: 1,
    }),
    renewal: renewal({ autoRenewStatus: 0 }),
    userId: 'u-1',
    nowMs: NOW,
  });
  assertEquals(result.ok, true);
  if (!result.ok) return;
  assertEquals(result.value.revokedAt, '2026-09-11T11:15:00.000Z');
  assertEquals(result.value.autoRenew, false);
  assertEquals(isActiveAt(result.value, NOW), false);
});

Deno.test('REVOKE senza revocationDate: si usa la data della notifica, mai now()', () => {
  const result = entitlementFromNotification({
    envelope: envelope({
      notificationType: 'REVOKE',
      signedDate: Date.parse('2026-09-11T11:45:00Z'),
    }),
    transaction: tx(),
    renewal: null,
    userId: 'u-1',
    nowMs: NOW,
  });
  assertEquals(result.ok, true);
  if (!result.ok) return;
  assertEquals(result.value.revokedAt, '2026-09-11T11:45:00.000Z');
  assertEquals(isActiveAt(result.value, NOW), false);
});

Deno.test('REFUND_REVERSED: Apple annulla il rimborso, il premium torna', () => {
  const result = entitlementFromNotification({
    envelope: envelope({ notificationType: 'REFUND_REVERSED' }),
    transaction: tx({ revocationDate: Date.parse('2026-09-11T11:15:00Z') }),
    renewal: renewal(),
    userId: 'u-1',
    nowMs: NOW,
  });
  assertEquals(result.ok, true);
  if (!result.ok) return;
  assertEquals(result.value.revokedAt, null);
  assertEquals(isActiveAt(result.value, NOW), true);
});

Deno.test('DID_FAIL_TO_RENEW/GRACE_PERIOD: la scadenza si sposta a fine grace period', () => {
  const grace = Date.parse('2026-09-25T10:00:00Z');
  const result = entitlementFromNotification({
    envelope: envelope({ notificationType: 'DID_FAIL_TO_RENEW', subtype: 'GRACE_PERIOD' }),
    transaction: tx({ expiresDate: Date.parse('2026-09-11T09:00:00Z') }),
    renewal: renewal({ autoRenewStatus: 1, gracePeriodExpiresDate: grace }),
    userId: 'u-1',
    nowMs: NOW,
  });
  assertEquals(result.ok, true);
  if (!result.ok) return;
  assertEquals(result.value.expiresAt, '2026-09-25T10:00:00.000Z');
  // Il rider paganti in retry di fatturazione NON perde il Coach a metà
  // sessione: è esattamente ciò che il grace period serve a evitare.
  assertEquals(isActiveAt(result.value, NOW), true);
});

Deno.test('DID_FAIL_TO_RENEW/GRACE_PERIOD: un grace period già passato non allunga nulla', () => {
  const result = entitlementFromNotification({
    envelope: envelope({ notificationType: 'DID_FAIL_TO_RENEW', subtype: 'GRACE_PERIOD' }),
    transaction: tx({ expiresDate: Date.parse('2026-09-11T09:00:00Z') }),
    renewal: renewal({ gracePeriodExpiresDate: Date.parse('2026-09-01T10:00:00Z') }),
    userId: 'u-1',
    nowMs: NOW,
  });
  assertEquals(result.ok, true);
  if (!result.ok) return;
  assertEquals(result.value.expiresAt, '2026-09-11T09:00:00.000Z');
  assertEquals(isActiveAt(result.value, NOW), false);
});

Deno.test('EXPIRED e GRACE_PERIOD_EXPIRED: premium finito e auto-rinnovo spento anche senza renewalInfo', () => {
  for (const type of ['EXPIRED', 'GRACE_PERIOD_EXPIRED']) {
    const result = entitlementFromNotification({
      envelope: envelope({ notificationType: type, subtype: 'VOLUNTARY' }),
      transaction: tx({ expiresDate: Date.parse('2026-09-11T09:00:00Z') }),
      renewal: null,
      userId: 'u-1',
      nowMs: NOW,
    });
    assertEquals(result.ok, true, type);
    if (!result.ok) continue;
    assertEquals(result.value.autoRenew, false, type);
    assertEquals(isActiveAt(result.value, NOW), false, type);
  }
});

Deno.test('DID_CHANGE_RENEWAL_STATUS/AUTO_RENEW_DISABLED: premium ancora vivo fino a scadenza', () => {
  const result = entitlementFromNotification({
    envelope: envelope({
      notificationType: 'DID_CHANGE_RENEWAL_STATUS',
      subtype: 'AUTO_RENEW_DISABLED',
    }),
    transaction: tx(),
    renewal: renewal({ autoRenewStatus: 0 }),
    userId: 'u-1',
    nowMs: NOW,
  });
  assertEquals(result.ok, true);
  if (!result.ok) return;
  assertEquals(result.value.autoRenew, false);
  // Ha disdetto, non è scaduto: paga fino al 2027, il premium resta.
  assertEquals(isActiveAt(result.value, NOW), true);
});

Deno.test('DID_CHANGE_RENEWAL_PREF: il cambio piano aggiorna il productId sulla stessa catena', () => {
  const result = entitlementFromNotification({
    envelope: envelope({ notificationType: 'DID_CHANGE_RENEWAL_PREF', subtype: 'UPGRADE' }),
    transaction: tx({ productId: 'com.enzocorsiero.kite.pro.monthly' }),
    renewal: renewal({ autoRenewProductId: 'com.enzocorsiero.kite.pro.yearly' }),
    userId: 'u-1',
    nowMs: NOW,
  });
  assertEquals(result.ok, true);
  if (!result.ok) return;
  assertEquals(result.value.productId, 'com.enzocorsiero.kite.pro.monthly');
  assertEquals(result.value.originalTransactionId, '2000000100000001');
});

Deno.test('tipo non gestito → ignored_notification, nessuna scrittura', () => {
  const result = entitlementFromNotification({
    envelope: envelope({ notificationType: 'TEST' }),
    transaction: tx(),
    renewal: null,
    userId: 'u-1',
    nowMs: NOW,
  });
  assertEquals(result, { ok: false, error: 'ignored_notification' });
});

Deno.test('prodotto fuori allowlist → unknown_product (arriva dritto da E10.12)', () => {
  const result = entitlementFromNotification({
    envelope: envelope(),
    transaction: tx({ productId: 'com.altro.app.pro' }),
    renewal: renewal(),
    userId: 'u-1',
    nowMs: NOW,
  });
  assertEquals(result, { ok: false, error: 'unknown_product' });
});

Deno.test('notifica senza notificationUUID → invalid_notification (niente idempotenza possibile)', () => {
  const result = entitlementFromNotification({
    envelope: envelope({ notificationUUID: '' }),
    transaction: tx(),
    renewal: renewal(),
    userId: 'u-1',
    nowMs: NOW,
  });
  assertEquals(result, { ok: false, error: 'invalid_notification' });
});
