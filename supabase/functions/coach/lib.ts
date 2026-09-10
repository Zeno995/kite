// Logica pura della Edge Function `coach`: nessuna I/O (fetch/DB) qui, solo
// validazione, pseudonimizzazione, costruzione del prompt e parsing della
// risposta — tutto testabile con `deno test`. index.ts orchestra auth,
// entitlement, consenso, quota, cache e chiamata a DeepSeek.
//
// Vincolo di prodotto (spec §7): a DeepSeek (server in Cina) escono SOLO
// metriche numeriche pseudonimizzate. Mai username, display name, email,
// id utente reale, nome dello spot, coordinate. La whitelist di
// `sanitizeRequest` è il punto in cui questo vincolo diventa codice: ciò che
// non è elencato qui non può, per costruzione, finire nel prompt.

export const MAX_DAILY_CALLS = 20;
export const DEEPSEEK_MODEL = 'deepseek-chat';
export const DEEPSEEK_URL = 'https://api.deepseek.com/chat/completions';
export const UPSTREAM_TIMEOUT_MS = 25_000;

/**
 * Durata del claim che serializza due richieste identiche concorrenti
 * (`public.coach_cache_claim`, 20260910100000_coach_cache_claim.sql).
 *
 * Vincolo: deve coprire l'intera finestra upstream, altrimenti un secondo
 * isolate potrebbe riprendere il claim mentre il primo sta ancora aspettando
 * DeepSeek — cioè proprio il doppio pagamento da evitare. 30 s > 25 s di
 * `UPSTREAM_TIMEOUT_MS`, con un margine per il giro di I/O attorno al fetch.
 */
export const CACHE_CLAIM_TTL_S = 30;

/**
 * Attese progressive di chi **perde** il claim: invece di chiamare DeepSeek
 * una seconda volta, rilegge la cache dopo ciascuna di queste pause e serve
 * la riga appena il vincitore la scrive.
 *
 * Il totale (8 s) copre la latenza tipica di `deepseek-chat` restando ben
 * sotto `UPSTREAM_TIMEOUT_MS`: se dopo 8 s la riga non c'è, il vincitore è
 * probabilmente morto e chi aspetta procede da solo — una chiamata in più nel
 * caso raro, mai una risposta negata.
 */
export const CACHE_WAIT_DELAYS_MS: readonly number[] = [400, 800, 1200, 1600, 2000, 2000];

export class CoachInputError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'CoachInputError';
  }
}

export type CoachScope = 'period' | 'session' | 'chat';
export type CoachLocale = 'it' | 'en';
export type CoachLevel = 'learning' | 'intermediate' | 'advanced';
export type CoachSport = 'kite' | 'wing';
export type CoachInsightKind = 'pattern' | 'progression' | 'milestone' | 'answer';

export interface ChatMessage {
  role: 'system' | 'user';
  content: string;
}

export interface CoachInsightOut {
  kind: CoachInsightKind;
  headline: string;
  body: string;
}

export interface CoachRequest {
  scope: CoachScope;
  scopeKey: string;
  locale: CoachLocale;
  level: CoachLevel;
  sport: CoachSport;
  metrics: Record<string, number>;
  wind?: { avgKn: number; gustKn: number };
  question?: string;
  /**
   * Solo per scope 'session': l'id di sessione estratto da `scopeKey`.
   * Non entra mai nel prompt (`buildMessages` non lo tocca): serve a
   * `index.ts` per valorizzare `coach_insights.session_id`, la colonna che
   * porta il `on delete cascade` verso `public.sessions`.
   */
  sessionId?: string;
}

/** Le uniche chiavi numeriche che possono lasciare il dispositivo. */
const METRIC_KEYS = [
  'sessions',
  'days',
  'hoursOnWater',
  'durationMin',
  'jumpCount',
  'maxJumpM',
  'avgJumpM',
  'maxAirtimeS',
  'topSpeedKn',
  'avgSpeedKn',
  'distanceKm',
  'foilPct',
  'foilTimeMin',
  'pumpPerMin',
  'gybeSuccessPct',
  'tackSuccessPct',
  'landingPeakG',
  'prevFoilPct',
  'prevMaxJumpM',
  'prevTopSpeedKn',
] as const;

const SCOPES: CoachScope[] = ['period', 'session', 'chat'];
const LOCALES: CoachLocale[] = ['it', 'en'];
const LEVELS: CoachLevel[] = ['learning', 'intermediate', 'advanced'];
const SPORTS: CoachSport[] = ['kite', 'wing'];
const KINDS: CoachInsightKind[] = ['pattern', 'progression', 'milestone', 'answer'];

