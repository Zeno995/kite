import { assertEquals, assertRejects, assertThrows } from 'jsr:@std/assert@1';
import {
  assertNoPii,
  buildMessages,
  CACHE_CLAIM_TTL_S,
  CACHE_WAIT_DELAYS_MS,
  CoachInputError,
  DEEPSEEK_MODEL,
  MAX_DAILY_CALLS,
  parseCompletion,
  pseudoId,
  sanitizeRequest,
  sha256Hex,
  UPSTREAM_TIMEOUT_MS,
} from './lib.ts';

function validBody(extra: Record<string, unknown> = {}) {
  return {
    scope: 'period',
    scopeKey: 'period:30',
    locale: 'it',
    level: 'intermediate',
    sport: 'wing',
    metrics: {
      sessions: 12,
      days: 30,
      hoursOnWater: 18.5,
      maxJumpM: 8.42,
      avgJumpM: 4.1,
      topSpeedKn: 27.4,
      avgSpeedKn: 14.2,
      foilPct: 71.5,
      pumpPerMin: 38.2,
      gybeSuccessPct: 62.5,
      jumpCount: 44,
    },
    wind: { avgKn: 19.4, gustKn: 27.1 },
    ...extra,
  };
}

// --- sanitizeRequest: whitelist stretta, mai PII ---

Deno.test('sanitizeRequest accetta un corpo valido e normalizza i numeri', () => {
  const req = sanitizeRequest(validBody());
  assertEquals(req.scope, 'period');
  assertEquals(req.scopeKey, 'period:30');
  assertEquals(req.metrics.sessions, 12);
  assertEquals(req.metrics.foilPct, 71.5);
  assertEquals(req.wind?.gustKn, 27.1);
  assertEquals(req.question, undefined);
});

Deno.test('sanitizeRequest scarta le chiavi non in whitelist (nome, email, coordinate)', () => {
  const req = sanitizeRequest(
    validBody({
      metrics: {
        sessions: 3,
        days: 30,
        displayName: 'Enzo Corsiero',
        email: 'corsiero.enzo@example.com',
        lat: 37.8721,
        lon: 12.4519,
        spotName: 'Lo Stagnone',
      },
    }),
  );
  assertEquals(Object.keys(req.metrics).sort(), ['days', 'sessions']);
  assertEquals(JSON.stringify(req).includes('Stagnone'), false);
  assertEquals(JSON.stringify(req).includes('@'), false);
});

Deno.test('sanitizeRequest rifiuta scope, locale, livello e numeri fuori contratto', () => {
  assertThrows(() => sanitizeRequest({ ...validBody(), scope: 'everything' }), CoachInputError);
  assertThrows(() => sanitizeRequest({ ...validBody(), locale: 'fr' }), CoachInputError);
  assertThrows(() => sanitizeRequest({ ...validBody(), level: 'pro' }), CoachInputError);
  assertThrows(() => sanitizeRequest({ ...validBody(), scopeKey: '' }), CoachInputError);
  assertThrows(
    () => sanitizeRequest({ ...validBody(), metrics: { sessions: Number.POSITIVE_INFINITY } }),
    CoachInputError,
  );
  assertThrows(() => sanitizeRequest({ ...validBody(), metrics: { sessions: 1e9 } }), CoachInputError);
  assertThrows(() => sanitizeRequest('nope'), CoachInputError);
});

Deno.test('sanitizeRequest: question solo per scope chat, tagliata e ripulita', () => {
  const chat = sanitizeRequest(
    validBody({ scope: 'chat', scopeKey: 'chat:abc', question: '  Perché cala il foil time?  ' }),
  );
  assertEquals(chat.question, 'Perché cala il foil time?');
  // Una question su scope period non viene inoltrata al modello.
  assertEquals(sanitizeRequest(validBody({ question: 'ciao' })).question, undefined);
  // Oltre 300 caratteri: rifiutata, non troncata in silenzio.
  assertThrows(
    () => sanitizeRequest(validBody({ scope: 'chat', scopeKey: 'chat:x', question: 'a'.repeat(301) })),
    CoachInputError,
  );
});

Deno.test('sanitizeRequest rifiuta una question che contiene PII', () => {
  assertThrows(
    () =>
      sanitizeRequest(
        validBody({ scope: 'chat', scopeKey: 'chat:x', question: 'scrivimi a mario@rossi.it' }),
      ),
    CoachInputError,
  );
  assertThrows(
    () =>
      sanitizeRequest(
        validBody({ scope: 'chat', scopeKey: 'chat:x', question: 'sono a 37.8721, 12.4519' }),
      ),
    CoachInputError,
  );
});

