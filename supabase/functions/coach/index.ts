// Edge Function `coach` (spec §4.3, §7): proxy verso DeepSeek con
// entitlement premium, consenso esplicito, quota giornaliera e cache.
// `verify_jwt = true` è dichiarato esplicitamente in supabase/config.toml
// (N207): senza JWT non si arriva nemmeno qui, ma l'identità viene comunque
// ricavata dal token, mai dal body.
// Ordine dei controlli — dal più economico al più costoso:
//   1) input valido  2) utente  3) entitlement  4) consenso
//   5) cache (nessuna chiamata upstream)  6) quota  7) DeepSeek
//
// DIPENDENZA DI DEPLOY: il gate premium è `public.has_premium_for(p_user uuid)`,
// creata da E10.11 (schema `entitlements`), `security definer`, `stable`, con
// `execute` concesso al solo `service_role`. Il brief di E10.2 la chiamava
// `has_active_premium` e indicava proprio questo come «l'unico punto d'attrito
// da allineare» se il redattore del paywall l'avesse nominata diversamente: è
// quello che è successo, e il nome usato qui è quello vero della migration.
// Finché quella migration non è su DB, PostgREST risponde PGRST202 e questa
// function restituisce 500 a ogni richiesta (fail-closed: nessun bypass del
// gate premium). Non pubblicare `coach` prima — vedi DEPLOY.md, «Edge Functions».
import { createClient } from 'jsr:@supabase/supabase-js@2';
import {
  buildMessages,
  CoachInputError,
  DEEPSEEK_MODEL,
  DEEPSEEK_URL,
  MAX_DAILY_CALLS,
  parseCompletion,
  pseudoId,
  sanitizeRequest,
  sha256Hex,
  UPSTREAM_TIMEOUT_MS,
  type CoachInsightOut,
  type CoachRequest,
} from './lib.ts';

function jsonResponse(body: unknown, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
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
  let messages;
  try {
    messages = buildMessages(parsed, pseudo);
  } catch (e) {
    console.error('coach: prompt rifiutato', e instanceof Error ? e.message : e);
    return jsonResponse({ error: 'bad request' }, 400);
  }
  const promptHash = await sha256Hex(JSON.stringify(messages));

  const { data: cached, error: cacheError } = await supabase
    .from('coach_insights')
    .select('body, model, created_at')
    .eq('user_id', userId)
    .eq('scope_key', parsed.scopeKey)
    .eq('prompt_hash', promptHash)
    .maybeSingle();
  if (cacheError) {
    // Cache best-effort (stesso spirito di `weather`): una lettura rotta non
    // deve bloccare la risposta, ma va loggata o la cache si spegne in
    // silenzio.
    console.error('coach_insights select fallita', cacheError);
  }
  if (cached) {
    return jsonResponse({
      cached: true,
      model: cached.model,
      createdAt: cached.created_at,
      insights: (cached.body as { insights: CoachInsightOut[] }).insights,
    }, 200);
  }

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
    sessionRef = sessionRow?.id ?? null;
  }

  const createdAt = new Date().toISOString();
  const { error: insertError } = await supabase.from('coach_insights').insert({
    user_id: userId,
    session_id: sessionRef,
    scope: parsed.scope,
    scope_key: parsed.scopeKey,
    prompt_hash: promptHash,
    body: { insights },
    model: DEEPSEEK_MODEL,
    created_at: createdAt,
  });
  if (insertError) {
    // Cache best-effort: la risposta è già stata pagata, si serve comunque.
    console.error('coach_insights insert fallita', insertError);
  }

  return jsonResponse({ cached: false, model: DEEPSEEK_MODEL, createdAt, insights }, 200);
});
