// Edge Function `app_store_notifications` (verify_jwt OFF): endpoint delle
// App Store Server Notifications V2.
//
// verify_jwt DEVE restare off: a chiamare è Apple, che non ha e non può
// avere un JWT Supabase. L'autenticazione non viene dall'header ma dal
// payload: `verifyAndDecodeNotification` accetta solo un JWS firmato da un
// certificato riconducibile alle root CA Apple e destinato al nostro bundle
// id. Un POST non firmato riceve 401 e non tocca nulla.
//
// Codici di risposta, letti dal punto di vista di Apple: 2xx = consegnata,
// qualunque altro = riprova (fino a 5 tentativi in 3 giorni). Per questo un
// abbonamento non ancora noto risponde 503 e non 200: è quasi sempre la
// corsa fra la notifica SUBSCRIBED e la chiamata del client a
// `verify_purchase`, e al tentativo successivo la riga esisterà. Per lo stesso
// motivo una verifica NON CONCLUSA (OCSP Apple irraggiungibile) risponde
// `502 apple_unavailable` e non `401 invalid_signature`: per Apple i due sono
// lo stesso retry, ma il 401 accuserebbe la firma di un guasto che è di Apple
// — e chi legge i log dovrebbe indovinare. Stessa distinzione di
// `verify_purchase` (E10.12), stessa funzione di classificazione.
//
// ORDINE DI DEPLOY — vincolo duro, in entrambe le direzioni.
// Questa function chiama `public.upsert_entitlement` con **undici** argomenti:
// i dieci di E10.11 più `p_preserve_revoked`, aggiunto dalla migration
// `20260916090000_entitlement_revocation_sticky.sql` (che fa `drop` + `create`,
// quindi sul DB esiste una sola firma, quella a undici).
//   1. Non deployare questa function su un database che non ha quella
//      migration: PostgREST non risolverebbe l'RPC (PGRST202) e OGNI notifica
//      diventerebbe `500 server`. Per Apple è un retry, quindi non si perde
//      nulla per tre giorni — ma dopo l'ultimo tentativo la notifica è persa e
//      l'entitlement resta indietro per sempre.
//   2. Non tornare indietro con la migration lasciando su questa function: è
//      lo stesso guasto visto dall'altro lato. Un rollback dello schema
//      richiede il rollback contestuale della function (o almeno il ripristino
//      dell'overload a dieci argomenti).
// `tool/app_store_notifications_preflight.sh` verifica proprio questa firma —
// va lanciato prima di ogni deploy, e il suo esito è la condizione del deploy.
import { createClient } from '@supabase/supabase-js';
import { Buffer } from 'node:buffer';
import {
  Environment,
  SignedDataVerifier,
  VerificationException,
  VerificationStatus,
  type JWSRenewalInfoDecodedPayload,
  type JWSTransactionDecodedPayload,
  type ResponseBodyV2DecodedPayload,
} from '@apple/app-store-server-library';
import { APPLE_ROOT_CERTS_B64 } from '../verify_purchase/apple_root_certs.ts';
import { classifyVerificationError, type AppleTransaction } from '../verify_purchase/lib.ts';
import {
  entitlementFromNotification,
  isEntitlementAffecting,
  notificationEnvironmentFromJws,
  type AppleNotificationEnvelope,
  type AppleRenewalInfo,
} from './lib.ts';