Deno.test('sanitizeRequest: scope session accetta lo scopeKey con id di sessione', () => {
  // L'id di sessione nasce sull'orologio come `UUID().uuidString`
  // (SessionRecorder.swift): senza questa forma dedicata `assertNoPii`
  // rifiuterebbe ogni richiesta di scope 'session'.
  const req = sanitizeRequest(
    validBody({ scope: 'session', scopeKey: 'session:8B2E5C41-9F3A-4D7E-B1C0-6A5D4E3F2B1A' }),
  );
  assertEquals(req.scope, 'session');
  assertEquals(req.sessionId, '8B2E5C41-9F3A-4D7E-B1C0-6A5D4E3F2B1A');
  // L'id non raggiunge il modello: nel prompt c'è lo scope, non lo scopeKey.
  const messages = buildMessages(req, 'aaaabbbbccccdddd');
  assertEquals(messages.map((m) => m.content).join('\n').includes('8B2E5C41'), false);
});

Deno.test('sanitizeRequest: scope session rifiuta gli scopeKey fuori forma', () => {
  // Senza prefisso.
  assertThrows(
    () => sanitizeRequest(validBody({ scope: 'session', scopeKey: '8b2e5c41-9f3a-4d7e-b1c0-6a5d4e3f2b1a' })),
    CoachInputError,
  );
  // Prefisso senza id.
  assertThrows(() => sanitizeRequest(validBody({ scope: 'session', scopeKey: 'session:' })), CoachInputError);
  // Id più corto del minimo di `sessions.id` (8 caratteri).
  assertThrows(() => sanitizeRequest(validBody({ scope: 'session', scopeKey: 'session:abc' })), CoachInputError);
  // Charset: la '@' di una email e il punto di una coordinata restano fuori.
  assertThrows(
    () => sanitizeRequest(validBody({ scope: 'session', scopeKey: 'session:mario@rossi.it' })),
    CoachInputError,
  );
  assertThrows(
    () => sanitizeRequest(validBody({ scope: 'session', scopeKey: 'session:37.8721,12.4519' })),
    CoachInputError,
  );
});

Deno.test('sanitizeRequest: gli altri scope non ammettono uuid nello scopeKey e non hanno sessionId', () => {
  assertThrows(
    () => sanitizeRequest(validBody({ scopeKey: 'period:8b2e5c41-9f3a-4d7e-b1c0-6a5d4e3f2b1a' })),
    CoachInputError,
  );
  assertEquals(sanitizeRequest(validBody()).sessionId, undefined);
  assertEquals(
    sanitizeRequest(validBody({ scope: 'chat', scopeKey: 'chat:abc', question: 'come va?' })).sessionId,
    undefined,
  );
});

// --- pseudonimizzazione ---

Deno.test('pseudoId è stabile, corto e non reversibile a occhio', async () => {
  const a = await pseudoId('11111111-1111-1111-1111-111111111111', 'salt');
  const b = await pseudoId('11111111-1111-1111-1111-111111111111', 'salt');
  const c = await pseudoId('22222222-2222-2222-2222-222222222222', 'salt');
  assertEquals(a, b);
  assertEquals(a === c, false);
  assertEquals(a.length, 16);
  assertEquals(a.includes('1111'), false);
});

Deno.test('sha256Hex produce 64 esadecimali stabili', async () => {
  const h = await sha256Hex('kite');
  assertEquals(h.length, 64);
  assertEquals(/^[0-9a-f]{64}$/.test(h), true);
  assertEquals(h, await sha256Hex('kite'));
});

// --- buildMessages: il prompt non contiene PII ---

Deno.test('buildMessages produce system+user, con id pseudonimo e senza PII', async () => {
  const pseudo = await pseudoId('11111111-1111-1111-1111-111111111111', 'salt');
  const messages = buildMessages(sanitizeRequest(validBody()), pseudo);
  assertEquals(messages.length, 2);
  assertEquals(messages[0].role, 'system');
  assertEquals(messages[1].role, 'user');
  const all = messages.map((m) => m.content).join('\n');
  assertEquals(all.includes(pseudo), true);
  assertEquals(all.includes('11111111'), false);
  assertNoPii(all); // non lancia
  // Le metriche ci sono davvero (il prompt non è un guscio vuoto).
  assertEquals(all.includes('8.42'), true);
  assertEquals(all.includes('71.5'), true);
});

