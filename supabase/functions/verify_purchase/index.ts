// Edge Function `verify_purchase` (verify_jwt ON): riceve dal client il JWS
// `signedTransaction` prodotto da StoreKit 2, ne verifica la firma con le
// root CA Apple (nessun intermediario: la decisione del founder esclude
// RevenueCat & co.) e scrive l'entitlement su `public.entitlements`.
//
// Perché la verifica sta qui e non sul device: il device può mentire. Il
// JWS è firmato da Apple, quindi la sua autenticità è dimostrabile lato
// server; l'utente a cui assegnarlo arriva dal JWT Supabase, non dal body.
import { createClient } from '@supabase/supabase-js';
import { Buffer } from 'node:buffer';
import {
  Environment,
  SignedDataVerifier,
  VerificationStatus,
  type JWSTransactionDecodedPayload,
} from '@apple/app-store-server-library';
import { APPLE_ROOT_CERTS_B64 } from './apple_root_certs.ts';
import {
  classifyVerificationError,
  entitlementFromTransaction,
  environmentFromEnv,
  environmentFromJws,
  isActiveAt,
  type AppleTransaction,
  type EntitlementUpsert,
} from './lib.ts';

function jsonResponse(body: unknown, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

const rootCerts: Buffer[] = APPLE_ROOT_CERTS_B64.map((b64) => Buffer.from(b64, 'base64'));

// `appAppleId` è obbligatorio in Production: il costruttore di
// SignedDataVerifier lancia `appAppleId is required when the environment is
// Production` (app-store-server-library@3.1.0, dist/jws_verification.js). Il
// chiamante lo verifica PRIMA, così una configurazione incompleta è un 500
// esplicito e non un 403 su ogni acquisto reale.
function verifierFor(environment: 'Sandbox' | 'Production', bundleId: string, appAppleId?: number) {
  return new SignedDataVerifier(
    rootCerts,
    // Controlli online (revoca certificati + scadenza sulla data corrente):
    // li vogliamo, è il server, non il device.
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
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY');
  const bundleId = Deno.env.get('APP_STORE_BUNDLE_ID');
  const appAppleIdRaw = Deno.env.get('APP_STORE_APP_APPLE_ID');
  // L'ambiente è una scelta del deploy, non del client: vedi lib.ts.
  const environment = environmentFromEnv(Deno.env.get('APP_STORE_ENVIRONMENT'));
  if (!supabaseUrl || !serviceRoleKey || !anonKey || !bundleId || environment === null) {
    console.error('verify_purchase: env mancanti', {
      hasUrl: Boolean(supabaseUrl),
      hasServiceRole: Boolean(serviceRoleKey),
      hasAnon: Boolean(anonKey),
      hasBundleId: Boolean(bundleId),
      environment: Deno.env.get('APP_STORE_ENVIRONMENT') ?? null,
    });
    return jsonResponse({ error: 'server misconfigured' }, 500);
  }
  const appAppleId = appAppleIdRaw ? Number(appAppleIdRaw) : undefined;
  if (environment === 'Production' && (appAppleId === undefined || !Number.isInteger(appAppleId))) {
    // Senza questo guard il verificatore Production non si costruisce
    // nemmeno e ogni acquisto vero tornerebbe 403 invalid_transaction,
    // indistinguibile da una firma falsa.
    console.error('verify_purchase: APP_STORE_APP_APPLE_ID mancante o non numerico in Production', {
      appAppleIdRaw: appAppleIdRaw ?? null,
    });
    return jsonResponse({ error: 'server misconfigured' }, 500);
  }

  const authHeader = req.headers.get('Authorization') ?? '';
  if (!authHeader.startsWith('Bearer ')) {
    return jsonResponse({ error: 'auth_required' }, 401);
  }

  // Utente: dal JWT, mai dal body.
  const userClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authHeader } },
  });
  const { data: userData, error: userError } = await userClient.auth.getUser();
  const userId = userData?.user?.id;
  if (userError || !userId) {
    console.error('verify_purchase: JWT non valido', userError);
    return jsonResponse({ error: 'auth_required' }, 401);
  }

  let jws: unknown;
  try {
    const body: unknown = await req.json();
    jws = (body as Record<string, unknown> | null)?.jws;
  } catch (e) {
    console.error('verify_purchase: body non JSON', e);
    return jsonResponse({ error: 'bad_request' }, 400);
  }
  if (typeof jws !== 'string' || jws.length < 20 || jws.length > 20000) {
    return jsonResponse({ error: 'bad_request' }, 400);
  }

  // L'ambiente dichiarato dal client serve solo a scartare presto un JWS
  // dell'altro ambiente (la libreria lo rifiuterebbe comunque, ma dopo un
  // giro OCSP): il verificatore usa sempre l'ambiente del deploy.
  const claimedEnvironment = environmentFromJws(jws);
  if (claimedEnvironment !== environment) {
    console.error('verify_purchase: ambiente del JWS diverso da quello del server', {
      claimed: claimedEnvironment,
      environment,
    });
    return jsonResponse({ error: 'invalid_transaction' }, 403);
  }

  let decoded: JWSTransactionDecodedPayload;
  try {
    decoded = await verifierFor(environment, bundleId, appAppleId).verifyAndDecodeTransaction(jws);
  } catch (e) {
    const status = (e as { status?: unknown } | null)?.status;
    if (
      classifyVerificationError(e, VerificationStatus.RETRYABLE_VERIFICATION_FAILURE) ===
        'apple_unavailable'
    ) {
      // OCSP irraggiungibile o in errore: la firma non è stata smentita, solo
      // non confermata. Per il client è un errore ritentabile, non un
      // acquisto invalido.
      console.error('verify_purchase: verifica non conclusa, Apple non raggiungibile', {
        environment,
        status,
        error: String(e),
      });
      return jsonResponse({ error: 'apple_unavailable' }, 502);
    }
    // Firma non valida, catena non riconducibile alle root Apple, bundle id
    // diverso, ambiente sbagliato: tutto qui dentro. Nessun entitlement.
    console.error('verify_purchase: JWS rifiutato', { environment, status, error: String(e) });
    return jsonResponse({ error: 'invalid_transaction' }, 403);
  }

  const tx: AppleTransaction = {
    transactionId: decoded.transactionId ?? '',
    originalTransactionId: decoded.originalTransactionId ?? '',
    productId: decoded.productId ?? '',
    bundleId: decoded.bundleId,
    environment: typeof decoded.environment === 'string' ? decoded.environment : undefined,
    purchaseDate: decoded.purchaseDate,
    expiresDate: decoded.expiresDate,
    revocationDate: decoded.revocationDate,
    revocationReason: typeof decoded.revocationReason === 'number' ? decoded.revocationReason : undefined,
    signedDate: decoded.signedDate,
    appAccountToken: decoded.appAccountToken,
  };

  const now = Date.now();
  const mapped = entitlementFromTransaction(tx, userId, now);
  if (!mapped.ok) {
    console.error('verify_purchase: transazione scartata', { reason: mapped.error, productId: tx.productId });
    return jsonResponse({ error: mapped.error }, 403);
  }
  const e: EntitlementUpsert = mapped.value;

  const admin = createClient(supabaseUrl, serviceRoleKey);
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
  });
  if (rpcError) {
    if (rpcError.message.includes('entitlement_owned_by_other_user')) {
      // Stesso abbonamento Apple, altro account Kite: non è un errore
      // tecnico, è la regola anti-condivisione di E10.11.
      console.error('verify_purchase: abbonamento già legato a un altro utente', {
        originalTransactionId: e.originalTransactionId,
      });
      return jsonResponse({ error: 'already_linked' }, 409);
    }
    console.error('verify_purchase: upsert fallito', rpcError);
    return jsonResponse({ error: 'server' }, 500);
  }

  return jsonResponse({
    active: isActiveAt(e, now),
    productId: e.productId,
    expiresAt: e.expiresAt,
    environment: e.environment,
    originalTransactionId: e.originalTransactionId,
  }, 200);
});
