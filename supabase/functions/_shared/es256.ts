// Firma JWT ES256 con una chiave privata PKCS#8 (.p8 Apple). Modulo
// condiviso perché serve a due Edge Function diverse: il client secret di
// `delete-account` (E9.3, revoca Sign in with Apple) e il token di
// autorizzazione APNs di `push` (E10.7). Una copia sola: un bug nella
// decodifica del PEM o nel formato della firma si riparerebbe altrimenti in
// un posto e resterebbe nell'altro.
//
// Nessuna libreria JWT: ES256 su P-256 è quello che WebCrypto firma
// nativamente, e la firma che produce è già nel formato r||s (64 byte) che
// JWS richiede — una dipendenza non aggiungerebbe niente.
//
// `_shared/` è la convenzione Supabase per il codice non deployato come
// function a sé (il prefisso `_` la esclude dallo scan dei bundle).

export function base64Url(bytes: Uint8Array): string {
  let binary = '';
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

export function base64UrlText(text: string): string {
  return base64Url(new TextEncoder().encode(text));
}

/// Il .p8 di Apple è un PKCS#8 PEM. `supabase secrets set` conserva gli a
/// capo, ma copiato da un `.env` può arrivare con `\n` letterali: entrambe
/// le forme devono funzionare, o la firma fallisce solo in produzione.
export function pemToPkcs8(pem: string): Uint8Array {
  const body = pem
    .replace(/\\n/g, '\n')
    .replace(/-----BEGIN [A-Z ]+-----/g, '')
    .replace(/-----END [A-Z ]+-----/g, '')
    .replace(/\s+/g, '');
  if (body.length === 0) throw new Error('chiave privata vuota o non in formato PEM');
  // Il padding viene ricalcolato invece che dato per buono: passando per un
  // `.env`, una shell o un copia-incolla il `=` finale può sparire o
  // moltiplicarsi, e `atob` rifiuta entrambe le forme.
  const unpadded = body.replace(/=+$/, '');
  const binary = atob(unpadded + '='.repeat((4 - (unpadded.length % 4)) % 4));
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

/// JWT compatto `header.claims.signature`. Header e claim li decide il
/// chiamante: Apple e APNs vogliono campi diversi (`typ`/`exp`/`aud` da una
/// parte, solo `iss`/`iat` dall'altra) e inventarne qui sarebbe sbagliato
/// per entrambi.
export async function signEs256Jwt(input: {
  header: object;
  claims: object;
  privateKeyPem: string;
}): Promise<string> {
  const signingInput =
    `${base64UrlText(JSON.stringify(input.header))}.` +
    `${base64UrlText(JSON.stringify(input.claims))}`;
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
    await crypto.subtle.sign(
      { name: 'ECDSA', hash: 'SHA-256' },
      key,
      new TextEncoder().encode(signingInput),
    ),
  );
  return `${signingInput}.${base64Url(signature)}`;
}