const EMAIL_RE = /[\w.+-]+@[\w-]+\.[\w.-]+/;
const UUID_RE = /[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/;
// Coppia "lat, lon" con decimali: la forma tipica in cui una posizione
// precisa si intrufola in un testo libero.
const COORD_RE = /-?\d{1,3}\.\d{3,}\s*,\s*-?\d{1,3}\.\d{3,}/;
// Forma chiusa dello `scopeKey` di scope 'session': prefisso fisso più l'id
// della sessione. Serve perché `assertNoPii` rifiuta qualunque uuid — la
// regola esiste per intercettare l'user id di auth — mentre un id di sessione
// *è* un uuid (`SessionRecorder.swift`: `UUID().uuidString`), quindi con il
// solo `assertNoPii` lo scope 'session' rispondeva 400 a ogni richiesta.
// Invece di indebolire il guard sulla privacy, lo scopeKey di questo scope
// passa da una whitelist di forma: `sessions.id` è `text` di 8..64 caratteri
// e il charset qui ammesso esclude per costruzione sia la '@' di una email
// sia il punto decimale di una coppia di coordinate. L'id resta comunque
// lato server (chiave di cache e FK): nel prompt finisce `scope=`, mai
// `scopeKey`.
const SESSION_SCOPE_KEY_RE = /^session:([A-Za-z0-9_-]{8,64})$/;

/** Lancia se [text] contiene qualcosa che somiglia a un dato personale. */
export function assertNoPii(text: string): void {
  if (EMAIL_RE.test(text)) throw new CoachInputError('pii: email');
  if (UUID_RE.test(text)) throw new CoachInputError('pii: uuid');
  if (COORD_RE.test(text)) throw new CoachInputError('pii: coordinate');
}

function requireEnum<T extends string>(value: unknown, allowed: T[], field: string): T {
  if (typeof value !== 'string' || !allowed.includes(value as T)) {
    throw new CoachInputError(`${field} non valido`);
  }
  return value as T;
}

function sanitizeMetrics(raw: unknown): Record<string, number> {
  if (raw === null || typeof raw !== 'object' || Array.isArray(raw)) {
    throw new CoachInputError('metrics non valide');
  }
  const source = raw as Record<string, unknown>;
  const out: Record<string, number> = {};
  for (const key of METRIC_KEYS) {
    const value = source[key];
    if (value === undefined || value === null) continue;
    if (typeof value !== 'number' || !Number.isFinite(value)) {
      throw new CoachInputError(`metrics.${key} non numerica`);
    }
    // Nessuna metrica reale di una sessione supera questi ordini di
    // grandezza: un valore fuori scala è un errore del client (o un
    // tentativo di iniettare testo in forma numerica), non un dato.
    if (Math.abs(value) > 1_000_000) throw new CoachInputError(`metrics.${key} fuori scala`);
    out[key] = Math.round(value * 100) / 100;
  }
  if (Object.keys(out).length === 0) throw new CoachInputError('metrics vuote');
  return out;
}

/**
 * Whitelist stretta: tutto ciò che non è dichiarato qui viene scartato senza
 * errore (chiavi extra) o rifiutato (valori fuori contratto). È l'unico
 * ingresso ammesso verso il prompt.
 */
export function sanitizeRequest(raw: unknown): CoachRequest {
  if (raw === null || typeof raw !== 'object' || Array.isArray(raw)) {
    throw new CoachInputError('body non valido');
  }
  const body = raw as Record<string, unknown>;
  const scope = requireEnum(body.scope, SCOPES, 'scope');
  const scopeKey = typeof body.scopeKey === 'string' ? body.scopeKey.trim() : '';
  if (scopeKey.length < 1 || scopeKey.length > 120) throw new CoachInputError('scopeKey non valido');
  let sessionId: string | undefined;
  if (scope === 'session') {
    const match = SESSION_SCOPE_KEY_RE.exec(scopeKey);
    if (match === null) throw new CoachInputError('scopeKey non valido');
    sessionId = match[1];
  } else {
    assertNoPii(scopeKey);
  }

  const req: CoachRequest = {
    scope,
    scopeKey,
    locale: requireEnum(body.locale, LOCALES, 'locale'),
    level: requireEnum(body.level, LEVELS, 'level'),
    sport: requireEnum(body.sport, SPORTS, 'sport'),
    metrics: sanitizeMetrics(body.metrics),
  };

  if (body.wind !== undefined && body.wind !== null) {
    const wind = body.wind as Record<string, unknown>;
    const avgKn = wind.avgKn;
    const gustKn = wind.gustKn;
    if (typeof avgKn !== 'number' || typeof gustKn !== 'number' ||
        !Number.isFinite(avgKn) || !Number.isFinite(gustKn) ||
        avgKn < 0 || avgKn > 120 || gustKn < 0 || gustKn > 200) {
      throw new CoachInputError('wind non valido');
    }
    req.wind = { avgKn: Math.round(avgKn * 10) / 10, gustKn: Math.round(gustKn * 10) / 10 };
  }

  if (sessionId !== undefined) req.sessionId = sessionId;

  if (scope === 'chat') {
    const question = typeof body.question === 'string' ? body.question.trim() : '';
    if (question.length < 3 || question.length > 300) throw new CoachInputError('question non valida');
    assertNoPii(question);
    req.question = question;
  }
  return req;
}

export async function sha256Hex(input: string): Promise<string> {
  if (typeof input !== 'string') throw new TypeError('sha256Hex richiede una stringa');
  const bytes = new TextEncoder().encode(input);
  const digest = await crypto.subtle.digest('SHA-256', bytes);
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

/**
 * Id pseudonimo stabile per utente: sha256(salt + userId) troncato a 16 hex.
 * Il salt è un secret del progetto (`COACH_PSEUDO_SALT`), quindi nemmeno chi
 * conoscesse l'id utente può ricostruire il pseudonimo dal solo hash.
 */
export async function pseudoId(userId: string, salt: string): Promise<string> {
  return (await sha256Hex(`${salt}:${userId}`)).slice(0, 16);
}

function metricsBlock(metrics: Record<string, number>): string {
  return Object.entries(metrics)
    .map(([k, v]) => `${k}=${v}`)
    .join(' ');
}

/** Prompt strutturato: sistema (ruolo + formato) + utente (solo numeri). */
export function buildMessages(req: CoachRequest, pseudo: string): ChatMessage[] {
  const lang = req.locale === 'it' ? 'italiano' : 'inglese';
  const system = [
    'Sei un coach di kitesurf e wingfoil che parla a un rider intermedio.',
    `Rispondi in ${lang}, in tono diretto e tecnico, senza motivazionalismi.`,
    'Ricevi SOLO metriche numeriche aggregate: non conosci il nome, la posizione',
    'né l\'attrezzatura del rider e non devi fingere di conoscerli.',
    'Non inventare numeri: usa solo quelli forniti. Se un dato manca, dillo.',
    'Rispondi esclusivamente con JSON valido nella forma',
    '{"insights":[{"kind":"pattern|progression|milestone|answer","headline":"…","body":"…"}]}',
    'con al massimo 3 elementi, headline max 120 caratteri, body max 900.',
  ].join(' ');

  const userParts = [
    `rider=${pseudo}`,
    `sport=${req.sport}`,
    `livello=${req.level}`,
    `scope=${req.scope}`,
    metricsBlock(req.metrics),
  ];
  if (req.wind) userParts.push(`ventoMedioKn=${req.wind.avgKn} raficaKn=${req.wind.gustKn}`);
  if (req.question) userParts.push(`domanda=${req.question}`);

  const messages: ChatMessage[] = [
    { role: 'system', content: system },
    { role: 'user', content: userParts.join('\n') },
  ];
  // Cintura di sicurezza: se qualcosa fosse sfuggito alla whitelist, il
  // prompt non parte comunque.
  assertNoPii(messages.map((m) => m.content).join('\n'));
  return messages;
}

function clamp(text: string, max: number): string {
  return text.length <= max ? text : text.slice(0, max);
}

/** Estrae gli insight dalla risposta DeepSeek; lancia se non è utilizzabile. */
export function parseCompletion(raw: unknown): CoachInsightOut[] {
  const choices = (raw as { choices?: unknown })?.choices;
  if (!Array.isArray(choices) || choices.length === 0) throw new CoachInputError('upstream: choices');
  const content = (choices[0] as { message?: { content?: unknown } })?.message?.content;
  if (typeof content !== 'string') throw new CoachInputError('upstream: content');

  let parsed: unknown;
  try {
    parsed = JSON.parse(content);
  } catch {
    throw new CoachInputError('upstream: JSON non valido');
  }
  const insights = (parsed as { insights?: unknown })?.insights;
  if (!Array.isArray(insights) || insights.length === 0) throw new CoachInputError('upstream: insights');

  const out: CoachInsightOut[] = [];
  for (const item of insights.slice(0, 3)) {
    const row = item as Record<string, unknown>;
    const kind = row.kind;
    const headline = row.headline;
    const body = row.body;
    if (typeof kind !== 'string' || !KINDS.includes(kind as CoachInsightKind)) {
      throw new CoachInputError('upstream: kind');
    }
    if (typeof headline !== 'string' || headline.trim().length === 0) {
      throw new CoachInputError('upstream: headline');
    }
    if (typeof body !== 'string' || body.trim().length === 0) {
      throw new CoachInputError('upstream: body');
    }
    out.push({
      kind: kind as CoachInsightKind,
      headline: clamp(headline.trim(), 120),
      body: clamp(body.trim(), 900),
    });
  }
  return out;
}
