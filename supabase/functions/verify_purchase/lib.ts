// Logica pura della verifica acquisti: nessun import npm, nessuna rete —
// gira sotto `deno test` in millisecondi. La verifica crittografica del JWS
// (catena di certificati Apple) sta in index.ts, che è l'unico punto in cui
// si può decidere se una transazione è autentica.

/// Allowlist server-side: il client dichiara un productId, ma è questo
/// insieme a decidere cosa vale come Kite Pro (stessi id di
/// `lib/data/iap/iap_store.dart`).
export const KITE_PRODUCT_IDS: ReadonlySet<string> = new Set([
  'com.enzocorsiero.kite.pro.monthly',
  'com.enzocorsiero.kite.pro.yearly',
]);

/// Sottoinsieme dei campi di `JWSTransactionDecodedPayload` che usiamo.
/// Le date Apple sono millisecondi dall'epoch.
export interface AppleTransaction {
  transactionId: string;
  originalTransactionId: string;
  productId: string;
  bundleId?: string;
  environment?: string;
  purchaseDate?: number;
  expiresDate?: number;
  revocationDate?: number;
  revocationReason?: number;
  signedDate?: number;
  appAccountToken?: string;
}

/// Riga pronta per `public.upsert_entitlement`.
export interface EntitlementUpsert {
  originalTransactionId: string;
  userId: string;
  productId: string;
  environment: 'Sandbox' | 'Production';
  purchasedAt: string;
  expiresAt: string | null;
  revokedAt: string | null;
  autoRenew: boolean | null;
  latestTransactionId: string;
  latestSignedDate: string;
}

/// Decodifica il payload di un JWS SENZA verificarne la firma. Serve solo a
/// scegliere quale verificatore usare (Sandbox o Production): il risultato
/// non entra mai in una decisione di entitlement, che nasce esclusivamente
/// dal payload restituito da `verifyAndDecodeTransaction`.
export function decodeJwsPayloadUnsafe(jws: string): Record<string, unknown> | null {
  const parts = jws.split('.');
  if (parts.length !== 3) return null;
  try {
    const b64 = parts[1].replaceAll('-', '+').replaceAll('_', '/');
    const padded = b64 + '='.repeat((4 - (b64.length % 4)) % 4);
    const json = atob(padded);
    const parsed: unknown = JSON.parse(json);
    if (typeof parsed !== 'object' || parsed === null) return null;
    return parsed as Record<string, unknown>;
  } catch {
    // Input arbitrario dal client: qualunque forma non-JWS finisce qui.
    return null;
  }
}

export function environmentFromJws(jws: string): 'Sandbox' | 'Production' {
  const payload = decodeJwsPayloadUnsafe(jws);
  // Default Production: un JWS illeggibile viene comunque verificato, e la
  // verifica fallirà. Mai "fidarsi" del sandbox per default.
  return payload?.environment === 'Sandbox' ? 'Sandbox' : 'Production';
}

function iso(ms: number | undefined): string | null {
  if (typeof ms !== 'number' || !Number.isFinite(ms)) return null;
  return new Date(ms).toISOString();
}

export function entitlementFromTransaction(
  tx: AppleTransaction,
  userId: string,
  nowMs: number,
): { ok: true; value: EntitlementUpsert } | { ok: false; error: string } {
  if (!tx.originalTransactionId || !tx.transactionId) {
    return { ok: false, error: 'invalid_transaction' };
  }
  if (!KITE_PRODUCT_IDS.has(tx.productId)) {
    return { ok: false, error: 'unknown_product' };
  }
  const purchasedAt = iso(tx.purchaseDate);
  if (purchasedAt === null) {
    return { ok: false, error: 'invalid_transaction' };
  }
  return {
    ok: true,
    value: {
      originalTransactionId: tx.originalTransactionId,
      userId,
      productId: tx.productId,
      environment: tx.environment === 'Sandbox' ? 'Sandbox' : 'Production',
      purchasedAt,
      expiresAt: iso(tx.expiresDate),
      revokedAt: iso(tx.revocationDate),
      // Lo stato di auto-rinnovo sta nel renewalInfo, non nella
      // transazione: qui resta null e lo aggiorna E10.13 dalle notifiche.
      autoRenew: null,
      latestTransactionId: tx.transactionId,
      // Mai `now()`: la monotonia dell'upsert deve basarsi sull'orologio di
      // Apple, altrimenti una richiesta ritardata sembrerebbe la più recente.
      latestSignedDate: iso(tx.signedDate) ?? purchasedAt,
    },
  };
}

export function isActiveAt(e: EntitlementUpsert, nowMs: number): boolean {
  if (e.revokedAt !== null) return false;
  if (e.expiresAt === null) return true;
  return Date.parse(e.expiresAt) > nowMs;
}
