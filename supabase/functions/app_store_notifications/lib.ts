// Logica pura delle App Store Server Notifications V2: nessun import npm,
// nessuna rete — gira sotto `deno test` in millisecondi. La verifica
// crittografica della notifica (catena di certificati Apple) sta in
// index.ts, che è l'unico punto in cui si decide se una notifica è autentica.
//
// La mappatura riusa `entitlementFromTransaction` di E10.12: la transazione
// firmata dentro la notifica ha esattamente la stessa forma di quella che il
// client invia a `verify_purchase`. Qui sopra ci mettiamo solo ciò che la
// transazione da sola non dice: il tipo di evento, il grace period e lo stato
// di auto-rinnovo, che vivono nel `renewalInfo`.
import {
  decodeJwsPayloadUnsafe,
  entitlementFromTransaction,
  type AppleTransaction,
  type EntitlementUpsert,
} from '../verify_purchase/lib.ts';

/// Campi di `responseBodyV2DecodedPayload` che usiamo. Le date Apple sono
/// millisecondi dall'epoch.
export interface AppleNotificationEnvelope {
  notificationType: string;
  subtype?: string;
  notificationUUID: string;
  signedDate?: number;
  environment?: string;
  bundleId?: string;
}

/// `EntitlementUpsert` più l'unica cosa che una notifica sa e una transazione
/// da sola no: se questo evento ha titolo per **togliere** una revoca già in
/// tabella.
///
/// Serve perché la revoca vive sulla riga, non sulla singola transazione
/// firmata. Un REVOKE (condivisione famiglia) o un REFUND scrivono
/// `revoked_at`; la notifica successiva sulla stessa catena
/// (DID_CHANGE_RENEWAL_STATUS, DID_RENEW, RENEWAL_EXTENDED, OFFER_REDEEMED…)
/// porta una transazione **senza** `revocationDate`, quindi `revokedAt = null`.
/// Se l'upsert scrivesse quel null, il premium tornerebbe a un utente
/// rimborsato. Con `preserveRevocation = true` il database tiene la revoca già
/// registrata (`p_preserve_revoked` di
/// `20260916090000_entitlement_revocation_sticky.sql`); solo gli eventi che
/// davvero ripartono da zero — REFUND_REVERSED (Apple annulla il rimborso) e
/// SUBSCRIBED (acquisto o riabbonamento nuovo sulla stessa catena) — la
/// mettono a `false`.
export interface NotificationEntitlementUpsert extends EntitlementUpsert {
  preserveRevocation: boolean;
}

/// Campi di `JWSRenewalInfoDecodedPayload` che usiamo.
export interface AppleRenewalInfo {
  autoRenewStatus?: number;
  autoRenewProductId?: string;
  gracePeriodExpiresDate?: number;
  expirationIntent?: number;
  originalTransactionId?: string;
}

/// Allowlist dei tipi che cambiano davvero lo stato dell'abbonamento. Tutto
/// il resto (`TEST`, `CONSUMPTION_REQUEST`, `REFUND_DECLINED`,
/// `RENEWAL_EXTENSION`, e qualunque tipo che Apple aggiungerà in futuro)
/// viene registrato nel log e ignorato: meglio un'assenza di effetto che un
/// effetto indovinato su una notifica che non conosciamo.
export const ENTITLEMENT_NOTIFICATION_TYPES: ReadonlySet<string> = new Set([
  'SUBSCRIBED',
  'DID_RENEW',
  'DID_CHANGE_RENEWAL_PREF',
  'DID_CHANGE_RENEWAL_STATUS',
  'DID_FAIL_TO_RENEW',
  'GRACE_PERIOD_EXPIRED',
  'EXPIRED',
  'REFUND',
  'REFUND_REVERSED',
  'REVOKE',
  'RENEWAL_EXTENDED',
  'OFFER_REDEEMED',
  'PRICE_INCREASE',
]);

export function isEntitlementAffecting(type: string): boolean {
  return ENTITLEMENT_NOTIFICATION_TYPES.has(type);
}

/// Nelle notifiche l'ambiente sta in `data.environment`, non nel claim di
/// primo livello che usa `environmentFromJws` di E10.12 per le transazioni.
/// Serve solo a scegliere quale verificatore usare; se sbagliamo, la verifica
/// fallisce e non concediamo nulla. Default Production: mai "fidarsi" del
/// sandbox per difetto.
export function notificationEnvironmentFromJws(jws: string): 'Sandbox' | 'Production' {
  const payload = decodeJwsPayloadUnsafe(jws);
  const data = payload?.data;
  if (typeof data !== 'object' || data === null) return 'Production';
  return (data as Record<string, unknown>).environment === 'Sandbox' ? 'Sandbox' : 'Production';
}

