// Edge Function `coach` (spec §4.3, §7): proxy verso DeepSeek con
// entitlement premium, consenso esplicito, quota giornaliera e cache.
// `verify_jwt = true` è dichiarato esplicitamente in supabase/config.toml
// (N207): senza JWT non si arriva nemmeno qui, ma l'identità viene comunque
// ricavata dal token, mai dal body.
// Ordine dei controlli — dal più economico al più costoso:
//   1) input valido  2) utente  3) entitlement  4) consenso
//   5) cache (nessuna chiamata upstream)  6) claim  7) quota  8) DeepSeek
//
// DIPENDENZA DI DEPLOY: il gate premium è `public.has_premium_for(p_user uuid)`,
// creata da E10.11 (schema `entitlements`), `security definer`, `stable`, con
// `execute` concesso al solo `service_role`. Il brief di E10.2 la chiamava
// `has_active_premium` e indicava proprio questo come «l'unico punto d'attrito
// da allineare» se il redattore del paywall l'avesse nominata diversamente: è
// quello che è successo, e il nome usato qui è quello vero della migration.
// Finché quella migration non è su DB, PostgREST risponde PGRST202 e questa
// function restituisce 500 a ogni richiesta (fail-closed: nessun bypass del
// gate premium). Non pubblicare `coach` prima: `tool/coach_preflight.sh`
// verifica in un colpo solo tutte le dipendenze di schema e lo dice — vedi
// DEPLOY.md, «Edge Functions».
import { createClient } from 'jsr:@supabase/supabase-js@2';
import {
  buildMessages,
  CACHE_CLAIM_TTL_S,
  CACHE_WAIT_DELAYS_MS,
  CoachInputError,
  DEEPSEEK_MODEL,
  DEEPSEEK_URL,
  MAX_DAILY_CALLS,
  parseCompletion,
  pseudoId,
  sanitizeRequest,
  sha256Hex,
  UPSTREAM_TIMEOUT_MS,
  type ChatMessage,
  type CoachInsightOut,
  type CoachRequest,
} from './lib.ts';

interface CachedInsights {
  model: string;
  createdAt: string;
  insights: CoachInsightOut[];
}

