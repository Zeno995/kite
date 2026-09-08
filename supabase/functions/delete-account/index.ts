// Edge Function `delete-account` (App Store 5.1.1(v), art. 17 GDPR).
// Ordine: revoca Apple → svuota Storage → auth.admin.deleteUser (che
// cascata su profiles → sessions/metrics/comments/reactions/follows/
// reports/blocked_users/group_members). La service_role vive solo qui,
// mai nel client. verify_jwt resta ON: l'header viene comunque riletto per
// ricavare l'uid, non lo si accetta mai dal body.
import { createClient } from 'jsr:@supabase/supabase-js@2';
import {
  APPLE_REVOKE_URL,
  APPLE_TOKEN_URL,
  bearerToken,
  chunk,
  deletionTargets,
  folderPrefixes,
  objectPaths,
  revokeForm,
  signAppleClientSecret,
  tokenExchangeForm,
} from './lib.ts';

const REMOVE_BATCH = 100;
const LIST_PAGE = 100;
/// Apple sul percorso critico: senza timeout esplicito `fetch` in Deno attende
/// indefinitamente e la cancellazione — che deve avvenire comunque — morirebbe
/// per wall clock invece di proseguire con `appleRevoked: false`.
const APPLE_TIMEOUT_MS = 10_000;

function jsonResponse(body: unknown, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

/// Best effort: la cancellazione non deve fermarsi se Apple risponde male o
/// se i segreti non sono ancora configurati — ma il risultato viene detto
/// al client, che lo mostra all'utente (data honesty).
async function revokeAppleToken(code: string): Promise<boolean> {
  const teamId = Deno.env.get('APPLE_TEAM_ID');
  const clientId = Deno.env.get('APPLE_CLIENT_ID');
  const keyId = Deno.env.get('APPLE_KEY_ID');
  const privateKeyPem = Deno.env.get('APPLE_PRIVATE_KEY');
  if (!teamId || !clientId || !keyId || !privateKeyPem) {
    console.error('apple revoke: segreti mancanti, revoca saltata');
    return false;
  }
  try {
    const clientSecret = await signAppleClientSecret({ teamId, clientId, keyId, privateKeyPem });
    const tokenResponse = await fetch(APPLE_TOKEN_URL, {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: tokenExchangeForm({ clientId, clientSecret, code }),
      // Scaduto il timeout l'AbortError cade nel catch qui sotto →
      // appleRevoked:false, e la cancellazione va avanti.
      signal: AbortSignal.timeout(APPLE_TIMEOUT_MS),
    });
    if (!tokenResponse.ok) {
      console.error('apple token exchange fallito', tokenResponse.status, await tokenResponse.text());
      return false;
    }
    const tokens = await tokenResponse.json() as { refresh_token?: string; access_token?: string };
    const token = tokens.refresh_token ?? tokens.access_token;
    if (!token) {
      console.error('apple token exchange senza refresh/access token');
      return false;
    }
    const revokeResponse = await fetch(APPLE_REVOKE_URL, {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: revokeForm({
        clientId,
        clientSecret,
        token,
        tokenTypeHint: tokens.refresh_token ? 'refresh_token' : 'access_token',
      }),
      signal: AbortSignal.timeout(APPLE_TIMEOUT_MS),
    });
    if (!revokeResponse.ok) {
      console.error('apple revoke fallito', revokeResponse.status, await revokeResponse.text());
      return false;
    }
    return true;
  } catch (error) {
    console.error('apple revoke: eccezione', error);
    return false;
  }
}

Deno.serve(async (req: Request) => {
  if (req.method !== 'POST') {
    return jsonResponse({ error: 'method not allowed' }, 405);
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY');
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!supabaseUrl || !anonKey || !serviceRoleKey) {
    return jsonResponse({ error: 'server misconfigured' }, 500);
  }

  // L'uid arriva SOLO dal JWT verificato, mai dal body.
  const jwt = bearerToken(req.headers.get('Authorization'));
  if (!jwt) return jsonResponse({ error: 'unauthorized' }, 401);
  const asUser = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: `Bearer ${jwt}` } },
  });
  const { data: userData, error: userError } = await asUser.auth.getUser(jwt);
  const uid = userData?.user?.id;
  if (userError || !uid) {
    console.error('delete-account: JWT non valido', userError);
    return jsonResponse({ error: 'unauthorized' }, 401);
  }

  let appleAuthorizationCode: string | null = null;
  try {
    const body = await req.json() as { appleAuthorizationCode?: unknown };
    if (typeof body?.appleAuthorizationCode === 'string' && body.appleAuthorizationCode.length > 0) {
      appleAuthorizationCode = body.appleAuthorizationCode;
    }
  } catch (error) {
    // Body assente o non JSON: la cancellazione procede senza revoca.
    console.error('delete-account: body non leggibile', error);
  }

  const appleRevoked = appleAuthorizationCode === null
    ? false
    : await revokeAppleToken(appleAuthorizationCode);

  const admin = createClient(supabaseUrl, serviceRoleKey);
  const storageRemoved: Record<string, number> = {};

  for (const target of deletionTargets(uid)) {
    let removed = 0;
    // `storage.list` non è ricorsiva: le cartelle tornano come voci con
    // `id: null` e vanno visitate a parte, o gli oggetti annidati restano
    // orfani. Coda di prefissi + `seen` per non ripercorrere lo stesso ramo.
    const seen = new Set<string>([target.prefix]);
    const pending: string[] = [target.prefix];
    while (pending.length > 0) {
      const prefix = pending.shift()!;
      // Pagina finché il prefisso non ha più oggetti: `remove` elimina le
      // righe già listate, quindi si rilegge sempre dall'offset 0.
      for (;;) {
        const { data: entries, error: listError } = await admin.storage
          .from(target.bucket)
          .list(prefix.replace(/\/$/, ''), { limit: LIST_PAGE });
        if (listError) {
          console.error('storage list fallita', target.bucket, prefix, listError);
          return jsonResponse({ error: 'delete_failed' }, 500);
        }
        const listed = entries ?? [];
        for (const nested of folderPrefixes(prefix, listed)) {
          if (!seen.has(nested)) {
            seen.add(nested);
            pending.push(nested);
          }
        }
        const paths = objectPaths(prefix, listed);
        if (paths.length === 0) break;
        let removedInPass = 0;
        for (const batch of chunk(paths, REMOVE_BATCH)) {
          const { data: removedObjects, error: removeError } = await admin.storage
            .from(target.bucket)
            .remove(batch);
          if (removeError) {
            console.error('storage remove fallita', target.bucket, prefix, removeError);
            return jsonResponse({ error: 'delete_failed' }, 500);
          }
          // Conteggio onesto: `remove` restituisce gli oggetti davvero
          // rimossi, che possono essere meno dei path richiesti.
          removedInPass += removedObjects?.length ?? 0;
        }
        removed += removedInPass;
        if (removedInPass === 0) {
          // Nessun oggetto rimosso su un prefisso non vuoto: rileggere
          // darebbe la stessa lista all'infinito. Si abbandona il ramo (con
          // log) invece di consumare il wall clock: l'account deve restare
          // cancellabile, il conteggio riportato resta quello reale.
          console.error(
            'storage remove senza effetto, prefisso abbandonato',
            target.bucket,
            prefix,
            paths.length,
          );
          break;
        }
      }
    }
    storageRemoved[target.bucket] = removed;
  }

  const { error: deleteError } = await admin.auth.admin.deleteUser(uid);
  if (deleteError) {
    // Mai un 200 "cancellato" se auth.users è ancora lì: il client deve
    // poter dire all'utente che l'account esiste ancora.
    console.error('auth.admin.deleteUser fallita', deleteError);
    return jsonResponse({ error: 'delete_failed' }, 500);
  }

  return jsonResponse({ deleted: true, appleRevoked, storageRemoved }, 200);
});