/// `null` quando Apple non manda `renewalInfo` (es. REVOKE da condivisione
/// famiglia): l'upsert di E10.11 lascia allora il valore già in tabella
/// invece di azzerarlo.
export function autoRenewFrom(renewal: AppleRenewalInfo | null): boolean | null {
  if (renewal === null || typeof renewal.autoRenewStatus !== 'number') return null;
  return renewal.autoRenewStatus === 1;
}

function iso(ms: number | undefined): string | null {
  if (typeof ms !== 'number' || !Number.isFinite(ms)) return null;
  return new Date(ms).toISOString();
}

export function entitlementFromNotification(args: {
  envelope: AppleNotificationEnvelope;
  transaction: AppleTransaction;
  renewal: AppleRenewalInfo | null;
  userId: string;
  nowMs: number;
}): { ok: true; value: NotificationEntitlementUpsert } | { ok: false; error: string } {
  const { envelope, transaction, renewal, userId, nowMs } = args;

  if (!isEntitlementAffecting(envelope.notificationType)) {
    return { ok: false, error: 'ignored_notification' };
  }
  if (!envelope.notificationUUID) {
    // Senza uuid non possiamo garantire idempotenza: rifiutiamo invece di
    // applicare qualcosa che potremmo riapplicare all'infinito.
    return { ok: false, error: 'invalid_notification' };
  }

  const base = entitlementFromTransaction(transaction, userId, nowMs);
  if (!base.ok) return base;
  // `preserveRevocation` parte a true: la regola di default è "una notifica
  // non toglie mai una revoca che non ha mai discusso". Solo i due rami che
  // ripartono davvero da zero la abbassano.
  const value: NotificationEntitlementUpsert = { ...base.value, preserveRevocation: true };

  // Ordine dei messaggi: conta la firma della NOTIFICA, non quella della
  // transazione. Un rimborso arriva con la stessa transaction signedDate del
  // rinnovo che lo precede: usando quella, l'upsert monotono di E10.11
  // scarterebbe il rimborso.
  const notificationSignedAt = iso(envelope.signedDate);
  if (notificationSignedAt !== null) {
    value.latestSignedDate = notificationSignedAt;
  }

  value.autoRenew = autoRenewFrom(renewal);

  switch (envelope.notificationType) {
    case 'REFUND':
    case 'REVOKE':
      // Rimborso o revoca (anche via condivisione famiglia): premium spento
      // subito, a prescindere dalla scadenza. `revocationDate` c'è quasi
      // sempre; quando manca vale la data della notifica — mai `now()`, che
      // renderebbe il risultato dipendente da quando l'abbiamo ricevuta.
      value.revokedAt = value.revokedAt ?? notificationSignedAt ?? new Date(nowMs).toISOString();
      break;

    case 'REFUND_REVERSED':
      // Apple ha annullato il rimborso: l'abbonamento torna valido. È uno dei
      // due soli eventi autorizzati ad azzerare `revoked_at` in tabella.
      value.revokedAt = null;
      value.preserveRevocation = false;
      break;

    case 'SUBSCRIBED':
      // Acquisto iniziale o riabbonamento: Apple riusa lo stesso
      // `originalTransactionId` quando un utente si riabbona dopo una
      // scadenza o un rimborso. Qui la transazione firmata è nuova e vale
      // come stato completo: se la vecchia revoca restasse appiccicata, chi
      // ripaga non riavrebbe mai il premium.
      value.preserveRevocation = false;
      break;

    case 'DID_FAIL_TO_RENEW':
      // Con il grace period attivo il rider paga ancora, semplicemente la
      // carta ha fatto storie: il premium resta acceso fino alla fine del
      // periodo di tolleranza. Prendiamo il massimo fra le due date, così una
      // notifica in ritardo non accorcia una scadenza già più lunga.
      if (envelope.subtype === 'GRACE_PERIOD') {
        const grace = iso(renewal?.gracePeriodExpiresDate);
        if (grace !== null) {
          const current = value.expiresAt;
          if (current === null || Date.parse(grace) > Date.parse(current)) {
            value.expiresAt = grace;
          }
        }
      }
      break;

    case 'EXPIRED':
    case 'GRACE_PERIOD_EXPIRED':
      // Finito davvero: `expiresDate` della transazione è già passata.
      // Forziamo l'auto-rinnovo a false anche quando Apple non manda il
      // renewalInfo, così la tabella non resta con un `true` che mente.
      value.autoRenew = autoRenewFrom(renewal) ?? false;
      break;

    default:
      // DID_RENEW, DID_CHANGE_RENEWAL_PREF, DID_CHANGE_RENEWAL_STATUS,
      // RENEWAL_EXTENDED, OFFER_REDEEMED, PRICE_INCREASE: la transazione
      // firmata contiene già lo stato corretto (prodotto e scadenza), il
      // renewalInfo l'auto-rinnovo. `revokedAt` resta quello della
      // transazione (quasi sempre null) ma con `preserveRevocation = true`
      // non cancella una revoca precedente: nessuno di questi eventi dice
      // che il rimborso è stato annullato.
      break;
  }

  return { ok: true, value };
}
