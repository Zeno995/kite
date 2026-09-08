// Logica pura della Edge Function `delete-account`: nessuna I/O qui (niente
// fetch, niente client Supabase), solo trasformazioni verificabili con
// `deno test`. index.ts orchestra revoca Apple → Storage → auth.users.
// Stessa divisione di `weather/lib.ts`.

export interface StorageTarget {
  bucket: string;
  prefix: string;
}

/// Bucket e prefissi da svuotare per [uid]. `tracks` prima di `avatars`:
/// le tracce sono il dato personale più sensibile (posizioni), se qualcosa
/// va storto a metà è quello che deve essere già sparito.
export function deletionTargets(uid: string): StorageTarget[] {
  return [
    { bucket: 'tracks', prefix: `${uid}/` },
    { bucket: 'avatars', prefix: `${uid}/` },
  ];
}

/// Una voce restituita da `storage.list`. Le cartelle arrivano con `id: null`
/// (sono prefissi sintetici, non oggetti): passarle a `remove` non cancella
/// nulla e non dà errore.
export interface StorageEntry {
  name: string;
  id?: string | null;
}

/// `storage.list(prefix)` restituisce nomi relativi al prefisso: `remove`
/// vuole invece il path completo. Le cartelle (`id === null`) sono escluse:
/// rimuoverle sarebbe un no-op silenzioso e il chiamante, che pagina finché
/// il prefisso non è vuoto, non uscirebbe mai dal ciclo.
export function objectPaths(prefix: string, entries: StorageEntry[]): string[] {
  return entries
    .filter((entry) =>
      typeof entry.name === 'string' && entry.name.length > 0 && entry.id !== null
    )
    .map((entry) => `${prefix}${entry.name}`);
}

/// I sotto-prefissi da svuotare a loro volta: `storage.list` non è ricorsiva,
/// quindi un oggetto sotto `<uid>/sub/` esiste ma non compare listando
/// `<uid>/`. Senza questa discesa resterebbe orfano dopo la cancellazione.
export function folderPrefixes(prefix: string, entries: StorageEntry[]): string[] {
  return entries
    .filter((entry) =>
      typeof entry.name === 'string' && entry.name.length > 0 && entry.id === null
    )
    .map((entry) => `${prefix}${entry.name}/`);
}

export function chunk<T>(items: T[], size: number): T[][] {
  if (!Number.isInteger(size) || size <= 0) {
    throw new Error('chunk: size deve essere un intero positivo');
  }
  const out: T[][] = [];
  for (let i = 0; i < items.length; i += size) out.push(items.slice(i, i + size));
  return out;
}

/// `Authorization: Bearer <jwt>` → `<jwt>`; qualunque altra forma → null
/// (il chiamante risponde 401 senza toccare nulla).
export function bearerToken(header: string | null): string | null {
  if (!header) return null;
  const match = /^Bearer\s+(\S+)$/i.exec(header.trim());
  return match ? match[1] : null;
}

// ── Client secret Apple (JWT ES256 firmato con la key .p8) ────────────────

export interface AppleSecretInput {
  teamId: string;
  clientId: string;
  keyId: string;
  privateKeyPem: string;
  /** Secondi epoch; iniettabile per rendere il test deterministico. */
  nowS?: number;
  /** Durata del secret; Apple ammette al massimo 6 mesi (15777000 s). */
  ttlS?: number;
}

export interface AppleClaims {
  iss: string;
  iat: number;
  exp: number;
  aud: string;
  sub: string;
}

const APPLE_MAX_TTL_S = 15_777_000;

export function appleClientSecretClaims(input: AppleSecretInput): AppleClaims {
  const iat = input.nowS ?? Math.floor(Date.now() / 1000);
  const ttl = input.ttlS ?? 300;
  if (!Number.isFinite(ttl) || ttl <= 0 || ttl > APPLE_MAX_TTL_S) {
    throw new Error('client secret ttl fuori range (1..15777000 s)');
  }
  return {
    iss: input.teamId,
    iat,
    exp: iat + ttl,
    aud: 'https://appleid.apple.com',
    sub: input.clientId,
  };
}

export function base64Url(bytes: Uint8Array): string {
  let binary = '';
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

/// Il .p8 di Apple è un PKCS#8 PEM. `supabase secrets set` conserva gli a
/// capo, ma copiato da un `.env` può arrivare con `\n` letterali: entrambe
/// le forme devono funzionare, o la revoca fallisce solo in produzione.
export function pemToPkcs8(pem: string): Uint8Array {
  const body = pem
    .replace(/\\n/g, '\n')
    .replace(/-----BEGIN [A-Z ]+-----/g, '')
    .replace(/-----END [A-Z ]+-----/g, '')
    .replace(/\s+/g, '');
  if (body.length === 0) throw new Error('APPLE_PRIVATE_KEY vuota o non in formato PEM');
  // Il padding viene ricalcolato invece che dato per buono: passando per un
  // `.env`, una shell o un copia-incolla il `=` finale può sparire o
  // moltiplicarsi, e `atob` rifiuta entrambe le forme.
  const unpadded = body.replace(/=+$/, '');
  const binary = atob(unpadded + '='.repeat((4 - (unpadded.length % 4)) % 4));
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

export async function signAppleClientSecret(input: AppleSecretInput): Promise<string> {
  const header = { alg: 'ES256', kid: input.keyId, typ: 'JWT' };
  const claims = appleClientSecretClaims(input);
  const encoder = new TextEncoder();
  const signingInput =
    `${base64Url(encoder.encode(JSON.stringify(header)))}.` +
    `${base64Url(encoder.encode(JSON.stringify(claims)))}`;
  // La copia non è un vezzo: TypeScript 5.7 tipizza `Uint8Array` su
  // `ArrayBufferLike`, che non soddisfa il `BufferSource` di `importKey`;
  // ricostruirla dà un `Uint8Array<ArrayBuffer>` senza `as` di comodo.
  const pkcs8 = new Uint8Array(pemToPkcs8(input.privateKeyPem));
  const key = await crypto.subtle.importKey(
    'pkcs8',
    pkcs8,
    { name: 'ECDSA', namedCurve: 'P-256' },
    false,
    ['sign'],
  );
  // WebCrypto produce già r||s (64 byte), il formato che JWS ES256 richiede.
  const signature = new Uint8Array(
    await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, key, encoder.encode(signingInput)),
  );
  return `${signingInput}.${base64Url(signature)}`;
}

export const APPLE_TOKEN_URL = 'https://appleid.apple.com/auth/token';
export const APPLE_REVOKE_URL = 'https://appleid.apple.com/auth/revoke';

export function tokenExchangeForm(input: {
  clientId: string;
  clientSecret: string;
  code: string;
}): URLSearchParams {
  return new URLSearchParams({
    client_id: input.clientId,
    client_secret: input.clientSecret,
    code: input.code,
    grant_type: 'authorization_code',
  });
}

export function revokeForm(input: {
  clientId: string;
  clientSecret: string;
  token: string;
  tokenTypeHint: 'refresh_token' | 'access_token';
}): URLSearchParams {
  return new URLSearchParams({
    client_id: input.clientId,
    client_secret: input.clientSecret,
    token: input.token,
    token_type_hint: input.tokenTypeHint,
  });
}