Deno.test('assertNoPii intercetta email, uuid e coppie di coordinate', () => {
  assertThrows(() => assertNoPii('scrivi a tizio@example.com'), CoachInputError);
  assertThrows(() => assertNoPii('user 11111111-1111-1111-1111-111111111111'), CoachInputError);
  assertThrows(() => assertNoPii('spot 37.8721, 12.4519'), CoachInputError);
});

// --- parsing della risposta DeepSeek ---

Deno.test('parseCompletion estrae al massimo 3 insight validi', () => {
  const raw = {
    choices: [
      {
        message: {
          content: JSON.stringify({
            insights: [
              { kind: 'pattern', headline: 'Atterri più duro in toeside', body: 'Dettaglio.' },
              { kind: 'progression', headline: 'Foil time in crescita', body: 'Dettaglio.' },
              { kind: 'milestone', headline: '9 m è vicino', body: 'Dettaglio.' },
              { kind: 'pattern', headline: 'Quarto', body: 'Da scartare.' },
            ],
          }),
        },
      },
    ],
  };
  const out = parseCompletion(raw);
  assertEquals(out.length, 3);
  assertEquals(out[0].kind, 'pattern');
  assertEquals(out[2].headline, '9 m è vicino');
});

Deno.test('parseCompletion rifiuta risposte malformate invece di inventare', () => {
  assertThrows(() => parseCompletion({}), CoachInputError);
  assertThrows(() => parseCompletion({ choices: [{ message: { content: 'ciao' } }] }), CoachInputError);
  assertThrows(
    () => parseCompletion({ choices: [{ message: { content: '{"insights":[]}' } }] }),
    CoachInputError,
  );
  assertThrows(
    () =>
      parseCompletion({
        choices: [{ message: { content: '{"insights":[{"kind":"boh","headline":"x","body":"y"}]}' } }],
      }),
    CoachInputError,
  );
});

Deno.test('parseCompletion taglia gli insight troppo lunghi invece di passarli interi', () => {
  const out = parseCompletion({
    choices: [
      {
        message: {
          content: JSON.stringify({
            insights: [{ kind: 'answer', headline: 'h'.repeat(200), body: 'b'.repeat(2000) }],
          }),
        },
      },
    ],
  });
  assertEquals(out[0].headline.length, 120);
  assertEquals(out[0].body.length, 900);
});

Deno.test('costanti di contratto', () => {
  assertEquals(MAX_DAILY_CALLS, 20);
  assertEquals(DEEPSEEK_MODEL, 'deepseek-chat');
});

// --- serializzazione della cache (claim) ---
//
// Queste non sono costanti arbitrarie: se le disuguaglianze qui sotto saltano,
// il claim smette di chiudere la race che deve chiudere. Il test le fissa
// perche' un domani cambiare UPSTREAM_TIMEOUT_MS senza guardare il TTL e'
// esattamente il modo in cui una protezione muore in silenzio.

Deno.test('il claim di cache copre tutta la finestra upstream', () => {
  // Se il TTL scadesse prima del timeout upstream, un secondo isolate
  // riprenderebbe il claim mentre il primo sta ancora aspettando DeepSeek:
  // due chiamate pagate, cioe' la race che il claim serve a evitare.
  assertEquals(CACHE_CLAIM_TTL_S * 1000 >= UPSTREAM_TIMEOUT_MS, true);
});

Deno.test('chi perde il claim aspetta meno del timeout upstream', () => {
  const total = CACHE_WAIT_DELAYS_MS.reduce((a, b) => a + b, 0);
  assertEquals(CACHE_WAIT_DELAYS_MS.length > 0, true);
  assertEquals(CACHE_WAIT_DELAYS_MS.every((d) => Number.isFinite(d) && d > 0), true);
  // Attesa limitata: chi perde non puo' restare appeso quanto (o piu' di)
  // chi sta davvero chiamando il modello.
  assertEquals(total < UPSTREAM_TIMEOUT_MS, true);
  assertEquals(total < CACHE_CLAIM_TTL_S * 1000, true);
  assertEquals(total, 8000);
});

Deno.test('sha256Hex rifiuta input non stringa', async () => {
  await assertRejects(() => sha256Hex(undefined as unknown as string), TypeError);
});