function jsonResponse(body: unknown, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

Deno.serve(async (req: Request) => {
  if (req.method !== 'POST') return jsonResponse({ error: 'method not allowed' }, 405);

  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  const deepseekKey = Deno.env.get('DEEPSEEK_API_KEY');
  const salt = Deno.env.get('COACH_PSEUDO_SALT') ?? serviceRoleKey;
  if (!supabaseUrl || !serviceRoleKey || !deepseekKey || !salt) {
    console.error('coach: env mancanti');
    return jsonResponse({ error: 'server misconfigured' }, 500);
  }

  let parsed: CoachRequest;
  try {
    parsed = sanitizeRequest(await req.json());
  } catch (e) {
    console.error('coach: input rifiutato', e instanceof Error ? e.message : e);
    return jsonResponse({ error: 'bad request' }, 400);
  }

  const authHeader = req.headers.get('Authorization') ?? '';
  const jwt = authHeader.startsWith('Bearer ') ? authHeader.slice(7) : '';
  if (jwt.length === 0) return jsonResponse({ error: 'auth required' }, 401);

  // service_role: mai esposta al client, usata solo qui per leggere/scrivere
  // le tabelle coach_* (che non hanno policy per il client) e per risolvere
  // l'utente dal JWT.
  const supabase = createClient(supabaseUrl, serviceRoleKey);

  const { data: userData, error: userError } = await supabase.auth.getUser(jwt);
  const userId = userData?.user?.id;
  if (userError || !userId) return jsonResponse({ error: 'auth required' }, 401);

  /**
   * Lettura della cache per (utente, scope_key, prompt_hash) — la stessa terna
   * dell'indice unico `coach_insights_cache_uidx`. Chiusura sul client invece
   * che funzione di modulo: il tipo del client di supabase-js dipende dai
   * parametri di `createClient`, e riscriverlo a mano in una firma è un modo
   * per sbagliarlo.
   *
   * Best-effort come in `weather`: una lettura rotta non deve negare la
   * risposta, ma va loggata o la cache si spegne in silenzio.
   */
  const readCache = async (
    scopeKey: string,
    promptHash: string,
  ): Promise<CachedInsights | null> => {
    const { data, error } = await supabase
      .from('coach_insights')
      .select('body, model, created_at')
      .eq('user_id', userId)
      .eq('scope_key', scopeKey)
      .eq('prompt_hash', promptHash)
      .maybeSingle();
    if (error) {
      console.error('coach_insights select fallita', error);
      return null;
    }
    if (!data) return null;
    return {
      model: data.model as string,
      createdAt: data.created_at as string,
      insights: (data.body as { insights: CoachInsightOut[] }).insights,
    };
  };

  const { data: premium, error: premiumError } = await supabase.rpc('has_premium_for', {
    p_user: userId,
  });
  if (premiumError) {
    console.error('coach: has_premium_for fallita', premiumError);
    return jsonResponse({ error: 'server misconfigured' }, 500);
  }
  if (premium !== true) return jsonResponse({ error: 'premium required' }, 402);

  const { data: consent, error: consentError } = await supabase.rpc('coach_consent_active', {
    p_user: userId,
  });
  if (consentError) {
    console.error('coach: coach_consent_active fallita', consentError);
    return jsonResponse({ error: 'server misconfigured' }, 500);
  }
  if (consent !== true) return jsonResponse({ error: 'consent required' }, 403);

  const pseudo = await pseudoId(userId, salt);
  let messages: ChatMessage[];
  try {
    messages = buildMessages(parsed, pseudo);
  } catch (e) {
    console.error('coach: prompt rifiutato', e instanceof Error ? e.message : e);
    return jsonResponse({ error: 'bad request' }, 400);
  }
  const promptHash = await sha256Hex(JSON.stringify(messages));

  const cached = await readCache(parsed.scopeKey, promptHash);
  if (cached) return jsonResponse({ cached: true, ...cached }, 200);

  // ── Serializzazione delle richieste identiche concorrenti ────────────────
  // Senza questo passo, due richieste con la stessa terna (utente, scope_key,
  // prompt_hash) davvero simultanee superano entrambe il miss qui sopra,
  // pagano entrambe DeepSeek, e la seconda sbatte contro
  // `coach_insights_cache_uidx` all'insert. `coach_cache_claim` ne lascia
  // passare una sola (20260910100000_coach_cache_claim.sql).
  //
  // Perché non un advisory lock, come suggeriva la review: un
  // `pg_advisory_xact_lock` vive quanto la transazione della RPC, che
  // committa prima che questa funzione torni dal `rpc()` — il lock sarebbe già
  // sparito quando parte il `fetch`, cioè proprio nella finestra da
  // proteggere. Serve stato persistente, e il claim è quello.
  let claimHeld = false;
  const { data: claimed, error: claimError } = await supabase.rpc('coach_cache_claim', {
    p_user: userId,
    p_scope_key: parsed.scopeKey,
    p_prompt_hash: promptHash,
    p_ttl_seconds: CACHE_CLAIM_TTL_S,
  });
  if (claimError) {
    // Il claim risparmia denaro, non protegge dati: se la RPC è rotta si
    // procede come prima (al peggio una chiamata pagata due volte), ma
    // l'errore non resta muto.
    console.error('coach: coach_cache_claim fallita', claimError);
  } else {
    claimHeld = claimed === true;
    if (!claimHeld) {
      // Qualcun altro sta già generando esattamente questa risposta: la si
      // aspetta invece di ricomprarla.
      for (const delay of CACHE_WAIT_DELAYS_MS) {
        await sleep(delay);
        const arrived = await readCache(parsed.scopeKey, promptHash);
        if (arrived) return jsonResponse({ cached: true, ...arrived }, 200);
      }
      // Attesa esaurita senza riga: chi teneva il claim è probabilmente morto
      // a metà. Si procede lo stesso — meglio una chiamata in più che una
      // risposta negata a chi ha pagato il premium.
      console.warn('coach: attesa del claim scaduta, procedo senza claim');
    }
  }

  try {
    const { data: allowed, error: quotaError } = await supabase.rpc('coach_quota_consume', {
      p_user: userId,
      p_limit: MAX_DAILY_CALLS,
    });
    if (quotaError) {
      console.error('coach: coach_quota_consume fallita', quotaError);
      return jsonResponse({ error: 'server misconfigured' }, 500);
    }
    if (allowed !== true) return jsonResponse({ error: 'quota exceeded' }, 429);

    let upstream: Response;
    try {
      upstream = await fetch(DEEPSEEK_URL, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          Authorization: `Bearer ${deepseekKey}`,
        },
        body: JSON.stringify({
          model: DEEPSEEK_MODEL,
          messages,
          temperature: 0.3,
          max_tokens: 700,
          response_format: { type: 'json_object' },
        }),
        signal: AbortSignal.timeout(UPSTREAM_TIMEOUT_MS),
      });
    } catch (e) {
      console.error('coach: DeepSeek irraggiungibile', e instanceof Error ? e.message : e);
      return jsonResponse({ error: 'upstream' }, 502);
    }
    if (!upstream.ok) {
      console.error('coach: DeepSeek status', upstream.status);
      return jsonResponse({ error: 'upstream' }, 502);
    }

    let insights: CoachInsightOut[];
    try {
      insights = parseCompletion(await upstream.json());
    } catch (e) {
      // Mai un insight inventato: se la risposta non è utilizzabile è un 502.
      console.error('coach: risposta non utilizzabile', e instanceof CoachInputError ? e.message : e);
      return jsonResponse({ error: 'upstream' }, 502);
    }

    // `coach_insights.session_id` esiste per il `on delete cascade` verso
    // `public.sessions` (20260909090000_coach.sql): quando l'utente cancella una
    // sessione, l'insight che l'AI ha generato su quella sessione deve sparire
    // con lei. Lasciandolo sempre a null il cascade non scattava mai e il corpo
    // generato sopravviveva alla sessione fino al purge a 30 giorni.
    // Resta null quando la sessione è solo locale (nessuna riga server: la FK
    // fallirebbe e spegnerebbe la cache) o quando l'id non appartiene a chi
    // chiama — il filtro su `user_id` è necessario perché qui si scrive con
    // service_role, quindi senza RLS a fare da rete.
    let sessionRef: string | null = null;
    if (parsed.sessionId !== undefined) {
      const { data: sessionRow, error: sessionError } = await supabase
        .from('sessions')
        .select('id')
        .eq('id', parsed.sessionId)
        .eq('user_id', userId)
        .maybeSingle();
      if (sessionError) {
        // Best-effort come il resto della cache: senza lookup si scrive null,
        // che è il comportamento previsto per una sessione solo-locale.
        console.error('coach: lookup sessione fallito', sessionError);
      }
      sessionRef = (sessionRow?.id as string | undefined) ?? null;
    }

    const createdAt = new Date().toISOString();
    // `ignoreDuplicates` invece di un insert secco: il claim copre il caso
    // normale, ma resta la coda in cui chi ha atteso invano procede lo stesso
    // e arriva secondo. Lì la riga in cache c'è già ed è equivalente (stesso
    // prompt_hash): sovrascriverla non aggiunge nulla, e un 23505 a log
    // sarebbe rumore, non un difetto da segnalare.
    const { error: insertError } = await supabase
      .from('coach_insights')
      .upsert({
        user_id: userId,
        session_id: sessionRef,
        scope: parsed.scope,
        scope_key: parsed.scopeKey,
        prompt_hash: promptHash,
        body: { insights },
        model: DEEPSEEK_MODEL,
        created_at: createdAt,
      }, { onConflict: 'user_id,scope_key,prompt_hash', ignoreDuplicates: true });
    if (insertError) {
      // Cache best-effort: la risposta è già stata pagata, si serve comunque.
      console.error('coach_insights upsert fallita', insertError);
    }

    return jsonResponse({ cached: false, model: DEEPSEEK_MODEL, createdAt, insights }, 200);
  } finally {
    // Rilascio in ogni uscita — 429, 502 e 200 — così una quota esaurita o un
    // DeepSeek giù non lasciano la terna bloccata fino alla scadenza del TTL.
    if (claimHeld) {
      const { error: releaseError } = await supabase.rpc('coach_cache_release', {
        p_user: userId,
        p_scope_key: parsed.scopeKey,
        p_prompt_hash: promptHash,
      });
      if (releaseError) console.error('coach: coach_cache_release fallita', releaseError);
    }
  }
});