function jsonResponse(body: unknown, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

const rootCerts: Buffer[] = APPLE_ROOT_CERTS_B64.map((b64) => Buffer.from(b64, 'base64'));

/// `String(e)` su una `VerificationException` dà solo "Error": il motivo vero
/// sta in `status`, l'unico campo che distingue una firma falsa da un bundle id
/// sbagliato o da un OCSP Apple irraggiungibile. È il log che si legge quando
/// il *Request a Test Notification* di App Store Connect non va a buon fine.
///
/// Il campo è letto attraverso il tipo della libreria, non attraverso un
/// `{ status?: unknown }` scritto a mano: se una versione futura di
/// `@apple/app-store-server-library` rinominasse `status`, `deno check` fallisce
/// QUI: senza il tipo, il log degraderebbe in silenzio a `undefined` proprio nel
/// ramo diagnostico che serve a chiudere il passo [UTENTE].
export function verificationStatusOf(e: unknown): VerificationStatus | undefined {
  if (e instanceof VerificationException) return e.status;
  // Fallback per l'eccezione che non supera `instanceof` (copia diversa del
  // modulo dopo un bundling, errore ri-lanciato): il campo resta quello, e
  // resta tipato.
  const status = (e as Partial<VerificationException> | null | undefined)?.status;
  return typeof status === 'number' ? status : undefined;
}

/// Risposta dei due rami di verifica firma. `classifyVerificationError` è la
/// stessa di `verify_purchase`: `RETRYABLE_VERIFICATION_FAILURE` (o un errore
/// di rete sfuggito alla libreria) significa "non ho potuto verificare", non
/// "non è autentica".
///
/// `export` (insieme a `verificationStatusOf`) perché il ramo ritentabile non
/// è raggiungibile da fuori con una richiesta HTTP: servirebbe una notifica
/// davvero firmata da Apple *e* un guasto OCSP in corso. Esportarlo permette di
/// provarlo chiamandolo con una `VerificationException` vera, senza simulare
/// la libreria.
export function verificationFailure(
  e: unknown,
  message: string,
  context: Record<string, unknown>,
): Response {
  const status = verificationStatusOf(e);
  if (
    classifyVerificationError(e, VerificationStatus.RETRYABLE_VERIFICATION_FAILURE) ===
      'apple_unavailable'
  ) {
    console.error('app_store_notifications: verifica non conclusa, Apple non raggiungibile', {
      ...context,
      status,
      error: String(e),
    });
    return jsonResponse({ error: 'apple_unavailable' }, 502);
  }
  console.error(message, { ...context, status, error: String(e) });
  return jsonResponse({ error: 'invalid_signature' }, 401);
}

function verifierFor(environment: 'Sandbox' | 'Production', bundleId: string, appAppleId?: number) {
  return new SignedDataVerifier(
    rootCerts,
    true,
    environment === 'Sandbox' ? Environment.SANDBOX : Environment.PRODUCTION,
    bundleId,
    environment === 'Sandbox' ? undefined : appAppleId,
  );
}

Deno.serve(async (req: Request) => {
  if (req.method !== 'POST') {
    return jsonResponse({ error: 'bad_request' }, 400);
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  const bundleId = Deno.env.get('APP_STORE_BUNDLE_ID');
  const appAppleIdRaw = Deno.env.get('APP_STORE_APP_APPLE_ID');
  if (!supabaseUrl || !serviceRoleKey || !bundleId) {
    console.error('app_store_notifications: env mancanti');
    return jsonResponse({ error: 'server' }, 500);
  }
  // `APP_STORE_APP_APPLE_ID` è l'id numerico dell'app su App Store Connect.
  // `Number('abc')` darebbe NaN in silenzio, e NaN arriva fino al costruttore
  // di SignedDataVerifier come se fosse un id valido: meglio un errore di
  // configurazione esplicito e loggato.
  const appAppleIdTrimmed = (appAppleIdRaw ?? '').trim();
  const appAppleId = appAppleIdTrimmed === '' ? undefined : Number(appAppleIdTrimmed);
  if (appAppleId !== undefined && !Number.isInteger(appAppleId)) {
    console.error('app_store_notifications: APP_STORE_APP_APPLE_ID non è un intero', {
      raw: appAppleIdTrimmed,
    });
    return jsonResponse({ error: 'server' }, 500);
  }

  let signedPayload: unknown;
  try {
    const body: unknown = await req.json();
    signedPayload = (body as Record<string, unknown> | null)?.signedPayload;
  } catch (e) {
    console.error('app_store_notifications: body non JSON', e);
    return jsonResponse({ error: 'bad_request' }, 400);
  }
  if (typeof signedPayload !== 'string' || signedPayload.length < 20 || signedPayload.length > 200000) {
    return jsonResponse({ error: 'bad_request' }, 400);
  }

  const environment = notificationEnvironmentFromJws(signedPayload);
  // In Production `appAppleId` è obbligatorio: il costruttore di
  // SignedDataVerifier lancia `appAppleId is required when the environment is
  // Production` (app-store-server-library@3.1.0). Senza questo guard
  // l'eccezione sfuggirebbe da `verifierFor` — che sta fuori da ogni try — e
  // il runtime risponderebbe 500 senza una riga di log, rendendo
  // irraggiungibile il ramo `401 invalid_signature` del contratto proprio
  // quando lo si verifica con il curl. Stessa guardia di `verify_purchase`.
  if (environment === 'Production' && appAppleId === undefined) {
    console.error('app_store_notifications: APP_STORE_APP_APPLE_ID mancante in Production');
    return jsonResponse({ error: 'server' }, 500);
  }
  let verifier: SignedDataVerifier;
  try {
    verifier = verifierFor(environment, bundleId, appAppleId);
  } catch (e) {
    // Rete di sicurezza per ogni altro motivo di rifiuto del costruttore
    // (root certs illeggibili, bundle id vuoto): errore di configurazione
    // nostro, non firma non valida.
    console.error('app_store_notifications: verificatore non costruibile', {
      environment,
      error: String(e),
    });
    return jsonResponse({ error: 'server' }, 500);
  }

  let payload: ResponseBodyV2DecodedPayload;
  try {
    payload = await verifier.verifyAndDecodeNotification(signedPayload);
  } catch (e) {
    return verificationFailure(e, 'app_store_notifications: notifica rifiutata', { environment });
  }

  const envelope: AppleNotificationEnvelope = {
    notificationType: payload.notificationType ?? '',
    subtype: payload.subtype,
    notificationUUID: payload.notificationUUID ?? '',
    signedDate: payload.signedDate,
    environment: payload.data?.environment,
    bundleId: payload.data?.bundleId,
  };
  if (!envelope.notificationUUID) {
    console.error('app_store_notifications: notifica senza notificationUUID');
    return jsonResponse({ error: 'bad_request' }, 400);
  }

  const admin = createClient(supabaseUrl, serviceRoleKey);

  // Decodifichiamo la transazione (se c'è) prima del claim: serve
  // `originalTransactionId` per il log, ed è comunque una verifica di firma
  // che deve fallire in 401/502, non in 500. Entrambi i rami di verifica stanno
  // PRIMA del claim: un 502 non lascia quindi traccia della notifica, e la
  // riconsegna di Apple la ritrova intatta.
  const signedTx = payload.data?.signedTransactionInfo;
  const signedRenewal = payload.data?.signedRenewalInfo;
  let decodedTx: JWSTransactionDecodedPayload | null = null;
  let decodedRenewal: JWSRenewalInfoDecodedPayload | null = null;
  try {
    if (typeof signedTx === 'string') {
      decodedTx = await verifier.verifyAndDecodeTransaction(signedTx);
    }
    if (typeof signedRenewal === 'string') {
      decodedRenewal = await verifier.verifyAndDecodeRenewalInfo(signedRenewal);
    }
  } catch (e) {
    return verificationFailure(e, 'app_store_notifications: payload interno rifiutato', {
      environment,
      notificationType: envelope.notificationType,
    });
  }

  const originalTransactionId =
    decodedTx?.originalTransactionId ?? decodedRenewal?.originalTransactionId ?? null;

  const { data: claimed, error: claimError } = await admin.rpc('claim_app_store_notification', {
    p_notification_uuid: envelope.notificationUUID,
    p_notification_type: envelope.notificationType,
    p_subtype: envelope.subtype ?? null,
    p_original_transaction_id: originalTransactionId,
    p_signed_date: typeof envelope.signedDate === 'number'
      ? new Date(envelope.signedDate).toISOString()
      : null,
  });
  if (claimError) {
    console.error('app_store_notifications: claim fallito', claimError);
    return jsonResponse({ error: 'server' }, 500);
  }
  if (claimed !== true) {
    // Già applicata: Apple sta solo riconsegnando. 200, altrimenti riproverà
    // per tre giorni una notifica di cui abbiamo già tenuto conto.
    return jsonResponse({ status: 'duplicate', notificationType: envelope.notificationType }, 200);
  }

  async function markApplied(): Promise<void> {
    const { error } = await admin.rpc('mark_app_store_notification_applied', {
      p_notification_uuid: envelope.notificationUUID,
    });
    if (error) {
      // Non è fatale: l'aggiornamento dell'entitlement è già andato a buon
      // fine e riapplicarlo è idempotente. Va però visto nei log, perché
      // significa che quella notifica verrà rielaborata a ogni riconsegna.
      console.error('app_store_notifications: mark_applied fallito', error);
    }
  }

  if (!isEntitlementAffecting(envelope.notificationType) || decodedTx === null) {
    console.error('app_store_notifications: notifica registrata e ignorata', {
      notificationType: envelope.notificationType,
      subtype: envelope.subtype,
      hasTransaction: decodedTx !== null,
    });
    await markApplied();
    return jsonResponse({ status: 'ignored', notificationType: envelope.notificationType }, 200);
  }

  if (originalTransactionId === null) {
    console.error('app_store_notifications: transazione senza originalTransactionId');
    await markApplied();
    return jsonResponse({ status: 'ignored', notificationType: envelope.notificationType }, 200);
  }

  const { data: ownerId, error: ownerError } = await admin.rpc('entitlement_owner', {
    p_original_transaction_id: originalTransactionId,
  });
  if (ownerError) {
    console.error('app_store_notifications: entitlement_owner fallito', ownerError);
    return jsonResponse({ error: 'server' }, 500);
  }
  if (typeof ownerId !== 'string' || ownerId.length === 0) {
    // Nessun account Kite ha ancora verificato questo abbonamento: quasi
    // sempre la notifica SUBSCRIBED che arriva prima della chiamata del
    // client a `verify_purchase`. Rispondiamo 503 senza marcarla applicata,
    // così Apple la riconsegna e al prossimo tentativo la troviamo.
    console.error('app_store_notifications: abbonamento non ancora attribuito', {
      originalTransactionId,
      notificationType: envelope.notificationType,
    });
    return jsonResponse({ error: 'unknown_subscription' }, 503);
  }

  const transaction: AppleTransaction = {
    transactionId: decodedTx.transactionId ?? '',
    originalTransactionId: decodedTx.originalTransactionId ?? '',
    productId: decodedTx.productId ?? '',
    bundleId: decodedTx.bundleId,
    environment: typeof decodedTx.environment === 'string' ? decodedTx.environment : undefined,
    purchaseDate: decodedTx.purchaseDate,
    expiresDate: decodedTx.expiresDate,
    revocationDate: decodedTx.revocationDate,
    revocationReason:
      typeof decodedTx.revocationReason === 'number' ? decodedTx.revocationReason : undefined,
    signedDate: decodedTx.signedDate,
    appAccountToken: decodedTx.appAccountToken,
  };
  const renewal: AppleRenewalInfo | null = decodedRenewal === null ? null : {
    autoRenewStatus:
      typeof decodedRenewal.autoRenewStatus === 'number' ? decodedRenewal.autoRenewStatus : undefined,
    autoRenewProductId: decodedRenewal.autoRenewProductId,
    gracePeriodExpiresDate: decodedRenewal.gracePeriodExpiresDate,
    expirationIntent:
      typeof decodedRenewal.expirationIntent === 'number' ? decodedRenewal.expirationIntent : undefined,
    originalTransactionId: decodedRenewal.originalTransactionId,
  };

  const mapped = entitlementFromNotification({
    envelope,
    transaction,
    renewal,
    userId: ownerId,
    nowMs: Date.now(),
  });
  if (!mapped.ok) {
    // Prodotto non nostro o transazione malformata: registrata, ignorata,
    // niente retry (riprovare non cambierebbe l'esito).
    console.error('app_store_notifications: notifica scartata', {
      reason: mapped.error,
      notificationType: envelope.notificationType,
      productId: transaction.productId,
    });
    await markApplied();
    return jsonResponse({ status: 'ignored', notificationType: envelope.notificationType }, 200);
  }

  const e = mapped.value;
  const { error: rpcError } = await admin.rpc('upsert_entitlement', {
    p_original_transaction_id: e.originalTransactionId,
    p_user_id: e.userId,
    p_product_id: e.productId,
    p_environment: e.environment,
    p_purchased_at: e.purchasedAt,
    p_expires_at: e.expiresAt,
    p_revoked_at: e.revokedAt,
    p_auto_renew: e.autoRenew,
    p_latest_transaction_id: e.latestTransactionId,
    p_latest_signed_date: e.latestSignedDate,
    // Una notifica che non parla di rimborsi non deve cancellare la revoca
    // già in tabella: la sua transazione firmata non porta `revocationDate`,
    // e senza questo flag l'upsert scriverebbe `revoked_at = null`
    // restituendo il premium a un utente rimborsato.
    p_preserve_revoked: e.preserveRevocation,
  });
  if (rpcError) {
    console.error('app_store_notifications: upsert fallito', rpcError);
    return jsonResponse({ error: 'server' }, 500);
  }

  await markApplied();
  return jsonResponse({ status: 'applied', notificationType: envelope.notificationType }, 200);
});
