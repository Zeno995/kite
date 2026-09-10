## E10 — Fase 3 premium: Coach AI, trend, spot intelligence, alert vento

Rendere reale la fase 3 approvata: Coach AI su DeepSeek dietro Edge Function con metriche pseudonimizzate, opt-in esplicito e quota; trend avanzati; spot intelligence da storico personale + community; alert vento con job schedulato e push APNs. I task **E10.10+ (paywall, StoreKit/IAP, entitlement)** sono scritti da un altro redattore in coda a questa sezione: qui non si tocca né il paywall né l'acquisto, si **consuma** soltanto l'entitlement che quei task producono.

**Ordine e dipendenze:** i task paywall/IAP **E10.10+ vanno eseguiti per primi** dentro l'epic, perché ogni gate premium di E10.1–E10.8 (server e client) consuma ciò che producono: la tabella `public.entitlements`, la funzione SQL `public.has_premium_for(p_user uuid) returns boolean` (il piano la chiamava `has_active_premium`: il nome vero, creato da E10.11, è `has_premium_for`) e il provider Dart `premiumEntitlementProvider`. Poi l'ordine interno è E10.1 → E10.2 → E10.3 → E10.4 → E10.5 → E10.6 → E10.7 → E10.8 → E10.9. E10.2 dipende da E10.1 (tabelle e RPC di quota), E10.3 da E10.1+E10.2 (contratto della Edge Function), E10.4 da E10.3 (repository e consenso), E10.8 da E10.7 (senza device token non c'è canale di consegna). Tutto l'epic parte **dopo E0** (`KiteLog`, analyzer stretto, CI con `deno test`), **dopo E1** (payload meteo con `localTime`/`utcOffsetSeconds`, `SpotRepository`/`WeatherRepository` nella forma finale, `sessionsStreamProvider` con metriche già decodificate), **dopo E4** (sheet impostazioni del profilo dove atterrano le righe "Coach" e "Alert vento", step 4 onboarding già ripulito dai toggle decorativi) e **dopo E5** (i mock Coach spariscono qui: E5 li lascia dietro banner ANTEPRIMA, E10.4 li elimina). E7 (l10n) viene **dopo** questo epic e localizzerà le stringhe introdotte qui: nascono in italiano come il resto delle stringhe nuove del piano, con la copy definitiva già decisa (nessun testo "provvisorio" da riscrivere). E11 (App Store) consuma da qui la privacy nutrition label (trasferimento dati a DeepSeek) e la capability Push.

**Difetti coperti**

- E10.1 — N94 (metà schema: `coach_insights`, quota, consenso non esistono a DB).
- E10.2 — N40 (metà server: Edge Function `coach` assente, nessuna pseudonimizzazione, nessun rate limit, nessuna cache).
- E10.3 — N253 (nessun opt-in esplicito, nessuna disclosure del trasferimento dati a un fornitore in Cina).
- E10.4 — N175 (tab Coach e chat interamente mock: insight inventati, "14 SESSIONS", badge PRO a tutti, "arrivo in fase 3").
- E10.5 — N50 (trend avanzati assenti: il benefit "Deep trends" del paywall non ha feature dietro).
- E10.6 — N51 (spot intelligence non implementata: `todaySessions` codice morto, nessuna RPC di statistiche spot).
- E10.7 — N47 (nessuna infrastruttura notifiche: né `aps-environment`, né registrazione device token, né tabella token).
- E10.8 — N49 (alert vento promessi e mai consegnati: nessuna soglia, nessun job, nessun canale).
- E10.9 — N52 (avatar membri e feed di gruppo: chiusura per **decisione documentata di rinvio**, fuori dal perimetro fase 3 approvato).

N94 e N40 sono lo stesso buco visto da due lati (schema e funzione): sono divisi in due task perché hanno cicli di test diversi e incompatibili (`tool/db.sh psql` su SQL, `deno test` su TypeScript), non perché siano difetti diversi.

Nota sulle righe: i numeri in **Files** sono quelli letti oggi su HEAD `c54f8ce` + working tree. Dopo E0–E7 slittano: cercare l'ancora di codice citata, non il numero.

---

### Task E10.1: Schema Coach — cache insight, quota giornaliera, consenso esplicito

**Chiude:** N94
**Files:**
- Create: `supabase/migrations/20260906090000_coach.sql`
- Create: `tool/sql/smoke_coach.sql`
- Test: `tool/sql/smoke_coach.sql` (smoke SQL contro il DB live, stessa tecnica di `tool/sql/smoke_spot_groups.sql:1-40`)
**Interfaces:**
- Consumes: `public.profiles` e `public.sessions` (`supabase/migrations/20260804113544_core.sql:3-14`, `:39-52`); il trigger `handle_new_user` che garantisce una riga `profiles` per ogni `auth.users`; la migration `20260905090000_integrity_validate.sql` di E0.2 già applicata.
- Produces:
  - `public.coach_consent(user_id uuid pk, opted_in_at timestamptz, revoked_at timestamptz, updated_at timestamptz)` — RLS own-only in select/insert/update.
  - `public.coach_insights(id uuid pk, user_id uuid, session_id text null, scope text in ('session','period','chat'), scope_key text, prompt_hash text, body jsonb, model text, created_at timestamptz)` — RLS: solo `select` own; nessun writer client, scrive la Edge Function con `service_role`.
  - `public.coach_quota(user_id uuid, day date, calls integer, pk (user_id, day))` — RLS senza policy: solo `service_role`.
  - `public.coach_consent_active(p_user uuid) returns boolean` (security definer, execute solo a `service_role`).
  - `public.coach_quota_consume(p_user uuid, p_limit integer) returns boolean` (security definer, execute solo a `service_role`, incremento atomico: `true` se la chiamata rientra nella quota).
  - Indice unico `coach_insights_cache_uidx (user_id, scope_key, prompt_hash)` = chiave di cache usata da E10.2.

Deviazione motivata rispetto al fix proposto dall'audit (`profiles.coach_opt_in_at`): `profiles_select` è `for select to authenticated, anon using (true)` (`20260804113544_core.sql:112`), quindi una colonna su `profiles` renderebbe la data di consenso al trattamento leggibile **da chiunque, anche anonimo**. Il consenso vive quindi in una tabella dedicata con RLS own-only; la semantica richiesta ("la Edge Function rifiuta se il flag è nullo") è identica.

- [ ] **Step 1: Scrivi il test che fallisce**

Crea `tool/sql/smoke_coach.sql`:

```sql
-- Smoke test per la migration 20260906090000_coach.sql.
-- Gira come ruolo "postgres" via `tool/db.sh psql -f tool/sql/smoke_coach.sql`.
-- Stessa tecnica di smoke_spot_groups.sql: transazione + rollback, utenti
-- finti in auth.users dentro la transazione (il trigger handle_new_user
-- crea le righe profiles), `set local role` + set_config('request.jwt.claims')
-- per impersonare authenticated/anon, blocchi do/exception per i casi che
-- DEVONO fallire (RLS violata e EXECUTE negato -> insufficient_privilege 42501).

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('11111111-1111-1111-1111-111111111111', 'coach-a@smoke.test'),
  ('22222222-2222-2222-2222-222222222222', 'coach-b@smoke.test');

-- ============================================================
-- Consenso: ognuno vede e scrive solo il proprio.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111"}', true);

insert into public.coach_consent (user_id, opted_in_at) values
  ('11111111-1111-1111-1111-111111111111', now());

do $$
begin
  insert into public.coach_consent (user_id, opted_in_at)
    values ('22222222-2222-2222-2222-222222222222', now());
  raise exception 'coach_consent: A ha potuto scrivere il consenso di B';
exception
  when insufficient_privilege then
    raise notice 'OK: coach_consent nega la scrittura del consenso altrui';
end $$;

select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222"}', true);
do $$
declare n int;
begin
  select count(*) into n from public.coach_consent;
  if n <> 0 then raise exception 'coach_consent: B vede % righe di A', n; end if;
  raise notice 'OK: coach_consent invisibile agli altri utenti';
end $$;

reset role;

-- ============================================================
-- Insight: select own, nessuna scrittura dal client.
-- ============================================================
insert into public.coach_insights (user_id, scope, scope_key, prompt_hash, body, model) values
  ('11111111-1111-1111-1111-111111111111', 'period', 'period:30',
   repeat('a', 64), '{"insights":[]}'::jsonb, 'deepseek-chat'),
  ('22222222-2222-2222-2222-222222222222', 'period', 'period:30',
   repeat('b', 64), '{"insights":[]}'::jsonb, 'deepseek-chat');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111"}', true);

do $$
declare n int;
begin
  select count(*) into n from public.coach_insights;
  if n <> 1 then raise exception 'coach_insights: A vede % righe invece di 1', n; end if;
  raise notice 'OK: coach_insights select own';
end $$;

do $$
begin
  insert into public.coach_insights (user_id, scope, scope_key, prompt_hash, body, model)
    values ('11111111-1111-1111-1111-111111111111', 'chat', 'chat:1',
            repeat('c', 64), '{}'::jsonb, 'deepseek-chat');
  raise exception 'coach_insights: il client ha potuto inserire un insight';
exception
  when insufficient_privilege then
    raise notice 'OK: coach_insights non ha policy di insert per il client';
end $$;

-- ============================================================
-- Quota: EXECUTE negato al client, cap rispettato lato server.
-- ============================================================
do $$
begin
  perform public.coach_quota_consume('11111111-1111-1111-1111-111111111111', 3);
  raise exception 'coach_quota_consume: authenticated ha potuto chiamarla';
exception
  when insufficient_privilege then
    raise notice 'OK: coach_quota_consume nega EXECUTE ad authenticated';
end $$;

reset role;

do $$
declare ok boolean;
begin
  for i in 1..3 loop
    select public.coach_quota_consume('11111111-1111-1111-1111-111111111111', 3) into ok;
    if not ok then raise exception 'coach_quota_consume: chiamata % rifiutata dentro la quota', i; end if;
  end loop;
  select public.coach_quota_consume('11111111-1111-1111-1111-111111111111', 3) into ok;
  if ok then raise exception 'coach_quota_consume: quarta chiamata accettata oltre il cap di 3'; end if;
  raise notice 'OK: coach_quota_consume incrementa e taglia al cap';
end $$;

do $$
declare v int;
begin
  select calls into v from public.coach_quota
   where user_id = '11111111-1111-1111-1111-111111111111' and day = current_date;
  if v <> 3 then raise exception 'coach_quota: calls = % invece di 3', v; end if;
  raise notice 'OK: coach_quota registra 3 chiamate';
end $$;

-- ============================================================
-- coach_consent_active
-- ============================================================
do $$
begin
  if not public.coach_consent_active('11111111-1111-1111-1111-111111111111') then
    raise exception 'coach_consent_active: falso su un consenso valido';
  end if;
  if public.coach_consent_active('22222222-2222-2222-2222-222222222222') then
    raise exception 'coach_consent_active: vero su un utente senza consenso';
  end if;
  update public.coach_consent set revoked_at = now() + interval '1 second'
   where user_id = '11111111-1111-1111-1111-111111111111';
  if public.coach_consent_active('11111111-1111-1111-1111-111111111111') then
    raise exception 'coach_consent_active: vero dopo la revoca';
  end if;
  raise notice 'OK: coach_consent_active rispetta opt-in e revoca';
end $$;

rollback;
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_coach.sql
```

Atteso: `ERROR: relation "public.coach_consent" does not exist` alla prima insert (uscita non-zero, transazione abortita).

- [ ] **Step 3: Implementazione minima**

Crea `supabase/migrations/20260906090000_coach.sql`:

```sql
-- Fase 3 Coach (spec §5 r.113, §7 r.122-126). Tre tabelle e due funzioni:
--   coach_consent   consenso esplicito all'invio delle metriche a DeepSeek
--   coach_insights  cache degli insight generati (chiave: utente+scope+hash prompt)
--   coach_quota     contatore giornaliero per utente (anti-abuso del budget)
--
-- Chi scrive cosa: il client scrive SOLO il proprio consenso; coach_insights
-- e coach_quota sono scritte esclusivamente dalla Edge Function `coach`
-- (service_role). RLS deny-by-default ovunque: coach_quota non ha policy,
-- coach_insights ha solo select own, coach_consent ha select/insert/update own.
--
-- Perché una tabella `coach_consent` e non `profiles.coach_opt_in_at`:
-- `profiles_select` è `for select to authenticated, anon using (true)`
-- (20260804113544_core.sql), quindi una colonna su profiles pubblicherebbe a
-- chiunque — anon incluso — la data in cui l'utente ha acconsentito a un
-- trattamento dati. La tabella dedicata tiene il consenso privato.

create table public.coach_consent (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  opted_in_at timestamptz,
  revoked_at timestamptz,
  updated_at timestamptz not null default now()
);

create table public.coach_insights (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  -- null per gli scope 'period'/'chat'; per 'session' punta alla sessione
  -- pubblicata (le sessioni solo-locali non hanno riga server: in quel caso
  -- resta null e scope_key porta l'id locale).
  session_id text references public.sessions(id) on delete cascade,
  scope text not null check (scope in ('session','period','chat')),
  scope_key text not null check (char_length(scope_key) between 1 and 120),
  prompt_hash text not null check (prompt_hash ~ '^[0-9a-f]{64}$'),
  body jsonb not null,
  model text not null check (char_length(model) between 1 and 60),
  created_at timestamptz not null default now()
);

-- Chiave di cache della Edge Function: stesso utente + stesso scope + stesso
-- prompt => stessa risposta, nessuna seconda chiamata a DeepSeek.
create unique index coach_insights_cache_uidx
  on public.coach_insights (user_id, scope_key, prompt_hash);
create index coach_insights_user_created_idx
  on public.coach_insights (user_id, created_at desc);

create table public.coach_quota (
  user_id uuid not null references public.profiles(id) on delete cascade,
  day date not null,
  calls integer not null default 0 check (calls >= 0),
  primary key (user_id, day)
);

alter table public.coach_consent enable row level security;
alter table public.coach_insights enable row level security;
alter table public.coach_quota enable row level security; -- nessuna policy: solo service_role

create policy coach_consent_select_own on public.coach_consent for select to authenticated
  using (user_id = auth.uid());
create policy coach_consent_insert_own on public.coach_consent for insert to authenticated
  with check (user_id = auth.uid());
create policy coach_consent_update_own on public.coach_consent for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

create policy coach_insights_select_own on public.coach_insights for select to authenticated
  using (user_id = auth.uid());
-- Nessuna policy insert/update/delete: scrive solo la Edge Function `coach`.

-- Consenso attivo = opt-in presente e non successivamente revocato. Il
-- confronto `revoked_at < opted_in_at` copre il caso "revoco e poi riattivo"
-- senza cancellare lo storico del consenso.
create or replace function public.coach_consent_active(p_user uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.coach_consent c
     where c.user_id = p_user
       and c.opted_in_at is not null
       and (c.revoked_at is null or c.revoked_at < c.opted_in_at)
  );
$$;
revoke execute on function public.coach_consent_active(uuid) from public, anon, authenticated;
grant execute on function public.coach_consent_active(uuid) to service_role;

-- Incremento atomico del contatore giornaliero: una sola istruzione, nessuna
-- finestra read-modify-write fra due richieste concorrenti dello stesso
-- utente. Ritorna false quando la quota è esaurita (la ON CONFLICT ... WHERE
-- non aggiorna nulla, quindi RETURNING non produce righe e v_calls resta null).
create or replace function public.coach_quota_consume(p_user uuid, p_limit integer)
returns boolean language plpgsql security definer set search_path = public as $$
declare
  v_calls integer;
begin
  if p_limit <= 0 then
    return false;
  end if;
  insert into public.coach_quota as q (user_id, day, calls)
       values (p_user, current_date, 1)
  on conflict (user_id, day) do update
     set calls = q.calls + 1
   where q.calls < p_limit
  returning q.calls into v_calls;
  return v_calls is not null;
end $$;
revoke execute on function public.coach_quota_consume(uuid, integer) from public, anon, authenticated;
grant execute on function public.coach_quota_consume(uuid, integer) to service_role;
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
tool/db.sh psql -v ON_ERROR_STOP=1 -c 'begin' -f supabase/migrations/20260906090000_coach.sql -c 'rollback'
tool/db.sh push
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_coach.sql
```

Atteso: la prova in transazione termina senza errori; `push` applica `20260906090000_coach.sql`; lo smoke stampa i sette `NOTICE: OK: …` e chiude con `ROLLBACK`.

- [ ] **Step 5: Commit**

```bash
git add supabase/migrations/20260906090000_coach.sql tool/sql/smoke_coach.sql
git commit -m "$(cat <<'EOF'
feat(coach): schema fase 3 — cache insight, quota giornaliera, consenso esplicito

coach_insights (cache per utente+scope+hash prompt), coach_quota (cap
giornaliero, incremento atomico via coach_quota_consume) e coach_consent
(opt-in/revoca, RLS own-only invece di una colonna su profiles, che è
leggibile da anon). Chiude N94.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task E10.2: Edge Function `coach` — proxy DeepSeek con prompt pseudonimizzato, cache e quota

**Chiude:** N40
**Files:**
- Create: `supabase/functions/coach/lib.ts`
- Create: `supabase/functions/coach/index.ts`
- Create: `supabase/functions/coach/lib_test.ts`
- Create (round di fix 3): `supabase/migrations/20260910100000_coach_cache_claim.sql`, `tool/sql/smoke_coach_cache_claim.sql`, `tool/coach_preflight.sh`
- Test: `supabase/functions/coach/lib_test.ts`, `tool/sql/smoke_coach_cache_claim.sql`
**Interfaces:**
- Consumes: da E10.1 `public.coach_insights` (+ indice `coach_insights_cache_uidx`), `public.coach_quota_consume(uuid, integer)`, `public.coach_consent_active(uuid)`; dalla migration del round di fix 3 `public.coach_cache_claim(uuid, text, text, integer)` e `public.coach_cache_release(uuid, text, text)`; da **E10.11** `public.has_premium_for(p_user uuid) returns boolean` (security definer, `stable`, execute a `service_role`) — il piano prevedeva `has_active_premium` e segnalava questo come «l'unico punto d'attrito da allineare» se il redattore del paywall l'avesse nominata diversamente: è quello che è successo (E10.11 crea `has_premium_for`), e il codice a HEAD usa il nome vero; pattern di orchestrazione di `supabase/functions/weather/index.ts:1-108` (client `service_role` da env, `jsonResponse`, logica pura in `lib.ts`); secret `DEEPSEEK_API_KEY` già presente nei secret del progetto.
- Produces: contratto HTTP `POST /functions/v1/coach` consumato da E10.3:
  - richiesta `{scope: 'period'|'session'|'chat', scopeKey: string, locale: 'it'|'en', level: 'learning'|'intermediate'|'advanced', sport: 'kite'|'wing', metrics: {...numeri...}, wind?: {avgKn, gustKn}, question?: string}`;
  - **`scopeKey`, forma vincolante** (rettificata dopo la review di E10.2): 1–120 caratteri; per `period` e `chat` una stringa libera che deve superare `assertNoPii` (niente email, uuid, coppie di coordinate); per **`session` esattamente `session:<id>` con `<id>` in `[A-Za-z0-9_-]{8,64}`**, da cui il server estrae l'id per la FK `coach_insights.session_id`. Altra forma su scope `session` → 400 `bad request`;
  - risposta 200 `{cached: bool, model: string, createdAt: string, insights: [{kind: 'pattern'|'progression'|'milestone'|'answer', headline: string, body: string}]}`;
  - errori: 400 `{error:'bad request'}` (input non valido), 401 `{error:'auth required'}`, 402 `{error:'premium required'}`, 403 `{error:'consent required'}`, 429 `{error:'quota exceeded'}`, 502 `{error:'upstream'}`.
  - `lib.ts` esporta: `MAX_DAILY_CALLS = 20`, `CoachInputError`, `sanitizeRequest(raw: unknown): CoachRequest`, `sha256Hex(s: string): Promise<string>`, `pseudoId(userId: string, salt: string): Promise<string>`, `buildMessages(req: CoachRequest, pseudo: string): ChatMessage[]`, `assertNoPii(text: string): void`, `parseCompletion(raw: unknown): CoachInsightOut[]`, `DEEPSEEK_MODEL = 'deepseek-chat'`.

**Prerequisito [UTENTE]:** ⛔️ **il deploy non va eseguito alla fine di questo task**: `coach` chiama `public.has_premium_for(p_user uuid)`, creata dalla migration di **E10.11**, e senza quella funzione risponde `PGRST202` → `500 server misconfigured` a ogni richiesta. Quando E10.11 è su DB: `tool/db.sh push`, `supabase secrets set COACH_PSEUDO_SALT=…` (una volta sola, mai ruotare), `tool/coach_preflight.sh` (verifica tabelle, funzioni e secret e **esce diverso da zero** finché manca qualcosa: oggi fallisce su `has_premium_for`), poi `supabase functions deploy coach --project-ref <SUPABASE_PROJECT_REF>` (`DEEPSEEK_API_KEY` è già nei secret; verificarla con `supabase secrets list`). Procedura completa in `DEPLOY.md`. Nulla in questo task dipende dal deploy per compilare o per passare i test: `deno test` gira solo su `lib.ts`.

- [ ] **Step 1: Scrivi il test che fallisce**

Crea `supabase/functions/coach/lib_test.ts`:

```ts
import { assertEquals, assertRejects, assertThrows } from 'jsr:@std/assert@1';
import {
  assertNoPii,
  buildMessages,
  CoachInputError,
  DEEPSEEK_MODEL,
  MAX_DAILY_CALLS,
  parseCompletion,
  pseudoId,
  sanitizeRequest,
  sha256Hex,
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

Deno.test('sha256Hex rifiuta input non stringa', async () => {
  await assertRejects(() => sha256Hex(undefined as unknown as string), TypeError);
});
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
deno test supabase/functions/coach/lib_test.ts
```

Atteso: `error: Module not found "file:///…/supabase/functions/coach/lib.ts"`.

- [ ] **Step 3: Implementazione minima**

Crea `supabase/functions/coach/lib.ts`:

```ts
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
  assertNoPii(scopeKey);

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
```

Crea `supabase/functions/coach/index.ts`:

```ts
// Edge Function `coach` (spec §4.3, §7): proxy verso DeepSeek con
// entitlement premium, consenso esplicito, quota giornaliera e cache.
// verify_jwt resta ON (default della piattaforma): senza JWT non si arriva
// nemmeno qui, ma l'identità viene comunque ricavata dal token, mai dal body.
// Ordine dei controlli — dal più economico al più costoso:
//   1) input valido  2) utente  3) entitlement  4) consenso
//   5) cache (nessuna chiamata upstream)  6) quota  7) DeepSeek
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

  const createdAt = new Date().toISOString();
  const { error: insertError } = await supabase.from('coach_insights').insert({
    user_id: userId,
    session_id: null,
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
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
deno test supabase/functions/coach/lib_test.ts
deno check supabase/functions/coach/index.ts
```

Atteso: `ok | 13 passed | 0 failed` per i test; `deno check` senza errori di tipo.

- [ ] **Step 5: Commit**

```bash
git add supabase/functions/coach/lib.ts supabase/functions/coach/index.ts supabase/functions/coach/lib_test.ts
git commit -m "$(cat <<'EOF'
feat(coach): Edge Function DeepSeek con prompt pseudonimizzato, cache e quota

Whitelist stretta delle metriche in ingresso (mai nome, email, spot,
coordinate), id pseudonimo salato al posto dell'user id, cache per
(utente, scope, hash prompt), cap di 20 chiamate/giorno e gate su
entitlement premium + consenso esplicito. Chiude N40.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>
EOF
)"
```

**Rettifica round di fix 3 — il codice a HEAD diverge dai blocchi qui sopra.**
La review ha chiesto di chiudere la race sull'indice unico di cache, lasciata
aperta nei round 1 e 2. La strada suggerita (`pg_advisory_xact_lock` prima
della chiamata upstream) non è percorribile: un advisory lock *xact* vive
quanto la transazione della RPC, che via PostgREST committa prima che la Edge
Function torni dal `rpc()`, quindi il lock sarebbe già rilasciato all'inizio
del `fetch`. Al suo posto, stato persistente:

- `supabase/migrations/20260910100000_coach_cache_claim.sql` — tabella
  `public.coach_cache_claims` (PK sulla stessa terna di
  `coach_insights_cache_uidx`, RLS senza policy) più
  `coach_cache_claim(p_user, p_scope_key, p_prompt_hash, p_ttl_seconds)` e
  `coach_cache_release(...)`, entrambe `security definer` con `execute` al solo
  `service_role`, e un job cron per i claim orfani. Smoke in
  `tool/sql/smoke_coach_cache_claim.sql`.
- `index.ts` — sul cache-miss prende il claim: chi lo vince chiama DeepSeek e
  lo rilascia in `finally` (anche su 429 e 502); chi lo perde aspetta secondo
  `CACHE_WAIT_DELAYS_MS` rileggendo la cache e serve la riga del vincitore. Se
  l'attesa scade procede lo stesso — mai una risposta negata. L'insert finale è
  diventato un upsert `ignoreDuplicates` per la coda di quel caso.
- `lib.ts` — due costanti nuove, `CACHE_CLAIM_TTL_S = 30` e
  `CACHE_WAIT_DELAYS_MS`, con i loro invarianti fissati in `lib_test.ts`
  (il TTL copre l'intera finestra upstream, l'attesa di chi perde no).
- `tool/coach_preflight.sh` — il blocco di deploy non è più solo prosa: un
  comando che verifica tabelle, funzioni ed `EXECUTE` a `service_role` più i
  secret, ed esce diverso da zero elencando ciò che manca.

---

### Task E10.3: Consenso esplicito al Coach + strato dati client (disclosure DeepSeek/Cina)

**Chiude:** N253
**Files:**
- Create: `lib/domain/coach_models.dart`
- Create: `lib/data/coach/coach_repository.dart`
- Create: `lib/ui/screens/coach/coach_consent_sheet.dart`
- Modify: `lib/ui/screens/coach/coach_chat_screen.dart:36-37` (import del nuovo file), `:118` (footnote dalla costante, non dal mock), `:165` (invariata, usa la variabile)
- Modify: `lib/data/mock/mock_data.dart:536-539` (rimozione `mockCoachPrivacyNote`), `lib/data/mock/mock_providers.dart:90-92` (rimozione `coachPrivacyNoteProvider`)
- Test: `test/data/coach_repository_test.dart` (nuovo), `test/ui/coach_consent_test.dart` (nuovo), `test/ui/coach_test.dart:167-174` (il test della footnote punta alla copy nuova)
**Interfaces:**
- Consumes: contratto HTTP della Edge Function `coach` (E10.2) — **vincolo su `scopeKey`**: 1–120 caratteri, per `period`/`chat` stringa libera che deve superare il guard PII del server (`period:$days` e `chat:<32 hex>` lo superano), per `session` la forma chiusa `session:<id>` con `<id>` in `[A-Za-z0-9_-]{8,64}` (E10.3 non usa quello scope); `supabaseClientProvider`, `authUserProvider` (`lib/data/remote/supabase_providers.dart:19,37`); `SessionListItem` (`lib/data/session_providers.dart:27-80`); `Sport` (`lib/domain/sport.dart`); `KiteLog.warn(String tag, String message, {Object? error, StackTrace? stackTrace})` (E0.7); `KiteColors`/`context.kiteColors`, `KitePrimaryButton`, `MonoLabel`, `KiteText` (foundation).
- Produces:
  - `lib/domain/coach_models.dart`: `enum CoachInsightKind { pattern, progression, milestone, answer }`; `class CoachInsight { const CoachInsight({required CoachInsightKind kind, required String headline, required String body}); }`; `class CoachResult { const CoachResult({required List<CoachInsight> insights, required bool cached, required DateTime createdAt}); }`.
  - `lib/data/coach/coach_repository.dart`: `abstract interface class CoachApi { Future<Map<String, dynamic>> invokeCoach(Map<String, dynamic> body); Future<Map<String, dynamic>?> fetchConsent(String userId); Future<void> writeConsent({required String userId, required bool granted}); }`; `class SupabaseCoachApi implements CoachApi`; `class CoachRepository` con `Future<CoachResult> insights({required List<SessionListItem> sessions, required Sport sport, required String level, DateTime? now, int days = 30})`, `Future<CoachInsight> answer({required String question, required List<SessionListItem> sessions, required Sport sport, required String level, DateTime? now})`, `Future<bool> hasConsent(String userId)`, `Future<void> grantConsent(String userId)`, `Future<void> revokeConsent(String userId)`; funzione pura `Map<String, num> buildCoachMetrics(List<SessionListItem> sessions, {required DateTime now, int days = 30})`; eccezioni `CoachPremiumRequiredException`, `CoachConsentRequiredException`, `CoachQuotaExceededException`, `CoachUnavailableException`; costanti `kCoachMinSessions = 3`, `kCoachDisclosureShort`, `kCoachDisclosureTitle`, `kCoachDisclosureBody`, `kCoachDisclosureNever`; provider `coachApiProvider` (`Provider<CoachApi?>`), `coachRepositoryProvider` (`Provider<CoachRepository?>`), `coachConsentProvider` (`FutureProvider.autoDispose<bool>`), azioni `Future<void> grantCoachConsentAction(WidgetRef ref)` e `Future<void> revokeCoachConsentAction(WidgetRef ref)`.
  - `lib/ui/screens/coach/coach_consent_sheet.dart`: `Future<bool> showCoachConsentSheet(BuildContext context, WidgetRef ref)` (`true` = consenso concesso e salvato).

- [ ] **Step 1: Scrivi il test che fallisce**

Crea `test/data/coach_repository_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/coach/coach_repository.dart';
import 'package:kite/data/session_providers.dart';
import 'package:kite/domain/coach_models.dart';
import 'package:kite/domain/jump.dart';
import 'package:kite/domain/maneuver.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/metrics/foil_metrics.dart';
import 'package:kite/metrics/speed_stats.dart';

SessionListItem _session({
  required String id,
  required DateTime startedAt,
  int durationS = 3600,
  double maxJumpM = 6,
  double maxSpeedMs = 12,
  int foilTimeS = 1800,
  int pumpCount = 40,
  bool gybeSuccess = true,
  String? spotName = 'Lo Stagnone',
}) {
  return SessionListItem(
    id: id,
    sport: Sport.wing,
    startedAt: startedAt,
    durationS: durationS,
    spotName: spotName,
    visibility: 'private',
    syncStatus: 'local',
    publishedAt: null,
    metrics: SessionMetrics(
      speed: SpeedStats(
        maxSpeedMs: maxSpeedMs,
        avgMovingSpeedMs: maxSpeedMs / 2,
        distanceM: 12000,
        movingTimeS: durationS,
      ),
      jumps: [
        Jump(tTakeoffMs: 1000, airtimeMs: 2400, heightM: maxJumpM, landingPeakG: 2.1),
      ],
      maneuvers: [
        Maneuver(
          tStartMs: 0,
          tEndMs: 2000,
          kind: ManeuverKind.gybe,
          success: gybeSuccess,
          entrySpeedMs: 10,
          exitSpeedMs: 9,
        ),
      ],
      foil: FoilMetrics(foilTimeS: foilTimeS, foilRatio: 0.5, pumpCount: pumpCount),
      issues: const [],
    ),
  );
}

/// Fake [CoachApi] — nessuna rete, stessa tecnica dei fake di
/// `test/data/spot_repository_test.dart`.
class _FakeCoachApi implements CoachApi {
  Map<String, dynamic>? lastBody;
  Map<String, dynamic> response = <String, dynamic>{
    'cached': false,
    'model': 'deepseek-chat',
    'createdAt': '2026-09-05T10:00:00.000Z',
    'insights': <Map<String, dynamic>>[
      {'kind': 'pattern', 'headline': 'Atterri più duro in toeside', 'body': 'Dettaglio.'},
    ],
  };
  Object? throwOnInvoke;

  Map<String, dynamic>? consentRow;
  final List<bool> consentWrites = <bool>[];

  @override
  Future<Map<String, dynamic>> invokeCoach(Map<String, dynamic> body) async {
    lastBody = body;
    final Object? failure = throwOnInvoke;
    if (failure != null) throw failure;
    return response;
  }

  @override
  Future<Map<String, dynamic>?> fetchConsent(String userId) async => consentRow;

  @override
  Future<void> writeConsent({required String userId, required bool granted}) async {
    consentWrites.add(granted);
    consentRow = granted
        ? <String, dynamic>{'opted_in_at': '2026-09-05T10:00:00.000Z', 'revoked_at': null}
        : <String, dynamic>{
            'opted_in_at': '2026-09-05T10:00:00.000Z',
            'revoked_at': '2026-09-05T11:00:00.000Z',
          };
  }
}

void main() {
  final DateTime now = DateTime(2026, 9, 5, 12);

  group('buildCoachMetrics (E10.3)', () {
    test('aggrega solo numeri: nessun nome di spot, id o data nel payload', () {
      final Map<String, num> metrics = buildCoachMetrics(
        [
          _session(id: 'a', startedAt: now.subtract(const Duration(days: 2))),
          _session(id: 'b', startedAt: now.subtract(const Duration(days: 9)), maxJumpM: 8.42),
        ],
        now: now,
      );

      expect(metrics['sessions'], 2);
      expect(metrics['days'], 30);
      expect(metrics['maxJumpM'], 8.42);
      expect(metrics['hoursOnWater'], 2);
      // Data honesty + privacy: nessuna chiave fuori dalla whitelist server.
      expect(metrics.keys.any((String k) => k.toLowerCase().contains('spot')), isFalse);
      expect(metrics.keys.any((String k) => k.toLowerCase().contains('id')), isFalse);
      expect(metrics.values.every((num v) => v.isFinite), isTrue);
    });

    test('esclude le sessioni fuori finestra e non inventa metriche assenti', () {
      final Map<String, num> metrics = buildCoachMetrics(
        [
          _session(id: 'recente', startedAt: now.subtract(const Duration(days: 3))),
          _session(id: 'vecchia', startedAt: now.subtract(const Duration(days: 90)), maxJumpM: 99),
        ],
        now: now,
      );
      expect(metrics['sessions'], 1);
      expect(metrics['maxJumpM'], 6);
      expect(metrics.containsKey('gustKn'), isFalse);
    });

    test('senza salti né foil non emette le chiavi corrispondenti', () {
      final SessionListItem bare = SessionListItem(
        id: 'bare',
        sport: Sport.kite,
        startedAt: now.subtract(const Duration(days: 1)),
        durationS: 1800,
        spotName: null,
        visibility: 'private',
        syncStatus: 'local',
        publishedAt: null,
        metrics: const SessionMetrics(
          speed: SpeedStats(maxSpeedMs: 0, avgMovingSpeedMs: 0, distanceM: 0, movingTimeS: 0),
          jumps: [],
          maneuvers: [],
          foil: null,
          issues: [],
        ),
      );
      final Map<String, num> metrics = buildCoachMetrics([bare], now: now);
      expect(metrics['sessions'], 1);
      expect(metrics.containsKey('maxJumpM'), isFalse);
      expect(metrics.containsKey('foilPct'), isFalse);
      expect(metrics.containsKey('pumpPerMin'), isFalse);
    });
  });

  group('CoachRepository (E10.3)', () {
    test('insights invia scope/level/sport e metriche, mai il nome dello spot', () async {
      final _FakeCoachApi api = _FakeCoachApi();
      final CoachRepository repo = CoachRepository(api);

      final CoachResult result = await repo.insights(
        sessions: [_session(id: 'a', startedAt: now.subtract(const Duration(days: 1)))],
        sport: Sport.wing,
        level: 'intermediate',
        now: now,
      );

      expect(result.insights.single.kind, CoachInsightKind.pattern);
      expect(result.cached, isFalse);
      final Map<String, dynamic> body = api.lastBody!;
      expect(body['scope'], 'period');
      expect(body['scopeKey'], 'period:30');
      expect(body['level'], 'intermediate');
      expect(body['sport'], 'wing');
      expect(body['locale'], 'it');
      expect(body.containsKey('question'), isFalse);
      expect(body.toString().contains('Stagnone'), isFalse);
    });

    test('answer manda scope chat con la domanda e ritorna un solo insight', () async {
      final _FakeCoachApi api = _FakeCoachApi();
      api.response = <String, dynamic>{
        'cached': false,
        'model': 'deepseek-chat',
        'createdAt': '2026-09-05T10:00:00.000Z',
        'insights': <Map<String, dynamic>>[
          {'kind': 'answer', 'headline': 'Vento in calo', 'body': 'Serve più portanza.'},
        ],
      };
      final CoachRepository repo = CoachRepository(api);

      final CoachInsight answer = await repo.answer(
        question: 'Perché cala il foil time?',
        sessions: [_session(id: 'a', startedAt: now.subtract(const Duration(days: 1)))],
        sport: Sport.wing,
        level: 'intermediate',
        now: now,
      );

      expect(answer.kind, CoachInsightKind.answer);
      expect(answer.body, 'Serve più portanza.');
      expect(api.lastBody!['scope'], 'chat');
      expect(api.lastBody!['question'], 'Perché cala il foil time?');
      expect((api.lastBody!['scopeKey'] as String).startsWith('chat:'), isTrue);
    });

    test('traduce gli stati HTTP in eccezioni tipizzate', () async {
      final _FakeCoachApi api = _FakeCoachApi();
      final CoachRepository repo = CoachRepository(api);
      final List<SessionListItem> sessions = [
        _session(id: 'a', startedAt: now.subtract(const Duration(days: 1))),
      ];

      api.throwOnInvoke = const CoachHttpStatus(402);
      await expectLater(
        repo.insights(sessions: sessions, sport: Sport.wing, level: 'intermediate', now: now),
        throwsA(isA<CoachPremiumRequiredException>()),
      );
      api.throwOnInvoke = const CoachHttpStatus(403);
      await expectLater(
        repo.insights(sessions: sessions, sport: Sport.wing, level: 'intermediate', now: now),
        throwsA(isA<CoachConsentRequiredException>()),
      );
      api.throwOnInvoke = const CoachHttpStatus(429);
      await expectLater(
        repo.insights(sessions: sessions, sport: Sport.wing, level: 'intermediate', now: now),
        throwsA(isA<CoachQuotaExceededException>()),
      );
      api.throwOnInvoke = const CoachHttpStatus(502);
      await expectLater(
        repo.insights(sessions: sessions, sport: Sport.wing, level: 'intermediate', now: now),
        throwsA(isA<CoachUnavailableException>()),
      );
    });

    test('una risposta senza insight utilizzabili è un errore, non una lista vuota', () async {
      final _FakeCoachApi api = _FakeCoachApi();
      api.response = <String, dynamic>{'cached': false, 'insights': <Map<String, dynamic>>[]};
      final CoachRepository repo = CoachRepository(api);
      await expectLater(
        repo.insights(
          sessions: [_session(id: 'a', startedAt: now.subtract(const Duration(days: 1)))],
          sport: Sport.wing,
          level: 'intermediate',
          now: now,
        ),
        throwsA(isA<CoachUnavailableException>()),
      );
    });

    test('consenso: assente -> false, concesso -> true, revocato -> false', () async {
      final _FakeCoachApi api = _FakeCoachApi();
      final CoachRepository repo = CoachRepository(api);

      expect(await repo.hasConsent('u1'), isFalse);
      await repo.grantConsent('u1');
      expect(api.consentWrites, [true]);
      expect(await repo.hasConsent('u1'), isTrue);
      await repo.revokeConsent('u1');
      expect(api.consentWrites, [true, false]);
      expect(await repo.hasConsent('u1'), isFalse);
    });
  });
}
```

Crea `test/ui/coach_consent_test.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/coach/coach_repository.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/screens/coach/coach_consent_sheet.dart';

class _FakeCoachApi implements CoachApi {
  Map<String, dynamic>? consentRow;
  final List<bool> writes = <bool>[];

  @override
  Future<Map<String, dynamic>> invokeCoach(Map<String, dynamic> body) async =>
      throw UnimplementedError();

  @override
  Future<Map<String, dynamic>?> fetchConsent(String userId) async => consentRow;

  @override
  Future<void> writeConsent({required String userId, required bool granted}) async {
    writes.add(granted);
    consentRow = <String, dynamic>{
      'opted_in_at': '2026-09-05T10:00:00.000Z',
      'revoked_at': granted ? null : '2026-09-05T11:00:00.000Z',
    };
  }
}

void main() {
  testWidgets('la sheet dichiara DeepSeek, la Cina e cosa non esce mai dal telefono', (tester) async {
    final _FakeCoachApi api = _FakeCoachApi();
    late bool granted;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [coachApiProvider.overrideWithValue(api)],
        child: MaterialApp(
          theme: kiteDarkTheme,
          home: Consumer(
            builder: (BuildContext context, WidgetRef ref, Widget? _) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () async {
                    granted = await showCoachConsentSheet(context, ref);
                  },
                  child: const Text('apri'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();

    expect(find.text(kCoachDisclosureTitle), findsOneWidget);
    expect(find.textContaining('DeepSeek'), findsWidgets);
    expect(find.textContaining('Cina'), findsWidgets);
    expect(find.textContaining('mai nome, email'), findsWidgets);
    expect(find.text('ATTIVA IL COACH'), findsOneWidget);
    expect(find.text('NON ORA'), findsOneWidget);

    await tester.tap(find.text('ATTIVA IL COACH'));
    await tester.pumpAndSettle();

    expect(api.writes, [true]);
    expect(granted, isTrue);
  });

  testWidgets('NON ORA non scrive alcun consenso', (tester) async {
    final _FakeCoachApi api = _FakeCoachApi();
    late bool granted;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [coachApiProvider.overrideWithValue(api)],
        child: MaterialApp(
          theme: kiteDarkTheme,
          home: Consumer(
            builder: (BuildContext context, WidgetRef ref, Widget? _) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () async {
                    granted = await showCoachConsentSheet(context, ref);
                  },
                  child: const Text('apri'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('NON ORA'));
    await tester.pumpAndSettle();

    expect(api.writes, isEmpty);
    expect(granted, isFalse);
  });
}
```

E in `test/ui/coach_test.dart` sostituisci il test `renders the verbatim dashed privacy footnote` (righe 167-174) con:

```dart
    testWidgets('la footnote dichiara DeepSeek e cosa non esce dal telefono', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(const CoachChatScreen()));
      await tester.pumpAndSettle();

      expect(find.text(kCoachDisclosureShort), findsOneWidget);
      expect(find.textContaining('DeepSeek'), findsWidgets);
    });
```

aggiungendo in testa al file `import 'package:kite/data/coach/coach_repository.dart';`.

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/data/coach_repository_test.dart test/ui/coach_consent_test.dart test/ui/coach_test.dart
```

Atteso: `Error: Error when reading 'lib/data/coach/coach_repository.dart': No such file or directory` (compilazione fallita per tutti e tre i file).

- [ ] **Step 3: Implementazione minima**

Crea `lib/domain/coach_models.dart`:

```dart
/// Modelli del Coach reale (fase 3). Sostituiscono, per le schermate, i
/// `CoachInsight`/`CoachMessage` mock di `data/mock/mock_data.dart`: qui non
/// esistono barre di confronto, serie di grafico o valori target, perché il
/// Coach reale restituisce testo, non dati numerici da ridisegnare. Un
/// grafico va costruito solo su metriche locali già misurate (E10.5), mai su
/// numeri prodotti da un modello linguistico.
library;

enum CoachInsightKind {
  pattern,
  progression,
  milestone,

  /// Risposta a una domanda in chat (8.2).
  answer;

  static CoachInsightKind fromName(String name) =>
      CoachInsightKind.values.firstWhere(
        (CoachInsightKind k) => k.name == name,
        orElse: () => CoachInsightKind.answer,
      );
}

class CoachInsight {
  const CoachInsight({
    required this.kind,
    required this.headline,
    required this.body,
  });

  final CoachInsightKind kind;
  final String headline;
  final String body;
}

class CoachResult {
  const CoachResult({
    required this.insights,
    required this.cached,
    required this.createdAt,
  });

  final List<CoachInsight> insights;

  /// `true` quando la risposta arriva dalla cache server (`coach_insights`):
  /// nessuna nuova chiamata a DeepSeek, nessun consumo di quota.
  final bool cached;
  final DateTime createdAt;
}
```

Crea `lib/data/coach/coach_repository.dart`:

```dart
/// Strato dati del Coach reale (fase 3): consenso esplicito + chiamata alla
/// Edge Function `coach`. Stessa divisione delle altre superfici remote
/// (`weather_providers.dart`, `spot_repository.dart`): [CoachApi] è un
/// contratto senza tipi `supabase_flutter` (un fake nei test non ha bisogno
/// di rete), [SupabaseCoachApi] è l'unica implementazione reale,
/// [CoachRepository] costruisce il payload e traduce gli errori.
///
/// Privacy (spec §7): il payload che lascia il telefono contiene SOLO numeri
/// aggregati — [buildCoachMetrics] è una whitelist, non una serializzazione
/// del modello sessione. Nome, email, username, id sessione, nome dello spot,
/// coordinate e tracciato non compaiono da nessuna parte, né qui né sul
/// server (la Edge Function ha una seconda whitelist che scarta il resto).
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/coach_models.dart';
import '../../domain/sport.dart';
import '../observability/kite_log.dart';
import '../remote/supabase_providers.dart';
import '../session_providers.dart';

/// Sotto questa soglia il Coach non ha abbastanza materiale per dire
/// qualcosa di vero: la schermata mostra un empty state con il conteggio
/// reale, mai un'analisi generica.
const int kCoachMinSessions = 3;

const String kCoachDisclosureTitle = 'Il Coach usa un fornitore esterno';

const String kCoachDisclosureBody =
    'Per generare gli insight, Kite invia le tue metriche a DeepSeek, un '
    'fornitore con server in Cina. Escono dal telefono solo numeri — '
    'sessioni, altezza dei salti, velocità, foil time, pump, vento medio — '
    'e un identificativo casuale che non è il tuo account.';

const String kCoachDisclosureNever =
    'Non escono mai: nome, email, username, posizione, nome dello spot, '
    'tracciato GPS, foto.';

/// Footnote breve, mostrata sotto la chat e nella riga Coach del profilo.
const String kCoachDisclosureShort =
    'Il Coach invia a DeepSeek (Cina) solo metriche pseudonimizzate: mai '
    'nome, email o posizione precisa. Puoi revocare il consenso dal profilo.';

/// Errore HTTP tipizzato del contratto della Edge Function — permette ai
/// test di simulare 402/403/429/502 senza costruire una `FunctionException`.
class CoachHttpStatus implements Exception {
  const CoachHttpStatus(this.status);

  final int status;

  @override
  String toString() => 'CoachHttpStatus($status)';
}

class CoachPremiumRequiredException implements Exception {
  const CoachPremiumRequiredException();
}

class CoachConsentRequiredException implements Exception {
  const CoachConsentRequiredException();
}

class CoachQuotaExceededException implements Exception {
  const CoachQuotaExceededException();
}

/// Backend irraggiungibile o risposta inutilizzabile: la UI mostra un errore
/// con RIPROVA, mai un insight inventato.
class CoachUnavailableException implements Exception {
  const CoachUnavailableException();
}

abstract interface class CoachApi {
  /// `POST /functions/v1/coach` — ritorna il corpo JSON decodificato.
  /// Lancia [CoachHttpStatus] per ogni risposta non 2xx.
  Future<Map<String, dynamic>> invokeCoach(Map<String, dynamic> body);

  /// Riga `coach_consent` dell'utente (`null` se non ha mai deciso).
  Future<Map<String, dynamic>?> fetchConsent(String userId);

  Future<void> writeConsent({required String userId, required bool granted});
}

class SupabaseCoachApi implements CoachApi {
  SupabaseCoachApi(this._client);

  final SupabaseClient _client;

  @override
  Future<Map<String, dynamic>> invokeCoach(Map<String, dynamic> body) async {
    try {
      final FunctionResponse response = await _client.functions.invoke('coach', body: body);
      final dynamic data = response.data;
      if (data is! Map) throw const CoachHttpStatus(502);
      return data.cast<String, dynamic>();
    } on FunctionException catch (e) {
      throw CoachHttpStatus(e.status);
    }
  }

  @override
  Future<Map<String, dynamic>?> fetchConsent(String userId) {
    return _client
        .from('coach_consent')
        .select('opted_in_at,revoked_at')
        .eq('user_id', userId)
        .maybeSingle();
  }

  @override
  Future<void> writeConsent({required String userId, required bool granted}) async {
    final String nowIso = DateTime.now().toUtc().toIso8601String();
    await _client.from('coach_consent').upsert(<String, dynamic>{
      'user_id': userId,
      if (granted) 'opted_in_at': nowIso,
      'revoked_at': granted ? null : nowIso,
      'updated_at': nowIso,
    }, onConflict: 'user_id');
  }
}

/// Whitelist delle metriche che possono lasciare il telefono. Ogni chiave
/// esiste anche nella whitelist server (`supabase/functions/coach/lib.ts`,
/// `METRIC_KEYS`): quello che non è qui non può arrivare al modello.
/// Le chiavi assenti (nessun salto, nessun foil) NON vengono emesse a zero:
/// uno zero inventato è un dato falso, non un dato mancante.
Map<String, num> buildCoachMetrics(
  List<SessionListItem> sessions, {
  required DateTime now,
  int days = 30,
}) {
  final DateTime from = now.subtract(Duration(days: days));
  final List<SessionListItem> window = sessions
      .where((SessionListItem s) => s.startedAt.isAfter(from))
      .toList();

  final Map<String, num> metrics = <String, num>{
    'sessions': window.length,
    'days': days,
  };
  if (window.isEmpty) return metrics;

  int durationS = 0;
  int jumpCount = 0;
  double? maxJumpM;
  double jumpSumM = 0;
  double? maxAirtimeS;
  double maxSpeedMs = 0;
  double speedSumMs = 0;
  double distanceM = 0;
  int foilTimeS = 0;
  int pumpCount = 0;
  int foilSessions = 0;
  int gybes = 0;
  int gybesOk = 0;

  for (final SessionListItem s in window) {
    durationS += s.durationS;
    distanceM += s.metrics.speed.distanceM;
    speedSumMs += s.metrics.speed.avgMovingSpeedMs;
    if (s.metrics.speed.maxSpeedMs > maxSpeedMs) maxSpeedMs = s.metrics.speed.maxSpeedMs;
    for (final jump in s.metrics.jumps) {
      jumpCount++;
      jumpSumM += jump.heightM;
      if (maxJumpM == null || jump.heightM > maxJumpM) maxJumpM = jump.heightM;
      final double airtimeS = jump.airtimeMs / 1000;
      if (maxAirtimeS == null || airtimeS > maxAirtimeS) maxAirtimeS = airtimeS;
    }
    for (final maneuver in s.metrics.maneuvers) {
      if (maneuver.kind != ManeuverKind.gybe) continue;
      gybes++;
      if (maneuver.success) gybesOk++;
    }
    final foil = s.metrics.foil;
    if (foil != null) {
      foilSessions++;
      foilTimeS += foil.foilTimeS;
      pumpCount += foil.pumpCount;
    }
  }

  metrics['hoursOnWater'] = _round2(durationS / 3600);
  metrics['distanceKm'] = _round2(distanceM / 1000);
  metrics['topSpeedKn'] = _round2(maxSpeedMs * _msToKn);
  metrics['avgSpeedKn'] = _round2(speedSumMs / window.length * _msToKn);
  if (jumpCount > 0) {
    metrics['jumpCount'] = jumpCount;
    metrics['maxJumpM'] = _round2(maxJumpM!);
    metrics['avgJumpM'] = _round2(jumpSumM / jumpCount);
    metrics['maxAirtimeS'] = _round2(maxAirtimeS!);
  }
  if (foilSessions > 0 && durationS > 0) {
    metrics['foilTimeMin'] = _round2(foilTimeS / 60);
    metrics['foilPct'] = _round2(foilTimeS / durationS * 100);
    metrics['pumpPerMin'] = _round2(pumpCount / (durationS / 60));
  }
  if (gybes > 0) {
    metrics['gybeSuccessPct'] = _round2(gybesOk / gybes * 100);
  }
  return metrics;
}

const double _msToKn = 1.9438444924;

double _round2(double v) => (v * 100).roundToDouble() / 100;

class CoachRepository {
  CoachRepository(this._api);

  final CoachApi _api;

  Future<CoachResult> insights({
    required List<SessionListItem> sessions,
    required Sport sport,
    required String level,
    DateTime? now,
    int days = 30,
  }) {
    final Map<String, num> metrics = buildCoachMetrics(
      sessions,
      now: now ?? DateTime.now(),
      days: days,
    );
    return _call(<String, dynamic>{
      'scope': 'period',
      'scopeKey': 'period:$days',
      'locale': 'it',
      'level': level,
      'sport': sport.name,
      'metrics': metrics,
    });
  }

  Future<CoachInsight> answer({
    required String question,
    required List<SessionListItem> sessions,
    required Sport sport,
    required String level,
    DateTime? now,
  }) async {
    final String trimmed = question.trim();
    final Map<String, num> metrics = buildCoachMetrics(sessions, now: now ?? DateTime.now());
    // scopeKey = hash della domanda: due volte la stessa domanda con le
    // stesse metriche riusano la cache server invece di ripagare DeepSeek.
    final String key = sha256.convert(utf8.encode(trimmed)).toString().substring(0, 32);
    final CoachResult result = await _call(<String, dynamic>{
      'scope': 'chat',
      'scopeKey': 'chat:$key',
      'locale': 'it',
      'level': level,
      'sport': sport.name,
      'metrics': metrics,
      'question': trimmed,
    });
    return result.insights.first;
  }

  Future<CoachResult> _call(Map<String, dynamic> body) async {
    Map<String, dynamic> raw;
    try {
      raw = await _api.invokeCoach(body);
    } on CoachHttpStatus catch (e, st) {
      KiteLog.warn('coach', 'Edge Function coach: HTTP ${e.status}', error: e, stackTrace: st);
      switch (e.status) {
        case 402:
          throw const CoachPremiumRequiredException();
        case 403:
          throw const CoachConsentRequiredException();
        case 429:
          throw const CoachQuotaExceededException();
        default:
          throw const CoachUnavailableException();
      }
    } catch (e, st) {
      KiteLog.warn('coach', 'Edge Function coach non raggiungibile', error: e, stackTrace: st);
      throw const CoachUnavailableException();
    }

    final dynamic rawInsights = raw['insights'];
    if (rawInsights is! List || rawInsights.isEmpty) {
      KiteLog.warn('coach', 'risposta senza insight utilizzabili');
      throw const CoachUnavailableException();
    }
    final List<CoachInsight> insights = <CoachInsight>[];
    for (final dynamic item in rawInsights) {
      if (item is! Map) continue;
      final String? headline = item['headline'] as String?;
      final String? text = item['body'] as String?;
      if (headline == null || text == null) continue;
      insights.add(
        CoachInsight(
          kind: CoachInsightKind.fromName(item['kind'] as String? ?? 'answer'),
          headline: headline,
          body: text,
        ),
      );
    }
    if (insights.isEmpty) throw const CoachUnavailableException();

    return CoachResult(
      insights: insights,
      cached: raw['cached'] == true,
      createdAt:
          DateTime.tryParse(raw['createdAt'] as String? ?? '')?.toLocal() ?? DateTime.now(),
    );
  }

  Future<bool> hasConsent(String userId) async {
    final Map<String, dynamic>? row = await _api.fetchConsent(userId);
    if (row == null) return false;
    final DateTime? optedIn = DateTime.tryParse(row['opted_in_at'] as String? ?? '');
    if (optedIn == null) return false;
    final DateTime? revoked = DateTime.tryParse(row['revoked_at'] as String? ?? '');
    return revoked == null || revoked.isBefore(optedIn);
  }

  Future<void> grantConsent(String userId) =>
      _api.writeConsent(userId: userId, granted: true);

  Future<void> revokeConsent(String userId) =>
      _api.writeConsent(userId: userId, granted: false);
}

// ── Riverpod wiring ─────────────────────────────────────────────────────

/// `null` offline / backend non configurato — stesso contratto delle altre
/// superfici remote.
final coachApiProvider = Provider<CoachApi?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  return client == null ? null : SupabaseCoachApi(client);
});

final coachRepositoryProvider = Provider<CoachRepository?>((ref) {
  final CoachApi? api = ref.watch(coachApiProvider);
  return api == null ? null : CoachRepository(api);
});

/// `false` quando l'utente non ha mai acconsentito, ha revocato, non è
/// loggato o il backend non è configurato. L'errore NON viene inghiottito:
/// se la lettura fallisce il provider lo propaga, così la UI mostra un
/// errore invece di trattarlo come "consenso mancante".
final coachConsentProvider = FutureProvider.autoDispose<bool>((ref) async {
  final CoachRepository? repo = ref.watch(coachRepositoryProvider);
  final String? userId = ref.watch(authUserProvider).valueOrNull?.id;
  if (repo == null || userId == null) return false;
  return repo.hasConsent(userId);
});

Future<void> grantCoachConsentAction(WidgetRef ref) async {
  final CoachRepository? repo = ref.read(coachRepositoryProvider);
  final String? userId = ref.read(authUserProvider).valueOrNull?.id;
  if (repo == null || userId == null) return;
  await repo.grantConsent(userId);
  ref.invalidate(coachConsentProvider);
}

Future<void> revokeCoachConsentAction(WidgetRef ref) async {
  final CoachRepository? repo = ref.read(coachRepositoryProvider);
  final String? userId = ref.read(authUserProvider).valueOrNull?.id;
  if (repo == null || userId == null) return;
  await repo.revokeConsent(userId);
  ref.invalidate(coachConsentProvider);
}
```

Aggiungi `import 'package:kite/domain/maneuver.dart';` in testa a `coach_repository.dart` (serve `ManeuverKind`).

Crea `lib/ui/screens/coach/coach_consent_sheet.dart`:

```dart
/// Attivazione del Coach: opt-in esplicito richiesto dalla spec §7 r.126 e
/// dagli art. 13(1)(f)/44 GDPR (trasferimento extra-UE). La sheet dice tre
/// cose in modo non equivocabile: chi è il destinatario (DeepSeek), dove
/// sono i server (Cina), cosa esce e cosa non esce mai. Nessun consenso
/// implicito: finché l'utente non tocca ATTIVA IL COACH, la Edge Function
/// risponde 403 e nessuna metrica lascia il telefono.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/coach/coach_repository.dart';
import '../../../data/observability/kite_log.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';

/// `true` solo se l'utente ha acconsentito **e** la scrittura è andata a
/// buon fine: un consenso non persistito non è un consenso.
Future<bool> showCoachConsentSheet(BuildContext context, WidgetRef ref) async {
  final bool? granted = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) => const _CoachConsentSheet(),
  );
  if (granted != true) return false;
  try {
    await grantCoachConsentAction(ref);
    return true;
  } catch (e, st) {
    KiteLog.warn('coach', 'salvataggio del consenso fallito', error: e, stackTrace: st);
    return false;
  }
}

class _CoachConsentSheet extends StatelessWidget {
  const _CoachConsentSheet();

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: colors.bgRaised,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
        ),
        padding: const EdgeInsets.fromLTRB(KiteSpacing.s5, KiteSpacing.s5, KiteSpacing.s5, KiteSpacing.s5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MonoLabel('COACH · CONSENSO', color: colors.coach),
            const SizedBox(height: KiteSpacing.s3),
            Text(kCoachDisclosureTitle, style: KiteText.titleMd(color: colors.textPrimary)),
            const SizedBox(height: KiteSpacing.s3),
            Text(kCoachDisclosureBody, style: KiteText.body(color: colors.textSecondary)),
            const SizedBox(height: KiteSpacing.s3),
            Text(kCoachDisclosureNever, style: KiteText.body(color: colors.textSecondary)),
            const SizedBox(height: KiteSpacing.s3),
            Text(
              'Puoi revocare il consenso quando vuoi da Profilo → Coach.',
              style: KiteText.note(color: colors.textTertiary),
            ),
            const SizedBox(height: KiteSpacing.s5),
            KitePrimaryButton(
              colors: colors,
              label: 'ATTIVA IL COACH',
              onPressed: () => Navigator.of(context).pop(true),
            ),
            const SizedBox(height: KiteSpacing.s2),
            SizedBox(
              height: 48,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text('NON ORA', style: KiteText.mono(color: colors.textTertiary)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
```

Se una delle firme di typography (`KiteText.titleMd`/`body`/`note`/`mono`) non esiste con quel nome, usare quella equivalente già impiegata in `lib/ui/foundation/widgets/login_sheet.dart` (stessa famiglia di sheet): il contratto di questo task è il testo e i due bottoni, non la scelta dello stile.

In `lib/ui/screens/coach/coach_chat_screen.dart` sostituisci la riga 118:

```dart
    // Footnote privacy: costante di prodotto (E10.3), non più un mock —
    // dichiara destinatario, paese e cosa non lascia mai il telefono.
    const String privacyNote = kCoachDisclosureShort;
```

aggiungendo `import '../../../data/coach/coach_repository.dart';` fra gli import e rimuovendo `coachPrivacyNoteProvider` da `lib/data/mock/mock_providers.dart:90-92` e `mockCoachPrivacyNote` da `lib/data/mock/mock_data.dart:536-539`.

- [ ] **Step 4: Esegui e verifica che passi**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/data/coach_repository_test.dart test/ui/coach_consent_test.dart test/ui/coach_test.dart
flutter analyze
```

Atteso: `All tests passed!` (11 test nuovi/aggiornati), `flutter analyze` 0 issue.

- [ ] **Step 5: Commit**

```bash
git add lib/domain/coach_models.dart lib/data/coach/coach_repository.dart \
        lib/ui/screens/coach/coach_consent_sheet.dart lib/ui/screens/coach/coach_chat_screen.dart \
        lib/data/mock/mock_data.dart lib/data/mock/mock_providers.dart \
        test/data/coach_repository_test.dart test/ui/coach_consent_test.dart test/ui/coach_test.dart
git commit -m "$(cat <<'EOF'
feat(coach): opt-in esplicito e strato dati con disclosure DeepSeek (Cina)

Sheet di attivazione che dichiara destinatario, paese e cosa non lascia mai
il telefono; consenso persistito su coach_consent e revocabile; repository
che costruisce un payload di sole metriche whitelisted e traduce
402/403/429/502 in eccezioni tipizzate. Chiude N253.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task E10.10: `in_app_purchase` (StoreKit 2), contratto `IapStore` e catalogo prodotti

**Chiude:** — (scope nuovo fase 3 deciso dal founder: nessun difetto d'audit dedicato; i due difetti dell'area, N95 e N128, sono chiusi da E10.11 e E10.15 che poggiano su questo task)
**Files:**
- Modify: `pubspec.yaml:30-50` (blocco `dependencies`)
- Create: `lib/data/iap/iap_store.dart`
- Create: `lib/data/iap/iap_providers.dart`
- Create: `ios/Kite.storekit`
- Create: `tool/add_storekit_config.rb`
- Create: `test/support/fake_iap_store.dart`
- Test: `test/data/iap_store_test.dart`
**Interfaces:**
- Consumes: `KiteLog.w/e(String tag, String message, {Object? error, StackTrace? stackTrace})` (E0.7); analyzer stretto di E0.4 (ogni `Future` non atteso va in `unawaited`).
- Produces:
  - `abstract final class KiteProducts { static const String monthlyId = 'com.enzocorsiero.kite.pro.monthly'; static const String yearlyId = 'com.enzocorsiero.kite.pro.yearly'; static const Set<String> all = {monthlyId, yearlyId}; static const String subscriptionGroup = 'kite_pro'; }`
  - `abstract interface class IapStore { Future<bool> isAvailable(); Future<IapCatalog> queryProducts(Set<String> ids); Stream<List<PurchaseDetails>> get purchaseStream; Future<bool> buy(ProductDetails product); Future<void> restorePurchases(); Future<void> completePurchase(PurchaseDetails purchase); }`
  - `class IapCatalog { const IapCatalog({required this.products, required this.notFoundIds}); final List<ProductDetails> products; final Set<String> notFoundIds; ProductDetails? byId(String id); ProductDetails? get monthly; ProductDetails? get yearly; bool get isComplete; }`
  - `class InAppPurchaseIapStore implements IapStore { InAppPurchaseIapStore(this._iap); }`
  - `class StoreUnavailableException implements Exception { const StoreUnavailableException(this.reason); final StoreUnavailableReason reason; }` con `enum StoreUnavailableReason { unsupportedPlatform, storeDisabled, productsMissing }`
  - `final iapStoreProvider = Provider<IapStore?>(...)` (`null` fuori da iOS/macOS), `final iapCatalogProvider = FutureProvider<IapCatalog>(...)`
  - `class FakeIapStore implements IapStore` in `test/support/fake_iap_store.dart` (riusata da E10.14 e E10.15).

- [ ] **Step 1: Scrivi il test che fallisce**

`test/support/fake_iap_store.dart` (fake condivisa: nessuna rete, nessun canale di piattaforma — stessa convenzione dei fake `WeatherApi`/`ProfileApi` del repo, qui però in `test/support/` perché tre file di test la usano):

```dart
import 'dart:async';

import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:kite/data/iap/iap_store.dart';

/// Store StoreKit finto, guidato dal test: nessun canale di piattaforma,
/// nessuna rete. Le liste pubbliche registrano le chiamate così i test
/// possono asserire *cosa* è stato chiesto allo store, non solo l'esito.
class FakeIapStore implements IapStore {
  FakeIapStore({
    this.available = true,
    List<ProductDetails>? products,
    Set<String>? notFoundIds,
    this.queryError,
  })  : products = products ?? <ProductDetails>[fakeMonthly(), fakeYearly()],
        notFoundIds = notFoundIds ?? <String>{};

  bool available;
  List<ProductDetails> products;
  Set<String> notFoundIds;

  /// Se valorizzato, [queryProducts] lo rilancia (simula un errore StoreKit).
  Object? queryError;

  final StreamController<List<PurchaseDetails>> controller =
      StreamController<List<PurchaseDetails>>.broadcast();

  final List<String> boughtProductIds = <String>[];
  final List<String> completedPurchaseIds = <String>[];
  int restoreCalls = 0;
  int queryCalls = 0;

  /// Quando `false`, [buy] ritorna `false` (StoreKit ha rifiutato di aprire
  /// il foglio di pagamento) senza emettere nulla sullo stream.
  bool buySucceeds = true;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<IapCatalog> queryProducts(Set<String> ids) async {
    queryCalls++;
    final Object? err = queryError;
    if (err != null) throw err;
    return IapCatalog(
      products: <ProductDetails>[for (final ProductDetails p in products) if (ids.contains(p.id)) p],
      notFoundIds: notFoundIds,
    );
  }

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => controller.stream;

  @override
  Future<bool> buy(ProductDetails product) async {
    boughtProductIds.add(product.id);
    return buySucceeds;
  }

  @override
  Future<void> restorePurchases() async {
    restoreCalls++;
  }

  @override
  Future<void> completePurchase(PurchaseDetails purchase) async {
    completedPurchaseIds.add(purchase.purchaseID ?? purchase.productID);
  }

  void dispose() => controller.close();
}

ProductDetails fakeMonthly() => ProductDetails(
      id: 'com.enzocorsiero.kite.pro.monthly',
      title: 'Kite Pro mensile',
      description: 'Coach, trend, spot intelligence, export GPX.',
      price: '4,99 €',
      rawPrice: 4.99,
      currencyCode: 'EUR',
      currencySymbol: '€',
    );

ProductDetails fakeYearly() => ProductDetails(
      id: 'com.enzocorsiero.kite.pro.yearly',
      title: 'Kite Pro annuale',
      description: 'Coach, trend, spot intelligence, export GPX.',
      price: '34,99 €',
      rawPrice: 34.99,
      currencyCode: 'EUR',
      currencySymbol: '€',
    );

/// Transazione StoreKit 2 finta: `serverVerificationData` è il JWS che il
/// client inoltra a `verify_purchase` (in_app_purchase_storekit mette lì
/// `receiptData`, cioè la `jwsRepresentation` della transazione).
PurchaseDetails fakePurchase({
  String productId = 'com.enzocorsiero.kite.pro.yearly',
  String jws = 'header.payload.signature',
  PurchaseStatus status = PurchaseStatus.purchased,
  String purchaseId = '2000000900000001',
  bool pendingComplete = true,
}) {
  final PurchaseDetails details = PurchaseDetails(
    purchaseID: purchaseId,
    productID: productId,
    verificationData: PurchaseVerificationData(
      localVerificationData: '{}',
      serverVerificationData: jws,
      source: 'app_store',
    ),
    transactionDate: '1788000000000',
    status: status,
  );
  details.pendingCompletePurchase = pendingComplete;
  return details;
}
```

`test/data/iap_store_test.dart`:

```dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:kite/data/iap/iap_providers.dart';
import 'package:kite/data/iap/iap_store.dart';

import '../support/fake_iap_store.dart';

void main() {
  test('KiteProducts: gli id sono quelli creati in App Store Connect', () {
    expect(KiteProducts.monthlyId, 'com.enzocorsiero.kite.pro.monthly');
    expect(KiteProducts.yearlyId, 'com.enzocorsiero.kite.pro.yearly');
    expect(KiteProducts.all, {KiteProducts.monthlyId, KiteProducts.yearlyId});
  });

  test('IapCatalog espone i due piani per id e sa se è completo', () {
    final IapCatalog full = IapCatalog(
      products: <ProductDetails>[fakeMonthly(), fakeYearly()],
      notFoundIds: const <String>{},
    );
    expect(full.monthly?.id, KiteProducts.monthlyId);
    expect(full.yearly?.id, KiteProducts.yearlyId);
    expect(full.isComplete, isTrue);
    // Il prezzo NON è mai calcolato da noi: arriva già formattato e
    // localizzato da StoreKit (`ProductDetails.price`).
    expect(full.yearly?.price, '34,99 €');

    final IapCatalog partial = IapCatalog(
      products: <ProductDetails>[fakeMonthly()],
      notFoundIds: <String>{KiteProducts.yearlyId},
    );
    expect(partial.yearly, isNull);
    expect(partial.isComplete, isFalse);
  });

  test('iapCatalogProvider chiede allo store esattamente i due id', () async {
    final FakeIapStore store = FakeIapStore();
    addTearDown(store.dispose);
    final ProviderContainer container = ProviderContainer(
      overrides: [iapStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);

    final IapCatalog catalog = await container.read(iapCatalogProvider.future);
    expect(store.queryCalls, 1);
    expect(catalog.products.map((ProductDetails p) => p.id).toSet(), KiteProducts.all);
  });

  test('iapCatalogProvider: store assente → StoreUnavailableException(unsupportedPlatform)', () async {
    final ProviderContainer container = ProviderContainer(
      overrides: [iapStoreProvider.overrideWithValue(null)],
    );
    addTearDown(container.dispose);

    await expectLater(
      container.read(iapCatalogProvider.future),
      throwsA(isA<StoreUnavailableException>()
          .having((StoreUnavailableException e) => e.reason, 'reason', StoreUnavailableReason.unsupportedPlatform)),
    );
  });

  test('iapCatalogProvider: acquisti disabilitati sul device → storeDisabled', () async {
    final FakeIapStore store = FakeIapStore(available: false);
    addTearDown(store.dispose);
    final ProviderContainer container = ProviderContainer(
      overrides: [iapStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);

    await expectLater(
      container.read(iapCatalogProvider.future),
      throwsA(isA<StoreUnavailableException>()
          .having((StoreUnavailableException e) => e.reason, 'reason', StoreUnavailableReason.storeDisabled)),
    );
  });

  test('iapCatalogProvider: prodotti non trovati → productsMissing (mai prezzi inventati)', () async {
    final FakeIapStore store = FakeIapStore(
      products: <ProductDetails>[fakeMonthly()],
      notFoundIds: <String>{KiteProducts.yearlyId},
    );
    addTearDown(store.dispose);
    final ProviderContainer container = ProviderContainer(
      overrides: [iapStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);

    await expectLater(
      container.read(iapCatalogProvider.future),
      throwsA(isA<StoreUnavailableException>()
          .having((StoreUnavailableException e) => e.reason, 'reason', StoreUnavailableReason.productsMissing)),
    );
  });

  test('il file StoreKit di debug dichiara gli stessi due id e i prezzi decisi', () {
    // ios/Kite.storekit serve solo al simulatore, ma se diverge dagli id
    // del codice il test manuale mente: qui lo si tiene allineato.
    final String raw = File('ios/Kite.storekit').readAsStringSync();
    final Map<String, dynamic> conf = jsonDecode(raw) as Map<String, dynamic>;
    final List<dynamic> groups = conf['subscriptionGroups'] as List<dynamic>;
    final List<dynamic> subs = (groups.single as Map<String, dynamic>)['subscriptions'] as List<dynamic>;
    final Map<String, String> prices = {
      for (final dynamic s in subs)
        (s as Map<String, dynamic>)['productID'] as String: s['displayPrice'] as String,
    };
    expect(prices.keys.toSet(), KiteProducts.all);
    expect(prices[KiteProducts.monthlyId], '4.99');
    expect(prices[KiteProducts.yearlyId], '34.99');
  });
}
```

Aggiungi in testa a `test/data/iap_store_test.dart` gli import usati dall'ultimo test:

```dart
import 'dart:convert';
import 'dart:io';
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
flutter test test/data/iap_store_test.dart
```

Atteso: fallimento in compilazione — `Error: Couldn't resolve the package 'in_app_purchase'` e `Error: Error when reading 'lib/data/iap/iap_store.dart': No such file or directory`.

- [ ] **Step 3: Implementazione minima**

`pubspec.yaml` — nel blocco `dependencies` (dopo `image: ^4.9.1`, riga 50):

```yaml
  # IAP nativi StoreKit 2 (decisione founder: nessun intermediario tipo
  # RevenueCat). in_app_purchase 3.3.0 endorsa in_app_purchase_storekit
  # 0.4.12, che usa StoreKit 2 di default: `PurchaseDetails.
  # verificationData.serverVerificationData` è il JWS della transazione,
  # che verifichiamo noi lato Supabase (E10.12).
  in_app_purchase: ^3.3.0
  # Link Termini/Privacy dal paywall (requisito App Review 3.1.2).
  url_launcher: ^6.3.2
```

`lib/data/iap/iap_store.dart`:

```dart
/// Confine fra l'app e StoreKit. Tutto ciò che tocca `in_app_purchase` vive
/// qui dietro [IapStore], così i test (paywall compreso) girano con
/// [FakeIapStore] senza canali di piattaforma — stessa separazione che
/// `weather_providers.dart` usa fra `WeatherApi` e `SupabaseWeatherApi`.
///
/// Regola di data honesty per tutto E10: i prezzi NON esistono nel codice.
/// L'unica fonte è `ProductDetails.price`, già formattato e localizzato da
/// StoreKit per lo storefront dell'utente. Se il catalogo non arriva, il
/// paywall mostra un errore, mai una cifra.
library;

import 'package:in_app_purchase/in_app_purchase.dart';

/// Identificatori dei prodotti auto-renewable creati in App Store Connect
/// (vedi il prerequisito [UTENTE] di E10.15). Gli stessi id stanno in
/// `ios/Kite.storekit` per il test locale e nell'allowlist della Edge
/// Function `verify_purchase` (E10.12).
abstract final class KiteProducts {
  static const String monthlyId = 'com.enzocorsiero.kite.pro.monthly';
  static const String yearlyId = 'com.enzocorsiero.kite.pro.yearly';
  static const Set<String> all = <String>{monthlyId, yearlyId};

  /// Reference name del gruppo di abbonamento in App Store Connect: i due
  /// piani devono stare nello stesso gruppo, altrimenti l'utente può
  /// ritrovarsi con due abbonamenti attivi insieme.
  static const String subscriptionGroup = 'kite_pro';
}

/// Perché il catalogo non è disponibile. Nessuno di questi casi produce un
/// prezzo di ripiego: il paywall mostra lo stato corrispondente.
enum StoreUnavailableReason {
  /// Piattaforma senza StoreKit (Android di E12, test, desktop).
  unsupportedPlatform,

  /// `InAppPurchase.isAvailable()` falso: acquisti disattivati dal device
  /// (restrizioni Screen Time) o store irraggiungibile.
  storeDisabled,

  /// Lo store risponde ma non conosce uno dei due id (prodotto non ancora
  /// approvato, o bundle id sbagliato).
  productsMissing,
}

class StoreUnavailableException implements Exception {
  const StoreUnavailableException(this.reason, [this.detail]);

  final StoreUnavailableReason reason;
  final String? detail;

  @override
  String toString() => 'StoreUnavailableException(${reason.name}${detail == null ? '' : ', $detail'})';
}

/// I due piani letti dallo store, più gli id che lo store non conosce.
class IapCatalog {
  const IapCatalog({required this.products, required this.notFoundIds});

  final List<ProductDetails> products;
  final Set<String> notFoundIds;

  ProductDetails? byId(String id) {
    for (final ProductDetails p in products) {
      if (p.id == id) return p;
    }
    return null;
  }

  ProductDetails? get monthly => byId(KiteProducts.monthlyId);
  ProductDetails? get yearly => byId(KiteProducts.yearlyId);

  /// `true` solo con entrambi i piani: il paywall non mostra mai un solo
  /// prezzo lasciando intendere che l'altro esista.
  bool get isComplete => monthly != null && yearly != null;
}

/// Contratto minimo verso StoreKit: solo ciò che il paywall usa davvero.
abstract interface class IapStore {
  Future<bool> isAvailable();
  Future<IapCatalog> queryProducts(Set<String> ids);

  /// Emette ogni transazione osservata da StoreKit, comprese quelle
  /// arrivate fuori dall'app (rinnovo, "Ask to Buy" approvato, ripristino).
  Stream<List<PurchaseDetails>> get purchaseStream;

  /// `false` se StoreKit ha rifiutato di aprire il foglio di pagamento.
  Future<bool> buy(ProductDetails product);

  Future<void> restorePurchases();

  /// Da chiamare SOLO dopo aver concesso l'entitlement lato server:
  /// finché la transazione non è finita, StoreKit la ripropone a ogni
  /// avvio (è la nostra rete di sicurezza contro le verifiche perse).
  Future<void> completePurchase(PurchaseDetails purchase);
}

class InAppPurchaseIapStore implements IapStore {
  InAppPurchaseIapStore(this._iap);

  final InAppPurchase _iap;

  @override
  Future<bool> isAvailable() => _iap.isAvailable();

  @override
  Future<IapCatalog> queryProducts(Set<String> ids) async {
    final ProductDetailsResponse response = await _iap.queryProductDetails(ids);
    final IAPError? error = response.error;
    if (error != null) {
      throw StoreUnavailableException(
        StoreUnavailableReason.storeDisabled,
        '${error.code}: ${error.message}',
      );
    }
    return IapCatalog(
      products: response.productDetails,
      notFoundIds: response.notFoundIDs.toSet(),
    );
  }

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => _iap.purchaseStream;

  @override
  Future<bool> buy(ProductDetails product) =>
      _iap.buyNonConsumable(purchaseParam: PurchaseParam(productDetails: product));

  @override
  Future<void> restorePurchases() => _iap.restorePurchases();

  @override
  Future<void> completePurchase(PurchaseDetails purchase) => _iap.completePurchase(purchase);
}
```

`lib/data/iap/iap_providers.dart`:

```dart
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../../core/kite_log.dart';
import 'iap_store.dart';

/// `null` fuori da iOS/macOS: `InAppPurchase.instance` asserisce se nessuna
/// implementazione di piattaforma è registrata, quindi non va nemmeno
/// costruita (Android arriverà con E12 e la sua implementazione Play).
/// Sovrascritto nei test con [FakeIapStore].
final iapStoreProvider = Provider<IapStore?>((ref) {
  final bool supported =
      defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS;
  if (!supported) return null;
  return InAppPurchaseIapStore(InAppPurchase.instance);
});

/// Catalogo StoreKit: unica fonte dei prezzi mostrati nel paywall. Fallisce
/// (non ripiega su valori nostri) quando lo store non è utilizzabile — il
/// paywall trasforma l'errore in uno stato leggibile (E10.15).
final iapCatalogProvider = FutureProvider<IapCatalog>((ref) async {
  final IapStore? store = ref.watch(iapStoreProvider);
  if (store == null) {
    throw const StoreUnavailableException(StoreUnavailableReason.unsupportedPlatform);
  }
  if (!await store.isAvailable()) {
    throw const StoreUnavailableException(StoreUnavailableReason.storeDisabled);
  }
  final IapCatalog catalog = await store.queryProducts(KiteProducts.all);
  if (!catalog.isComplete) {
    KiteLog.e(
      'iap',
      'catalogo StoreKit incompleto: mancano ${catalog.notFoundIds.join(", ")}',
    );
    throw StoreUnavailableException(
      StoreUnavailableReason.productsMissing,
      catalog.notFoundIds.join(','),
    );
  }
  return catalog;
});
```

`ios/Kite.storekit` — configurazione StoreKit locale (serve solo al simulatore/Xcode: permette di provare acquisto, rinnovo accelerato e rimborso senza App Store Connect):

```json
{
  "identifier" : "3B7C1F2A",
  "nonRenewingSubscriptions" : [

  ],
  "products" : [

  ],
  "settings" : {
    "_askToBuyEnabled" : false,
    "_billingIssuesEnabled" : false,
    "_storefront" : "ITA",
    "_storeKitErrors" : [

    ]
  },
  "subscriptionGroups" : [
    {
      "id" : "20976431",
      "localizations" : [

      ],
      "name" : "kite_pro",
      "subscriptions" : [
        {
          "adHocOffers" : [

          ],
          "codeOffers" : [

          ],
          "displayPrice" : "4.99",
          "familyShareable" : false,
          "groupNumber" : 1,
          "internalID" : "20976432",
          "introductoryOffer" : null,
          "localizations" : [
            {
              "description" : "Coach AI, trend avanzati, spot intelligence, export GPX.",
              "displayName" : "Kite Pro mensile",
              "locale" : "it_IT"
            },
            {
              "description" : "AI coach, deep trends, spot intelligence, GPX export.",
              "displayName" : "Kite Pro monthly",
              "locale" : "en_US"
            }
          ],
          "productID" : "com.enzocorsiero.kite.pro.monthly",
          "recurringSubscriptionPeriod" : "P1M",
          "referenceName" : "Kite Pro Monthly",
          "subscriptionGroupID" : "20976431",
          "type" : "RecurringSubscription"
        },
        {
          "adHocOffers" : [

          ],
          "codeOffers" : [

          ],
          "displayPrice" : "34.99",
          "familyShareable" : false,
          "groupNumber" : 1,
          "internalID" : "20976433",
          "introductoryOffer" : null,
          "localizations" : [
            {
              "description" : "Coach AI, trend avanzati, spot intelligence, export GPX.",
              "displayName" : "Kite Pro annuale",
              "locale" : "it_IT"
            },
            {
              "description" : "AI coach, deep trends, spot intelligence, GPX export.",
              "displayName" : "Kite Pro yearly",
              "locale" : "en_US"
            }
          ],
          "productID" : "com.enzocorsiero.kite.pro.yearly",
          "recurringSubscriptionPeriod" : "P1Y",
          "referenceName" : "Kite Pro Yearly",
          "subscriptionGroupID" : "20976431",
          "type" : "RecurringSubscription"
        }
      ]
    }
  ],
  "version" : {
    "major" : 4,
    "minor" : 0
  }
}
```

Nota: nessuna `introductoryOffer` (`null`) — non esiste alcun trial, coerente con la copy decisa in E5.1. Se Xcode 26.5 aprendo il file segnala una versione di schema diversa, aprilo dall'editor StoreKit e salva: riscrive `version` senza toccare id e prezzi (il test di parità continua a passare perché controlla solo `productID`/`displayPrice`).

`tool/add_storekit_config.rb` (stesso stile di `tool/add_entitlements.rb`: xcodeproj, idempotente, eseguibile dalla root):

```ruby
#!/usr/bin/env ruby
# Registra ios/Kite.storekit nel Runner.xcodeproj e lo collega allo scheme
# Runner (LaunchAction -> StoreKitConfigurationFileReference), così
# `flutter run` sul simulatore usa lo store locale invece di StoreKit
# reale. Non tocca gli scheme di release: la configurazione StoreKit è
# ignorata dai build di distribuzione (Xcode la applica solo al Run).
# Idempotente: rieseguirlo non duplica né il file reference né l'elemento
# nello scheme.
# Uso: ruby tool/add_storekit_config.rb   (dalla root del repo)
require 'xcodeproj'
require 'rexml/document'

PROJ_PATH = 'ios/Runner.xcodeproj'
SCHEME_PATH = 'ios/Runner.xcodeproj/xcshareddata/xcschemes/Runner.xcscheme'
STOREKIT_FILE = 'Kite.storekit'

abort("#{PROJ_PATH} non trovato: eseguire dalla root del repo") unless File.directory?(PROJ_PATH)
abort("ios/#{STOREKIT_FILE} non trovato") unless File.exist?(File.join('ios', STOREKIT_FILE))
abort("#{SCHEME_PATH} non trovato") unless File.exist?(SCHEME_PATH)

proj = Xcodeproj::Project.open(PROJ_PATH)
group = proj.main_group
unless group.files.any? { |f| f.path == STOREKIT_FILE }
  group.new_file(STOREKIT_FILE)
  puts "aggiunto file reference #{STOREKIT_FILE}"
end
proj.save

doc = REXML::Document.new(File.read(SCHEME_PATH))
launch = REXML::XPath.first(doc, '//LaunchAction')
abort('LaunchAction non trovata nello scheme Runner') if launch.nil?

existing = REXML::XPath.first(launch, 'StoreKitConfigurationFileReference')
if existing
  existing.attributes['identifier'] = "../../../#{STOREKIT_FILE}"
else
  ref = REXML::Element.new('StoreKitConfigurationFileReference')
  ref.attributes['identifier'] = "../../../#{STOREKIT_FILE}"
  launch.add_element(ref)
end

formatter = REXML::Formatters::Pretty.new(3)
formatter.compact = true
out = String.new
formatter.write(doc, out)
File.write(SCHEME_PATH, "#{out}\n")
puts "scheme Runner: StoreKitConfigurationFileReference -> #{STOREKIT_FILE}"
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
flutter pub get
ruby tool/add_storekit_config.rb
flutter test test/data/iap_store_test.dart
flutter analyze
```

Atteso: `flutter pub get` risolve `in_app_purchase 3.3.0` + `in_app_purchase_storekit 0.4.12` + `url_launcher 6.3.2`; lo script stampa le due righe "aggiunto file reference"/"scheme Runner: …" (rieseguendolo, solo la seconda); 6 test verdi; `flutter analyze` 0 issue. Verifica manuale opzionale sul simulatore: `flutter run --dart-define-from-file=.env.app` e, in una schermata di debug o via `flutter run` + hot reload di un `ref.read(iapCatalogProvider.future)`, il catalogo restituisce due prodotti con `price` `4,99 €` / `34,99 €` (storefront ITA del file StoreKit).

- [ ] **Step 5: Commit**

```bash
git add pubspec.yaml pubspec.lock lib/data/iap/iap_store.dart lib/data/iap/iap_providers.dart \
        ios/Kite.storekit ios/Runner.xcodeproj/project.pbxproj \
        ios/Runner.xcodeproj/xcshareddata/xcschemes/Runner.xcscheme \
        tool/add_storekit_config.rb test/support/fake_iap_store.dart test/data/iap_store_test.dart
git commit -m "$(cat <<'EOF'
feat(iap): contratto IapStore su StoreKit 2 e catalogo prodotti Kite Pro

in_app_purchase 3.3.0 (StoreKit 2 di default) dietro l'interfaccia IapStore,
con catalogo che espone solo i prezzi letti dallo store: nessuna cifra nel
codice. File StoreKit locale + script xcodeproj per provare acquisti sul
simulatore.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task E10.11: schema `entitlements` — fonte di verità server del premium

**Chiude:** N95 (la parte server: tabella, RLS, RPC di gate e di upsert. La Edge Function di verifica è E10.12, le notifiche Apple E10.13, il client IAP E10.10/E10.14: senza questa tabella nessuno dei tre ha dove scrivere)
**Files:**
- Create: `supabase/migrations/20260910110000_entitlements.sql`
- Create: `tool/sql/smoke_entitlements.sql`
**Interfaces:**
- Consumes: `tool/db.sh psql|push` (E0.6), `public.profiles(id)` (`supabase/migrations/20260804113544_core.sql:3-12`), convenzione smoke `do $$ … exception when … then null; end $$;` (E0.2).
- Produces:
  - Tabella `public.entitlements(original_transaction_id text pk, user_id uuid not null → profiles(id) on delete cascade, product_id text not null, environment text not null check in ('Sandbox','Production'), purchased_at timestamptz not null, expires_at timestamptz, revoked_at timestamptz, auto_renew boolean, latest_transaction_id text not null, latest_signed_date timestamptz not null, updated_at timestamptz not null default now())`, RLS con la sola policy `entitlements_select_own` (nessuna scrittura dal client).
  - `public.has_premium() returns boolean` (security definer, `grant execute to authenticated`) — usata dal client e dalle RPC premium.
  - `public.has_premium_for(p_user uuid) returns boolean` (solo `service_role`) — usata dalle Edge Function `coach`/`verify_purchase`.
  - `public.upsert_entitlement(p_original_transaction_id text, p_user_id uuid, p_product_id text, p_environment text, p_purchased_at timestamptz, p_expires_at timestamptz, p_revoked_at timestamptz, p_auto_renew boolean, p_latest_transaction_id text, p_latest_signed_date timestamptz) returns public.entitlements` (solo `service_role`), idempotente e monotona su `latest_signed_date`, che solleva `entitlement_owned_by_other_user` (errcode 42501) se un altro utente prova ad appropriarsi di un abbonamento ancora vivo.
**Prerequisito [UTENTE]:** nessuno per applicare la migration. Perché la catena serva a qualcosa serve poi (E10.15) l'accordo Paid Apps firmato e i prodotti creati in App Store Connect.

> **Nota sulla versione della migration (rettifica post-review E10.2).** Il
> piano prevedeva `20260910090000_entitlements.sql`, ma quel prefisso è già
> occupato da `supabase/migrations/20260910090000_coach_body_bound_and_gc.sql`,
> pushata sul DB live. La CLI Supabase usa il prefisso come **versione** della
> migration: due file con la stessa versione fanno fallire `tool/db.sh push`, e
> con lui il deploy della Edge Function `coach`, che aspetta proprio
> `has_premium_for`. Il nuovo nome è `20260910110000_entitlements.sql`
> (`…100000` è di `20260910100000_coach_cache_claim.sql`). `DEPLOY.md` cita già
> questo nome: non rinominarlo di nuovo.


- [ ] **Step 1: Scrivi il test che fallisce**

`tool/sql/smoke_entitlements.sql` (stessa tecnica di `tool/sql/smoke_core_hardening.sql`: transazione + rollback, utenti finti dentro la transazione, `set local role` per impersonare, blocchi `do/exception` per ciò che DEVE fallire):

```sql
-- Smoke test per 20260910110000_entitlements.sql.
-- Gira come ruolo "postgres": tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_entitlements.sql

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'ent-a@smoke.test'),
  ('aaaaaaaa-0000-0000-0000-000000000002', 'ent-b@smoke.test');

-- ============================================================
-- 1. upsert_entitlement crea la riga (chiamata come service_role,
--    esattamente come farà la Edge Function).
-- ============================================================
set local role service_role;

do $$
declare
  v_row public.entitlements;
begin
  v_row := public.upsert_entitlement(
    '1000000111111111',
    'aaaaaaaa-0000-0000-0000-000000000001',
    'com.enzocorsiero.kite.pro.yearly',
    'Sandbox',
    now() - interval '1 day',
    now() + interval '364 days',
    null,
    true,
    '1000000111111111',
    now() - interval '1 day'
  );
  if v_row.user_id <> 'aaaaaaaa-0000-0000-0000-000000000001' then
    raise exception 'upsert_entitlement: user_id non salvato';
  end if;
  if v_row.expires_at is null then
    raise exception 'upsert_entitlement: expires_at non salvato';
  end if;
end $$;

-- ============================================================
-- 2. Monotonia: una notifica in ritardo (signed_date più vecchia) non
--    deve sovrascrivere lo stato più recente.
-- ============================================================
do $$
declare
  v_row public.entitlements;
begin
  -- rinnovo recente
  v_row := public.upsert_entitlement(
    '1000000111111111', 'aaaaaaaa-0000-0000-0000-000000000001',
    'com.enzocorsiero.kite.pro.yearly', 'Sandbox',
    now() - interval '1 day', now() + interval '400 days', null, true,
    '1000000111111112', now());
  if v_row.expires_at < now() + interval '390 days' then
    raise exception 'upsert_entitlement: rinnovo non applicato';
  end if;

  -- stessa riga, evento più vecchio che proverebbe a scadere l'abbonamento
  v_row := public.upsert_entitlement(
    '1000000111111111', 'aaaaaaaa-0000-0000-0000-000000000001',
    'com.enzocorsiero.kite.pro.yearly', 'Sandbox',
    now() - interval '1 day', now() - interval '1 hour', null, false,
    '1000000111111110', now() - interval '2 days');
  if v_row.expires_at < now() then
    raise exception 'upsert_entitlement: un evento vecchio ha sovrascritto lo stato recente';
  end if;
end $$;

-- ============================================================
-- 3. Un altro utente NON può appropriarsi di un abbonamento vivo.
-- ============================================================
do $$
declare
  v_row public.entitlements;
begin
  v_row := public.upsert_entitlement(
    '1000000111111111', 'aaaaaaaa-0000-0000-0000-000000000002',
    'com.enzocorsiero.kite.pro.yearly', 'Sandbox',
    now(), now() + interval '400 days', null, true,
    '1000000111111113', now());
  raise exception 'upsert_entitlement: trasferimento a un altro utente non bloccato';
exception
  when insufficient_privilege then null;  -- errcode 42501 atteso
end $$;

-- ============================================================
-- 4. has_premium(): true per il titolare, false per l'altro utente.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000001","role":"authenticated"}', true);

do $$
begin
  if not public.has_premium() then
    raise exception 'has_premium(): false per un abbonamento attivo';
  end if;
end $$;

-- Il titolare vede la propria riga...
do $$
declare v_n int;
begin
  select count(*) into v_n from public.entitlements;
  if v_n <> 1 then
    raise exception 'entitlements_select_own: il titolare vede % righe invece di 1', v_n;
  end if;
end $$;

-- ...e non può scriverci (nessuna policy insert/update/delete).
do $$
declare v_rows int;
begin
  insert into public.entitlements
    (original_transaction_id, user_id, product_id, environment, purchased_at,
     expires_at, latest_transaction_id, latest_signed_date)
  values ('9999999999', 'aaaaaaaa-0000-0000-0000-000000000001',
          'com.enzocorsiero.kite.pro.yearly', 'Production', now(),
          now() + interval '1 year', '9999999999', now());
  raise exception 'entitlements: INSERT dal client non bloccato';
exception
  when insufficient_privilege then null;
end $$;

do $$
declare v_rows int;
begin
  update public.entitlements set expires_at = now() + interval '99 years';
  get diagnostics v_rows = row_count;
  if v_rows <> 0 then
    raise exception 'entitlements: UPDATE dal client ha toccato % righe', v_rows;
  end if;
end $$;

-- L'altro utente non vede nulla e non è premium.
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}', true);
do $$
declare v_n int;
begin
  select count(*) into v_n from public.entitlements;
  if v_n <> 0 then
    raise exception 'entitlements_select_own: utente B vede % righe altrui', v_n;
  end if;
  if public.has_premium() then
    raise exception 'has_premium(): true per un utente senza abbonamento';
  end if;
end $$;

-- anon: niente lettura, niente has_premium (nessun grant).
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
do $$
declare v_n int;
begin
  select count(*) into v_n from public.entitlements;
  if v_n <> 0 then
    raise exception 'entitlements: anon vede % righe', v_n;
  end if;
end $$;

do $$
begin
  perform public.has_premium();
  raise exception 'has_premium(): eseguibile da anon';
exception
  when insufficient_privilege then null;
end $$;

-- ============================================================
-- 5. Revoca (rimborso) e scadenza tolgono il premium.
-- ============================================================
set local role service_role;
do $$
declare v_row public.entitlements;
begin
  v_row := public.upsert_entitlement(
    '1000000111111111', 'aaaaaaaa-0000-0000-0000-000000000001',
    'com.enzocorsiero.kite.pro.yearly', 'Sandbox',
    now() - interval '1 day', now() + interval '400 days', now(), false,
    '1000000111111114', now() + interval '1 second');
  if v_row.revoked_at is null then
    raise exception 'upsert_entitlement: revoked_at non salvato';
  end if;
end $$;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000001","role":"authenticated"}', true);
do $$
begin
  if public.has_premium() then
    raise exception 'has_premium(): true su un abbonamento rimborsato';
  end if;
end $$;

rollback;
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_entitlements.sql
```

Atteso: `ERROR:  relation "public.entitlements" does not exist` (o `function public.upsert_entitlement(...) does not exist`) — la tabella non esiste ancora.

- [ ] **Step 3: Implementazione minima**

`supabase/migrations/20260910110000_entitlements.sql`:

```sql
-- Fase 3 — fonte di verità server dell'abbonamento Kite Pro (N95).
--
-- Perché lato server e non solo su device: un gate scritto solo nel client
-- è aggirabile, e soprattutto un ripristino acquisti su un altro iPhone non
-- avrebbe alcuno stato da ripristinare. La riga qui è scritta SOLO dalle
-- Edge Function `verify_purchase` (JWS della transazione StoreKit 2
-- verificato con le root CA Apple) e `app_store_notifications` (App Store
-- Server Notifications V2), entrambe con service_role: dal client si legge
-- e basta.
--
-- Chiave primaria: `original_transaction_id`. È l'identificatore stabile di
-- una catena di abbonamento (resta lo stesso attraverso rinnovi, upgrade
-- mensile→annuale e ripristini), quindi una riga per abbonamento, non una
-- per transazione: `latest_transaction_id`/`latest_signed_date` dicono da
-- quale evento arriva lo stato corrente.

create table public.entitlements (
  original_transaction_id text primary key check (char_length(original_transaction_id) between 1 and 64),
  user_id uuid not null references public.profiles(id) on delete cascade,
  product_id text not null check (char_length(product_id) between 1 and 120),
  environment text not null check (environment in ('Sandbox', 'Production')),
  purchased_at timestamptz not null,
  -- null solo in teoria (un non-consumabile non scade): per gli abbonamenti
  -- è sempre valorizzato. `expires_at <= now()` = premium finito.
  expires_at timestamptz,
  -- Rimborso/revoca (REFUND, REVOKE): toglie il premium subito, a
  -- prescindere da expires_at.
  revoked_at timestamptz,
  auto_renew boolean,
  latest_transaction_id text not null,
  -- `signedDate` dell'ultimo evento Apple applicato: rende l'upsert
  -- monotono (una notifica in ritardo non riporta indietro lo stato).
  latest_signed_date timestamptz not null,
  updated_at timestamptz not null default now()
);

create index entitlements_user_idx on public.entitlements (user_id, expires_at desc);

alter table public.entitlements enable row level security;

-- Sola lettura, solo le proprie righe. Nessuna policy di scrittura: RLS
-- deny-by-default lascia insert/update/delete al solo service_role.
create policy entitlements_select_own on public.entitlements
  for select to authenticated
  using (user_id = auth.uid());

-- ============================================================
-- Gate premium
-- ============================================================
-- security definer perché serve anche quando la chiamante è un'altra
-- funzione (coach) che non ha bisogno di vedere la riga intera; niente
-- parametri, così nessun utente può interrogare lo stato di un altro.
create or replace function public.has_premium()
returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.entitlements e
    where e.user_id = auth.uid()
      and e.revoked_at is null
      and (e.expires_at is null or e.expires_at > now())
  );
$$;

revoke execute on function public.has_premium() from public, anon;
grant execute on function public.has_premium() to authenticated;

-- Versione per le Edge Function (service_role): l'utente è quello del JWT
-- che la function ha già validato.
create or replace function public.has_premium_for(p_user uuid)
returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.entitlements e
    where e.user_id = p_user
      and e.revoked_at is null
      and (e.expires_at is null or e.expires_at > now())
  );
$$;

revoke execute on function public.has_premium_for(uuid) from public, anon, authenticated;
grant execute on function public.has_premium_for(uuid) to service_role;

-- ============================================================
-- Scrittura (solo Edge Function)
-- ============================================================
create or replace function public.upsert_entitlement(
  p_original_transaction_id text,
  p_user_id uuid,
  p_product_id text,
  p_environment text,
  p_purchased_at timestamptz,
  p_expires_at timestamptz,
  p_revoked_at timestamptz,
  p_auto_renew boolean,
  p_latest_transaction_id text,
  p_latest_signed_date timestamptz
) returns public.entitlements
language plpgsql security definer set search_path = public as $$
declare
  v_row public.entitlements;
begin
  select * into v_row from public.entitlements
    where original_transaction_id = p_original_transaction_id;

  -- Un abbonamento ancora vivo appartiene all'account Kite che l'ha
  -- verificato per primo: senza questo, due account potrebbero condividere
  -- lo stesso acquisto passandosi l'Apple ID. Il trasferimento è ammesso
  -- solo quando l'abbonamento è già scaduto o revocato.
  if found
     and v_row.user_id <> p_user_id
     and v_row.revoked_at is null
     and (v_row.expires_at is null or v_row.expires_at > now()) then
    raise exception 'entitlement_owned_by_other_user' using errcode = '42501';
  end if;

  insert into public.entitlements (
    original_transaction_id, user_id, product_id, environment, purchased_at,
    expires_at, revoked_at, auto_renew, latest_transaction_id, latest_signed_date, updated_at
  ) values (
    p_original_transaction_id, p_user_id, p_product_id, p_environment, p_purchased_at,
    p_expires_at, p_revoked_at, p_auto_renew, p_latest_transaction_id, p_latest_signed_date, now()
  )
  on conflict (original_transaction_id) do update set
    user_id = excluded.user_id,
    product_id = excluded.product_id,
    environment = excluded.environment,
    purchased_at = excluded.purchased_at,
    expires_at = excluded.expires_at,
    revoked_at = excluded.revoked_at,
    auto_renew = coalesce(excluded.auto_renew, entitlements.auto_renew),
    latest_transaction_id = excluded.latest_transaction_id,
    latest_signed_date = excluded.latest_signed_date,
    updated_at = now()
  -- Monotonia: applichiamo solo eventi non più vecchi di quello già
  -- registrato (le notifiche Apple possono arrivare fuori ordine).
  where excluded.latest_signed_date >= entitlements.latest_signed_date
  returning * into v_row;

  if v_row.original_transaction_id is null then
    -- WHERE dell'ON CONFLICT falso: in tabella c'è già uno stato più
    -- recente, lo restituiamo invariato (chiamata idempotente, non errore).
    select * into v_row from public.entitlements
      where original_transaction_id = p_original_transaction_id;
  end if;

  return v_row;
end $$;

revoke execute on function public.upsert_entitlement(text, uuid, text, text, timestamptz, timestamptz, timestamptz, boolean, text, timestamptz)
  from public, anon, authenticated;
grant execute on function public.upsert_entitlement(text, uuid, text, text, timestamptz, timestamptz, timestamptz, boolean, text, timestamptz)
  to service_role;
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
# 1. prova a vuoto: la migration deve applicarsi e tornare indietro pulita
tool/db.sh psql -v ON_ERROR_STOP=1 -c 'begin' -f supabase/migrations/20260910110000_entitlements.sql -c 'rollback'
# 2. push definitivo (da qui il file non si tocca più: ogni correzione è una nuova migration)
tool/db.sh push
# 3. smoke
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_entitlements.sql
```

Atteso: (1) `ROLLBACK` senza errori; (2) `Applying migration 20260910110000_entitlements.sql... Finished supabase db push.`; (3) lo smoke arriva a `ROLLBACK` senza sollevare — nessun `raise exception` scatta, quindi: solo service_role scrive, il client legge le proprie righe, `has_premium()` segue scadenza e revoca, l'upsert è monotono e non trasferisce abbonamenti vivi.

- [ ] **Step 5: Commit**

```bash
git add supabase/migrations/20260910110000_entitlements.sql tool/sql/smoke_entitlements.sql
git commit -m "$(cat <<'EOF'
feat(db): tabella entitlements, has_premium() e upsert monotono per gli IAP

Fonte di verità server dell'abbonamento Kite Pro (N95): una riga per
original_transaction_id, scritta solo da service_role (Edge Function),
leggibile solo dal titolare. has_premium()/has_premium_for() sono il gate
usato da client e Edge Function; upsert_entitlement è idempotente, monotono
su signedDate e rifiuta il trasferimento di un abbonamento ancora attivo.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task E10.12: Edge Function `verify_purchase` — verifica della firma JWS StoreKit 2

**Chiude:** — (completa lato server ciò che E10.11 ha aperto: senza questa function la tabella `entitlements` non ha chi la scrive. Il difetto N95 è già spuntato in E10.11)
**Files:**
- Create: `supabase/functions/verify_purchase/lib.ts`
- Create: `supabase/functions/verify_purchase/index.ts`
- Create: `supabase/functions/verify_purchase/deno.json`
- Create: `tool/fetch_apple_root_certs.sh`
- Modify: `supabase/config.toml` (in coda, nuova sezione `[functions.verify_purchase]`)
- Test: `supabase/functions/verify_purchase/lib_test.ts`
**Interfaces:**
- Consumes: `public.upsert_entitlement(...)` e `public.entitlements` (E10.11); `KiteProducts.monthlyId/yearlyId` (E10.10, replicati qui come allowlist server-side — un client non può aggiungere prodotti); stile `weather/index.ts` (`jsonResponse`, service_role solo lato server, `console.error` su ogni ramo d'errore).
- Produces:
  - `POST /functions/v1/verify_purchase` con body `{"jws": "<signedTransaction>"}` e header `Authorization: Bearer <user JWT>` → `200 {"active": bool, "productId": string, "expiresAt": string|null, "environment": "Sandbox"|"Production", "originalTransactionId": string}`; `400 {"error":"bad_request"}`, `401 {"error":"auth_required"}`, `403 {"error":"invalid_transaction"|"unknown_product"}`, `409 {"error":"already_linked"}`, `502 {"error":"apple_unavailable"}`.
  - `supabase/functions/verify_purchase/lib.ts`: `KITE_PRODUCT_IDS: ReadonlySet<string>`, `interface AppleTransaction`, `interface EntitlementUpsert`, `decodeJwsPayloadUnsafe(jws: string): Record<string, unknown> | null`, `environmentFromJws(jws: string): 'Sandbox' | 'Production'`, `entitlementFromTransaction(tx: AppleTransaction, userId: string, nowMs: number): {ok: true; value: EntitlementUpsert} | {ok: false; error: string}`, `isActiveAt(e: EntitlementUpsert, nowMs: number): boolean`. Riusate da E10.13.
  - `supabase/functions/verify_purchase/apple_root_certs.ts` (generato da `tool/fetch_apple_root_certs.sh`, committato): `export const APPLE_ROOT_CERTS_B64: readonly string[]`.
**Prerequisito [UTENTE]:** nessuno per il codice e i test. Per il deploy servono i secret del progetto: `supabase secrets set APP_STORE_BUNDLE_ID=com.enzocorsiero.kite APP_STORE_ENVIRONMENT=Sandbox --project-ref $SUPABASE_PROJECT_REF` (in produzione `Production` + `APP_STORE_APP_APPLE_ID=<id numerico dell'app in App Store Connect>`, disponibile solo dopo aver creato la scheda app).

- [ ] **Step 1: Scrivi il test che fallisce**

`supabase/functions/verify_purchase/lib_test.ts` (Deno, zero rete: la verifica crittografica sta in `index.ts` con la libreria Apple, qui si testa tutta la logica che decide *cosa diventa* l'entitlement):

```ts
import { assertEquals } from 'jsr:@std/assert@1';
import {
  decodeJwsPayloadUnsafe,
  entitlementFromTransaction,
  environmentFromJws,
  isActiveAt,
  KITE_PRODUCT_IDS,
  type AppleTransaction,
} from './lib.ts';

const NOW = Date.parse('2026-09-10T12:00:00Z');

function jwsWith(payload: Record<string, unknown>): string {
  const b64url = (s: string) =>
    btoa(s).replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', '');
  return `${b64url('{"alg":"ES256"}')}.${b64url(JSON.stringify(payload))}.c2ln`;
}

function tx(overrides: Partial<AppleTransaction> = {}): AppleTransaction {
  return {
    transactionId: '2000000100000001',
    originalTransactionId: '2000000100000001',
    productId: 'com.enzocorsiero.kite.pro.yearly',
    bundleId: 'com.enzocorsiero.kite',
    environment: 'Sandbox',
    purchaseDate: Date.parse('2026-09-10T11:00:00Z'),
    expiresDate: Date.parse('2027-09-10T11:00:00Z'),
    signedDate: Date.parse('2026-09-10T11:00:01Z'),
    ...overrides,
  };
}

Deno.test('allowlist: solo i due prodotti Kite Pro', () => {
  assertEquals(
    [...KITE_PRODUCT_IDS].sort(),
    ['com.enzocorsiero.kite.pro.monthly', 'com.enzocorsiero.kite.pro.yearly'],
  );
});

Deno.test('decodeJwsPayloadUnsafe legge il payload senza verificarlo', () => {
  const payload = decodeJwsPayloadUnsafe(jwsWith({ environment: 'Sandbox', productId: 'x' }));
  assertEquals(payload?.environment, 'Sandbox');
});

Deno.test('decodeJwsPayloadUnsafe: input non JWS → null (mai throw)', () => {
  assertEquals(decodeJwsPayloadUnsafe('non-un-jws'), null);
  assertEquals(decodeJwsPayloadUnsafe('a.b'), null);
  assertEquals(decodeJwsPayloadUnsafe('a.###.c'), null);
  assertEquals(decodeJwsPayloadUnsafe(''), null);
});

Deno.test('environmentFromJws: default Production quando il claim manca o è ignoto', () => {
  assertEquals(environmentFromJws(jwsWith({ environment: 'Sandbox' })), 'Sandbox');
  assertEquals(environmentFromJws(jwsWith({ environment: 'Production' })), 'Production');
  assertEquals(environmentFromJws(jwsWith({})), 'Production');
  assertEquals(environmentFromJws('spazzatura'), 'Production');
});

Deno.test('entitlementFromTransaction: abbonamento valido → riga da scrivere', () => {
  const result = entitlementFromTransaction(tx(), 'u-1', NOW);
  assertEquals(result.ok, true);
  if (!result.ok) return;
  assertEquals(result.value.originalTransactionId, '2000000100000001');
  assertEquals(result.value.userId, 'u-1');
  assertEquals(result.value.productId, 'com.enzocorsiero.kite.pro.yearly');
  assertEquals(result.value.environment, 'Sandbox');
  assertEquals(result.value.expiresAt, '2027-09-10T11:00:00.000Z');
  assertEquals(result.value.revokedAt, null);
  assertEquals(isActiveAt(result.value, NOW), true);
});

Deno.test('entitlementFromTransaction rifiuta un prodotto fuori allowlist', () => {
  const result = entitlementFromTransaction(tx({ productId: 'com.altro.app.pro' }), 'u-1', NOW);
  assertEquals(result, { ok: false, error: 'unknown_product' });
});

Deno.test('entitlementFromTransaction rifiuta una transazione senza originalTransactionId', () => {
  const result = entitlementFromTransaction(tx({ originalTransactionId: '' }), 'u-1', NOW);
  assertEquals(result, { ok: false, error: 'invalid_transaction' });
});

Deno.test('entitlementFromTransaction: revoca (rimborso) → revokedAt valorizzato e premium spento', () => {
  const revoked = entitlementFromTransaction(
    tx({ revocationDate: Date.parse('2026-09-10T11:30:00Z'), revocationReason: 1 }),
    'u-1',
    NOW,
  );
  assertEquals(revoked.ok, true);
  if (!revoked.ok) return;
  assertEquals(revoked.value.revokedAt, '2026-09-10T11:30:00.000Z');
  assertEquals(isActiveAt(revoked.value, NOW), false);
});

Deno.test('isActiveAt: scaduto ieri → false, senza scadenza → true', () => {
  const expired = entitlementFromTransaction(
    tx({ expiresDate: Date.parse('2026-09-09T11:00:00Z') }),
    'u-1',
    NOW,
  );
  assertEquals(expired.ok, true);
  if (expired.ok) assertEquals(isActiveAt(expired.value, NOW), false);

  const lifetime = entitlementFromTransaction(tx({ expiresDate: undefined }), 'u-1', NOW);
  assertEquals(lifetime.ok, true);
  if (lifetime.ok) {
    assertEquals(lifetime.value.expiresAt, null);
    assertEquals(isActiveAt(lifetime.value, NOW), true);
  }
});

Deno.test('entitlementFromTransaction: signedDate assente → si usa purchaseDate, mai now()', () => {
  const result = entitlementFromTransaction(tx({ signedDate: undefined }), 'u-1', NOW);
  assertEquals(result.ok, true);
  if (result.ok) assertEquals(result.value.latestSignedDate, '2026-09-10T11:00:00.000Z');
});
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
deno test supabase/functions/verify_purchase/lib_test.ts
```

Atteso: `error: Module not found "file:///…/supabase/functions/verify_purchase/lib.ts"`.

- [ ] **Step 3: Implementazione minima**

`supabase/functions/verify_purchase/lib.ts`:

```ts
// Logica pura della verifica acquisti: nessun import npm, nessuna rete —
// gira sotto `deno test` in millisecondi. La verifica crittografica del JWS
// (catena di certificati Apple) sta in index.ts, che è l'unico punto in cui
// si può decidere se una transazione è autentica.

/// Allowlist server-side: il client dichiara un productId, ma è questo
/// insieme a decidere cosa vale come Kite Pro (stessi id di
/// `lib/data/iap/iap_store.dart`).
export const KITE_PRODUCT_IDS: ReadonlySet<string> = new Set([
  'com.enzocorsiero.kite.pro.monthly',
  'com.enzocorsiero.kite.pro.yearly',
]);

/// Sottoinsieme dei campi di `JWSTransactionDecodedPayload` che usiamo.
/// Le date Apple sono millisecondi dall'epoch.
export interface AppleTransaction {
  transactionId: string;
  originalTransactionId: string;
  productId: string;
  bundleId?: string;
  environment?: string;
  purchaseDate?: number;
  expiresDate?: number;
  revocationDate?: number;
  revocationReason?: number;
  signedDate?: number;
  appAccountToken?: string;
}

/// Riga pronta per `public.upsert_entitlement`.
export interface EntitlementUpsert {
  originalTransactionId: string;
  userId: string;
  productId: string;
  environment: 'Sandbox' | 'Production';
  purchasedAt: string;
  expiresAt: string | null;
  revokedAt: string | null;
  autoRenew: boolean | null;
  latestTransactionId: string;
  latestSignedDate: string;
}

/// Decodifica il payload di un JWS SENZA verificarne la firma. Serve solo a
/// scegliere quale verificatore usare (Sandbox o Production): il risultato
/// non entra mai in una decisione di entitlement, che nasce esclusivamente
/// dal payload restituito da `verifyAndDecodeTransaction`.
export function decodeJwsPayloadUnsafe(jws: string): Record<string, unknown> | null {
  const parts = jws.split('.');
  if (parts.length !== 3) return null;
  try {
    const b64 = parts[1].replaceAll('-', '+').replaceAll('_', '/');
    const padded = b64 + '='.repeat((4 - (b64.length % 4)) % 4);
    const json = atob(padded);
    const parsed: unknown = JSON.parse(json);
    if (typeof parsed !== 'object' || parsed === null) return null;
    return parsed as Record<string, unknown>;
  } catch {
    // Input arbitrario dal client: qualunque forma non-JWS finisce qui.
    return null;
  }
}

export function environmentFromJws(jws: string): 'Sandbox' | 'Production' {
  const payload = decodeJwsPayloadUnsafe(jws);
  // Default Production: un JWS illeggibile viene comunque verificato, e la
  // verifica fallirà. Mai "fidarsi" del sandbox per default.
  return payload?.environment === 'Sandbox' ? 'Sandbox' : 'Production';
}

function iso(ms: number | undefined): string | null {
  if (typeof ms !== 'number' || !Number.isFinite(ms)) return null;
  return new Date(ms).toISOString();
}

export function entitlementFromTransaction(
  tx: AppleTransaction,
  userId: string,
  nowMs: number,
): { ok: true; value: EntitlementUpsert } | { ok: false; error: string } {
  if (!tx.originalTransactionId || !tx.transactionId) {
    return { ok: false, error: 'invalid_transaction' };
  }
  if (!KITE_PRODUCT_IDS.has(tx.productId)) {
    return { ok: false, error: 'unknown_product' };
  }
  const purchasedAt = iso(tx.purchaseDate);
  if (purchasedAt === null) {
    return { ok: false, error: 'invalid_transaction' };
  }
  return {
    ok: true,
    value: {
      originalTransactionId: tx.originalTransactionId,
      userId,
      productId: tx.productId,
      environment: tx.environment === 'Sandbox' ? 'Sandbox' : 'Production',
      purchasedAt,
      expiresAt: iso(tx.expiresDate),
      revokedAt: iso(tx.revocationDate),
      // Lo stato di auto-rinnovo sta nel renewalInfo, non nella
      // transazione: qui resta null e lo aggiorna E10.13 dalle notifiche.
      autoRenew: null,
      latestTransactionId: tx.transactionId,
      // Mai `now()`: la monotonia dell'upsert deve basarsi sull'orologio di
      // Apple, altrimenti una richiesta ritardata sembrerebbe la più recente.
      latestSignedDate: iso(tx.signedDate) ?? purchasedAt,
    },
  };
}

export function isActiveAt(e: EntitlementUpsert, nowMs: number): boolean {
  if (e.revokedAt !== null) return false;
  if (e.expiresAt === null) return true;
  return Date.parse(e.expiresAt) > nowMs;
}
```

`supabase/functions/verify_purchase/deno.json` (fissa la versione della libreria Apple per tutte le function che la usano):

```json
{
  "imports": {
    "@apple/app-store-server-library": "npm:@apple/app-store-server-library@3.1.0",
    "@supabase/supabase-js": "jsr:@supabase/supabase-js@2"
  }
}
```

`supabase/functions/verify_purchase/index.ts`:

```ts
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
  type JWSTransactionDecodedPayload,
} from '@apple/app-store-server-library';
import { APPLE_ROOT_CERTS_B64 } from './apple_root_certs.ts';
import {
  entitlementFromTransaction,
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
  if (!supabaseUrl || !serviceRoleKey || !anonKey || !bundleId) {
    console.error('verify_purchase: env mancanti');
    return jsonResponse({ error: 'server misconfigured' }, 500);
  }
  const appAppleId = appAppleIdRaw ? Number(appAppleIdRaw) : undefined;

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

  const environment = environmentFromJws(jws);
  let decoded: JWSTransactionDecodedPayload;
  try {
    decoded = await verifierFor(environment, bundleId, appAppleId).verifyAndDecodeTransaction(jws);
  } catch (e) {
    // Firma non valida, catena non riconducibile alle root Apple, bundle id
    // diverso, ambiente sbagliato: tutto qui dentro. Nessun entitlement.
    console.error('verify_purchase: JWS rifiutato', { environment, error: String(e) });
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
```

`tool/fetch_apple_root_certs.sh` (genera il modulo committato con le root CA pubbliche di Apple — mai scritte a mano):

```bash
#!/usr/bin/env bash
# Scarica le root CA pubbliche Apple e genera
# supabase/functions/verify_purchase/apple_root_certs.ts (base64 del DER),
# usato da SignedDataVerifier per validare la catena dei JWS StoreKit.
# Rieseguirlo è idempotente: se Apple non cambia i certificati, il file
# generato è identico (git diff vuoto).
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
out="$repo_root/supabase/functions/verify_purchase/apple_root_certs.ts"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

urls=(
  "https://www.apple.com/certificateauthority/AppleRootCA-G3.cer"
  "https://www.apple.com/certificateauthority/AppleRootCA-G2.cer"
)

{
  echo "// GENERATO da tool/fetch_apple_root_certs.sh — non modificare a mano."
  echo "// Root CA pubbliche Apple (DER in base64) usate da SignedDataVerifier"
  echo "// per verificare la catena dei JWS StoreKit 2 / App Store Server."
  echo "export const APPLE_ROOT_CERTS_B64: readonly string[] = ["
  for url in "${urls[@]}"; do
    file="$tmp/$(basename "$url")"
    curl -fsSL "$url" -o "$file"
    # Un DER X.509 inizia sempre con SEQUENCE lungo: 0x30 0x82.
    if [[ "$(head -c 2 "$file" | xxd -p)" != 3082* ]]; then
      echo "tool/fetch_apple_root_certs.sh: $url non è un certificato DER" >&2
      exit 1
    fi
    echo "  // $url"
    echo "  // sha256: $(shasum -a 256 "$file" | cut -d' ' -f1)"
    echo "  '$(base64 < "$file" | tr -d '\n')',"
  done
  echo "];"
} > "$out"

echo "scritto $out"
```

`supabase/config.toml` — in coda al file:

```toml
# Edge Function di verifica acquisti (E10.12): il client la chiama con la
# propria sessione, l'utente esce dal JWT. verify_jwt esplicito perché qui
# non c'è alcun percorso anonimo legittimo.
[functions.verify_purchase]
verify_jwt = true
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
chmod +x tool/fetch_apple_root_certs.sh
tool/fetch_apple_root_certs.sh
deno test supabase/functions/verify_purchase/lib_test.ts
deno check supabase/functions/verify_purchase/index.ts
supabase functions deploy verify_purchase --project-ref $SUPABASE_PROJECT_REF
```

Atteso: lo script stampa `scritto …/apple_root_certs.ts` (due certificati, ~1,2 KB di base64 ciascuno); `deno test` 10 test verdi; `deno check` senza errori (scarica `npm:@apple/app-store-server-library@3.1.0` e le sue dipendenze node); il deploy termina con `Deployed Functions on project`. Verifica end-to-end (dopo E10.14, con un acquisto sandbox reale): un `curl -X POST "$SUPABASE_URL/functions/v1/verify_purchase" -H "Authorization: Bearer <jwt utente>" -d '{"jws":"non-un-jws-valido"}'` deve rispondere `403 {"error":"invalid_transaction"}` — se rispondesse 200 la verifica non sta verificando nulla.

- [ ] **Step 5: Commit**

```bash
git add supabase/functions/verify_purchase/lib.ts supabase/functions/verify_purchase/index.ts \
        supabase/functions/verify_purchase/lib_test.ts supabase/functions/verify_purchase/deno.json \
        supabase/functions/verify_purchase/apple_root_certs.ts \
        tool/fetch_apple_root_certs.sh supabase/config.toml
git commit -m "$(cat <<'EOF'
feat(functions): verify_purchase — verifica JWS StoreKit 2 lato server

Il client inoltra il signedTransaction di StoreKit 2; la function ne
verifica la firma contro le root CA Apple (@apple/app-store-server-library,
nessun intermediario di terze parti), controlla bundle id e allowlist
prodotti, e scrive l'entitlement con service_role. L'utente arriva dal JWT
Supabase, mai dal body; la logica di mappatura è pura e testata con deno.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task E10.4: Coach reale — insight dal backend, stati onesti, badge PRO solo con entitlement

**Chiude:** N175
**Files:**
- Create: `lib/data/coach/coach_providers.dart`
- Modify: `lib/ui/screens/coach/coach_screen.dart:1-692` (riscrittura completa del file)
- Modify: `lib/ui/screens/coach/coach_chat_screen.dart:1-183` (doc, import, stato e `build`; da riga 187 in giù restano `_Header`, `_MessageBubble`, `_SuggestedChips`, `_InputBar` con le sole modifiche indicate), `:312-387` (`_FoilTimeChart` eliminato)
- Modify: `lib/data/mock/mock_data.dart:348-539` (blocco `── 8.1/8.2 Coach ──` eliminato per intero), `lib/data/mock/mock_providers.dart:70-92` (blocco `── 8.1/8.2 Coach ──` eliminato per intero)
- Test: `test/data/coach_providers_test.dart` (nuovo), `test/ui/coach_test.dart:1-226` (riscrittura completa)
**Interfaces:**
- Consumes: da **E10.3** `CoachApi` (`Future<Map<String, dynamic>> invokeCoach(Map<String, dynamic>)`, `Future<Map<String, dynamic>?> fetchConsent(String)`, `Future<void> writeConsent({required String userId, required bool granted})`), `CoachRepository(CoachApi api)` con `insights({required List<SessionListItem> sessions, required Sport sport, required String level, DateTime? now, int days = 30})`, `answer({required String question, required List<SessionListItem> sessions, required Sport sport, required String level, DateTime? now})`, `hasConsent(String)`; `coachApiProvider` (`Provider<CoachApi?>`), `coachRepositoryProvider` (`Provider<CoachRepository?>`), `coachConsentProvider` (`FutureProvider.autoDispose<bool>`), `showCoachConsentSheet(BuildContext, WidgetRef)`, `kCoachMinSessions = 3`, `kCoachDisclosureShort`, `CoachPremiumRequiredException`/`CoachConsentRequiredException`/`CoachQuotaExceededException`/`CoachUnavailableException`; da `lib/domain/coach_models.dart` `CoachInsightKind`, `CoachInsight`, `CoachResult`. Da **E10.10+** `premiumEntitlementProvider` da `lib/data/iap/iap_providers.dart` (il file che E10.10 già crea): `FutureProvider<bool>`, `false` per anonimo/offline, alimentato dalla RPC `public.has_premium()` di E10.11. Due possibili punti d'attrito, entrambi risolvibili in una riga: se i task IAP lo esporranno come `StreamProvider<bool>` il codice qui sotto compila lo stesso (`.valueOrNull` esiste su entrambi); se lo metteranno in un altro file, cambia solo l'`import` in `coach_providers.dart` e in `test/ui/coach_test.dart`. Inoltre: `sessionsStreamProvider`/`SessionListItem` (`lib/data/session_providers.dart:27,82`), `preferencesProvider` (`lib/data/providers.dart:97`), `authUserProvider` (`lib/data/remote/supabase_providers.dart:37`), `ensureSignedIn` (`lib/ui/foundation/widgets/login_sheet.dart:38`), `KiteLog.w` (`lib/core/kite_log.dart`, E0.7), `KiteRoutes.paywall`/`KiteRoutes.coachChat` (`lib/ui/shell/router.dart:44,48`).
- Produces: `lib/data/coach/coach_providers.dart` → `enum CoachGate { offline, signedOut, notPremium, noConsent, notEnoughSessions, ready }`; funzioni pure `CoachGate coachGateFor({required bool online, required bool signedIn, required bool premium, required bool consent, required int recentSessionCount})`, `Sport coachSportFor(String? sportPref, List<SessionListItem> recent)`, `String coachLevelFor(String? levelPref)`, `List<SessionListItem> coachRecentSessions(List<SessionListItem> all, {required DateTime now, int days = 30})`; provider `coachRecentSessionsProvider` (`Provider<List<SessionListItem>>`), `coachSessionCountProvider` (`Provider<int>`), `coachGateProvider` (`Provider<CoachGate>`), `coachInsightsProvider` (`FutureProvider.autoDispose<CoachResult>`), `coachAnswerAction(WidgetRef ref, String question)` (`Future<CoachInsight>`). `CoachScreen`/`CoachChatScreen` restano con lo stesso nome e costruttore (`router.dart` non cambia).

- [ ] **Step 1: Scrivi il test che fallisce**

Crea `test/data/coach_providers_test.dart` (logica pura del gate, nessun widget, nessuna rete):

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/coach/coach_providers.dart';
import 'package:kite/data/session_providers.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/metrics/speed_stats.dart';

SessionListItem _s(String id, DateTime startedAt, Sport sport) => SessionListItem(
  id: id,
  sport: sport,
  startedAt: startedAt,
  durationS: 3600,
  spotName: 'Lo Stagnone',
  metrics: const SessionMetrics(
    speed: SpeedStats(maxSpeedMs: 10, avgMovingSpeedMs: 6, distanceM: 8000, movingTimeS: 3000),
    jumps: [],
    maneuvers: [],
    foil: null,
    issues: [],
  ),
  visibility: 'private',
  syncStatus: 'local',
  publishedAt: null,
);

void main() {
  final DateTime now = DateTime(2026, 9, 5, 12);

  group('coachGateFor — ordine dei gate (il primo che blocca vince)', () {
    test('offline vince su tutto', () {
      expect(
        coachGateFor(online: false, signedIn: true, premium: true, consent: true, recentSessionCount: 10),
        CoachGate.offline,
      );
    });

    test('sloggato prima di premium', () {
      expect(
        coachGateFor(online: true, signedIn: false, premium: false, consent: false, recentSessionCount: 10),
        CoachGate.signedOut,
      );
    });

    test('senza entitlement premium', () {
      expect(
        coachGateFor(online: true, signedIn: true, premium: false, consent: true, recentSessionCount: 10),
        CoachGate.notPremium,
      );
    });

    test('senza consenso esplicito', () {
      expect(
        coachGateFor(online: true, signedIn: true, premium: true, consent: false, recentSessionCount: 10),
        CoachGate.noConsent,
      );
    });

    test('sotto la soglia minima di sessioni', () {
      expect(
        coachGateFor(online: true, signedIn: true, premium: true, consent: true, recentSessionCount: kCoachMinSessions - 1),
        CoachGate.notEnoughSessions,
      );
    });

    test('esattamente alla soglia: pronto', () {
      expect(
        coachGateFor(online: true, signedIn: true, premium: true, consent: true, recentSessionCount: kCoachMinSessions),
        CoachGate.ready,
      );
    });
  });

  group('coachRecentSessions', () {
    test('tiene solo le sessioni dentro la finestra di 30 giorni', () {
      final List<SessionListItem> all = [
        _s('a', now.subtract(const Duration(days: 1)), Sport.wing),
        _s('b', now.subtract(const Duration(days: 29, hours: 23)), Sport.wing),
        _s('c', now.subtract(const Duration(days: 31)), Sport.kite),
      ];
      final List<SessionListItem> recent = coachRecentSessions(all, now: now);
      expect(recent.map((s) => s.id), ['a', 'b']);
    });
  });

  group('coachSportFor', () {
    test("'wing'/'kite' vincono sul contenuto delle sessioni", () {
      expect(coachSportFor('kite', [_s('a', now, Sport.wing)]), Sport.kite);
      expect(coachSportFor('wing', [_s('a', now, Sport.kite)]), Sport.wing);
    });

    test("'both' segue lo sport della sessione più recente", () {
      expect(
        coachSportFor('both', [_s('a', now, Sport.kite), _s('b', now.subtract(const Duration(days: 3)), Sport.wing)]),
        Sport.kite,
      );
    });

    test('pref assente e nessuna sessione: wing (default onboarding 1.1)', () {
      expect(coachSportFor(null, const []), Sport.wing);
    });
  });

  group('coachLevelFor', () {
    test('accetta solo i tre livelli del DB, altrimenti intermediate', () {
      expect(coachLevelFor('learning'), 'learning');
      expect(coachLevelFor('advanced'), 'advanced');
      expect(coachLevelFor(null), 'intermediate');
      expect(coachLevelFor('pro'), 'intermediate');
    });
  });
}
```

Riscrivi `test/ui/coach_test.dart` per intero:

```dart
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/coach/coach_providers.dart';
import 'package:kite/data/coach/coach_repository.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/iap/iap_providers.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/data/remote/auth_repository.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/domain/session_summary.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/metrics/speed_stats.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/screens/coach/coach_chat_screen.dart';
import 'package:kite/ui/screens/coach/coach_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// [CoachApi] finta: nessuna rete, nessun `SupabaseClient`. Registra le
/// richieste così i test possono asserire *cosa* è stato mandato al server
/// (livello, sport, conteggio metriche), non solo il risultato a schermo —
/// stessa tecnica dei fake `SpotApi`/`WeatherApi` di `spot_test.dart`.
class _FakeCoachApi implements CoachApi {
  _FakeCoachApi({this.consentGranted = true, this.body, this.error});

  final bool consentGranted;
  final Map<String, dynamic>? body;
  final Object? error;
  final List<Map<String, dynamic>> requests = [];

  @override
  Future<Map<String, dynamic>> invokeCoach(Map<String, dynamic> body) async {
    requests.add(body);
    final Object? err = error;
    if (err != null) throw err;
    return this.body ??
        {
          'cached': false,
          'model': 'deepseek-chat',
          'createdAt': '2026-09-05T10:00:00.000Z',
          'insights': [
            {'kind': 'pattern', 'headline': 'Atterri più duro in toeside', 'body': 'Corpo del pattern.'},
            {'kind': 'progression', 'headline': 'Foil time in crescita', 'body': 'Corpo della progressione.'},
          ],
        };
  }

  @override
  Future<Map<String, dynamic>?> fetchConsent(String userId) async =>
      consentGranted ? {'user_id': userId, 'opted_in_at': '2026-09-01T10:00:00.000Z', 'revoked_at': null} : null;

  @override
  Future<void> writeConsent({required String userId, required bool granted}) async {}
}

class _FakeAuthClient implements AuthClient {
  _FakeAuthClient(this._user);

  final User? _user;

  @override
  User? get currentUser => _user;

  @override
  Stream<AuthState> get onAuthStateChange {
    final User? user = _user;
    if (user == null) return Stream.value(AuthState(AuthChangeEvent.signedOut, null));
    return Stream.value(
      AuthState(AuthChangeEvent.signedIn, Session(accessToken: 't', tokenType: 'bearer', user: user)),
    );
  }

  @override
  Future<AuthResponse> signInWithIdToken({
    required OAuthProvider provider,
    required String idToken,
    String? nonce,
  }) => throw UnimplementedError('non esercitato da questi test');

  @override
  Future<void> signOut() async {}
}

User _user(String id) => User(
  id: id,
  appMetadata: const {},
  userMetadata: const {},
  aud: 'authenticated',
  createdAt: '2026-09-01T00:00:00.000Z',
);

Future<KitePreferences> _prefs({String sport = 'wing', String level = 'advanced'}) async {
  SharedPreferences.setMockInitialValues({'pref_sport': sport, 'pref_level': level});
  return KitePreferences(await SharedPreferences.getInstance());
}

Future<void> _seed(KiteDb db, int count) async {
  final DateTime now = DateTime.now();
  for (var i = 0; i < count; i++) {
    await db.sessionDao.insertFullSession(
      summary: SessionSummary(
        id: 'coach-s$i',
        sport: Sport.wing,
        startedAt: now.subtract(Duration(days: i + 1)),
        durationS: 3600,
      ),
      metrics: const SessionMetrics(
        speed: SpeedStats(maxSpeedMs: 11, avgMovingSpeedMs: 6, distanceM: 9000, movingTimeS: 3000),
        jumps: [],
        maneuvers: [],
        foil: null,
        issues: [],
      ),
      cleanedTrack: const [],
      spotName: 'Lo Stagnone',
    );
  }
}

Widget _wrap(
  Widget child, {
  required KiteDb db,
  required KitePreferences prefs,
  CoachApi? api,
  bool signedIn = true,
  bool premium = true,
}) {
  return ProviderScope(
    overrides: [
      kiteDbProvider.overrideWithValue(db),
      preferencesProvider.overrideWithValue(prefs),
      authRepositoryProvider.overrideWithValue(
        AuthRepository.withAuthClient(_FakeAuthClient(signedIn ? _user('u1') : null)),
      ),
      premiumEntitlementProvider.overrideWith((ref) async => premium),
      coachApiProvider.overrideWithValue(api),
    ],
    child: MaterialApp(theme: kiteDarkTheme, home: child),
  );
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

void main() {
  late KiteDb db;

  setUp(() => db = KiteDb(NativeDatabase.memory()));
  tearDown(() async => db.close());

  group('CoachScreen — stati di gate (nessun dato inventato)', () {
    testWidgets('offline (nessuna CoachApi): messaggio, nessun insight, nessun badge PRO', (tester) async {
      final KitePreferences prefs = await _prefs();
      await _seed(db, 5);
      await tester.pumpWidget(_wrap(const CoachScreen(), db: db, prefs: prefs, api: null));
      await tester.pumpAndSettle();

      expect(find.text('Il Coach ha bisogno di una connessione.'), findsOneWidget);
      expect(find.text('PRO'), findsNothing);
      expect(find.textContaining('ANTEPRIMA'), findsNothing);
      expect(find.textContaining('14 SESSIONI'), findsNothing);
      await _settle(tester);
    });

    testWidgets('senza entitlement: card Kite Pro, nessun badge PRO, nessun insight', (tester) async {
      final KitePreferences prefs = await _prefs();
      await _seed(db, 5);
      await tester.pumpWidget(
        _wrap(const CoachScreen(), db: db, prefs: prefs, api: _FakeCoachApi(), premium: false),
      );
      await tester.pumpAndSettle();

      expect(find.text('Il Coach è parte di Kite Pro.'), findsOneWidget);
      expect(find.text('SCOPRI KITE PRO'), findsOneWidget);
      expect(find.text('PRO'), findsNothing);
      expect(find.text('Atterri più duro in toeside'), findsNothing);
      await _settle(tester);
    });

    testWidgets('senza consenso: invito ad attivare, nessuna chiamata al backend', (tester) async {
      final KitePreferences prefs = await _prefs();
      await _seed(db, 5);
      final _FakeCoachApi api = _FakeCoachApi(consentGranted: false);
      await tester.pumpWidget(_wrap(const CoachScreen(), db: db, prefs: prefs, api: api));
      await tester.pumpAndSettle();

      expect(find.text('ATTIVA IL COACH'), findsOneWidget);
      expect(api.requests, isEmpty);
      await _settle(tester);
    });

    testWidgets('meno di 3 sessioni: dice quante ne servono e quante ce ne sono', (tester) async {
      final KitePreferences prefs = await _prefs();
      await _seed(db, 2);
      final _FakeCoachApi api = _FakeCoachApi();
      await tester.pumpWidget(_wrap(const CoachScreen(), db: db, prefs: prefs, api: api));
      await tester.pumpAndSettle();

      expect(find.text('Servono almeno 3 sessioni negli ultimi 30 giorni. Ne hai 2.'), findsOneWidget);
      expect(api.requests, isEmpty);
      await _settle(tester);
    });
  });

  group('CoachScreen — insight reali', () {
    testWidgets('rende gli insight del backend, il badge PRO e il conteggio reale', (tester) async {
      final KitePreferences prefs = await _prefs();
      await _seed(db, 4);
      final _FakeCoachApi api = _FakeCoachApi();
      await tester.pumpWidget(_wrap(const CoachScreen(), db: db, prefs: prefs, api: api));
      await tester.pumpAndSettle();

      expect(find.text('2 INSIGHT · 4 SESSIONI (30 GIORNI)'), findsOneWidget);
      expect(find.text('PRO'), findsOneWidget);
      expect(find.text('Atterri più duro in toeside'), findsOneWidget);
      expect(find.text('Corpo del pattern.'), findsOneWidget);
      expect(find.text('PATTERN RILEVATO'), findsOneWidget);
      expect(find.text('PROGRESSIONE · 30 GIORNI'), findsOneWidget);

      // Nessuna affordance morta ereditata dal mock.
      expect(find.textContaining('SEE THE'), findsNothing);
      expect(find.text('DISMISS'), findsNothing);
      await _settle(tester);
    });

    testWidgets('la richiesta porta livello e sport reali dalle preferenze', (tester) async {
      final KitePreferences prefs = await _prefs(sport: 'kite', level: 'learning');
      await _seed(db, 4);
      final _FakeCoachApi api = _FakeCoachApi();
      await tester.pumpWidget(_wrap(const CoachScreen(), db: db, prefs: prefs, api: api));
      await tester.pumpAndSettle();

      expect(api.requests, hasLength(1));
      expect(api.requests.single['level'], 'learning');
      expect(api.requests.single['sport'], 'kite');
      expect(api.requests.single['scope'], 'period');
      await _settle(tester);
    });

    testWidgets('nessun insight: empty state, mai un insight inventato', (tester) async {
      final KitePreferences prefs = await _prefs();
      await _seed(db, 4);
      final _FakeCoachApi api = _FakeCoachApi(
        body: {
          'cached': false,
          'model': 'deepseek-chat',
          'createdAt': '2026-09-05T10:00:00.000Z',
          'insights': <Map<String, dynamic>>[],
        },
      );
      await tester.pumpWidget(_wrap(const CoachScreen(), db: db, prefs: prefs, api: api));
      await tester.pumpAndSettle();

      expect(find.text('Nessun insight per gli ultimi 30 giorni.'), findsOneWidget);
      await _settle(tester);
    });

    testWidgets('errore upstream: stato d\'errore con RIPROVA, nessun contenuto finto', (tester) async {
      final KitePreferences prefs = await _prefs();
      await _seed(db, 4);
      final _FakeCoachApi api = _FakeCoachApi(error: const CoachUnavailableException('upstream'));
      await tester.pumpWidget(_wrap(const CoachScreen(), db: db, prefs: prefs, api: api));
      await tester.pumpAndSettle();

      expect(find.text('Il Coach non risponde. Riprova tra poco.'), findsOneWidget);
      expect(find.text('RIPROVA'), findsOneWidget);
      await _settle(tester);
    });

    testWidgets('quota esaurita: messaggio dedicato', (tester) async {
      final KitePreferences prefs = await _prefs();
      await _seed(db, 4);
      final _FakeCoachApi api = _FakeCoachApi(error: const CoachQuotaExceededException());
      await tester.pumpWidget(_wrap(const CoachScreen(), db: db, prefs: prefs, api: api));
      await tester.pumpAndSettle();

      expect(find.text('Hai raggiunto il limite di richieste di oggi.'), findsOneWidget);
      await _settle(tester);
    });
  });

  group('CoachChatScreen — risposte reali', () {
    testWidgets('parte vuota, senza messaggi di esempio e senza banner ANTEPRIMA', (tester) async {
      final KitePreferences prefs = await _prefs();
      await _seed(db, 4);
      await tester.pumpWidget(
        _wrap(const CoachChatScreen(), db: db, prefs: prefs, api: _FakeCoachApi()),
      );
      await tester.pumpAndSettle();

      expect(find.text('LEGGE LE TUE ULTIME 4 SESSIONI'), findsOneWidget);
      expect(find.textContaining('ANTEPRIMA'), findsNothing);
      expect(find.textContaining('Perché ieri il foil time'), findsNothing);
      expect(find.text('Chiedi qualcosa sulle tue sessioni.'), findsOneWidget);
      await _settle(tester);
    });

    testWidgets('inviando una domanda arriva la risposta del backend, mai "arrivo in fase 3"', (tester) async {
      final KitePreferences prefs = await _prefs();
      await _seed(db, 4);
      final _FakeCoachApi api = _FakeCoachApi(
        body: {
          'cached': false,
          'model': 'deepseek-chat',
          'createdAt': '2026-09-05T10:00:00.000Z',
          'insights': [
            {'kind': 'answer', 'headline': 'Il vento è calato', 'body': 'Da 24 a 17 nodi nell\'ultima mezz\'ora.'},
          ],
        },
      );
      await tester.pumpWidget(
        _wrap(const CoachChatScreen(), db: db, prefs: prefs, api: api),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Perché il foil time è calato?');
      await tester.tap(find.byKey(const Key('coachChatSendButton')));
      await tester.pumpAndSettle();

      expect(find.text('Perché il foil time è calato?'), findsOneWidget);
      expect(find.text('Da 24 a 17 nodi nell\'ultima mezz\'ora.'), findsOneWidget);
      expect(find.textContaining('arrivo in fase 3'), findsNothing);
      expect(api.requests.single['scope'], 'chat');
      expect(api.requests.single['question'], 'Perché il foil time è calato?');
      await _settle(tester);
    });

    testWidgets('errore di rete: bolla d\'errore, la domanda resta visibile', (tester) async {
      final KitePreferences prefs = await _prefs();
      await _seed(db, 4);
      final _FakeCoachApi api = _FakeCoachApi(error: const CoachUnavailableException('upstream'));
      await tester.pumpWidget(
        _wrap(const CoachChatScreen(), db: db, prefs: prefs, api: api),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Domanda');
      await tester.tap(find.byKey(const Key('coachChatSendButton')));
      await tester.pumpAndSettle();

      expect(find.text('Domanda'), findsOneWidget);
      expect(find.text('Il Coach non risponde. Riprova tra poco.'), findsOneWidget);
      await _settle(tester);
    });
  });
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/data/coach_providers_test.dart test/ui/coach_test.dart` → fallisce in compilazione: `Error: Couldn't resolve the package 'kite/data/coach/coach_providers.dart'` e, in `coach_test.dart`, `Error: Undefined name 'coachApiProvider'`/`'premiumEntitlementProvider'` finché E10.3 ed E10.10+ non sono stati eseguiti (sono prerequisiti dichiarati); con quelli in casa, fallisce su `Undefined name 'coachGateFor'` e su `Found 0 widgets with text "2 INSIGHT · 4 SESSIONI (30 GIORNI)"`.

- [ ] **Step 3: Implementazione minima**

Crea `lib/data/coach/coach_providers.dart`:

```dart
/// Gate e provider di schermata del Coach (E10.4). La logica di rete sta in
/// `coach_repository.dart` (E10.3), qui vive solo la decisione "che cosa può
/// vedere questo utente adesso" — pura e testabile senza widget — più i
/// provider che le schermate 8.1/8.2 consumano.
///
/// Nessun dato inventato: il conteggio sessioni viene da
/// `sessionsStreamProvider`, il livello/sport dalle preferenze reali, gli
/// insight dalla Edge Function. Se manca un ingrediente si mostra lo stato
/// corrispondente, mai un contenuto di esempio.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/coach_models.dart';
import '../../domain/sport.dart';
import '../iap/iap_providers.dart';
import '../providers.dart';
import '../remote/supabase_providers.dart';
import '../session_providers.dart';
import 'coach_repository.dart';

/// Ordine di valutazione: il primo gate che blocca vince. È l'ordine in cui
/// l'utente può *agire*: senza rete non serve parlare di abbonamento, senza
/// login non esiste un entitlement da leggere, e così via.
enum CoachGate { offline, signedOut, notPremium, noConsent, notEnoughSessions, ready }

CoachGate coachGateFor({
  required bool online,
  required bool signedIn,
  required bool premium,
  required bool consent,
  required int recentSessionCount,
}) {
  if (!online) return CoachGate.offline;
  if (!signedIn) return CoachGate.signedOut;
  if (!premium) return CoachGate.notPremium;
  if (!consent) return CoachGate.noConsent;
  if (recentSessionCount < kCoachMinSessions) return CoachGate.notEnoughSessions;
  return CoachGate.ready;
}

/// Finestra di analisi: le sessioni degli ultimi [days] giorni, nell'ordine
/// (decrescente) in cui arrivano dal DAO.
List<SessionListItem> coachRecentSessions(
  List<SessionListItem> all, {
  required DateTime now,
  int days = 30,
}) {
  final DateTime cutoff = now.subtract(Duration(days: days));
  return all.where((s) => !s.startedAt.isBefore(cutoff)).toList();
}

/// `'both'` non è uno sport per il prompt (il DB accetta solo `kite`/`wing`):
/// si usa lo sport della sessione più recente, e in assenza di sessioni il
/// default dichiarato dall'onboarding 1.1 (wing).
Sport coachSportFor(String? sportPref, List<SessionListItem> recent) {
  switch (sportPref) {
    case 'kite':
      return Sport.kite;
    case 'wing':
      return Sport.wing;
    default:
      if (recent.isEmpty) return Sport.wing;
      SessionListItem latest = recent.first;
      for (final SessionListItem s in recent) {
        if (s.startedAt.isAfter(latest.startedAt)) latest = s;
      }
      return latest.sport;
  }
}

/// Solo i tre valori ammessi da `profiles.level` (core.sql:9); qualunque
/// altra cosa (pref legacy, valore corrotto) vale `intermediate`.
String coachLevelFor(String? levelPref) {
  const Set<String> allowed = {'learning', 'intermediate', 'advanced'};
  return allowed.contains(levelPref) ? levelPref! : 'intermediate';
}

final coachRecentSessionsProvider = Provider<List<SessionListItem>>((ref) {
  final List<SessionListItem> all = ref.watch(sessionsStreamProvider).valueOrNull ?? const [];
  return coachRecentSessions(all, now: DateTime.now());
});

final coachSessionCountProvider = Provider<int>(
  (ref) => ref.watch(coachRecentSessionsProvider).length,
);

final coachGateProvider = Provider<CoachGate>((ref) {
  return coachGateFor(
    online: ref.watch(coachRepositoryProvider) != null,
    signedIn: ref.watch(authUserProvider).valueOrNull != null,
    premium: ref.watch(premiumEntitlementProvider).valueOrNull ?? false,
    consent: ref.watch(coachConsentProvider).valueOrNull ?? false,
    recentSessionCount: ref.watch(coachSessionCountProvider),
  );
});

/// Insight del periodo. `autoDispose`: uscendo dalla tab si libera, e il
/// rientro rilegge (la cache vera vive lato server, `coach_insights`, quindi
/// un secondo giro non consuma quota — E10.1/E10.2).
final coachInsightsProvider = FutureProvider.autoDispose<CoachResult>((ref) async {
  final CoachRepository? repo = ref.watch(coachRepositoryProvider);
  if (repo == null) throw const CoachUnavailableException('offline');
  final List<SessionListItem> sessions = ref.watch(coachRecentSessionsProvider);
  final KitePreferences prefs = ref.watch(preferencesProvider);
  return repo.insights(
    sessions: sessions,
    sport: coachSportFor(prefs.sport, sessions),
    level: coachLevelFor(prefs.level),
  );
});

/// Una domanda della chat 8.2. Rilancia le eccezioni di
/// `coach_repository.dart`: la schermata le traduce in copy leggibile.
Future<CoachInsight> coachAnswerAction(WidgetRef ref, String question) {
  final CoachRepository? repo = ref.read(coachRepositoryProvider);
  if (repo == null) throw const CoachUnavailableException('offline');
  final List<SessionListItem> sessions = ref.read(coachRecentSessionsProvider);
  final KitePreferences prefs = ref.read(preferencesProvider);
  return repo.answer(
    question: question,
    sessions: sessions,
    sport: coachSportFor(prefs.sport, sessions),
    level: coachLevelFor(prefs.level),
  );
}
```

Sostituisci per intero `lib/ui/screens/coach/coach_screen.dart`:

```dart
/// S9 Coach — insight reali (ui-spec §3 8.1), fase 3.
///
/// REAL: ogni card viene da [coachInsightsProvider] (Edge Function `coach`,
/// E10.2) sulle sessioni locali degli ultimi 30 giorni. Niente mock, niente
/// banner ANTEPRIMA: quando manca un ingrediente (rete, login, entitlement,
/// consenso, sessioni) la schermata dice *quale* e offre l'azione per
/// risolverlo — mai un insight di esempio.
///
/// Il badge PRO compare solo con un entitlement attivo
/// (`premiumEntitlementProvider`, E10.10+): prima era stampato a chiunque.
///
/// Rispetto al mockup spariscono la barra di confronto HEELSIDE/TOESIDE, il
/// grafico della card Progression e le azioni `SEE THE N CLIPS`/`DISMISS`:
/// il contratto della Edge Function porta solo `kind`/`headline`/`body`, e
/// disegnare un grafico non correlato all'insight sarebbe un numero
/// inventato. I trend con i loro grafici vivono in History (E10.5).
///
/// Colore: violetto (`coach`) possiede la schermata; l'unico amber è la
/// label della card "Prossimo traguardo" (target di PB), stessa eccezione
/// documentata prima di questa riscrittura.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../data/coach/coach_providers.dart';
import '../../../data/coach/coach_repository.dart';
import '../../../domain/coach_models.dart';
import '../../foundation/icons.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/kite_card.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/login_sheet.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../shell/router.dart';
import 'coach_consent_sheet.dart';

/// Copy degli stati, una costante per messaggio così i test puntano a
/// queste e non a stringhe duplicate.
const String kCoachOfflineText = 'Il Coach ha bisogno di una connessione.';
const String kCoachSignedOutText = 'Accedi per far leggere al Coach le tue sessioni.';
const String kCoachPremiumText = 'Il Coach è parte di Kite Pro.';
const String kCoachConsentText =
    'Il Coach analizza le tue metriche con un modello esterno. Serve il tuo consenso esplicito.';
const String kCoachEmptyText = 'Nessun insight per gli ultimi 30 giorni.';
const String kCoachErrorText = 'Il Coach non risponde. Riprova tra poco.';
const String kCoachQuotaText = 'Hai raggiunto il limite di richieste di oggi.';

String kCoachNotEnoughText(int have) =>
    'Servono almeno $kCoachMinSessions sessioni negli ultimi 30 giorni. Ne hai $have.';

final class CoachScreen extends ConsumerWidget {
  const CoachScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final KiteColors colors = context.kiteColors;
    final CoachGate gate = ref.watch(coachGateProvider);
    final int sessionCount = ref.watch(coachSessionCountProvider);
    final bool premium = ref.watch(premiumEntitlementProvider).valueOrNull ?? false;

    final AsyncValue<CoachResult>? insightsAsync =
        gate == CoachGate.ready ? ref.watch(coachInsightsProvider) : null;
    final List<CoachInsight> insights = insightsAsync?.valueOrNull?.insights ?? const [];

    return Scaffold(
      backgroundColor: colors.bgInk,
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            KiteSpacing.s5,
            KiteSpacing.s3,
            KiteSpacing.s5,
            110,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Header(
                colors: colors,
                insightCount: insightsAsync?.hasValue == true ? insights.length : null,
                sessionCount: sessionCount,
                showProBadge: premium,
              ),
              const SizedBox(height: KiteSpacing.s5),
              ..._bodyFor(context, ref, colors, gate, sessionCount, insightsAsync),
            ],
          ),
        ),
      ),
      bottomNavigationBar: gate != CoachGate.ready
          ? null
          : SafeArea(
              top: false,
              child: _StickyAskCoach(
                colors: colors,
                onTap: () => context.push(KiteRoutes.coachChat),
              ),
            ),
    );
  }

  List<Widget> _bodyFor(
    BuildContext context,
    WidgetRef ref,
    KiteColors colors,
    CoachGate gate,
    int sessionCount,
    AsyncValue<CoachResult>? insightsAsync,
  ) {
    switch (gate) {
      case CoachGate.offline:
        return [CoachStateCard(colors: colors, message: kCoachOfflineText)];
      case CoachGate.signedOut:
        return [
          CoachStateCard(
            colors: colors,
            message: kCoachSignedOutText,
            actionLabel: 'ACCEDI',
            onAction: () => ensureSignedIn(context, ref),
          ),
        ];
      case CoachGate.notPremium:
        return [
          CoachStateCard(
            colors: colors,
            message: kCoachPremiumText,
            actionLabel: 'SCOPRI KITE PRO',
            onAction: () => context.push(KiteRoutes.paywall),
          ),
        ];
      case CoachGate.noConsent:
        return [
          CoachStateCard(
            colors: colors,
            message: kCoachConsentText,
            actionLabel: 'ATTIVA IL COACH',
            onAction: () => showCoachConsentSheet(context, ref),
          ),
        ];
      case CoachGate.notEnoughSessions:
        return [CoachStateCard(colors: colors, message: kCoachNotEnoughText(sessionCount))];
      case CoachGate.ready:
        final AsyncValue<CoachResult> async = insightsAsync!;
        return async.when(
          loading: () => [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Center(child: CircularProgressIndicator(color: colors.coach)),
            ),
          ],
          error: (Object error, StackTrace stack) => [
            CoachStateCard(
              colors: colors,
              message: error is CoachQuotaExceededException ? kCoachQuotaText : kCoachErrorText,
              actionLabel: error is CoachQuotaExceededException ? null : 'RIPROVA',
              onAction: error is CoachQuotaExceededException
                  ? null
                  : () => ref.invalidate(coachInsightsProvider),
            ),
          ],
          data: (CoachResult result) {
            if (result.insights.isEmpty) {
              return [CoachStateCard(colors: colors, message: kCoachEmptyText)];
            }
            return [
              for (int i = 0; i < result.insights.length; i++) ...[
                if (i > 0) const SizedBox(height: KiteSpacing.s3),
                _InsightCard(colors: colors, insight: result.insights[i]),
              ],
            ];
          },
        );
    }
  }
}

// ── Header (icona + titolo + caption reale + badge PRO) ────────────────────

class _Header extends StatelessWidget {
  const _Header({
    required this.colors,
    required this.insightCount,
    required this.sessionCount,
    required this.showProBadge,
  });

  final KiteColors colors;

  /// `null` finché gli insight non sono caricati: la caption non annuncia un
  /// numero che ancora non esiste.
  final int? insightCount;
  final int sessionCount;
  final bool showProBadge;

  @override
  Widget build(BuildContext context) {
    final int? count = insightCount;
    final String caption = count == null
        ? '$sessionCount SESSIONI (30 GIORNI)'
        : '$count INSIGHT · $sessionCount SESSIONI (30 GIORNI)';

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  KiteIcon.coach(color: colors.coach, size: 19),
                  const SizedBox(width: 9),
                  Text('Coach', style: KiteText.titleLg(color: colors.textPrimary)),
                ],
              ),
              const SizedBox(height: 9),
              Text(
                caption,
                style: TextStyle(
                  fontFamily: 'IBMPlexMono',
                  fontWeight: FontWeight.w400,
                  fontSize: 10.5,
                  color: colors.textTertiary,
                ),
              ),
            ],
          ),
        ),
        if (showProBadge) _ProBadge(colors: colors),
      ],
    );
  }
}

class _ProBadge extends StatelessWidget {
  const _ProBadge({required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      decoration: BoxDecoration(
        border: Border.all(color: colors.coach.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(KiteRadii.r1),
      ),
      child: Text(
        'PRO',
        style: TextStyle(
          fontFamily: 'IBMPlexMono',
          fontWeight: FontWeight.w600,
          fontSize: 8.5,
          letterSpacing: 0.1 * 8.5,
          color: colors.coach,
        ),
      ),
    );
  }
}

// ── Card di stato (riusata anche dalla chat) ───────────────────────────────

class CoachStateCard extends StatelessWidget {
  const CoachStateCard({
    super.key,
    required this.colors,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final KiteColors colors;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final String? label = actionLabel;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            message,
            style: TextStyle(
              fontFamily: 'Archivo',
              fontWeight: FontWeight.w400,
              fontSize: 13,
              height: 1.5,
              color: colors.textSecondary,
            ),
          ),
          if (label != null) ...[
            const SizedBox(height: 14),
            Semantics(
              button: true,
              label: label,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onAction,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    border: Border.all(color: colors.coach.withValues(alpha: 0.5)),
                    borderRadius: BorderRadius.circular(KiteRadii.r1),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontFamily: 'IBMPlexMono',
                      fontWeight: FontWeight.w600,
                      fontSize: 9.5,
                      letterSpacing: 0.1 * 9.5,
                      color: colors.coach,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ── Card insight (una sola anatomia, la label cambia col kind) ─────────────

class _InsightCard extends StatelessWidget {
  const _InsightCard({required this.colors, required this.insight});

  final KiteColors colors;
  final CoachInsight insight;

  @override
  Widget build(BuildContext context) {
    final bool isPattern = insight.kind == CoachInsightKind.pattern;
    final Color labelColor = switch (insight.kind) {
      CoachInsightKind.pattern => colors.coach,
      CoachInsightKind.progression => colors.ok,
      // L'unico amber della schermata: è un target di PB (eccezione già
      // documentata a ui-spec §1.3 per questa card).
      CoachInsightKind.milestone => colors.signal,
      CoachInsightKind.answer => colors.coach,
    };
    final String label = switch (insight.kind) {
      CoachInsightKind.pattern => 'PATTERN RILEVATO',
      CoachInsightKind.progression => 'PROGRESSIONE · 30 GIORNI',
      CoachInsightKind.milestone => 'PROSSIMO TRAGUARDO',
      CoachInsightKind.answer => 'COACH',
    };

    final Widget content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MonoLabel(label, color: labelColor),
        const SizedBox(height: 12),
        Text(
          insight.headline,
          style: TextStyle(
            fontFamily: 'Archivo',
            fontWeight: FontWeight.w600,
            fontSize: isPattern ? 17 : 15,
            height: 1.28,
            letterSpacing: -0.015 * (isPattern ? 17 : 15),
            color: colors.textPrimary,
          ),
        ),
        const SizedBox(height: 11),
        Text(
          insight.body,
          style: TextStyle(
            fontFamily: 'Archivo',
            fontWeight: FontWeight.w400,
            fontSize: 12.5,
            height: 1.6,
            color: colors.textSecondary,
          ),
        ),
      ],
    );

    if (isPattern) {
      return KiteCard(
        colors: colors,
        accentColor: colors.coach.withValues(alpha: 0.45),
        child: content,
      );
    }
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r3),
      ),
      child: content,
    );
  }
}

// ── CTA "Chiedi al Coach" ──────────────────────────────────────────────────

class _StickyAskCoach extends StatelessWidget {
  const _StickyAskCoach({required this.colors, required this.onTap});

  final KiteColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(KiteSpacing.s5, 14, KiteSpacing.s5, 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [colors.bgInk.withValues(alpha: 0), colors.bgInk],
          stops: const [0, 0.3],
        ),
      ),
      child: KiteCoachButton(
        colors: colors,
        label: 'Chiedi al Coach',
        onPressed: onTap,
      ),
    );
  }
}
```

Sostituisci le righe 1-183 di `lib/ui/screens/coach/coach_chat_screen.dart` con:

```dart
/// S9 Coach — conversazione reale (ui-spec §3 8.2), fase 3.
///
/// REAL: ogni risposta viene dalla Edge Function `coach` via
/// [coachAnswerAction] (E10.4/E10.3), sulle sole sessioni locali degli
/// ultimi 30 giorni. Sparita la risposta finta "Coach is thinking… (arrivo
/// in fase 3)", spariti i messaggi di esempio e il banner ANTEPRIMA.
///
/// La conversazione resta effimera (stato di widget, non persistita): il
/// server salva solo l'insight in cache, non la cronologia della chat.
/// Uscendo dalla schermata la conversazione sparisce — comportamento
/// invariato e dichiarato in UI dall'empty state.
///
/// La nota privacy è [kCoachDisclosureShort] (E10.3), l'unica formulazione
/// che nomina il trasferimento delle metriche pseudonimizzate al fornitore
/// del modello.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/kite_log.dart';
import '../../../data/coach/coach_providers.dart';
import '../../../data/coach/coach_repository.dart';
import '../../../domain/coach_models.dart';
import '../../foundation/icons.dart';
import '../../foundation/tokens.dart';
import '../../foundation/widgets/back_chevron.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../foundation/widgets/tolerance_note.dart';
import '../../shell/router.dart';
import 'coach_screen.dart';

/// Domande suggerite: sono *prompt*, non contenuti — restano costanti e
/// oneste (nessuna promette una feature che non c'è: niente "mostra le mie
/// clip", che richiederebbe un video che non registriamo).
const List<String> kCoachSuggestedPrompts = [
  'Come sto progredendo nell\'ultimo mese?',
  'Qual è il mio punto debole più evidente?',
  'Che cosa provo nella prossima sessione?',
];

const String kCoachChatEmptyText = 'Chiedi qualcosa sulle tue sessioni.';

enum _BubbleRole { user, coach, error }

class _ChatBubble {
  const _ChatBubble({required this.role, required this.text, this.headline});

  final _BubbleRole role;
  final String text;

  /// Solo per le risposte del Coach: `CoachInsight.headline`, reso in
  /// grassetto sopra il corpo. `null` per le bolle utente/errore.
  final String? headline;
}

void _goBack(BuildContext context) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(KiteRoutes.coach);
  }
}

final class CoachChatScreen extends ConsumerStatefulWidget {
  const CoachChatScreen({super.key});

  @override
  ConsumerState<CoachChatScreen> createState() => _CoachChatScreenState();
}

class _CoachChatScreenState extends ConsumerState<CoachChatScreen> {
  final List<_ChatBubble> _messages = [];
  final TextEditingController _inputController = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  /// Traduce le eccezioni del repository in copy leggibile. Mai un
  /// `catch (_)` muto: ogni ramo inatteso finisce in `KiteLog.w` con
  /// stacktrace prima di diventare una bolla d'errore.
  String _errorTextFor(Object error, StackTrace stack) {
    if (error is CoachQuotaExceededException) return kCoachQuotaText;
    if (error is CoachConsentRequiredException) return kCoachConsentText;
    if (error is CoachPremiumRequiredException) return kCoachPremiumText;
    if (error is CoachUnavailableException) return kCoachErrorText;
    KiteLog.w('coach.chat', 'errore inatteso dalla richiesta Coach', error: error, stackTrace: stack);
    return kCoachErrorText;
  }

  Future<void> _send(String raw) async {
    final String question = raw.trim();
    if (question.isEmpty || _sending) return;
    setState(() {
      _messages.add(_ChatBubble(role: _BubbleRole.user, text: question));
      _sending = true;
    });
    try {
      final CoachInsight answer = await coachAnswerAction(ref, question);
      if (!mounted) return;
      setState(() {
        _messages.add(
          _ChatBubble(role: _BubbleRole.coach, text: answer.body, headline: answer.headline),
        );
      });
    } catch (e, st) {
      if (!mounted) return;
      setState(() {
        _messages.add(_ChatBubble(role: _BubbleRole.error, text: _errorTextFor(e, st)));
      });
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _handleSend() {
    final String text = _inputController.text;
    _inputController.clear();
    FocusScope.of(context).unfocus();
    unawaited(_send(text));
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    final int sessionCount = ref.watch(coachSessionCountProvider);
    final CoachGate gate = ref.watch(coachGateProvider);

    return Scaffold(
      backgroundColor: colors.bgInk,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _Header(
              colors: colors,
              sessionCount: sessionCount,
              onBack: () => _goBack(context),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  KiteSpacing.s5,
                  16,
                  KiteSpacing.s5,
                  KiteSpacing.s6,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (gate != CoachGate.ready)
                      CoachStateCard(
                        colors: colors,
                        message: switch (gate) {
                          CoachGate.offline => kCoachOfflineText,
                          CoachGate.signedOut => kCoachSignedOutText,
                          CoachGate.notPremium => kCoachPremiumText,
                          CoachGate.noConsent => kCoachConsentText,
                          CoachGate.notEnoughSessions => kCoachNotEnoughText(sessionCount),
                          CoachGate.ready => kCoachChatEmptyText,
                        },
                      )
                    else ...[
                      if (_messages.isEmpty)
                        Text(
                          kCoachChatEmptyText,
                          style: TextStyle(
                            fontFamily: 'Archivo',
                            fontWeight: FontWeight.w400,
                            fontSize: 13,
                            color: colors.textTertiary,
                          ),
                        ),
                      for (int i = 0; i < _messages.length; i++) ...[
                        if (i > 0) const SizedBox(height: 14),
                        _MessageBubble(colors: colors, message: _messages[i]),
                      ],
                      if (_sending) ...[
                        const SizedBox(height: 14),
                        MonoLabel('IL COACH STA LEGGENDO…', color: colors.textTertiary),
                      ],
                      const SizedBox(height: 14),
                      _SuggestedChips(
                        colors: colors,
                        labels: kCoachSuggestedPrompts,
                        onTap: (String label) => unawaited(_send(label)),
                      ),
                    ],
                    const SizedBox(height: KiteSpacing.s5),
                    ToleranceNote(colors: colors, headline: null, body: kCoachDisclosureShort),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: gate != CoachGate.ready
          ? null
          : SafeArea(
              top: false,
              child: _InputBar(
                colors: colors,
                controller: _inputController,
                onSend: _handleSend,
              ),
            ),
    );
  }
}
```

Gli import in cima al blocco appena scritto includono già `import 'dart:async';` (per `unawaited`) e `import '../../../core/kite_log.dart';` (E0.7): aggiungili alla lista sopra, in ordine alfabetico, se il blocco venisse ricomposto a mano.

Nella parte rimanente del file, tre modifiche puntuali:

1. `_Header` (righe 187-240): la caption diventa reale —

```dart
              MonoLabel(
                'LEGGE LE TUE ULTIME $sessionCount SESSIONI',
                color: colors.textTertiary,
              ),
```

2. `_MessageBubble` (righe 244-308): il modello è `_ChatBubble`, il grafico incorporato sparisce —

```dart
class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.colors, required this.message});

  final KiteColors colors;
  final _ChatBubble message;

  @override
  Widget build(BuildContext context) {
    final bool isUser = message.role == _BubbleRole.user;
    final bool isError = message.role == _BubbleRole.error;
    final Color borderColor = isError
        ? colors.alert.withValues(alpha: 0.45)
        : colors.coach.withValues(alpha: 0.35);
    final String? headline = message.headline;

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: isUser ? 280 : 320),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
          decoration: BoxDecoration(
            color: isUser ? colors.bgRaised : colors.bgSurface,
            border: isUser ? null : Border.all(color: borderColor),
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(8),
              topRight: const Radius.circular(8),
              bottomLeft: Radius.circular(isUser ? 8 : 3),
              bottomRight: Radius.circular(isUser ? 3 : 8),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (headline != null) ...[
                Text(
                  headline,
                  style: TextStyle(
                    fontFamily: 'Archivo',
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    height: 1.4,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Text(
                message.text,
                style: TextStyle(
                  fontFamily: 'Archivo',
                  fontWeight: FontWeight.w400,
                  fontSize: 13,
                  height: 1.5,
                  color: isError ? colors.alert : colors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
```

3. `_FoilTimeChart` (righe 312-387) va eliminato per intero: disegnava barre da `CoachMessage.embeddedChartValues`, che non esiste più (il contratto della Edge Function non porta serie numeriche). `_SuggestedChips` e `_InputBar` restano invariati.

Infine elimina il blocco `── 8.1/8.2 Coach ──` da `lib/data/mock/mock_data.dart` (righe 348-539: `CoachInsightKind`, `CoachComparisonBar`, `CoachInsight`, `mockCoachInsight*`, `mockCoachInsightsSessionCount`, `CoachMessageRole`, `CoachMessage`, `mockCoachChat`, `mockCoachChatSessionCount`, `mockCoachSuggestedReplies`, `mockCoachPrivacyNote`) e il blocco corrispondente da `lib/data/mock/mock_providers.dart` (righe 70-92).

Non si tocca `lib/ui/screens/onboarding/step2_level.dart:91-97` ("We never gate a metric behind level. This only shapes what Coach says to you."): con questo task la frase diventa **vera** — `coachLevelFor(prefs.level)` finisce nel campo `level` della richiesta alla Edge Function e ne modella il tono (E10.2), e nessuna metrica è gated dal livello. Il fix alternativo suggerito dall'audit (togliere la frase) valeva per lo scenario "Coach rimosso dalla build"; qui il Coach esiste.

- [ ] **Step 4: Esegui e verifica che passi**

```
flutter test test/data/coach_providers_test.dart test/ui/coach_test.dart
flutter analyze
flutter test
```

Atteso: 6+4+... tutti i test dei due file verdi (`+21: All tests passed`), `flutter analyze` 0 issue (l'analyzer stretto di E0.4 segnalerebbe il `Future` non atteso in `_handleSend`: è già in `unawaited`), suite completa verde. Verifica manuale sull'app con backend configurato: tab Coach da utente senza abbonamento → card "Il Coach è parte di Kite Pro." senza badge PRO; da utente Pro senza consenso → "ATTIVA IL COACH"; dopo il consenso, con ≥3 sessioni → insight reali con `model: deepseek-chat` nei log della function.

- [ ] **Step 5: Commit**

```
git add lib/data/coach/coach_providers.dart lib/ui/screens/coach/coach_screen.dart lib/ui/screens/coach/coach_chat_screen.dart lib/data/mock/mock_data.dart lib/data/mock/mock_providers.dart test/data/coach_providers_test.dart test/ui/coach_test.dart
git commit -m "feat(coach): schermata e chat Coach reali su Edge Function, stati onesti, PRO solo con entitlement (N175)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E10.5: Trend avanzati dentro History — metriche, medie mobili, breakdown per spot, timeline dei PB

**Chiude:** N50
**Files:**
- Create: `lib/data/trends_providers.dart`
- Modify: `lib/ui/screens/history/history_screen.dart:1-32` (doc di libreria), `:34-51` (import), `:77-79` (stato), `:96-117` (calcolo del grafico), `:174-201` (chip metrica + card grafico + tile), `:525-638` (`_MaxHeightChartCard` → `_TrendChartCard`), `:640-745` (`_MaxHeightPainter` → `_TrendPainter`)
- Test: `test/data/trends_providers_test.dart` (nuovo), `test/ui/history_test.dart:253-264` (il test del badge diventa il test della card trend) + 3 test nuovi in coda al `main`
**Interfaces:**
- Consumes: `SessionListItem` con `metrics` già decodificate (`lib/data/session_providers.dart:27-78`), `Jump` (`lib/domain/jump.dart`), `Maneuver`/`ManeuverKind` (`lib/domain/maneuver.dart`), `FoilMetrics` (`lib/metrics/foil_metrics.dart:5-24`), `SpeedStats` (`lib/metrics/speed_stats.dart:5-31`), `Sport` (`lib/domain/sport.dart`); `premiumEntitlementProvider` (E10.10+, stesso contratto dichiarato in E10.4); `KiteSegmentedControl` (`lib/ui/foundation/widgets/kite_chips.dart:102`), `MonoLabel`, `MetricTile.plain/.delta`, `KiteRoutes.paywall`.
- Produces: `lib/data/trends_providers.dart` → `enum TrendMetric { maxHeight, airtime, topSpeed, foilPct, pumpPerMin, gybeSuccess }` con l'extension `TrendMetricX` (`String get chipLabel`, `String get title`, `String get unit`, `int get decimals`, `bool get isPremium`); `double? trendValueFor(SessionListItem session, TrendMetric metric)`; `class TrendPoint { final String sessionId; final DateTime date; final double value; }`; `class TrendSeries { final List<TrendPoint> points; final List<double> movingAvg; final TrendPoint? best; final int? changePct; bool get isEmpty; }`; `TrendSeries buildTrendSeries(List<SessionListItem> newestFirst, TrendMetric metric, {int take = 8, int window = 3})`; `class SpotTrendRow { final String spot; final int sessions; final double best; final double avg; }`; `List<SpotTrendRow> buildSpotBreakdown(List<SessionListItem> sessions, TrendMetric metric, {int limit = 5})`; `class PbStep { final String sessionId; final DateTime at; final double value; }`; `List<PbStep> buildPbTimeline(List<SessionListItem> sessions, TrendMetric metric)`.

**Perimetro del gate premium (decisione, non deducibile dal codice).** History resta gratis per intero: log delle sessioni, segmentato MONTH/SEASON/ALL TIME, grafico max altezza e i due delta tile che ci sono oggi non cambiano e non finiscono dietro il paywall (BRIEF: "mai paywall su tracking, storico, community, meteo base"). Il premium è solo il *di più* che questo task aggiunge: le cinque metriche oltre l'altezza, il breakdown per spot e la timeline dei PB. Per l'utente gratis quelle chip sono visibili ma bloccate (tap → `/paywall`), che è esattamente il benefit "Deep trends" promesso dal paywall (E5.1).

**Deviazione motivata rispetto al fix proposto dall'audit** (`TrendsScreen` su route `/trends`): ui-spec §3 4.1 dice esplicitamente che History *è* la schermata dei trend ("History + stat trends" è una voce sola, nessun mockup 4.x separato) e `home_screen.dart:163` ("TRENDS ›") punta già a `/history`. Una schermata separata creerebbe due posti dove guardare gli stessi numeri e una voce di navigazione che il mockup non ha. I contenuti richiesti dall'audit (selettore metrica × periodo, media mobile, breakdown per spot, timeline PB) ci sono tutti, dentro History.

- [ ] **Step 1: Scrivi il test che fallisce**

Crea `test/data/trends_providers_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/session_providers.dart';
import 'package:kite/data/trends_providers.dart';
import 'package:kite/domain/jump.dart';
import 'package:kite/domain/maneuver.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/metrics/foil_metrics.dart';
import 'package:kite/metrics/speed_stats.dart';

SessionListItem _s({
  required String id,
  required DateTime startedAt,
  String? spotName = 'Lo Stagnone',
  Sport sport = Sport.wing,
  List<Jump> jumps = const [],
  List<Maneuver> maneuvers = const [],
  FoilMetrics? foil,
  double maxSpeedMs = 10,
  int movingTimeS = 3000,
}) => SessionListItem(
  id: id,
  sport: sport,
  startedAt: startedAt,
  durationS: 3600,
  spotName: spotName,
  metrics: SessionMetrics(
    speed: SpeedStats(
      maxSpeedMs: maxSpeedMs,
      avgMovingSpeedMs: maxSpeedMs / 2,
      distanceM: 9000,
      movingTimeS: movingTimeS,
    ),
    jumps: jumps,
    maneuvers: maneuvers,
    foil: foil,
    issues: const [],
  ),
  visibility: 'private',
  syncStatus: 'local',
  publishedAt: null,
);

Jump _j(double h, {int airtimeMs = 2000}) =>
    Jump(tTakeoffMs: 1000, airtimeMs: airtimeMs, heightM: h, landingPeakG: 1.8);

Maneuver _gybe({required bool success}) => Maneuver(
  tStartMs: 0,
  tEndMs: 1000,
  kind: ManeuverKind.gybe,
  success: success,
  entrySpeedMs: 9,
  exitSpeedMs: 8,
);

void main() {
  final DateTime now = DateTime(2026, 9, 5, 12);

  group('trendValueFor', () {
    test('maxHeight: massimo dei salti, null senza salti', () {
      expect(trendValueFor(_s(id: 'a', startedAt: now, jumps: [_j(5), _j(8.42)]), TrendMetric.maxHeight), 8.42);
      expect(trendValueFor(_s(id: 'b', startedAt: now), TrendMetric.maxHeight), isNull);
    });

    test('airtime: massimo airtime in secondi', () {
      final SessionListItem s = _s(id: 'a', startedAt: now, jumps: [_j(5, airtimeMs: 2940), _j(6, airtimeMs: 1500)]);
      expect(trendValueFor(s, TrendMetric.airtime), closeTo(2.94, 1e-9));
    });

    test('topSpeed: m/s convertiti in nodi', () {
      expect(trendValueFor(_s(id: 'a', startedAt: now, maxSpeedMs: 10), TrendMetric.topSpeed), closeTo(19.438444924, 1e-9));
    });

    test('foilPct e pumpPerMin: null senza metriche foil', () {
      expect(trendValueFor(_s(id: 'a', startedAt: now), TrendMetric.foilPct), isNull);
      expect(trendValueFor(_s(id: 'a', startedAt: now), TrendMetric.pumpPerMin), isNull);

      final SessionListItem s = _s(
        id: 'b',
        startedAt: now,
        foil: const FoilMetrics(foilTimeS: 1800, foilRatio: 0.68, pumpCount: 40),
        movingTimeS: 3000,
      );
      expect(trendValueFor(s, TrendMetric.foilPct), closeTo(68, 1e-9));
      expect(trendValueFor(s, TrendMetric.pumpPerMin), closeTo(0.8, 1e-9));
    });

    test('gybeSuccess: percentuale sui soli gybe, null se non ce ne sono', () {
      expect(trendValueFor(_s(id: 'a', startedAt: now), TrendMetric.gybeSuccess), isNull);
      final SessionListItem s = _s(
        id: 'b',
        startedAt: now,
        maneuvers: [_gybe(success: true), _gybe(success: true), _gybe(success: false), _gybe(success: false)],
      );
      expect(trendValueFor(s, TrendMetric.gybeSuccess), closeTo(50, 1e-9));
    });
  });

  group('buildTrendSeries', () {
    test('salta le sessioni senza valore, ordina in avanti nel tempo e limita a take', () {
      final List<SessionListItem> newestFirst = [
        _s(id: 's1', startedAt: now.subtract(const Duration(days: 1)), jumps: [_j(9)]),
        _s(id: 's2', startedAt: now.subtract(const Duration(days: 2))), // niente salti
        _s(id: 's3', startedAt: now.subtract(const Duration(days: 3)), jumps: [_j(6)]),
        _s(id: 's4', startedAt: now.subtract(const Duration(days: 4)), jumps: [_j(3)]),
      ];
      final TrendSeries series = buildTrendSeries(newestFirst, TrendMetric.maxHeight, take: 2);

      expect(series.points.map((p) => p.sessionId), ['s3', 's1']);
      expect(series.points.map((p) => p.value), [6, 9]);
      expect(series.best?.sessionId, 's1');
      expect(series.changePct, 50);
    });

    test('media mobile su finestra 3, con finestra parziale a inizio serie', () {
      final List<SessionListItem> newestFirst = [
        _s(id: 'c', startedAt: now.subtract(const Duration(days: 1)), jumps: [_j(9)]),
        _s(id: 'b', startedAt: now.subtract(const Duration(days: 2)), jumps: [_j(6)]),
        _s(id: 'a', startedAt: now.subtract(const Duration(days: 3)), jumps: [_j(3)]),
      ];
      final TrendSeries series = buildTrendSeries(newestFirst, TrendMetric.maxHeight);
      expect(series.movingAvg, [3, 4.5, 6]);
    });

    test('serie vuota: nessun best, nessuna variazione', () {
      final TrendSeries series = buildTrendSeries(const [], TrendMetric.maxHeight);
      expect(series.isEmpty, isTrue);
      expect(series.best, isNull);
      expect(series.changePct, isNull);
    });
  });

  group('buildSpotBreakdown', () {
    test('raggruppa per spot, ordina per numero di sessioni e taglia a limit', () {
      final List<SessionListItem> sessions = [
        _s(id: 'a', startedAt: now, spotName: 'Lo Stagnone', jumps: [_j(8)]),
        _s(id: 'b', startedAt: now, spotName: 'Lo Stagnone', jumps: [_j(6)]),
        _s(id: 'c', startedAt: now, spotName: 'Punta S. Teodoro', jumps: [_j(9)]),
        _s(id: 'd', startedAt: now, spotName: null, jumps: [_j(4)]),
      ];
      final List<SpotTrendRow> rows = buildSpotBreakdown(sessions, TrendMetric.maxHeight, limit: 2);

      expect(rows.map((r) => r.spot), ['Lo Stagnone', 'Punta S. Teodoro']);
      expect(rows.first.sessions, 2);
      expect(rows.first.best, 8);
      expect(rows.first.avg, 7);
    });
  });

  group('buildPbTimeline', () {
    test('solo i massimi progressivi, in ordine cronologico', () {
      final List<SessionListItem> sessions = [
        _s(id: 'd', startedAt: now.subtract(const Duration(days: 1)), jumps: [_j(7)]),
        _s(id: 'c', startedAt: now.subtract(const Duration(days: 2)), jumps: [_j(9)]),
        _s(id: 'b', startedAt: now.subtract(const Duration(days: 3)), jumps: [_j(5)]),
        _s(id: 'a', startedAt: now.subtract(const Duration(days: 4)), jumps: [_j(6)]),
      ];
      final List<PbStep> steps = buildPbTimeline(sessions, TrendMetric.maxHeight);
      expect(steps.map((s) => s.sessionId), ['a', 'c']);
      expect(steps.map((s) => s.value), [6, 9]);
    });
  });
}
```

In `test/ui/history_test.dart`, sostituisci il test alle righe 253-264 con:

```dart
  testWidgets('la card trend mostra titolo, variazione e PB reali', (tester) async {
    await seedFixtures();
    await tester.pumpWidget(_appWith(db));
    await tester.pumpAndSettle();

    // pb-session (8.42 M) e second-wing-session (5.5 M) sono entrambe nella
    // finestra MONTH: la serie va da 5.5 a 8.42 (+53%) e il PB è quello
    // reale di sempre.
    expect(find.text('Max altezza · ultime 2'), findsOneWidget);
    expect(find.text('+53% · PB 8.42'), findsOneWidget);

    await _settle(tester);
  });
```

e aggiungi in coda al `main` di quel file:

```dart
  testWidgets('utente gratis: chip premium bloccate e card di upsell', (tester) async {
    await seedFixtures();
    await tester.pumpWidget(_appWith(db));
    await tester.pumpAndSettle();

    // ALTEZZA è libera; le altre cinque portano il marcatore ✦.
    expect(find.text('ALTEZZA'), findsOneWidget);
    expect(find.text('VELOCITÀ ✦'), findsOneWidget);
    expect(find.text('VELOCITÀ'), findsNothing);
    expect(find.text('Trend avanzati con Kite Pro'), findsOneWidget);
    expect(find.text('Best per spot'), findsNothing);
    expect(find.text('I tuoi PB nel tempo'), findsNothing);
    expect(find.text('Max altezza · ultime 2'), findsOneWidget);

    await _settle(tester);
  });

  testWidgets('utente gratis: la chip bloccata apre il paywall', (tester) async {
    await seedFixtures();
    await tester.pumpWidget(_appWithRouter(db));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('VELOCITÀ ✦'));
    await tester.tap(find.text('VELOCITÀ ✦'));
    await tester.pumpAndSettle();

    // Il router finto monta un segnaposto sulla route del paywall: qui conta
    // che il tap navighi invece di cambiare metrica.
    expect(find.text('PAYWALL'), findsOneWidget);

    await _settle(tester);
  });

  testWidgets('utente Pro: cambia metrica, vede breakdown per spot e timeline PB', (tester) async {
    await seedFixtures();
    await tester.pumpWidget(_appWith(db, premium: true));
    await tester.pumpAndSettle();

    expect(find.text('Trend avanzati con Kite Pro'), findsNothing);
    expect(find.text('Best per spot'), findsOneWidget);
    expect(find.text('I tuoi PB nel tempo'), findsOneWidget);

    await tester.tap(find.text('VELOCITÀ'));
    await tester.pumpAndSettle();
    expect(find.text('Top speed · ultime 3'), findsOneWidget);

    await _settle(tester);
  });

  testWidgets('metrica senza dati: il grafico dice che non ce ne sono, non disegna zeri', (tester) async {
    await seedFixtures();
    await tester.pumpWidget(_appWith(db, premium: true));
    await tester.pumpAndSettle();

    await tester.tap(find.text('GYBE'));
    await tester.pumpAndSettle();

    expect(find.text('Nessun dato per questa metrica nel periodo'), findsOneWidget);

    await _settle(tester);
  });
```

Infine estendi `_appWith` (righe 23-28) con l'override dell'entitlement e aggiungi la variante con router (serve solo al test della chip bloccata: `context.push` richiede un `GoRouter` nell'albero, stessa ragione documentata da `_wrapWithRouter` in `coach_test.dart`):

```dart
Widget _appWith(KiteDb db, {bool premium = false}) {
  return ProviderScope(
    overrides: [
      kiteDbProvider.overrideWithValue(db),
      premiumEntitlementProvider.overrideWith((ref) async => premium),
    ],
    child: MaterialApp(theme: kiteDarkTheme, home: const HistoryScreen()),
  );
}

Widget _appWithRouter(KiteDb db) {
  final GoRouter router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(path: '/', builder: (context, state) => const HistoryScreen()),
      GoRoute(
        path: KiteRoutes.paywall,
        builder: (context, state) => const Scaffold(body: Center(child: Text('PAYWALL'))),
      ),
    ],
  );
  return ProviderScope(
    overrides: [
      kiteDbProvider.overrideWithValue(db),
      premiumEntitlementProvider.overrideWith((ref) async => false),
    ],
    child: MaterialApp.router(theme: kiteDarkTheme, routerConfig: router),
  );
}
```

con gli import `import 'package:go_router/go_router.dart';`, `import 'package:kite/data/iap/iap_providers.dart';` e `import 'package:kite/ui/shell/router.dart';`.

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/data/trends_providers_test.dart test/ui/history_test.dart` → il primo file non compila (`Couldn't resolve the package 'kite/data/trends_providers.dart'`), il secondo fallisce con `Found 0 widgets with text "Max altezza · ultime 2"` (oggi la card dice `Max height · last 2`).

- [ ] **Step 3: Implementazione minima**

Crea `lib/data/trends_providers.dart`:

```dart
/// Trend avanzati (E10.5) — funzioni pure sopra la lista di sessioni già in
/// memoria (`sessionsStreamProvider`): nessuna query nuova, nessun provider
/// con stato. History le chiama sul suo periodo selezionato.
///
/// Ogni metrica sa dire "non ho dati" con `null`: una sessione senza salti
/// non vale 0 m, una sessione kite non vale 0% di foil. Le serie saltano i
/// `null` invece di appiattirli a zero (regola data honesty).
library;

import '../domain/jump.dart';
import '../domain/maneuver.dart';
import 'session_providers.dart';

/// m/s → nodi. Quarta copia consapevole della stessa costante
/// (`ui/foundation/format.dart:13`, `session_providers.dart:332`,
/// `sync/sync_service.dart:34`): questo file sta in `data/` e non deve
/// dipendere da `ui/`.
const double _kMsToKt = 1.9438444924;

enum TrendMetric { maxHeight, airtime, topSpeed, foilPct, pumpPerMin, gybeSuccess }

extension TrendMetricX on TrendMetric {
  /// Etichetta della chip (mono, maiuscola).
  String get chipLabel => switch (this) {
    TrendMetric.maxHeight => 'ALTEZZA',
    TrendMetric.airtime => 'AIRTIME',
    TrendMetric.topSpeed => 'VELOCITÀ',
    TrendMetric.foilPct => 'FOIL %',
    TrendMetric.pumpPerMin => 'PUMP',
    TrendMetric.gybeSuccess => 'GYBE',
  };

  /// Titolo della card grafico.
  String get title => switch (this) {
    TrendMetric.maxHeight => 'Max altezza',
    TrendMetric.airtime => 'Max airtime',
    TrendMetric.topSpeed => 'Top speed',
    TrendMetric.foilPct => 'Tempo in foil',
    TrendMetric.pumpPerMin => 'Pump al minuto',
    TrendMetric.gybeSuccess => 'Gybe riusciti',
  };

  String get unit => switch (this) {
    TrendMetric.maxHeight => 'M',
    TrendMetric.airtime => 'S',
    TrendMetric.topSpeed => 'KT',
    TrendMetric.foilPct => '%',
    TrendMetric.pumpPerMin => '/MIN',
    TrendMetric.gybeSuccess => '%',
  };

  int get decimals => switch (this) {
    TrendMetric.maxHeight => 2,
    TrendMetric.airtime => 2,
    TrendMetric.topSpeed => 1,
    TrendMetric.foilPct => 0,
    TrendMetric.pumpPerMin => 1,
    TrendMetric.gybeSuccess => 0,
  };

  /// L'altezza resta gratis: è il grafico che History ha sempre avuto e
  /// nessun paywall può togliere lo storico (BRIEF). Le altre cinque sono
  /// il benefit "Deep trends" del paywall.
  bool get isPremium => this != TrendMetric.maxHeight;
}

/// `null` = questa sessione non ha niente da dire su questa metrica.
double? trendValueFor(SessionListItem session, TrendMetric metric) {
  switch (metric) {
    case TrendMetric.maxHeight:
      final List<Jump> jumps = session.metrics.jumps;
      if (jumps.isEmpty) return null;
      return jumps.map((j) => j.heightM).reduce((a, b) => a > b ? a : b);
    case TrendMetric.airtime:
      final List<Jump> jumps = session.metrics.jumps;
      if (jumps.isEmpty) return null;
      return jumps.map((j) => j.airtimeMs).reduce((a, b) => a > b ? a : b) / 1000;
    case TrendMetric.topSpeed:
      final double ms = session.metrics.speed.maxSpeedMs;
      if (ms <= 0) return null;
      return ms * _kMsToKt;
    case TrendMetric.foilPct:
      final double? ratio = session.metrics.foil?.foilRatio;
      return ratio == null ? null : ratio * 100;
    case TrendMetric.pumpPerMin:
      final int? pumps = session.metrics.foil?.pumpCount;
      final int movingS = session.metrics.speed.movingTimeS;
      if (pumps == null || movingS <= 0) return null;
      return pumps / (movingS / 60);
    case TrendMetric.gybeSuccess:
      final List<Maneuver> gybes = session.metrics.maneuvers
          .where((m) => m.kind == ManeuverKind.gybe)
          .toList();
      if (gybes.isEmpty) return null;
      final int ok = gybes.where((m) => m.success).length;
      return ok / gybes.length * 100;
  }
}

class TrendPoint {
  const TrendPoint({required this.sessionId, required this.date, required this.value});

  final String sessionId;
  final DateTime date;
  final double value;
}

class TrendSeries {
  const TrendSeries({
    required this.points,
    required this.movingAvg,
    required this.best,
    required this.changePct,
  });

  /// Cronologico crescente (sinistra → destra sul grafico).
  final List<TrendPoint> points;

  /// Stessa lunghezza di [points]: media mobile, finestra parziale sui primi
  /// punti (mai un valore inventato per riempire la finestra).
  final List<double> movingAvg;

  /// Il punto col valore massimo della serie — `null` se la serie è vuota.
  final TrendPoint? best;

  /// Variazione percentuale primo→ultimo punto; `null` con meno di 2 punti
  /// o con primo punto a 0 (divisione impossibile).
  final int? changePct;

  bool get isEmpty => points.isEmpty;
}

/// [newestFirst] è la lista del DAO (decrescente). Prende le [take] sessioni
/// più recenti che hanno un valore per [metric] e le restituisce in ordine
/// cronologico crescente.
TrendSeries buildTrendSeries(
  List<SessionListItem> newestFirst,
  TrendMetric metric, {
  int take = 8,
  int window = 3,
}) {
  final List<TrendPoint> collected = [];
  for (final SessionListItem s in newestFirst) {
    if (collected.length >= take) break;
    final double? v = trendValueFor(s, metric);
    if (v == null) continue;
    collected.add(TrendPoint(sessionId: s.id, date: s.startedAt, value: v));
  }
  final List<TrendPoint> points = collected.reversed.toList();

  final List<double> movingAvg = [];
  for (var i = 0; i < points.length; i++) {
    final int from = i - window + 1 < 0 ? 0 : i - window + 1;
    double sum = 0;
    for (var j = from; j <= i; j++) {
      sum += points[j].value;
    }
    movingAvg.add(sum / (i - from + 1));
  }

  TrendPoint? best;
  for (final TrendPoint p in points) {
    if (best == null || p.value > best.value) best = p;
  }

  int? changePct;
  if (points.length >= 2 && points.first.value != 0) {
    changePct = (((points.last.value - points.first.value) / points.first.value) * 100).round();
  }

  return TrendSeries(points: points, movingAvg: movingAvg, best: best, changePct: changePct);
}

class SpotTrendRow {
  const SpotTrendRow({
    required this.spot,
    required this.sessions,
    required this.best,
    required this.avg,
  });

  final String spot;
  final int sessions;
  final double best;
  final double avg;
}

/// Un breakdown per spot ha senso solo sulle sessioni che hanno un valore
/// per la metrica e un nome di spot: `spotName == null` non diventa
/// "Sconosciuto", viene semplicemente escluso.
List<SpotTrendRow> buildSpotBreakdown(
  List<SessionListItem> sessions,
  TrendMetric metric, {
  int limit = 5,
}) {
  final Map<String, List<double>> bySpot = {};
  for (final SessionListItem s in sessions) {
    final String? spot = s.spotName;
    final double? v = trendValueFor(s, metric);
    if (spot == null || spot.trim().isEmpty || v == null) continue;
    (bySpot[spot] ??= []).add(v);
  }

  final List<SpotTrendRow> rows = [
    for (final MapEntry<String, List<double>> e in bySpot.entries)
      SpotTrendRow(
        spot: e.key,
        sessions: e.value.length,
        best: e.value.reduce((a, b) => a > b ? a : b),
        avg: e.value.reduce((a, b) => a + b) / e.value.length,
      ),
  ]..sort((a, b) {
    final int byCount = b.sessions.compareTo(a.sessions);
    return byCount != 0 ? byCount : b.best.compareTo(a.best);
  });

  return rows.length <= limit ? rows : rows.sublist(0, limit);
}

class PbStep {
  const PbStep({required this.sessionId, required this.at, required this.value});

  final String sessionId;
  final DateTime at;
  final double value;
}

/// Massimi progressivi in ordine cronologico: una riga per ogni volta che il
/// record personale su [metric] è stato battuto.
List<PbStep> buildPbTimeline(List<SessionListItem> sessions, TrendMetric metric) {
  final List<SessionListItem> chronological = [...sessions]
    ..sort((a, b) => a.startedAt.compareTo(b.startedAt));
  final List<PbStep> steps = [];
  double? running;
  for (final SessionListItem s in chronological) {
    final double? v = trendValueFor(s, metric);
    if (v == null) continue;
    if (running == null || v > running) {
      running = v;
      steps.add(PbStep(sessionId: s.id, at: s.startedAt, value: v));
    }
  }
  return steps;
}
```

`history_screen.dart` — doc di libreria (righe 1-32), aggiungi in coda al commento esistente, prima di `library;`:

```dart
/// Trend avanzati (E10.5): sopra il grafico c'è la riga di chip metrica
/// (`data/trends_providers.dart`'s `TrendMetric`). ALTEZZA è gratis — è il
/// grafico che questa schermata ha sempre avuto; le altre cinque, il
/// breakdown per spot e la timeline dei PB richiedono l'entitlement
/// (`premiumEntitlementProvider`) e per l'utente gratis diventano una chip
/// bloccata che porta al paywall. Nessuna parte dello *storico* è a
/// pagamento: log, segmentato di periodo e delta tile restano invariati.
```

Import (righe 34-51), aggiungi:

```dart
import '../../../data/iap/iap_providers.dart';
import '../../../data/trends_providers.dart';
```

Stato (righe 77-79):

```dart
class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  /// Default MONTH — matches the mockup's pre-selected segment.
  _Period _period = _Period.month;

  /// Default ALTEZZA: l'unica metrica gratis, quindi l'unica che ogni utente
  /// può davvero vedere al primo frame.
  TrendMetric _metric = TrendMetric.maxHeight;
```

Calcolo del grafico (righe 96-117) diventa:

```dart
    // Serie della metrica selezionata: le 8 sessioni più recenti del periodo
    // che hanno un valore per quella metrica (le altre non valgono zero).
    final bool premium = ref.watch(premiumEntitlementProvider).valueOrNull ?? false;
    final TrendMetric metric = premium ? _metric : TrendMetric.maxHeight;
    final TrendSeries series = buildTrendSeries(periodSessions, metric);
    final List<SpotTrendRow> spotRows = premium
        ? buildSpotBreakdown(periodSessions, metric)
        : const [];
    final List<PbStep> pbSteps = premium ? buildPbTimeline(periodSessions, metric) : const [];
```

Corpo (righe 174-201) diventa:

```dart
                            const SizedBox(height: KiteSpacing.s4),
                            _MetricChips(
                              colors: colors,
                              selected: metric,
                              premium: premium,
                              onSelect: (TrendMetric m) => setState(() => _metric = m),
                              onLocked: () => context.push(KiteRoutes.paywall),
                            ),
                            const SizedBox(height: KiteSpacing.s3),
                            _TrendChartCard(
                              colors: colors,
                              metric: metric,
                              series: series,
                              pb: metric == TrendMetric.maxHeight ? profile.bestHeightM : null,
                            ),
                            const SizedBox(height: KiteSpacing.s3),
                            Row(
                              children: [
                                Expanded(
                                  child: _foilTile(
                                    colors,
                                    currentAvg.avgFoilPct,
                                    previousAvg?.avgFoilPct,
                                  ),
                                ),
                                const SizedBox(width: KiteSpacing.s2),
                                Expanded(
                                  child: _pumpTile(
                                    colors,
                                    currentAvg.avgPumpPerMin,
                                    previousAvg?.avgPumpPerMin,
                                  ),
                                ),
                              ],
                            ),
                            if (!premium) ...[
                              const SizedBox(height: KiteSpacing.s3),
                              _DeepTrendsUpsell(
                                colors: colors,
                                onTap: () => context.push(KiteRoutes.paywall),
                              ),
                            ] else ...[
                              if (spotRows.isNotEmpty) ...[
                                const SizedBox(height: KiteSpacing.s3),
                                _SpotBreakdownCard(colors: colors, metric: metric, rows: spotRows),
                              ],
                              if (pbSteps.isNotEmpty) ...[
                                const SizedBox(height: KiteSpacing.s3),
                                _PbTimelineCard(colors: colors, metric: metric, steps: pbSteps),
                              ],
                            ],
                            const SizedBox(height: KiteSpacing.s6),
```

Sostituisci `_MaxHeightChartCard` (righe 525-638) e `_MaxHeightPainter` (righe 640-745) con:

```dart
// ── Chip metrica ────────────────────────────────────────────────────────

/// Le chip premium restano visibili e leggibili (l'utente deve sapere che
/// cosa gli manca) ma con un lucchetto: il tap porta al paywall invece di
/// cambiare il grafico.
class _MetricChips extends StatelessWidget {
  const _MetricChips({
    required this.colors,
    required this.selected,
    required this.premium,
    required this.onSelect,
    required this.onLocked,
  });

  final KiteColors colors;
  final TrendMetric selected;
  final bool premium;
  final ValueChanged<TrendMetric> onSelect;
  final VoidCallback onLocked;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: TrendMetric.values.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (BuildContext context, int i) {
          final TrendMetric metric = TrendMetric.values[i];
          final bool locked = metric.isPremium && !premium;
          final bool isSelected = metric == selected;
          return Semantics(
            button: true,
            selected: isSelected,
            label: locked ? '${metric.chipLabel} — Kite Pro' : metric.chipLabel,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: locked ? onLocked : () => onSelect(metric),
              child: Container(
                alignment: Alignment.center,
                constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                padding: const EdgeInsets.symmetric(horizontal: 13),
                decoration: BoxDecoration(
                  color: isSelected ? colors.bgSurface : Colors.transparent,
                  border: Border.all(
                    color: isSelected ? colors.hairlineStrong : colors.hairline,
                  ),
                  borderRadius: BorderRadius.circular(KiteRadii.r1),
                ),
                child: Text(
                  locked ? '${metric.chipLabel} ✦' : metric.chipLabel,
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontWeight: FontWeight.w600,
                    fontSize: 9.5,
                    letterSpacing: 0.1 * 9.5,
                    color: locked
                        ? colors.textTertiary
                        : (isSelected ? colors.textPrimary : colors.textSecondary),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

// ── Card grafico della metrica selezionata ──────────────────────────────

class _TrendChartCard extends StatelessWidget {
  const _TrendChartCard({
    required this.colors,
    required this.metric,
    required this.series,
    required this.pb,
  });

  final KiteColors colors;
  final TrendMetric metric;
  final TrendSeries series;

  /// PB di sempre (`profileStatsProvider.bestHeightM`) — esiste solo per
  /// l'altezza: per le altre metriche il badge mostra il best della serie,
  /// mai un "PB" che non abbiamo calcolato per davvero.
  final double? pb;

  @override
  Widget build(BuildContext context) {
    final bool hasData = series.points.isNotEmpty;
    final int? pct = series.changePct;
    final double? best = pb ?? series.best?.value;
    final String? badge = best == null
        ? null
        : (pct == null
              ? 'PB ${best.toStringAsFixed(metric.decimals)}'
              : '${pct >= 0 ? '+' : ''}$pct% · PB ${best.toStringAsFixed(metric.decimals)}');

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.bgMap,
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              MonoLabel(
                '${metric.title} · ultime ${series.points.length}',
                color: colors.textTertiary,
              ),
              if (badge != null)
                Text(
                  badge,
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontWeight: FontWeight.w500,
                    fontSize: 9.5,
                    color: colors.signal,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 96,
            child: hasData
                ? CustomPaint(
                    painter: _TrendPainter(
                      values: [for (final TrendPoint p in series.points) p.value],
                      movingAvg: series.movingAvg,
                      unit: metric.unit,
                      lineColor: colors.signal,
                      avgColor: colors.measure,
                      gridColor: colors.hairlineSubtle,
                      strongGridColor: colors.hairline,
                      axisLabelColor: colors.textTertiary,
                    ),
                  )
                : Center(
                    child: Text(
                      'Nessun dato per questa metrica nel periodo',
                      textAlign: TextAlign.center,
                      style: KiteText.note(color: colors.textTertiary),
                    ),
                  ),
          ),
          if (hasData) ...[
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _dayMonthLabel(series.points.first.date),
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontWeight: FontWeight.w400,
                    fontSize: 8,
                    color: colors.textTertiary,
                  ),
                ),
                Text(
                  _dayMonthLabel(series.points.last.date),
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontWeight: FontWeight.w400,
                    fontSize: 8,
                    color: colors.textTertiary,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Linea del valore + linea della media mobile — ui-spec §2 "Charts":
/// piatto `bg.map` (dalla card), max 3 gridline, nessuna legenda (la media
/// mobile è la linea sottile ciano, la sola convenzione già usata altrove
/// per "misura derivata"). Statico, niente animazione: un `CustomPainter`
/// che finisce in un frame è banale da testare.
class _TrendPainter extends CustomPainter {
  const _TrendPainter({
    required this.values,
    required this.movingAvg,
    required this.unit,
    required this.lineColor,
    required this.avgColor,
    required this.gridColor,
    required this.strongGridColor,
    required this.axisLabelColor,
  });

  final List<double> values;
  final List<double> movingAvg;
  final String unit;
  final Color lineColor;
  final Color avgColor;
  final Color gridColor;
  final Color strongGridColor;
  final Color axisLabelColor;

  static const double _padTop = 6;
  static const double _padBottom = 8;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty || size.width <= 0 || size.height <= 0) return;

    final double maxV = values.reduce((a, b) => a > b ? a : b);
    double axisMax = maxV.ceilToDouble();
    if (axisMax <= maxV) axisMax += 1;
    if (axisMax <= 0) axisMax = 1;

    final double plotH = size.height - _padTop - _padBottom;
    final double plotW = size.width;

    final double y1 = _padTop + plotH * 0.2;
    final double y2 = _padTop + plotH * 0.55;
    final double yBase = _padTop + plotH;
    canvas.drawLine(Offset(0, y1), Offset(plotW, y1), Paint()..color = gridColor..strokeWidth = 1);
    canvas.drawLine(Offset(0, y2), Offset(plotW, y2), Paint()..color = gridColor..strokeWidth = 1);
    canvas.drawLine(
      Offset(0, yBase),
      Offset(plotW, yBase),
      Paint()..color = strongGridColor..strokeWidth = 1,
    );

    Offset pointAt(List<double> series, int i) {
      final double x = series.length == 1 ? plotW / 2 : plotW * i / (series.length - 1);
      final double v = series[i].clamp(0, axisMax);
      return Offset(x, _padTop + plotH * (1 - v / axisMax));
    }

    Path pathFor(List<double> series) {
      final Path path = Path();
      for (var i = 0; i < series.length; i++) {
        final Offset o = pointAt(series, i);
        if (i == 0) {
          path.moveTo(o.dx, o.dy);
        } else {
          path.lineTo(o.dx, o.dy);
        }
      }
      return path;
    }

    if (movingAvg.length == values.length && values.length > 1) {
      canvas.drawPath(
        pathFor(movingAvg),
        Paint()
          ..color = avgColor.withValues(alpha: 0.7)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
    }

    canvas.drawPath(
      pathFor(values),
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    canvas.drawCircle(pointAt(values, values.length - 1), 4, Paint()..color = lineColor);

    final TextPainter tp = TextPainter(
      text: TextSpan(
        text: '${axisMax.toInt()} $unit',
        style: TextStyle(fontFamily: 'IBMPlexMono', fontSize: 7.5, color: axisLabelColor),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, const Offset(4, 2));
  }

  @override
  bool shouldRepaint(covariant _TrendPainter oldDelegate) =>
      !identical(values, oldDelegate.values) ||
      !identical(movingAvg, oldDelegate.movingAvg) ||
      unit != oldDelegate.unit ||
      lineColor != oldDelegate.lineColor;
}

// ── Upsell (utente gratis) ──────────────────────────────────────────────

class _DeepTrendsUpsell extends StatelessWidget {
  const _DeepTrendsUpsell({required this.colors, required this.onTap});

  final KiteColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Trend avanzati con Kite Pro',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            border: Border.all(color: colors.coach.withValues(alpha: 0.4)),
            borderRadius: BorderRadius.circular(KiteRadii.r2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MonoLabel('KITE PRO', color: colors.coach),
              const SizedBox(height: 10),
              Text(
                'Trend avanzati con Kite Pro',
                style: TextStyle(
                  fontFamily: 'Archivo',
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Airtime, velocità, foil, pump e gybe nel tempo, il meglio per ogni spot e la storia dei tuoi record.',
                style: TextStyle(
                  fontFamily: 'Archivo',
                  fontWeight: FontWeight.w400,
                  fontSize: 11.5,
                  height: 1.5,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Breakdown per spot (premium) ────────────────────────────────────────

class _SpotBreakdownCard extends StatelessWidget {
  const _SpotBreakdownCard({required this.colors, required this.metric, required this.rows});

  final KiteColors colors;
  final TrendMetric metric;
  final List<SpotTrendRow> rows;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Best per spot',
            style: TextStyle(
              fontFamily: 'Archivo',
              fontWeight: FontWeight.w600,
              fontSize: 13,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          MonoLabel('${metric.title.toUpperCase()} · ${metric.unit}', color: colors.textTertiary),
          const SizedBox(height: 12),
          for (final SpotTrendRow row in rows) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      row.spot,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Archivo',
                        fontWeight: FontWeight.w500,
                        fontSize: 12.5,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '${row.sessions}×',
                    style: TextStyle(
                      fontFamily: 'IBMPlexMono',
                      fontWeight: FontWeight.w400,
                      fontSize: 9.5,
                      color: colors.textTertiary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    row.best.toStringAsFixed(metric.decimals),
                    style: TextStyle(
                      fontFamily: 'IBMPlexMono',
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                      color: colors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ── Timeline dei PB (premium) ───────────────────────────────────────────

class _PbTimelineCard extends StatelessWidget {
  const _PbTimelineCard({required this.colors, required this.metric, required this.steps});

  final KiteColors colors;
  final TrendMetric metric;
  final List<PbStep> steps;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'I tuoi PB nel tempo',
            style: TextStyle(
              fontFamily: 'Archivo',
              fontWeight: FontWeight.w600,
              fontSize: 13,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 12),
          for (final PbStep step in steps) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                children: [
                  Text(
                    _dayMonthLabel(step.at),
                    style: TextStyle(
                      fontFamily: 'IBMPlexMono',
                      fontWeight: FontWeight.w400,
                      fontSize: 9.5,
                      color: colors.textTertiary,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${step.value.toStringAsFixed(metric.decimals)} ${metric.unit}',
                    style: TextStyle(
                      fontFamily: 'IBMPlexMono',
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                      color: colors.signal,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
```

`_bestHeight` (righe 263-267) resta: lo usa ancora `_SessionRow` (riga 769).

- [ ] **Step 4: Esegui e verifica che passi**

```
flutter test test/data/trends_providers_test.dart test/ui/history_test.dart
flutter analyze
flutter test
```

Atteso: 10 test verdi in `trends_providers_test.dart`, `history_test.dart` verde (i test esistenti su righe, PB, segmentato e raggruppamento per mese non cambiano: la metrica di default resta l'altezza), `flutter analyze` 0 issue, suite completa verde. Verifica manuale: da utente gratis le chip VELOCITÀ/FOIL %/… mostrano `✦` e portano al paywall; da utente Pro il grafico cambia metrica e sotto compaiono "Best per spot" e "I tuoi PB nel tempo".

- [ ] **Step 5: Commit**

```
git add lib/data/trends_providers.dart lib/ui/screens/history/history_screen.dart test/data/trends_providers_test.dart test/ui/history_test.dart
git commit -m "feat(history): trend avanzati premium — metriche, media mobile, breakdown per spot, timeline PB (N50)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E10.6: Spot intelligence — RPC `spot_stats`/`spot_sessions_today` con soglia di privacy, sezione premium su Spot

**Chiude:** N51
**Files:**
- Create: `supabase/migrations/20260911090000_spot_intelligence.sql`
- Create: `tool/sql/smoke_spot_intelligence.sql`
- Create: `lib/data/community/spot_stats_repository.dart`
- Modify: `lib/ui/screens/spot/spot_screen.dart:1-29` (doc di libreria), `:31-49` (import), `:184-196` (blocco "Today at this spot"), `:688-756` (`_SpotSessionRow` sul nuovo modello) + nuove card in coda al file
- Modify: `lib/domain/community_models.dart:190` e `:235-238` (campo `todaySessions` rimosso), `lib/data/mock/mock_data.dart:139` (uso corrispondente) e la costante `mockSpotTodaySessions` che resta senza consumatori
- Test: `tool/sql/smoke_spot_intelligence.sql`, `test/data/spot_stats_repository_test.dart` (nuovo), `test/ui/spot_test.dart` (3 test nuovi in coda)
**Interfaces:**
- Consumes: `public.sessions`/`public.session_metrics`/`public.profiles`/`public.blocked_users` (`20260804113544_core.sql:39-69`, `20260804114313_social.sql:55-60`); `tool/db.sh psql|push` (E0.6); convenzione smoke `do $$ … exception … end $$;` (`tool/sql/smoke_spot_groups.sql`); lato client `supabaseClientProvider` (`lib/data/remote/supabase_providers.dart:19`), `spotInfoRealProvider` (`lib/data/community/spot_repository.dart:158`), `premiumEntitlementProvider` (E10.10+), `KiteLog.w`, `KiteRoutes.paywall`.
- Produces:
  - `public.spot_sessions_today(p_spot uuid, p_since timestamptz) returns table (session_id text, user_id uuid, display_name text, username citext, avatar_url text, sport text, started_at timestamptz, duration_s integer, max_jump_m double precision, foil_time_s double precision)` — security definer, execute a `authenticated, anon`, solo sessioni `visibility='public'`, `p_since` clampato a 48 h, esclude i blocchi reciproci, max 20 righe.
  - `public.spot_stats(p_spot uuid, p_utc_offset_seconds integer default null) returns table (riders_count integer, sessions_count integer, sessions_30d integer, best_hour_start smallint, best_hour_end smallint, best_month smallint, record_jump_m double precision, record_speed_kn double precision, suppressed boolean)` — security definer, execute a `authenticated, anon`, **una riga sempre**: con meno di `kSpotStatsMinRiders = 5` rider distinti tutti i campi sono `null` e `suppressed = true`.
  - `lib/data/community/spot_stats_repository.dart` → `class SpotStats`, `class SpotTodaySession`, `abstract interface class SpotStatsApi`, `SupabaseSpotStatsApi`, `SpotStatsRepository`, provider `spotStatsApiProvider` (`Provider<SpotStatsApi?>`), `spotStatsRepositoryProvider` (`Provider<SpotStatsRepository?>`), `spotStatsProvider` (`FutureProvider.family<SpotStats?, String>`), `spotTodaySessionsProvider` (`FutureProvider.family<List<SpotTodaySession>, String>`).
  - `SpotInfo` senza il campo morto `todaySessions`.

**Perimetro (decisione).** `spot_sessions_today` è **community e resta gratis**: è la stessa informazione del feed, filtrata per spot, e la community non va mai dietro paywall (BRIEF). Premium è la sola sezione "Intelligence" — aggregati storici, fascia oraria e mese migliori, record dello spot — cioè il benefit "Spot intelligence" del paywall (E5.1).

**Soglia di privacy.** Gli aggregati sono calcolati su sessioni `public`, ma un aggregato su pochi rider è di fatto un dato personale ("l'unico che va lì di mattina"): sotto 5 rider distinti la RPC non restituisce numeri, restituisce `suppressed = true` e la UI dice perché. La soglia sta **nella funzione**, non nel client: un client modificato non può abbassarla.

**Deviazione motivata** rispetto al fix dell'audit ("mese/ora migliori incrociando `session_metrics` e `weather_cache`"): `weather_cache` è una cache di *previsione* per coordinate arrotondate con TTL 30 minuti (`20260804124329_weather_cache.sql`), non uno storico, e `sessions.conditions` non viene mai scritto (nessun writer in `lib/data/sync/`). Non esiste quindi alcun vento storico da incrociare: inventarne uno sarebbe un numero falso. La fascia migliore viene perciò dall'unico dato reale che abbiamo — *quando la gente ci va davvero* — ed è etichettata come tale ("quando si va in acqua qui"), non come previsione.

- [ ] **Step 1: Scrivi il test che fallisce**

Crea `tool/sql/smoke_spot_intelligence.sql`:

```sql
-- Smoke test per 20260911090000_spot_intelligence.sql.
-- Gira come ruolo "postgres": tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_spot_intelligence.sql
-- Stessa tecnica di smoke_spot_groups.sql: transazione + rollback, utenti
-- finti dentro la transazione (il trigger handle_new_user crea i profiles),
-- `set local role` per impersonare, blocchi do/exception per cio' che DEVE
-- fallire.

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('11111111-0000-0000-0000-000000000001', 'si-1@smoke.test'),
  ('11111111-0000-0000-0000-000000000002', 'si-2@smoke.test'),
  ('11111111-0000-0000-0000-000000000003', 'si-3@smoke.test'),
  ('11111111-0000-0000-0000-000000000004', 'si-4@smoke.test'),
  ('11111111-0000-0000-0000-000000000005', 'si-5@smoke.test');

insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('22222222-0000-0000-0000-000000000001', 'Smoke Spot Intelligence', 37.86, 12.46, 'IT', 'community', 'smoke');

-- 4 rider, una sessione pubblica ciascuno: sotto la soglia k=5.
insert into public.sessions (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
select
  'si-session-' || i,
  ('11111111-0000-0000-0000-00000000000' || i)::uuid,
  'wing',
  '22222222-0000-0000-0000-000000000001',
  now() - interval '2 hours',
  3600,
  'public',
  now()
from generate_series(1, 4) as i;

insert into public.session_metrics (session_id, metrics, max_jump_m, max_speed_kn)
select 'si-session-' || i, '{}'::jsonb, 5.0 + i, 20.0 + i from generate_series(1, 4) as i;

-- ============================================================
-- 1. Sotto soglia: suppressed = true, nessun numero.
-- ============================================================
do $$
declare r record;
begin
  select * into r from public.spot_stats('22222222-0000-0000-0000-000000000001');
  if r is null then raise exception 'spot_stats: attesa una riga anche sotto soglia'; end if;
  if not r.suppressed then raise exception 'spot_stats: con 4 rider doveva sopprimere'; end if;
  if r.riders_count is not null or r.record_jump_m is not null then
    raise exception 'spot_stats: soppressa ma con numeri dentro (%, %)', r.riders_count, r.record_jump_m;
  end if;
  raise notice 'OK: spot_stats sopprime sotto i 5 rider';
end $$;

-- ============================================================
-- 2. Quinto rider: la soglia e' raggiunta, i numeri escono.
-- ============================================================
insert into public.sessions (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values ('si-session-5', '11111111-0000-0000-0000-000000000005', 'wing',
        '22222222-0000-0000-0000-000000000001', now() - interval '3 hours', 3600, 'public', now());
insert into public.session_metrics (session_id, metrics, max_jump_m, max_speed_kn)
values ('si-session-5', '{}'::jsonb, 9.5, 31.2);

do $$
declare r record;
begin
  select * into r from public.spot_stats('22222222-0000-0000-0000-000000000001');
  if r.suppressed then raise exception 'spot_stats: con 5 rider non doveva sopprimere'; end if;
  if r.riders_count <> 5 then raise exception 'spot_stats: attesi 5 rider, trovati %', r.riders_count; end if;
  if r.sessions_count <> 5 then raise exception 'spot_stats: attese 5 sessioni, trovate %', r.sessions_count; end if;
  if r.sessions_30d <> 5 then raise exception 'spot_stats: attese 5 sessioni in 30gg, trovate %', r.sessions_30d; end if;
  if r.record_jump_m <> 9.5 then raise exception 'spot_stats: record salto atteso 9.5, trovato %', r.record_jump_m; end if;
  if r.record_speed_kn <> 31.2 then raise exception 'spot_stats: record velocita'' atteso 31.2, trovato %', r.record_speed_kn; end if;
  if r.best_hour_end <> least(r.best_hour_start + 3, 24) then
    raise exception 'spot_stats: la fascia migliore deve essere di 3 ore troncate a 24 (% -> %)',
      r.best_hour_start, r.best_hour_end;
  end if;
  raise notice 'OK: spot_stats restituisce gli aggregati sopra soglia';
end $$;

-- ============================================================
-- 3. Le sessioni private non entrano in nessun conteggio.
-- ============================================================
insert into public.sessions (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values ('si-private', '11111111-0000-0000-0000-000000000001', 'wing',
        '22222222-0000-0000-0000-000000000001', now() - interval '1 hour', 3600, 'private', now());

do $$
declare r record;
begin
  select * into r from public.spot_stats('22222222-0000-0000-0000-000000000001');
  if r.sessions_count <> 5 then
    raise exception 'spot_stats: una sessione privata e'' finita negli aggregati (% sessioni)', r.sessions_count;
  end if;
  raise notice 'OK: spot_stats ignora le sessioni private';
end $$;

-- ============================================================
-- 4. spot_sessions_today: solo pubbliche, finestra clampata a 48h.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-0000-0000-0000-000000000002","role":"authenticated"}', true);

do $$
declare n integer;
begin
  select count(*) into n from public.spot_sessions_today(
    '22222222-0000-0000-0000-000000000001', now() - interval '12 hours');
  if n <> 5 then raise exception 'spot_sessions_today: attese 5 sessioni pubbliche, trovate %', n; end if;

  -- p_since assurdo (un anno fa): il clamp a 48h non deve farlo passare.
  select count(*) into n from public.spot_sessions_today(
    '22222222-0000-0000-0000-000000000001', now() - interval '365 days');
  if n <> 5 then raise exception 'spot_sessions_today: il clamp a 48h non ha funzionato (% righe)', n; end if;
  raise notice 'OK: spot_sessions_today filtra pubbliche e clampa la finestra';
end $$;

-- ============================================================
-- 5. Un utente bloccato sparisce dalla lista di oggi.
-- ============================================================
insert into public.blocked_users (blocker_id, blocked_id)
values ('11111111-0000-0000-0000-000000000002', '11111111-0000-0000-0000-000000000001');

do $$
declare n integer;
begin
  select count(*) into n from public.spot_sessions_today(
    '22222222-0000-0000-0000-000000000001', now() - interval '12 hours');
  if n <> 4 then raise exception 'spot_sessions_today: atteso 4 dopo il blocco, trovate %', n; end if;
  raise notice 'OK: spot_sessions_today esclude gli utenti bloccati';
end $$;

reset role;

rollback;

\echo 'SMOKE SPOT INTELLIGENCE: tutti i controlli superati.'
```

Crea `test/data/spot_stats_repository_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/community/spot_stats_repository.dart';
import 'package:kite/domain/sport.dart';

class _FakeSpotStatsApi implements SpotStatsApi {
  _FakeSpotStatsApi({this.stats, this.sessions = const []});

  final Map<String, dynamic>? stats;
  final List<Map<String, dynamic>> sessions;
  final List<DateTime> sinceCalls = [];

  @override
  Future<Map<String, dynamic>?> fetchStats(String spotId, {int? utcOffsetSeconds}) async => stats;

  @override
  Future<List<Map<String, dynamic>>> fetchTodaySessions(String spotId, DateTime since) async {
    sinceCalls.add(since);
    return sessions;
  }
}

void main() {
  test('SpotStats.fromRow legge la riga soppressa senza inventare numeri', () async {
    final SpotStatsRepository repo = SpotStatsRepository(
      _FakeSpotStatsApi(
        stats: {
          'riders_count': null,
          'sessions_count': null,
          'sessions_30d': null,
          'best_hour_start': null,
          'best_hour_end': null,
          'best_month': null,
          'record_jump_m': null,
          'record_speed_kn': null,
          'suppressed': true,
        },
      ),
    );

    final SpotStats? stats = await repo.stats('spot-1');
    expect(stats, isNotNull);
    expect(stats!.suppressed, isTrue);
    expect(stats.ridersCount, isNull);
    expect(stats.recordJumpM, isNull);
    expect(stats.bestWindowLabel, isNull);
  });

  test('SpotStats.fromRow costruisce la fascia oraria e il mese migliori', () async {
    final SpotStatsRepository repo = SpotStatsRepository(
      _FakeSpotStatsApi(
        stats: {
          'riders_count': 12,
          'sessions_count': 88,
          'sessions_30d': 9,
          'best_hour_start': 15,
          'best_hour_end': 18,
          'best_month': 7,
          'record_jump_m': 9.5,
          'record_speed_kn': 31.2,
          'suppressed': false,
        },
      ),
    );

    final SpotStats stats = (await repo.stats('spot-1'))!;
    expect(stats.suppressed, isFalse);
    expect(stats.ridersCount, 12);
    expect(stats.sessions30d, 9);
    expect(stats.bestWindowLabel, '15:00–18:00');
    expect(stats.bestMonthLabel, 'LUGLIO');
    expect(stats.recordJumpM, 9.5);
    expect(stats.recordSpeedKn, 31.2);
  });

  test('todaySessions: la finestra parte dalla mezzanotte locale', () async {
    final _FakeSpotStatsApi api = _FakeSpotStatsApi(
      sessions: [
        {
          'session_id': 's1',
          'user_id': 'u1',
          'display_name': 'Marco Fadda',
          'username': 'marco',
          'avatar_url': null,
          'sport': 'wing',
          'started_at': '2026-09-05T09:00:00.000Z',
          'duration_s': 5400,
          'max_jump_m': 7.9,
          'foil_time_s': 1862.0,
        },
      ],
    );
    final SpotStatsRepository repo = SpotStatsRepository(api);
    final DateTime now = DateTime(2026, 9, 5, 14, 30);

    final List<SpotTodaySession> rows = await repo.todaySessions('spot-1', now: now);

    expect(api.sinceCalls.single, DateTime(2026, 9, 5));
    expect(rows.single.riderName, 'Marco Fadda');
    expect(rows.single.sport, Sport.wing);
    expect(rows.single.maxJumpM, 7.9);
    expect(rows.single.foilTimeLabel, '31:02');
  });

  test('riga senza display_name ricade sullo username, mai su un nome inventato', () async {
    final SpotStatsRepository repo = SpotStatsRepository(
      _FakeSpotStatsApi(
        sessions: [
          {
            'session_id': 's1',
            'user_id': 'u1',
            'display_name': null,
            'username': 'kite_luca',
            'avatar_url': null,
            'sport': 'kite',
            'started_at': '2026-09-05T09:00:00.000Z',
            'duration_s': 3600,
            'max_jump_m': null,
            'foil_time_s': null,
          },
        ],
      ),
    );

    final List<SpotTodaySession> rows = await repo.todaySessions('spot-1', now: DateTime(2026, 9, 5, 14));
    expect(rows.single.riderName, 'kite_luca');
    expect(rows.single.maxJumpM, isNull);
    expect(rows.single.foilTimeLabel, isNull);
  });
}
```

In coda al `main` di `test/ui/spot_test.dart` aggiungi (dentro il gruppo "real spot + real weather", riusando `onlineOverrides`/`spotRow`):

```dart
    testWidgets('lista "Oggi a questo spot" dalle sessioni pubbliche reali', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: [
            ...onlineOverrides(spotRow: spotRow(), hourly: [_hourAtLocal(DateTime.now())]),
            spotStatsRepositoryProvider.overrideWithValue(
              SpotStatsRepository(
                _FakeSpotStatsApi(
                  sessions: [
                    {
                      'session_id': 's1',
                      'user_id': 'u1',
                      'display_name': 'Marco Fadda',
                      'username': 'marco',
                      'avatar_url': null,
                      'sport': 'wing',
                      'started_at': DateTime.now().toUtc().toIso8601String(),
                      'duration_s': 5400,
                      'max_jump_m': 7.9,
                      'foil_time_s': 1862.0,
                    },
                  ],
                ),
              ),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('OGGI A QUESTO SPOT'), findsOneWidget);
      expect(find.text('Marco Fadda'), findsOneWidget);
      expect(find.text('7.90'), findsOneWidget);
    });

    testWidgets('Intelligence: utente gratis vede l\'upsell, non i numeri', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: [
            ...onlineOverrides(spotRow: spotRow(), hourly: [_hourAtLocal(DateTime.now())]),
            spotStatsRepositoryProvider.overrideWithValue(
              SpotStatsRepository(_FakeSpotStatsApi(stats: _statsRow())),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Intelligence dello spot con Kite Pro'), findsOneWidget);
      expect(find.text('15:00–18:00'), findsNothing);
      expect(find.text('9.50'), findsNothing);
    });

    testWidgets('Intelligence: utente Pro vede fascia, mese e record reali', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: [
            ...onlineOverrides(spotRow: spotRow(), hourly: [_hourAtLocal(DateTime.now())]),
            premiumEntitlementProvider.overrideWith((ref) async => true),
            spotStatsRepositoryProvider.overrideWithValue(
              SpotStatsRepository(_FakeSpotStatsApi(stats: _statsRow())),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('QUANDO SI VA IN ACQUA QUI'), findsOneWidget);
      expect(find.text('15:00–18:00'), findsOneWidget);
      expect(find.text('LUGLIO'), findsOneWidget);
      expect(find.text('9.50'), findsOneWidget);
      expect(find.textContaining('12 rider'), findsOneWidget);
    });

    testWidgets('Intelligence soppressa: dice perché, non mostra zeri', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: [
            ...onlineOverrides(spotRow: spotRow(), hourly: [_hourAtLocal(DateTime.now())]),
            premiumEntitlementProvider.overrideWith((ref) async => true),
            spotStatsRepositoryProvider.overrideWithValue(
              SpotStatsRepository(
                _FakeSpotStatsApi(
                  stats: {
                    'riders_count': null,
                    'sessions_count': null,
                    'sessions_30d': null,
                    'best_hour_start': null,
                    'best_hour_end': null,
                    'best_month': null,
                    'record_jump_m': null,
                    'record_speed_kn': null,
                    'suppressed': true,
                  },
                ),
              ),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Troppo pochi rider pubblici qui per statistiche anonime.'),
        findsOneWidget,
      );
      expect(find.text('0'), findsNothing);
    });
```

con, in cima al file, la fake condivisa e la riga di comodo:

```dart
class _FakeSpotStatsApi implements SpotStatsApi {
  _FakeSpotStatsApi({this.stats, this.sessions = const []});

  final Map<String, dynamic>? stats;
  final List<Map<String, dynamic>> sessions;

  @override
  Future<Map<String, dynamic>?> fetchStats(String spotId, {int? utcOffsetSeconds}) async => stats;

  @override
  Future<List<Map<String, dynamic>>> fetchTodaySessions(String spotId, DateTime since) async => sessions;
}

Map<String, dynamic> _statsRow() => {
  'riders_count': 12,
  'sessions_count': 88,
  'sessions_30d': 9,
  'best_hour_start': 15,
  'best_hour_end': 18,
  'best_month': 7,
  'record_jump_m': 9.5,
  'record_speed_kn': 31.2,
  'suppressed': false,
};
```

e gli import `import 'package:kite/data/community/spot_stats_repository.dart';`, `import 'package:kite/data/iap/iap_providers.dart';`.

- [ ] **Step 2: Esegui e verifica che fallisca**

```
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_spot_intelligence.sql
flutter test test/data/spot_stats_repository_test.dart test/ui/spot_test.dart
```

Atteso: `ERROR: function public.spot_stats(unknown) does not exist`; i test Dart non compilano (`Couldn't resolve the package 'kite/data/community/spot_stats_repository.dart'`).

- [ ] **Step 3: Implementazione minima**

Crea `supabase/migrations/20260911090000_spot_intelligence.sql`:

```sql
-- Spot intelligence (fase 3, E10.6): statistiche aggregate di uno spot e
-- lista delle sessioni pubbliche di oggi.
--
-- Privacy: gli aggregati girano solo su sessioni `visibility = 'public'` e
-- solo se allo spot ci sono almeno 5 rider distinti. Sotto quella soglia la
-- funzione restituisce una riga con tutti i campi a null e `suppressed`
-- true: un aggregato su due o tre persone e' di fatto un dato personale
-- ("l'unico che ci va di mattina"). La soglia sta qui, non nel client:
-- un'app modificata non puo' abbassarla.
--
-- Fuso orario: `spots` non ha una colonna timezone. `p_utc_offset_seconds`
-- lascia al chiamante la possibilita' di passare l'offset vero dello spot
-- (Open-Meteo lo restituisce nel payload della function `weather`); quando
-- e' null si ricade su una stima dalla longitudine (15 gradi = 1 ora, senza
-- ora legale). La fascia oraria e' larga 3 ore proprio per assorbire quella
-- approssimazione, ed e' etichettata in UI come "quando si va in acqua qui",
-- mai come previsione.

create or replace function public.spot_stats(
  p_spot uuid,
  p_utc_offset_seconds integer default null
) returns table (
  riders_count integer,
  sessions_count integer,
  sessions_30d integer,
  best_hour_start smallint,
  best_hour_end smallint,
  best_month smallint,
  record_jump_m double precision,
  record_speed_kn double precision,
  suppressed boolean
) language plpgsql stable security definer set search_path = public as $$
declare
  k_min_riders constant integer := 5;
  v_offset integer;
  v_riders integer;
  v_sessions integer;
  v_30d integer;
  v_hour smallint;
  v_month smallint;
  v_jump double precision;
  v_speed double precision;
begin
  select coalesce(p_utc_offset_seconds, (round(s.lon / 15.0) * 3600)::integer)
    into v_offset
  from public.spots s
  where s.id = p_spot;

  if v_offset is null then
    -- Spot inesistente: nessun dato, ma nemmeno un errore (la pagina spot
    -- gestisce gia' il "non trovato" altrove).
    return query select null::integer, null::integer, null::integer,
                        null::smallint, null::smallint, null::smallint,
                        null::double precision, null::double precision, true;
    return;
  end if;

  select count(distinct s.user_id)::integer,
         count(*)::integer,
         count(*) filter (where s.started_at >= now() - interval '30 days')::integer
    into v_riders, v_sessions, v_30d
  from public.sessions s
  where s.spot_id = p_spot and s.visibility = 'public';

  if coalesce(v_riders, 0) < k_min_riders then
    return query select null::integer, null::integer, null::integer,
                        null::smallint, null::smallint, null::smallint,
                        null::double precision, null::double precision, true;
    return;
  end if;

  -- Ora di partenza piu' frequente, in ora locale dello spot. `at time zone
  -- 'UTC'` prima della somma: senza, `extract` userebbe il TimeZone della
  -- sessione psql/PostgREST e il risultato dipenderebbe da chi chiama.
  -- La fascia e' [h, h+3) troncata a 24.
  select extract(hour from (s.started_at at time zone 'UTC') + make_interval(secs => v_offset))::smallint
    into v_hour
  from public.sessions s
  where s.spot_id = p_spot and s.visibility = 'public'
  group by 1
  order by count(*) desc, 1
  limit 1;

  select extract(month from (s.started_at at time zone 'UTC') + make_interval(secs => v_offset))::smallint
    into v_month
  from public.sessions s
  where s.spot_id = p_spot and s.visibility = 'public'
  group by 1
  order by count(*) desc, 1
  limit 1;

  select max(m.max_jump_m), max(m.max_speed_kn)
    into v_jump, v_speed
  from public.sessions s
  join public.session_metrics m on m.session_id = s.id
  where s.spot_id = p_spot and s.visibility = 'public';

  return query select v_riders, v_sessions, v_30d,
                      v_hour,
                      least(v_hour + 3, 24)::smallint,
                      v_month,
                      v_jump, v_speed, false;
end $$;

revoke execute on function public.spot_stats(uuid, integer) from public;
grant execute on function public.spot_stats(uuid, integer) to authenticated, anon;

-- Sessioni pubbliche di oggi allo spot. `p_since` e' la mezzanotte locale
-- del chiamante (il fuso del client), clampata a 48 ore: un client
-- modificato non puo' usarla per farsi dare l'intero storico. Esclude i
-- blocchi in entrambe le direzioni, come il feed.
create or replace function public.spot_sessions_today(
  p_spot uuid,
  p_since timestamptz
) returns table (
  session_id text,
  user_id uuid,
  display_name text,
  username citext,
  avatar_url text,
  sport text,
  started_at timestamptz,
  duration_s integer,
  max_jump_m double precision,
  foil_time_s double precision
) language sql stable security definer set search_path = public as $$
  select s.id, s.user_id, p.display_name, p.username, p.avatar_url,
         s.sport, s.started_at, s.duration_s, m.max_jump_m, m.foil_time_s
  from public.sessions s
  join public.profiles p on p.id = s.user_id
  left join public.session_metrics m on m.session_id = s.id
  where s.spot_id = p_spot
    and s.visibility = 'public'
    and s.started_at >= greatest(p_since, now() - interval '48 hours')
    and s.started_at <= now()
    and not exists (
      select 1 from public.blocked_users b
      where (b.blocker_id = auth.uid() and b.blocked_id = s.user_id)
         or (b.blocker_id = s.user_id and b.blocked_id = auth.uid())
    )
  order by s.started_at desc
  limit 20;
$$;

revoke execute on function public.spot_sessions_today(uuid, timestamptz) from public;
grant execute on function public.spot_sessions_today(uuid, timestamptz) to authenticated, anon;
```

Crea `lib/data/community/spot_stats_repository.dart`:

```dart
/// Spot intelligence (E10.6) — le due RPC `spot_stats`/`spot_sessions_today`
/// della migration 20260911090000. Stessa divisione di
/// `spot_repository.dart`: [SpotStatsApi] è un contratto agnostico dalla
/// rete (solo `Map`/`List`), [SupabaseSpotStatsApi] è l'unica
/// implementazione vera, [SpotStatsRepository] trasforma le righe in
/// modelli.
///
/// Data honesty: ogni campo numerico è nullable e nasce `null` se il server
/// non lo manda. `SpotStats.suppressed` significa "il server si è rifiutato
/// di rispondere per privacy", ed è diverso da "zero".
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/kite_log.dart';
import '../../domain/sport.dart';
import '../remote/supabase_providers.dart';

const List<String> _kMonthNamesIt = [
  'GENNAIO', 'FEBBRAIO', 'MARZO', 'APRILE', 'MAGGIO', 'GIUGNO',
  'LUGLIO', 'AGOSTO', 'SETTEMBRE', 'OTTOBRE', 'NOVEMBRE', 'DICEMBRE',
];

class SpotStats {
  const SpotStats({
    required this.suppressed,
    required this.ridersCount,
    required this.sessionsCount,
    required this.sessions30d,
    required this.bestHourStart,
    required this.bestHourEnd,
    required this.bestMonth,
    required this.recordJumpM,
    required this.recordSpeedKn,
  });

  /// `true` = sotto la soglia di privacy del server (meno di 5 rider
  /// pubblici): tutti i campi sotto sono `null` e la UI lo dice.
  final bool suppressed;

  final int? ridersCount;
  final int? sessionsCount;
  final int? sessions30d;
  final int? bestHourStart;
  final int? bestHourEnd;
  final int? bestMonth;
  final double? recordJumpM;
  final double? recordSpeedKn;

  /// `15:00–18:00` — `null` se manca uno dei due estremi.
  String? get bestWindowLabel {
    final int? from = bestHourStart;
    final int? to = bestHourEnd;
    if (from == null || to == null) return null;
    String hh(int h) => '${h.toString().padLeft(2, '0')}:00';
    return '${hh(from)}–${hh(to)}';
  }

  String? get bestMonthLabel {
    final int? m = bestMonth;
    if (m == null || m < 1 || m > 12) return null;
    return _kMonthNamesIt[m - 1];
  }

  factory SpotStats.fromRow(Map<String, dynamic> row) => SpotStats(
    suppressed: (row['suppressed'] as bool?) ?? true,
    ridersCount: (row['riders_count'] as num?)?.toInt(),
    sessionsCount: (row['sessions_count'] as num?)?.toInt(),
    sessions30d: (row['sessions_30d'] as num?)?.toInt(),
    bestHourStart: (row['best_hour_start'] as num?)?.toInt(),
    bestHourEnd: (row['best_hour_end'] as num?)?.toInt(),
    bestMonth: (row['best_month'] as num?)?.toInt(),
    recordJumpM: (row['record_jump_m'] as num?)?.toDouble(),
    recordSpeedKn: (row['record_speed_kn'] as num?)?.toDouble(),
  );
}

class SpotTodaySession {
  const SpotTodaySession({
    required this.sessionId,
    required this.userId,
    required this.riderName,
    required this.sport,
    required this.startedAt,
    required this.durationS,
    required this.maxJumpM,
    required this.foilTimeS,
  });

  final String sessionId;
  final String userId;

  /// `display_name`, altrimenti `username`, altrimenti `Rider` — mai un nome
  /// inventato: `Rider` è un'etichetta, non un nome.
  final String riderName;
  final Sport sport;
  final DateTime startedAt;
  final int durationS;
  final double? maxJumpM;
  final double? foilTimeS;

  /// `31:02` — `null` se lo spezzone foil non esiste.
  String? get foilTimeLabel {
    final double? s = foilTimeS;
    if (s == null) return null;
    final int total = s.round();
    final int m = total ~/ 60;
    return '$m:${(total % 60).toString().padLeft(2, '0')}';
  }

  factory SpotTodaySession.fromRow(Map<String, dynamic> row) {
    final String? display = (row['display_name'] as String?)?.trim();
    final String? username = (row['username'] as String?)?.trim();
    return SpotTodaySession(
      sessionId: row['session_id'] as String,
      userId: row['user_id'] as String,
      riderName: (display != null && display.isNotEmpty)
          ? display
          : ((username != null && username.isNotEmpty) ? username : 'Rider'),
      sport: Sport.values.byName(row['sport'] as String),
      startedAt: DateTime.parse(row['started_at'] as String).toLocal(),
      durationS: (row['duration_s'] as num).toInt(),
      maxJumpM: (row['max_jump_m'] as num?)?.toDouble(),
      foilTimeS: (row['foil_time_s'] as num?)?.toDouble(),
    );
  }
}

abstract interface class SpotStatsApi {
  /// Riga singola della RPC `spot_stats` — `null` se la RPC non risponde
  /// con una riga.
  Future<Map<String, dynamic>?> fetchStats(String spotId, {int? utcOffsetSeconds});

  Future<List<Map<String, dynamic>>> fetchTodaySessions(String spotId, DateTime since);
}

class SupabaseSpotStatsApi implements SpotStatsApi {
  SupabaseSpotStatsApi(this._client);

  final SupabaseClient _client;

  @override
  Future<Map<String, dynamic>?> fetchStats(String spotId, {int? utcOffsetSeconds}) async {
    final dynamic result = await _client.rpc(
      'spot_stats',
      params: {'p_spot': spotId, 'p_utc_offset_seconds': utcOffsetSeconds},
    );
    if (result is List && result.isNotEmpty) {
      return (result.first as Map).cast<String, dynamic>();
    }
    if (result is Map) return result.cast<String, dynamic>();
    return null;
  }

  @override
  Future<List<Map<String, dynamic>>> fetchTodaySessions(String spotId, DateTime since) async {
    final dynamic result = await _client.rpc(
      'spot_sessions_today',
      params: {'p_spot': spotId, 'p_since': since.toUtc().toIso8601String()},
    );
    if (result is! List) return const [];
    return [for (final dynamic row in result) (row as Map).cast<String, dynamic>()];
  }
}

class SpotStatsRepository {
  SpotStatsRepository(this._api);

  final SpotStatsApi _api;

  Future<SpotStats?> stats(String spotId, {int? utcOffsetSeconds}) async {
    final Map<String, dynamic>? row = await _api.fetchStats(spotId, utcOffsetSeconds: utcOffsetSeconds);
    return row == null ? null : SpotStats.fromRow(row);
  }

  /// `since` = mezzanotte locale del *lettore*: è il "oggi" che l'utente
  /// vede sul proprio orologio. Il server la clampa comunque a 48 ore.
  Future<List<SpotTodaySession>> todaySessions(String spotId, {DateTime? now}) async {
    final DateTime n = now ?? DateTime.now();
    final DateTime since = DateTime(n.year, n.month, n.day);
    final List<Map<String, dynamic>> rows = await _api.fetchTodaySessions(spotId, since);
    return [for (final Map<String, dynamic> row in rows) SpotTodaySession.fromRow(row)];
  }
}

final spotStatsApiProvider = Provider<SpotStatsApi?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  return client == null ? null : SupabaseSpotStatsApi(client);
});

final spotStatsRepositoryProvider = Provider<SpotStatsRepository?>((ref) {
  final SpotStatsApi? api = ref.watch(spotStatsApiProvider);
  return api == null ? null : SpotStatsRepository(api);
});

/// `null` = offline o richiesta fallita; la sezione Intelligence sparisce.
/// Mai un `SpotStats` con zeri al posto dei dati.
final spotStatsProvider = FutureProvider.family<SpotStats?, String>((ref, spotId) async {
  final SpotStatsRepository? repo = ref.watch(spotStatsRepositoryProvider);
  if (repo == null) return null;
  try {
    return await repo.stats(spotId);
  } catch (e, st) {
    KiteLog.w('spot.stats', 'spot_stats fallita per $spotId', error: e, stackTrace: st);
    return null;
  }
});

final spotTodaySessionsProvider =
    FutureProvider.family<List<SpotTodaySession>, String>((ref, spotId) async {
  final SpotStatsRepository? repo = ref.watch(spotStatsRepositoryProvider);
  if (repo == null) return const [];
  try {
    return await repo.todaySessions(spotId);
  } catch (e, st) {
    KiteLog.w('spot.today', 'spot_sessions_today fallita per $spotId', error: e, stackTrace: st);
    return const [];
  }
});
```

`spot_screen.dart` — nel doc di libreria (righe 1-29) sostituisci il paragrafo che dichiara `"TODAY AT THIS SPOT" / ★ SAVED still have no backend` con:

```dart
/// "OGGI A QUESTO SPOT" è reale da E10.6 (`spotTodaySessionsProvider`, RPC
/// `spot_sessions_today`): sessioni pubbliche di oggi a questo spot, gratis
/// come tutto il resto della community. La sezione "Intelligence" (fascia
/// oraria e mese in cui si va in acqua qui, record dello spot) viene da
/// `spot_stats`, richiede l'entitlement premium e, sotto i 5 rider pubblici,
/// il server non risponde con numeri: la card lo dice invece di mostrare
/// zeri. ★ SAVED non ha ancora backend e resta nascosto.
```

Import (righe 31-49), aggiungi:

```dart
import '../../../data/community/spot_stats_repository.dart';
import '../../../data/iap/iap_providers.dart';
```

Sostituisci il blocco righe 184-196 con:

```dart
                  Consumer(
                    builder: (BuildContext context, WidgetRef ref, Widget? child) {
                      final List<SpotTodaySession> today =
                          ref.watch(spotTodaySessionsProvider(widget.spotId)).valueOrNull ?? const [];
                      if (today.isEmpty) return const SizedBox.shrink();
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const SizedBox(height: KiteSpacing.s6),
                          MonoLabel('OGGI A QUESTO SPOT', color: colors.textTertiary),
                          const SizedBox(height: KiteSpacing.s3),
                          for (int i = 0; i < today.length; i++) ...[
                            if (i > 0) const SizedBox(height: 8),
                            _SpotSessionRow(colors: colors, session: today[i]),
                          ],
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: KiteSpacing.s6),
                  _IntelligenceSection(colors: colors, spotId: widget.spotId),
```

Sostituisci `_SpotSessionRow` (righe 690-756) con la versione sul nuovo modello (stessa anatomia, nessun `FeedPost`):

```dart
class _SpotSessionRow extends StatelessWidget {
  const _SpotSessionRow({required this.colors, required this.session});

  final KiteColors colors;
  final SpotTodaySession session;

  @override
  Widget build(BuildContext context) {
    final String metaCaption =
        '${session.sport.name.toUpperCase()} · ${session.foilTimeLabel ?? '—'} FOIL';
    final String valueStr = session.maxJumpM?.toStringAsFixed(2) ?? '—';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(shape: BoxShape.circle, color: colors.bgRaised),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  session.riderName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Archivo',
                    fontWeight: FontWeight.w600,
                    fontSize: 12.5,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  metaCaption,
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontWeight: FontWeight.w400,
                    fontSize: 9,
                    color: colors.measure,
                  ),
                ),
              ],
            ),
          ),
          Text(
            valueStr,
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontWeight: FontWeight.w600,
              fontSize: 16,
              color: colors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
```

Aggiungi in coda al file la sezione Intelligence:

```dart
// ── Intelligence dello spot (premium — RPC `spot_stats`) ────────────────

class _IntelligenceSection extends ConsumerWidget {
  const _IntelligenceSection({required this.colors, required this.spotId});

  final KiteColors colors;
  final String spotId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final SpotStats? stats = ref.watch(spotStatsProvider(spotId)).valueOrNull;
    // Offline o RPC fallita: niente sezione (non c'è nulla di onesto da
    // dire e non è un errore che riguardi l'utente).
    if (stats == null) return const SizedBox.shrink();

    final bool premium = ref.watch(premiumEntitlementProvider).valueOrNull ?? false;
    if (!premium) {
      return _IntelligenceUpsell(colors: colors, onTap: () => context.push(KiteRoutes.paywall));
    }
    if (stats.suppressed) {
      return _IntelligenceCard(
        colors: colors,
        child: Text(
          'Troppo pochi rider pubblici qui per statistiche anonime.',
          style: KiteText.note(color: colors.textTertiary),
        ),
      );
    }

    final String? window = stats.bestWindowLabel;
    final String? month = stats.bestMonthLabel;
    return _IntelligenceCard(
      colors: colors,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MonoLabel('QUANDO SI VA IN ACQUA QUI', color: colors.textTertiary),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _IntelligenceValue(colors: colors, value: window ?? '—', label: 'Fascia più battuta')),
              const SizedBox(width: KiteSpacing.s2),
              Expanded(child: _IntelligenceValue(colors: colors, value: month ?? '—', label: 'Mese più battuto')),
            ],
          ),
          const SizedBox(height: 14),
          MonoLabel('RECORD DELLO SPOT', color: colors.textTertiary),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _IntelligenceValue(
                  colors: colors,
                  value: stats.recordJumpM?.toStringAsFixed(2) ?? '—',
                  label: 'Salto più alto (m)',
                ),
              ),
              const SizedBox(width: KiteSpacing.s2),
              Expanded(
                child: _IntelligenceValue(
                  colors: colors,
                  value: stats.recordSpeedKn?.toStringAsFixed(1) ?? '—',
                  label: 'Velocità massima (kt)',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '${stats.ridersCount} rider · ${stats.sessionsCount} sessioni pubbliche · ${stats.sessions30d} negli ultimi 30 giorni',
            style: KiteText.note(color: colors.textTertiary),
          ),
        ],
      ),
    );
  }
}

class _IntelligenceCard extends StatelessWidget {
  const _IntelligenceCard({required this.colors, required this.child});

  final KiteColors colors;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r3),
      ),
      child: child,
    );
  }
}

class _IntelligenceValue extends StatelessWidget {
  const _IntelligenceValue({required this.colors, required this.value, required this.label});

  final KiteColors colors;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: TextStyle(
            fontFamily: 'IBMPlexMono',
            fontWeight: FontWeight.w600,
            fontSize: 15,
            color: colors.textPrimary,
          ),
        ),
        const SizedBox(height: 5),
        Text(label, style: KiteText.note(color: colors.textTertiary)),
      ],
    );
  }
}

class _IntelligenceUpsell extends StatelessWidget {
  const _IntelligenceUpsell({required this.colors, required this.onTap});

  final KiteColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Intelligence dello spot con Kite Pro',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            border: Border.all(color: colors.coach.withValues(alpha: 0.4)),
            borderRadius: BorderRadius.circular(KiteRadii.r2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MonoLabel('KITE PRO', color: colors.coach),
              const SizedBox(height: 10),
              Text(
                'Intelligence dello spot con Kite Pro',
                style: TextStyle(
                  fontFamily: 'Archivo',
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Fascia oraria e mese in cui si va davvero in acqua qui, e i record dello spot.',
                style: TextStyle(
                  fontFamily: 'Archivo',
                  fontWeight: FontWeight.w400,
                  fontSize: 11.5,
                  height: 1.5,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
```

Infine rimuovi il campo morto `todaySessions` da `SpotInfo` (`lib/domain/community_models.dart`: parametro al costruttore e campo con il suo doc comment), l'argomento corrispondente in `mockSpotInfo` (`lib/data/mock/mock_data.dart:139`) e la costante `mockSpotTodaySessions` che resta senza consumatori. Se `FeedPost` non è più importato da `spot_screen.dart`, rimuovi anche quell'import.

- [ ] **Step 4: Esegui e verifica che passi**

```
tool/db.sh psql -v ON_ERROR_STOP=1 -c 'begin' -f supabase/migrations/20260911090000_spot_intelligence.sql -c 'rollback'
tool/db.sh push
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_spot_intelligence.sql
flutter test test/data/spot_stats_repository_test.dart test/ui/spot_test.dart
flutter analyze && flutter test
```

Atteso: la prova in transazione stampa `CREATE FUNCTION`×2 e `ROLLBACK`; `push` applica la migration; lo smoke stampa i 5 `OK:` e `SMOKE SPOT INTELLIGENCE: tutti i controlli superati.`; 4 test verdi nel repository test, `spot_test.dart` verde (i test esistenti su meteo e gruppo non cambiano), analyze 0 issue, suite completa verde.

- [ ] **Step 5: Commit**

```
git add supabase/migrations/20260911090000_spot_intelligence.sql tool/sql/smoke_spot_intelligence.sql lib/data/community/spot_stats_repository.dart lib/ui/screens/spot/spot_screen.dart lib/domain/community_models.dart lib/data/mock/mock_data.dart test/data/spot_stats_repository_test.dart test/ui/spot_test.dart
git commit -m "feat(spot): spot intelligence — RPC statistiche con soglia di privacy e sessioni di oggi reali (N51)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E10.7: Infrastruttura notifiche — capability APNs, token dispositivo, outbox e Edge Function `push`

**Chiude:** N47
**Files:**
- Create: `supabase/migrations/20260912090000_notifications.sql`
- Create: `tool/sql/smoke_notifications.sql`
- Create: `supabase/functions/push/lib.ts`
- Create: `supabase/functions/push/index.ts`
- Create: `supabase/functions/push/lib_test.ts`
- Create: `tool/add_push_capability.rb`
- Create: `ios/Runner/RunnerRelease.entitlements`
- Create: `lib/platform/push_notifications.dart`
- Create: `lib/data/push/push_repository.dart`
- Modify: `ios/Runner/Runner.entitlements:4-11` (aggiunta `aps-environment`), `ios/Runner/AppDelegate.swift:45-97` (registrazione canale + delegate notifiche; il resto del file non cambia), `lib/main.dart:36-45` (override del provider di piattaforma), `lib/data/remote/supabase_providers.dart` (nessuna modifica: si consuma soltanto)
- Modify: `supabase/config.toml` (in coda, nuova sezione `[functions.push]`)
- Test: `supabase/functions/push/lib_test.ts`, `test/platform/push_notifications_test.dart` (nuovo), `test/data/push_repository_test.dart` (nuovo), `tool/sql/smoke_notifications.sql`
**Interfaces:**
- Consumes: `public.profiles` (`20260804113544_core.sql:3-12`); `tool/db.sh` (E0.6); stile Edge Function di `supabase/functions/weather/index.ts:1-108` (`jsonResponse`, `service_role` solo lato server, `console.error` su ogni ramo d'errore); `MethodChannel` con la convenzione di `lib/platform/watch_sync.dart:15-47` e il suo test `test/platform/watch_sync_test.dart:15-34`; `xcodeproj`/`plist` con la convenzione di `tool/add_entitlements.rb` e `tool/add_apple_signin_entitlement.rb`; `authUserProvider`, `supabaseClientProvider`; `KiteLog.w/e`.
- Produces:
  - `public.device_tokens(token text pk, user_id uuid, platform text, environment text, created_at, updated_at)` — RLS own-only in select/insert/update/delete.
  - `public.notification_outbox(id uuid pk, user_id uuid, kind text, title text, body text, payload jsonb, dedup_key text unique, created_at, claimed_at, sent_at, attempts integer, last_error text)` — RLS senza policy (solo `service_role`).
  - `public.notifications_enqueue(p_user uuid, p_kind text, p_title text, p_body text, p_payload jsonb, p_dedup_key text) returns uuid` (solo `service_role`, idempotente sul `dedup_key`: se la riga c'è già ritorna il suo id senza duplicare).
  - `public.notifications_claim_batch(p_limit integer default 50) returns setof public.notification_outbox` (solo `service_role`, `for update skip locked`).
  - `public.notifications_mark_sent(p_ids uuid[])`, `public.notifications_mark_failed(p_id uuid, p_error text)`, `public.device_tokens_drop(p_tokens text[])` (tutte solo `service_role`).
  - Edge Function `push` (`POST /functions/v1/push`, autorizzata con `service_role`): svuota l'outbox verso APNs. `lib.ts` esporta `APNS_HOST_PRODUCTION`, `APNS_HOST_SANDBOX`, `interface ApnsConfig`, `pemToPkcs8(pem: string): Uint8Array`, `buildApnsJwt(cfg: ApnsConfig, nowMs: number): Promise<string>`, `apnsUrl(host: string, deviceToken: string): string`, `buildApnsPayload(n: {title: string; body: string; data: Record<string, unknown>}): string`, `isTokenGone(status: number, reason: string | null): boolean`, `MAX_ATTEMPTS = 5`.
  - `lib/platform/push_notifications.dart` → `enum PushPermission { granted, denied, unsupported }`; `class PushRegistration { const PushRegistration({required this.permission, required this.token, required this.environment}); final PushPermission permission; final String? token; final String environment; }`; `abstract interface class PushNotifications { Future<PushRegistration> requestAuthorization(); Future<PushRegistration> currentRegistration(); }`; `class MethodChannelPushNotifications implements PushNotifications` (canale `kite/push`); `class FakePushNotifications implements PushNotifications`; `final pushNotificationsProvider = Provider<PushNotifications?>(...)` (`null` fuori da iOS).
  - `lib/data/push/push_repository.dart` → `abstract interface class DeviceTokenApi { Future<void> upsert({required String userId, required String token, required String platform, required String environment}); Future<void> delete(String token); }`, `SupabaseDeviceTokenApi`, `class PushRepository { Future<PushRegistration> enableForCurrentUser(String userId); Future<void> disable(); }`, provider `deviceTokenApiProvider`, `pushRepositoryProvider`, azione `Future<PushRegistration?> enablePushAction(WidgetRef ref)`.

**Prerequisito [UTENTE]:**
1. Apple Developer portal → Identifiers → `com.enzocorsiero.kite` → abilitare **Push Notifications** e rigenerare i profili (con signing automatico basta aprire una volta Xcode dopo il passo 3).
2. Keys → **+** → Apple Push Notifications service (APNs) → scaricare il file `AuthKey_<KEYID>.p8` (una volta sola: Apple non lo ridà) e annotare Key ID e Team ID (`25T7KR6CEZ`).
3. `supabase secrets set APNS_KEY_ID=<KEYID> APNS_TEAM_ID=25T7KR6CEZ APNS_BUNDLE_ID=com.enzocorsiero.kite APNS_ENVIRONMENT=sandbox PUSH_CRON_SECRET="$(openssl rand -hex 32)" --project-ref $SUPABASE_PROJECT_REF` e `supabase secrets set APNS_PRIVATE_KEY="$(cat AuthKey_<KEYID>.p8)" --project-ref $SUPABASE_PROJECT_REF` (in produzione `APNS_ENVIRONMENT=production`). Il `.p8` **non** va nel repo: `.gitignore` ha già `*.p8`? verificarlo, altrimenti aggiungerlo in questo task.
4. `supabase functions deploy push --project-ref $SUPABASE_PROJECT_REF`.
Nulla di tutto questo serve per compilare o per far passare i test: `deno test` gira solo su `lib.ts`, i test Flutter usano `FakePushNotifications`, e senza i secret la function risponde `500 {"error":"server misconfigured"}` come già fa `weather`.

**Deviazione motivata rispetto al fix dell'audit (Firebase Cloud Messaging).** Qui si parla a APNs direttamente, con una chiave `.p8` e un JWT ES256 costruito nella Edge Function: (a) niente `firebase_messaging` nel bundle iOS, quindi nessun SDK di terze parti e nessun trasferimento dati verso Google da dichiarare nella privacy nutrition label (E11) per una feature che è solo "il vento è salito al tuo spot"; (b) niente `GoogleService-Info.plist` né un secondo pannello di controllo, coerente con la decisione "nessuna terza parte" già presa per gli acquisti; (c) il costo è zero su entrambe le strade, ma FCM aggiungerebbe una dipendenza e un fornitore. Quando arriverà Android (E12) servirà comunque FCM per quella piattaforma: `device_tokens.platform` e `notification_outbox` sono già neutri, e l'unica aggiunta sarà un secondo mittente dentro la function `push`. Il resto del fix proposto (tabella token, webhook su insert social) resta escluso di proposito: le notifiche social non sono nel perimetro (la copy di prodotto le esclude — "no streak nagging, no 'your friends are riding'"), l'unico consumatore dell'outbox è l'alert vento di E10.8.

- [ ] **Step 1: Scrivi il test che fallisce**

Crea `tool/sql/smoke_notifications.sql`:

```sql
-- Smoke test per 20260912090000_notifications.sql.
-- tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_notifications.sql

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('33333333-0000-0000-0000-000000000001', 'push-a@smoke.test'),
  ('33333333-0000-0000-0000-000000000002', 'push-b@smoke.test');

-- ============================================================
-- 1. device_tokens: ognuno vede e scrive solo i propri.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"33333333-0000-0000-0000-000000000001","role":"authenticated"}', true);

insert into public.device_tokens (token, user_id, platform, environment)
values ('token-a', '33333333-0000-0000-0000-000000000001', 'ios', 'sandbox');

do $$
begin
  insert into public.device_tokens (token, user_id, platform, environment)
  values ('token-b-forged', '33333333-0000-0000-0000-000000000002', 'ios', 'sandbox');
  raise exception 'device_tokens: A ha potuto registrare un token per B';
exception
  when insufficient_privilege then
    raise notice 'OK: device_tokens nega la scrittura per conto di altri';
end $$;

select set_config('request.jwt.claims', '{"sub":"33333333-0000-0000-0000-000000000002","role":"authenticated"}', true);
do $$
declare n integer;
begin
  select count(*) into n from public.device_tokens;
  if n <> 0 then raise exception 'device_tokens: B vede % token di A', n; end if;
  raise notice 'OK: device_tokens invisibili agli altri utenti';
end $$;

-- ============================================================
-- 2. notification_outbox: nessuna policy, il client non vede nulla.
-- ============================================================
reset role;
select public.notifications_enqueue(
  '33333333-0000-0000-0000-000000000001', 'wind_alert', 'Vento a Lo Stagnone',
  '22 kt da SSE dalle 15:00', '{"spotId":"x"}'::jsonb, 'dedup-1');

set local role authenticated;
do $$
declare n integer;
begin
  select count(*) into n from public.notification_outbox;
  if n <> 0 then raise exception 'notification_outbox: un client autenticato vede % righe', n; end if;
  raise notice 'OK: notification_outbox chiusa ai client';
end $$;
reset role;

-- ============================================================
-- 3. enqueue idempotente sul dedup_key.
-- ============================================================
do $$
declare v_first uuid; v_second uuid; n integer;
begin
  select id into v_first from public.notification_outbox where dedup_key = 'dedup-1';
  v_second := public.notifications_enqueue(
    '33333333-0000-0000-0000-000000000001', 'wind_alert', 'Doppione', 'Doppione',
    '{}'::jsonb, 'dedup-1');
  if v_second <> v_first then raise exception 'notifications_enqueue: dedup_key non idempotente'; end if;
  select count(*) into n from public.notification_outbox where dedup_key = 'dedup-1';
  if n <> 1 then raise exception 'notifications_enqueue: % righe per lo stesso dedup_key', n; end if;
  raise notice 'OK: notifications_enqueue idempotente sul dedup_key';
end $$;

-- ============================================================
-- 4. claim_batch: prende, incrementa attempts, non riprende subito.
-- ============================================================
do $$
declare n integer; v_attempts integer;
begin
  select count(*) into n from public.notifications_claim_batch(10);
  if n <> 1 then raise exception 'claim_batch: attesa 1 riga, trovate %', n; end if;

  select attempts into v_attempts from public.notification_outbox where dedup_key = 'dedup-1';
  if v_attempts <> 1 then raise exception 'claim_batch: attempts atteso 1, trovato %', v_attempts; end if;

  select count(*) into n from public.notifications_claim_batch(10);
  if n <> 0 then raise exception 'claim_batch: ha ripreso subito una riga gia'' reclamata (%)', n; end if;
  raise notice 'OK: claim_batch reclama una volta sola';
end $$;

-- ============================================================
-- 5. mark_sent chiude la riga; device_tokens_drop cancella i token morti.
-- ============================================================
do $$
declare v_id uuid; n integer;
begin
  select id into v_id from public.notification_outbox where dedup_key = 'dedup-1';
  perform public.notifications_mark_sent(array[v_id]);
  select count(*) into n from public.notification_outbox where id = v_id and sent_at is not null;
  if n <> 1 then raise exception 'mark_sent: sent_at non impostato'; end if;

  perform public.device_tokens_drop(array['token-a']);
  select count(*) into n from public.device_tokens where token = 'token-a';
  if n <> 0 then raise exception 'device_tokens_drop: token ancora presente'; end if;
  raise notice 'OK: mark_sent e device_tokens_drop';
end $$;

-- ============================================================
-- 6. EXECUTE negato ai client su tutte le funzioni di servizio.
-- ============================================================
set local role authenticated;
do $$
begin
  perform public.notifications_claim_batch(1);
  raise exception 'notifications_claim_batch: un authenticated ha potuto chiamarla';
exception
  when insufficient_privilege then
    raise notice 'OK: notifications_claim_batch nega EXECUTE ad authenticated';
end $$;
reset role;

rollback;

\echo 'SMOKE NOTIFICATIONS: tutti i controlli superati.'
```

Crea `supabase/functions/push/lib_test.ts`:

```ts
import { assert, assertEquals, assertStringIncludes } from 'jsr:@std/assert@1';
import {
  APNS_HOST_PRODUCTION,
  APNS_HOST_SANDBOX,
  apnsUrl,
  buildApnsJwt,
  buildApnsPayload,
  isTokenGone,
  pemToPkcs8,
  type ApnsConfig,
} from './lib.ts';

/// Chiave P-256 vera generata al volo: non serve nessun segreto reale per
/// verificare che il JWT sia firmato ES256 con i claim giusti.
async function generatePem(): Promise<string> {
  const pair = await crypto.subtle.generateKey(
    { name: 'ECDSA', namedCurve: 'P-256' },
    true,
    ['sign', 'verify'],
  );
  const pkcs8 = new Uint8Array(await crypto.subtle.exportKey('pkcs8', pair.privateKey));
  const b64 = btoa(String.fromCharCode(...pkcs8));
  const lines = b64.match(/.{1,64}/g)!.join('\n');
  return `-----BEGIN PRIVATE KEY-----\n${lines}\n-----END PRIVATE KEY-----\n`;
}

Deno.test('pemToPkcs8: toglie header/footer e a capo, decodifica il base64', async () => {
  const pem = await generatePem();
  const der = pemToPkcs8(pem);
  assert(der.length > 100, 'DER troppo corto per una chiave P-256');
  // 0x30 = SEQUENCE: primo byte di ogni struttura DER.
  assertEquals(der[0], 0x30);
});

Deno.test('buildApnsJwt: header ES256 + kid, claim iss/iat', async () => {
  const cfg: ApnsConfig = {
    keyId: 'ABC1234567',
    teamId: '25T7KR6CEZ',
    bundleId: 'com.enzocorsiero.kite',
    privateKeyPem: await generatePem(),
    environment: 'sandbox',
  };
  const jwt = await buildApnsJwt(cfg, Date.UTC(2026, 8, 5, 12, 0, 0));
  const [rawHeader, rawClaims, rawSig] = jwt.split('.');
  const decode = (s: string) =>
    JSON.parse(atob(s.replace(/-/g, '+').replace(/_/g, '/').padEnd(Math.ceil(s.length / 4) * 4, '=')));

  assertEquals(decode(rawHeader), { alg: 'ES256', kid: 'ABC1234567' });
  assertEquals(decode(rawClaims), { iss: '25T7KR6CEZ', iat: Math.floor(Date.UTC(2026, 8, 5, 12) / 1000) });
  // ES256 = r||s, 32 byte ciascuno -> 64 byte -> 86 caratteri base64url.
  assertEquals(rawSig.length, 86);
});

Deno.test('apnsUrl: host + path del device token', () => {
  assertEquals(
    apnsUrl(APNS_HOST_SANDBOX, 'deadbeef'),
    'https://api.sandbox.push.apple.com/3/device/deadbeef',
  );
  assertEquals(APNS_HOST_PRODUCTION, 'https://api.push.apple.com');
});

Deno.test('buildApnsPayload: alert + sound, i dati custom fuori da aps', () => {
  const payload = buildApnsPayload({
    title: 'Vento a Lo Stagnone',
    body: '22 kt da SSE dalle 15:00',
    data: { spotId: 'abc', kind: 'wind_alert' },
  });
  const parsed = JSON.parse(payload);
  assertEquals(parsed.aps.alert.title, 'Vento a Lo Stagnone');
  assertEquals(parsed.aps.alert.body, '22 kt da SSE dalle 15:00');
  assertEquals(parsed.aps.sound, 'default');
  assertEquals(parsed.spotId, 'abc');
  assert(!('spotId' in parsed.aps), 'i dati custom non vanno dentro aps');
  assertStringIncludes(payload, 'wind_alert');
});

Deno.test('isTokenGone: solo 410 e i due reason definitivi', () => {
  assert(isTokenGone(410, 'Unregistered'));
  assert(isTokenGone(400, 'BadDeviceToken'));
  assert(!isTokenGone(429, 'TooManyRequests'));
  assert(!isTokenGone(500, 'InternalServerError'));
  assert(!isTokenGone(400, 'PayloadTooLarge'));
});
```

Crea `test/platform/push_notifications_test.dart`:

```dart
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/platform/push_notifications.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel('kite/push');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  void mock(Object? Function(MethodCall call) handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async => handler(call));
  }

  test('requestAuthorization: permesso concesso con token e ambiente', () async {
    final List<String> calls = [];
    mock((MethodCall call) {
      calls.add(call.method);
      return {'permission': 'granted', 'token': 'abc123', 'environment': 'sandbox'};
    });

    final PushRegistration reg = await MethodChannelPushNotifications().requestAuthorization();

    expect(calls, ['requestAuthorization']);
    expect(reg.permission, PushPermission.granted);
    expect(reg.token, 'abc123');
    expect(reg.environment, 'sandbox');
  });

  test('permesso negato: nessun token, mai una stringa vuota spacciata per token', () async {
    mock((_) => {'permission': 'denied', 'token': null, 'environment': 'sandbox'});

    final PushRegistration reg = await MethodChannelPushNotifications().requestAuthorization();

    expect(reg.permission, PushPermission.denied);
    expect(reg.token, isNull);
  });

  test('canale non implementato (piattaforma senza push): unsupported, nessuna eccezione', () async {
    mock((_) => throw MissingPluginException('no impl'));

    final PushRegistration reg = await MethodChannelPushNotifications().currentRegistration();

    expect(reg.permission, PushPermission.unsupported);
    expect(reg.token, isNull);
  });
}
```

Crea `test/data/push_repository_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/push/push_repository.dart';
import 'package:kite/platform/push_notifications.dart';

class _FakeDeviceTokenApi implements DeviceTokenApi {
  final List<Map<String, String>> upserts = [];
  final List<String> deletes = [];

  @override
  Future<void> upsert({
    required String userId,
    required String token,
    required String platform,
    required String environment,
  }) async {
    upserts.add({'userId': userId, 'token': token, 'platform': platform, 'environment': environment});
  }

  @override
  Future<void> delete(String token) async => deletes.add(token);
}

void main() {
  test('enableForCurrentUser: permesso concesso -> token registrato lato server', () async {
    final _FakeDeviceTokenApi api = _FakeDeviceTokenApi();
    final PushRepository repo = PushRepository(
      api,
      FakePushNotifications(
        registration: const PushRegistration(
          permission: PushPermission.granted,
          token: 'abc123',
          environment: 'sandbox',
        ),
      ),
    );

    final PushRegistration reg = await repo.enableForCurrentUser('user-1');

    expect(reg.permission, PushPermission.granted);
    expect(api.upserts.single, {
      'userId': 'user-1',
      'token': 'abc123',
      'platform': 'ios',
      'environment': 'sandbox',
    });
  });

  test('permesso negato: nessuna scrittura sul server', () async {
    final _FakeDeviceTokenApi api = _FakeDeviceTokenApi();
    final PushRepository repo = PushRepository(
      api,
      FakePushNotifications(
        registration: const PushRegistration(
          permission: PushPermission.denied,
          token: null,
          environment: 'sandbox',
        ),
      ),
    );

    await repo.enableForCurrentUser('user-1');

    expect(api.upserts, isEmpty);
  });

  test('disable: cancella il token corrente dal server', () async {
    final _FakeDeviceTokenApi api = _FakeDeviceTokenApi();
    final PushRepository repo = PushRepository(
      api,
      FakePushNotifications(
        registration: const PushRegistration(
          permission: PushPermission.granted,
          token: 'abc123',
          environment: 'sandbox',
        ),
      ),
    );

    await repo.disable();

    expect(api.deletes, ['abc123']);
  });
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_notifications.sql
deno test --allow-none supabase/functions/push/lib_test.ts
flutter test test/platform/push_notifications_test.dart test/data/push_repository_test.dart
```

Atteso: `ERROR: relation "public.device_tokens" does not exist`; Deno: `Module not found "file:///…/supabase/functions/push/lib.ts"`; Flutter: `Couldn't resolve the package 'kite/platform/push_notifications.dart'`.

- [ ] **Step 3: Implementazione minima**

Crea `supabase/migrations/20260912090000_notifications.sql`:

```sql
-- Infrastruttura notifiche (fase 3, E10.7): token dei dispositivi e coda di
-- invio. Nessun contenuto social qui: l'unico produttore previsto e'
-- l'alert vento (E10.8), coerente con la copy di prodotto che esclude
-- esplicitamente le notifiche sociali.
--
-- device_tokens: RLS own-only. Il token APNs identifica un dispositivo, non
-- e' un dato pubblico: nessun altro utente deve poterlo leggere.
-- notification_outbox: nessuna policy, quindi invisibile a anon e
-- authenticated (RLS deny-by-default). Ci scrivono solo le funzioni
-- security definer qui sotto, chiamate dal service_role dentro le Edge
-- Function.

create table public.device_tokens (
  token text primary key check (char_length(token) between 8 and 200),
  user_id uuid not null references public.profiles(id) on delete cascade,
  platform text not null check (platform in ('ios','android')),
  environment text not null default 'production' check (environment in ('sandbox','production')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index device_tokens_user_idx on public.device_tokens (user_id);

create table public.notification_outbox (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  kind text not null check (kind in ('wind_alert')),
  title text not null check (char_length(title) between 1 and 120),
  body text not null check (char_length(body) between 1 and 300),
  payload jsonb not null default '{}'::jsonb,
  -- Chiave di deduplica decisa dal produttore (E10.8 usa
  -- '<alert_id>:<ora locale della finestra>'): due tentativi di accodare la
  -- stessa notifica non generano due push.
  dedup_key text not null unique,
  created_at timestamptz not null default now(),
  claimed_at timestamptz,
  sent_at timestamptz,
  attempts integer not null default 0,
  last_error text
);
create index notification_outbox_pending_idx
  on public.notification_outbox (created_at)
  where sent_at is null;

alter table public.device_tokens enable row level security;
alter table public.notification_outbox enable row level security; -- nessuna policy: solo service_role

create policy device_tokens_select_own on public.device_tokens for select to authenticated
  using (user_id = auth.uid());
create policy device_tokens_insert_own on public.device_tokens for insert to authenticated
  with check (user_id = auth.uid());
create policy device_tokens_update_own on public.device_tokens for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy device_tokens_delete_own on public.device_tokens for delete to authenticated
  using (user_id = auth.uid());

-- Idempotente sul dedup_key: ritorna l'id esistente invece di sollevare.
create or replace function public.notifications_enqueue(
  p_user uuid, p_kind text, p_title text, p_body text,
  p_payload jsonb, p_dedup_key text
) returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  insert into public.notification_outbox (user_id, kind, title, body, payload, dedup_key)
  values (p_user, p_kind, p_title, p_body, coalesce(p_payload, '{}'::jsonb), p_dedup_key)
  on conflict (dedup_key) do nothing
  returning id into v_id;

  if v_id is null then
    select id into v_id from public.notification_outbox where dedup_key = p_dedup_key;
  end if;
  return v_id;
end $$;

-- Reclamo con `for update skip locked`: due invocazioni concorrenti della
-- function `push` non spediscono la stessa notifica due volte. Una riga
-- reclamata torna disponibile dopo 10 minuti (worker morto a meta' strada)
-- e viene abbandonata dopo MAX_ATTEMPTS tentativi.
create or replace function public.notifications_claim_batch(p_limit integer default 50)
returns setof public.notification_outbox
language sql security definer set search_path = public as $$
  update public.notification_outbox o
     set claimed_at = now(), attempts = o.attempts + 1
   where o.id in (
     select id from public.notification_outbox
      where sent_at is null
        and attempts < 5
        and (claimed_at is null or claimed_at < now() - interval '10 minutes')
      order by created_at
      limit greatest(coalesce(p_limit, 50), 1)
      for update skip locked
   )
  returning o.*;
$$;

create or replace function public.notifications_mark_sent(p_ids uuid[])
returns void language sql security definer set search_path = public as $$
  update public.notification_outbox set sent_at = now(), last_error = null
   where id = any(p_ids);
$$;

create or replace function public.notifications_mark_failed(p_id uuid, p_error text)
returns void language sql security definer set search_path = public as $$
  update public.notification_outbox
     set last_error = left(coalesce(p_error, 'unknown'), 300), claimed_at = null
   where id = p_id;
$$;

-- APNs risponde 410/BadDeviceToken quando l'app e' stata disinstallata:
-- quel token va cancellato, non ritentato.
create or replace function public.device_tokens_drop(p_tokens text[])
returns void language sql security definer set search_path = public as $$
  delete from public.device_tokens where token = any(p_tokens);
$$;

revoke execute on function public.notifications_enqueue(uuid, text, text, text, jsonb, text) from public, anon, authenticated;
revoke execute on function public.notifications_claim_batch(integer) from public, anon, authenticated;
revoke execute on function public.notifications_mark_sent(uuid[]) from public, anon, authenticated;
revoke execute on function public.notifications_mark_failed(uuid, text) from public, anon, authenticated;
revoke execute on function public.device_tokens_drop(text[]) from public, anon, authenticated;

grant execute on function public.notifications_enqueue(uuid, text, text, text, jsonb, text) to service_role;
grant execute on function public.notifications_claim_batch(integer) to service_role;
grant execute on function public.notifications_mark_sent(uuid[]) to service_role;
grant execute on function public.notifications_mark_failed(uuid, text) to service_role;
grant execute on function public.device_tokens_drop(text[]) to service_role;
```

Crea `supabase/functions/push/lib.ts`:

```ts
// Logica pura dell'invio APNs (E10.7): costruzione del JWT ES256 con la
// chiave .p8, URL, payload e classificazione degli errori. Nessuna rete e
// nessun client Supabase qui dentro — sta tutto in index.ts — cosi'
// `deno test` copre la parte che sbaglia piu' facilmente.
//
// Perche' niente libreria JWT: APNs vuole ES256 su P-256, che WebCrypto sa
// firmare nativamente, e la firma WebCrypto e' gia' nel formato r||s che
// JWS richiede. Una dipendenza in piu' non aggiungerebbe nulla.

export const APNS_HOST_PRODUCTION = 'https://api.push.apple.com';
export const APNS_HOST_SANDBOX = 'https://api.sandbox.push.apple.com';

/// Oltre questi tentativi la riga di outbox viene abbandonata (stesso
/// valore del predicato `attempts < 5` della migration).
export const MAX_ATTEMPTS = 5;

export interface ApnsConfig {
  keyId: string;
  teamId: string;
  bundleId: string;
  privateKeyPem: string;
  environment: 'sandbox' | 'production';
}

function base64UrlEncode(bytes: Uint8Array): string {
  let binary = '';
  for (const b of bytes) binary += String.fromCharCode(b);
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function utf8Base64Url(text: string): string {
  return base64UrlEncode(new TextEncoder().encode(text));
}

/// PEM PKCS#8 (`-----BEGIN PRIVATE KEY-----`) -> DER. Tollera CRLF e spazi:
/// la chiave arriva da una variabile d'ambiente, non da un file.
export function pemToPkcs8(pem: string): Uint8Array {
  const body = pem
    .replace(/-----BEGIN [A-Z ]+-----/g, '')
    .replace(/-----END [A-Z ]+-----/g, '')
    .replace(/\s+/g, '');
  const binary = atob(body);
  const out = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) out[i] = binary.charCodeAt(i);
  return out;
}

/// JWT di autorizzazione APNs. Apple accetta lo stesso token per un'ora e
/// rifiuta chi lo rigenera piu' di una volta ogni 20 minuti: index.ts ne
/// costruisce uno per invocazione, che con un cron orario e' esattamente
/// dentro la finestra.
export async function buildApnsJwt(cfg: ApnsConfig, nowMs: number): Promise<string> {
  const header = utf8Base64Url(JSON.stringify({ alg: 'ES256', kid: cfg.keyId }));
  const claims = utf8Base64Url(
    JSON.stringify({ iss: cfg.teamId, iat: Math.floor(nowMs / 1000) }),
  );
  const signingInput = `${header}.${claims}`;

  const key = await crypto.subtle.importKey(
    'pkcs8',
    pemToPkcs8(cfg.privateKeyPem),
    { name: 'ECDSA', namedCurve: 'P-256' },
    false,
    ['sign'],
  );
  const signature = new Uint8Array(
    await crypto.subtle.sign(
      { name: 'ECDSA', hash: 'SHA-256' },
      key,
      new TextEncoder().encode(signingInput),
    ),
  );
  return `${signingInput}.${base64UrlEncode(signature)}`;
}

export function apnsUrl(host: string, deviceToken: string): string {
  return `${host}/3/device/${deviceToken}`;
}

export function buildApnsPayload(
  n: { title: string; body: string; data: Record<string, unknown> },
): string {
  return JSON.stringify({
    aps: {
      alert: { title: n.title, body: n.body },
      sound: 'default',
    },
    ...n.data,
  });
}

/// `true` = il token non esiste piu' (app disinstallata, token di un'altra
/// app/ambiente): va cancellato, non ritentato. Ogni altro errore e'
/// transitorio o di configurazione e viene solo loggato.
export function isTokenGone(status: number, reason: string | null): boolean {
  if (status === 410) return true;
  return status === 400 && (reason === 'BadDeviceToken' || reason === 'Unregistered');
}
```

Crea `supabase/functions/push/index.ts`:

```ts
// Edge Function `push` (E10.7): svuota `notification_outbox` verso APNs.
// Non e' esposta ai client: chiede l'header `x-push-secret` uguale al
// secret PUSH_CRON_SECRET, cosi' solo il cron di E10.8 (o un altro job
// server) puo' invocarla anche se qualcuno conoscesse l'URL.
import { createClient } from 'jsr:@supabase/supabase-js@2';
import {
  APNS_HOST_PRODUCTION,
  APNS_HOST_SANDBOX,
  apnsUrl,
  buildApnsJwt,
  buildApnsPayload,
  isTokenGone,
  type ApnsConfig,
} from './lib.ts';

function jsonResponse(body: unknown, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

Deno.serve(async (req: Request) => {
  const cronSecret = Deno.env.get('PUSH_CRON_SECRET');
  if (!cronSecret || req.headers.get('x-push-secret') !== cronSecret) {
    return jsonResponse({ error: 'forbidden' }, 403);
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  const keyId = Deno.env.get('APNS_KEY_ID');
  const teamId = Deno.env.get('APNS_TEAM_ID');
  const bundleId = Deno.env.get('APNS_BUNDLE_ID');
  const privateKeyPem = Deno.env.get('APNS_PRIVATE_KEY');
  const environment = Deno.env.get('APNS_ENVIRONMENT') === 'production' ? 'production' : 'sandbox';
  if (!supabaseUrl || !serviceRoleKey || !keyId || !teamId || !bundleId || !privateKeyPem) {
    console.error('push: secret mancanti (APNS_* o SUPABASE_*)');
    return jsonResponse({ error: 'server misconfigured' }, 500);
  }

  const cfg: ApnsConfig = { keyId, teamId, bundleId, privateKeyPem, environment };
  const supabase = createClient(supabaseUrl, serviceRoleKey);

  const { data: batch, error: claimError } = await supabase.rpc('notifications_claim_batch', {
    p_limit: 50,
  });
  if (claimError) {
    console.error('push: claim batch fallito', claimError);
    return jsonResponse({ error: 'claim failed' }, 500);
  }
  const rows = (batch ?? []) as Array<{
    id: string;
    user_id: string;
    title: string;
    body: string;
    kind: string;
    payload: Record<string, unknown>;
  }>;
  if (rows.length === 0) return jsonResponse({ sent: 0, failed: 0 }, 200);

  let jwt: string;
  try {
    jwt = await buildApnsJwt(cfg, Date.now());
  } catch (e) {
    console.error('push: chiave APNs non valida', e);
    return jsonResponse({ error: 'server misconfigured' }, 500);
  }

  const host = environment === 'production' ? APNS_HOST_PRODUCTION : APNS_HOST_SANDBOX;
  const sentIds: string[] = [];
  const deadTokens: string[] = [];
  let failed = 0;

  for (const row of rows) {
    const { data: tokens, error: tokenError } = await supabase
      .from('device_tokens')
      .select('token')
      .eq('user_id', row.user_id);
    if (tokenError) {
      console.error('push: lettura token fallita', row.id, tokenError);
      await supabase.rpc('notifications_mark_failed', { p_id: row.id, p_error: 'token read failed' });
      failed++;
      continue;
    }
    const deviceTokens = (tokens ?? []).map((t: { token: string }) => t.token);
    if (deviceTokens.length === 0) {
      // Nessun dispositivo registrato: la notifica non ha destinatari e non
      // va ritentata all'infinito. `sent` e' onesto quanto basta: e' uscita
      // dalla coda perche' non c'era dove mandarla, e il log lo dice.
      console.error('push: nessun device token per', row.user_id);
      sentIds.push(row.id);
      continue;
    }

    const payload = buildApnsPayload({
      title: row.title,
      body: row.body,
      data: { ...row.payload, kind: row.kind },
    });

    let anyDelivered = false;
    let lastError = 'unknown';
    for (const token of deviceTokens) {
      let response: Response;
      try {
        response = await fetch(apnsUrl(host, token), {
          method: 'POST',
          headers: {
            'authorization': `bearer ${jwt}`,
            'apns-topic': bundleId,
            'apns-push-type': 'alert',
            'apns-priority': '10',
            'content-type': 'application/json',
          },
          body: payload,
        });
      } catch (e) {
        lastError = `network: ${e}`;
        console.error('push: fetch APNs fallita', token, e);
        continue;
      }
      if (response.ok) {
        anyDelivered = true;
        continue;
      }
      let reason: string | null = null;
      try {
        reason = ((await response.json()) as { reason?: string }).reason ?? null;
      } catch {
        reason = null;
      }
      lastError = `${response.status} ${reason ?? ''}`.trim();
      console.error('push: APNs ha rifiutato', token, lastError);
      if (isTokenGone(response.status, reason)) deadTokens.push(token);
    }

    if (anyDelivered) {
      sentIds.push(row.id);
    } else {
      failed++;
      await supabase.rpc('notifications_mark_failed', { p_id: row.id, p_error: lastError });
    }
  }

  if (sentIds.length > 0) {
    const { error } = await supabase.rpc('notifications_mark_sent', { p_ids: sentIds });
    if (error) console.error('push: mark_sent fallito', error);
  }
  if (deadTokens.length > 0) {
    const { error } = await supabase.rpc('device_tokens_drop', { p_tokens: deadTokens });
    if (error) console.error('push: device_tokens_drop fallito', error);
  }

  return jsonResponse({ sent: sentIds.length, failed, droppedTokens: deadTokens.length }, 200);
});
```

In coda a `supabase/config.toml`:

```toml
# La function `push` non e' chiamata dai client: l'autorizzazione e' il
# secret PUSH_CRON_SECRET nell'header `x-push-secret` (vedi index.ts), non
# il JWT dell'utente.
[functions.push]
verify_jwt = false
```

Crea `ios/Runner/RunnerRelease.entitlements`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>com.apple.developer.applesignin</key>
	<array>
		<string>Default</string>
	</array>
	<key>com.apple.developer.healthkit</key>
	<true/>
	<key>aps-environment</key>
	<string>production</string>
</dict>
</plist>
```

e aggiungi a `ios/Runner/Runner.entitlements` (che resta il file di Debug/Profile) la chiave `aps-environment` = `development`.

Crea `tool/add_push_capability.rb`:

```ruby
#!/usr/bin/env ruby
# Capability Push Notifications sul target Runner (E10.7).
#
# Due file di entitlements invece di uno: `aps-environment` deve valere
# `development` per i build firmati con un provisioning di sviluppo e
# `production` per quelli App Store/Ad Hoc. Un solo file costringerebbe a
# cambiarlo a mano prima di ogni archive (e a dimenticarselo).
#
# Stesso stile di tool/add_entitlements.rb: apre il progetto con xcodeproj,
# scrive CODE_SIGN_ENTITLEMENTS per configurazione, salva. Il *contenuto*
# dei plist e' versionato (ios/Runner/Runner.entitlements e
# ios/Runner/RunnerRelease.entitlements), qui si scrive solo il wiring, con
# la gem `plist` per la chiave aps-environment del file di debug.
# Idempotente: rieseguirlo e' un no-op.
# Uso: ruby tool/add_push_capability.rb   (dalla root del repo)
require 'xcodeproj'
begin
  require 'plist'
rescue LoadError
  abort("gem 'plist' non trovata — installa con: gem install plist")
end

PROJ_PATH = 'ios/Runner.xcodeproj'
DEBUG_ENTITLEMENTS = 'Runner/Runner.entitlements'
RELEASE_ENTITLEMENTS = 'Runner/RunnerRelease.entitlements'

abort("#{PROJ_PATH} non trovato: eseguire dalla root del repo") unless File.directory?(PROJ_PATH)
[DEBUG_ENTITLEMENTS, RELEASE_ENTITLEMENTS].each do |rel|
  abort("file mancante: ios/#{rel}") unless File.exist?(File.join('ios', rel))
end

# aps-environment=development nel file di debug (il file di release e'
# versionato gia' con `production`).
debug_path = File.join('ios', DEBUG_ENTITLEMENTS)
debug = Plist.parse_xml(debug_path)
debug['aps-environment'] = 'development'
Plist::Emit.save_plist(debug, debug_path)

proj = Xcodeproj::Project.open(PROJ_PATH)
runner = proj.targets.find { |t| t.name == 'Runner' }
abort('Runner non trovato') unless runner

runner.build_configurations.each do |cfg|
  cfg.build_settings['CODE_SIGN_ENTITLEMENTS'] =
    cfg.name == 'Release' ? RELEASE_ENTITLEMENTS : DEBUG_ENTITLEMENTS
end

runner_group = proj.main_group.groups.find { |g| g.display_name == 'Runner' }
if runner_group && !runner_group.files.any? { |f| f.path == 'RunnerRelease.entitlements' }
  runner_group.new_file('RunnerRelease.entitlements')
end

proj.save

puts 'OK: aps-environment development/production e CODE_SIGN_ENTITLEMENTS per configurazione'
```

`ios/Runner/AppDelegate.swift` — quattro innesti.

(a) In cima al file, insieme agli import esistenti (righe 1-4), aggiungi `import UserNotifications`, e sotto `watchSyncLog` (riga 8) il log dedicato:

```swift
private let pushLog = OSLog(subsystem: "com.enzocorsiero.kite", category: "Push")
```

(b) Nel corpo della classe (accanto a `watchChannel`, righe 52-65) le due proprietà memorizzate — devono stare qui, non in una extension, che non può dichiararne:

```swift
  /// Canale app-level per le notifiche push. Come `watchChannel`, esiste
  /// solo da quando l'engine implicito e' pronto.
  private var pushChannel: FlutterMethodChannel?

  /// Completion in attesa del device token APNs: `registerForRemoteNotifications`
  /// e' asincrona e risponde su uno dei due delegate di registrazione.
  /// Letto/scritto solo sul main thread, come `inboxDeliveryInFlight`.
  private var pendingTokenReplies: [FlutterResult] = []
```

(c) Dentro `didInitializeImplicitFlutterEngine` (righe 76-85), subito dopo la creazione di `watchChannel`:

```swift
    let push = FlutterMethodChannel(
      name: "kite/push",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    push.setMethodCallHandler { [weak self] call, result in
      self?.handlePushCall(call, result: result)
    }
    pushChannel = push
    UNUserNotificationCenter.current().delegate = self
```

e, sempre nel corpo della classe (accanto a `applicationDidBecomeActive`, righe 87-96), i due override della registrazione APNs: `FlutterAppDelegate` è una classe Objective-C e i suoi metodi si possono sovrascrivere anche in una extension, ma tenerli qui li mette accanto agli altri override del ciclo di vita già presenti:

```swift
  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    let token = deviceToken.map { String(format: "%02x", $0) }.joined()
    flushTokenReplies(token: token)
  }

  override func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    os_log("push: registrazione APNs fallita: %{public}@",
           log: pushLog, type: .error, error.localizedDescription)
    flushTokenReplies(token: nil)
  }
```

(d) In coda al file, le due extension senza stato:

```swift
// MARK: - Push notifications (APNs diretto, nessun SDK)

extension AppDelegate {
  /// `sandbox` sui build firmati con entitlements di sviluppo,
  /// `production` altrimenti: e' il valore che decide a quale host APNs il
  /// server deve parlare, quindi lo dichiara il dispositivo invece di farlo
  /// indovinare alla Edge Function.
  fileprivate var apsEnvironment: String {
    #if DEBUG
    return "sandbox"
    #else
    return "production"
    #endif
  }

  fileprivate func handlePushCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "requestAuthorization":
      UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
        if let error {
          os_log("push: requestAuthorization fallita: %{public}@",
                 log: pushLog, type: .error, error.localizedDescription)
        }
        DispatchQueue.main.async {
          guard granted else {
            result(["permission": "denied", "token": nil, "environment": self.apsEnvironment])
            return
          }
          self.pendingTokenReplies.append(result)
          UIApplication.shared.registerForRemoteNotifications()
        }
      }
    case "currentRegistration":
      UNUserNotificationCenter.current().getNotificationSettings { settings in
        DispatchQueue.main.async {
          guard settings.authorizationStatus == .authorized else {
            result(["permission": "denied", "token": nil, "environment": self.apsEnvironment])
            return
          }
          self.pendingTokenReplies.append(result)
          UIApplication.shared.registerForRemoteNotifications()
        }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  fileprivate func flushTokenReplies(token: String?) {
    let replies = pendingTokenReplies
    pendingTokenReplies.removeAll()
    let permission = token == nil ? "denied" : "granted"
    for reply in replies {
      reply(["permission": permission, "token": token, "environment": apsEnvironment])
    }
  }
}

extension AppDelegate: UNUserNotificationCenterDelegate {
  /// Un alert vento serve anche con l'app aperta (si sta guardando la
  /// pagina spot proprio mentre il vento sale): banner + suono anche in
  /// foreground.
  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .sound])
  }
}
```

Crea `lib/platform/push_notifications.dart`:

```dart
/// Canale di piattaforma per le notifiche push (E10.7). Lato Swift:
/// `ios/Runner/AppDelegate.swift`, canale `kite/push`, metodi
/// `requestAuthorization` e `currentRegistration`, entrambi con reply
/// `{permission: 'granted'|'denied', token: String?, environment:
/// 'sandbox'|'production'}`.
///
/// Nessun SDK: APNs si parla direttamente dalla Edge Function `push`. Su
/// piattaforme senza implementazione nativa (Android oggi, i test) il canale
/// non risponde e il risultato è [PushPermission.unsupported] — mai
/// un'eccezione che risalga alla UI.
library;

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/kite_log.dart';

enum PushPermission { granted, denied, unsupported }

class PushRegistration {
  const PushRegistration({
    required this.permission,
    required this.token,
    required this.environment,
  });

  final PushPermission permission;

  /// Token APNs esadecimale — `null` ogni volta che il permesso non è
  /// `granted`, e mai una stringa vuota al suo posto.
  final String? token;

  /// `'sandbox'` o `'production'`: decide a quale host APNs il server deve
  /// parlare, quindi lo dichiara il dispositivo, non il server.
  final String environment;
}

abstract interface class PushNotifications {
  /// Mostra il prompt di sistema (la prima volta) e registra il dispositivo.
  Future<PushRegistration> requestAuthorization();

  /// Stato attuale senza mostrare alcun prompt.
  Future<PushRegistration> currentRegistration();
}

class MethodChannelPushNotifications implements PushNotifications {
  const MethodChannelPushNotifications();

  static const MethodChannel _channel = MethodChannel('kite/push');

  @override
  Future<PushRegistration> requestAuthorization() => _invoke('requestAuthorization');

  @override
  Future<PushRegistration> currentRegistration() => _invoke('currentRegistration');

  Future<PushRegistration> _invoke(String method) async {
    try {
      final Map<Object?, Object?>? reply =
          await _channel.invokeMapMethod<Object?, Object?>(method);
      if (reply == null) return _unsupported;
      final String? token = reply['token'] as String?;
      final PushPermission permission = reply['permission'] == 'granted'
          ? PushPermission.granted
          : PushPermission.denied;
      return PushRegistration(
        permission: permission,
        token: (token != null && token.isNotEmpty) ? token : null,
        environment: (reply['environment'] as String?) ?? 'production',
      );
    } on MissingPluginException {
      return _unsupported;
    } on PlatformException catch (e, st) {
      KiteLog.w('push', 'canale kite/push in errore su $method', error: e, stackTrace: st);
      return _unsupported;
    }
  }

  static const PushRegistration _unsupported = PushRegistration(
    permission: PushPermission.unsupported,
    token: null,
    environment: 'production',
  );
}

class FakePushNotifications implements PushNotifications {
  FakePushNotifications({required this.registration});

  final PushRegistration registration;
  int requestCount = 0;

  @override
  Future<PushRegistration> requestAuthorization() async {
    requestCount++;
    return registration;
  }

  @override
  Future<PushRegistration> currentRegistration() async => registration;
}

/// `null` fuori da iOS: nessun'altra piattaforma ha oggi l'implementazione
/// nativa (Android arriva con E12).
final pushNotificationsProvider = Provider<PushNotifications?>((ref) {
  if (kIsWeb) return null;
  return Platform.isIOS ? const MethodChannelPushNotifications() : null;
});
```

Crea `lib/data/push/push_repository.dart`:

```dart
/// Registrazione del dispositivo per le notifiche (E10.7): dal permesso di
/// sistema alla riga in `device_tokens`. Un token senza permesso non esiste,
/// e senza token non si scrive niente sul server.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/kite_log.dart';
import '../../platform/push_notifications.dart';
import '../remote/supabase_providers.dart';

abstract interface class DeviceTokenApi {
  Future<void> upsert({
    required String userId,
    required String token,
    required String platform,
    required String environment,
  });

  Future<void> delete(String token);
}

class SupabaseDeviceTokenApi implements DeviceTokenApi {
  SupabaseDeviceTokenApi(this._client);

  final SupabaseClient _client;

  @override
  Future<void> upsert({
    required String userId,
    required String token,
    required String platform,
    required String environment,
  }) async {
    await _client.from('device_tokens').upsert({
      'token': token,
      'user_id': userId,
      'platform': platform,
      'environment': environment,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }, onConflict: 'token');
  }

  @override
  Future<void> delete(String token) async {
    await _client.from('device_tokens').delete().eq('token', token);
  }
}

class PushRepository {
  PushRepository(this._api, this._push);

  final DeviceTokenApi _api;
  final PushNotifications _push;

  /// Chiede il permesso (prompt di sistema la prima volta) e, se concesso,
  /// registra il token. Ritorna sempre lo stato reale: la UI deve poter dire
  /// "hai negato le notifiche" invece di far finta che sia tutto a posto.
  Future<PushRegistration> enableForCurrentUser(String userId) async {
    final PushRegistration reg = await _push.requestAuthorization();
    final String? token = reg.token;
    if (reg.permission != PushPermission.granted || token == null) return reg;
    await _api.upsert(
      userId: userId,
      token: token,
      platform: 'ios',
      environment: reg.environment,
    );
    return reg;
  }

  /// Toglie questo dispositivo dai destinatari (l'utente disattiva tutti gli
  /// alert). Il permesso di sistema resta com'è: quello lo governa iOS.
  Future<void> disable() async {
    final PushRegistration reg = await _push.currentRegistration();
    final String? token = reg.token;
    if (token == null) return;
    await _api.delete(token);
  }
}

final deviceTokenApiProvider = Provider<DeviceTokenApi?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  return client == null ? null : SupabaseDeviceTokenApi(client);
});

final pushRepositoryProvider = Provider<PushRepository?>((ref) {
  final DeviceTokenApi? api = ref.watch(deviceTokenApiProvider);
  final PushNotifications? push = ref.watch(pushNotificationsProvider);
  if (api == null || push == null) return null;
  return PushRepository(api, push);
});

/// `null` = offline, piattaforma senza push o utente sloggato. Chi chiama
/// deve aver già garantito il login (`ensureSignedIn`).
Future<PushRegistration?> enablePushAction(WidgetRef ref) async {
  final PushRepository? repo = ref.read(pushRepositoryProvider);
  final String? userId = ref.read(authUserProvider).valueOrNull?.id;
  if (repo == null || userId == null) return null;
  try {
    return await repo.enableForCurrentUser(userId);
  } catch (e, st) {
    KiteLog.w('push', 'registrazione device token fallita', error: e, stackTrace: st);
    return null;
  }
}
```

`lib/main.dart` non richiede modifiche funzionali: `pushNotificationsProvider` si risolve da solo per piattaforma. Se in E12 servirà un override per Android, il punto è lo stesso `ProviderScope.overrides` di `main()` (righe 38-42).

- [ ] **Step 4: Esegui e verifica che passi**

```
tool/db.sh psql -v ON_ERROR_STOP=1 -c 'begin' -f supabase/migrations/20260912090000_notifications.sql -c 'rollback'
tool/db.sh push
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_notifications.sql
deno test supabase/functions/push/lib_test.ts
flutter test test/platform/push_notifications_test.dart test/data/push_repository_test.dart
ruby tool/add_push_capability.rb
flutter analyze && flutter test
```

Atteso: la prova in transazione stampa `CREATE TABLE`×2, `CREATE POLICY`×4, `CREATE FUNCTION`×5 e `ROLLBACK`; lo smoke stampa i 6 `OK:` e `SMOKE NOTIFICATIONS: tutti i controlli superati.`; `deno test` 5 test verdi; 3+3 test Flutter verdi; lo script ruby stampa `OK: aps-environment development/production e CODE_SIGN_ENTITLEMENTS per configurazione`; analyze 0 issue, suite completa verde. Verifica end-to-end (dopo i passi [UTENTE]): su dispositivo reale accettare il prompt, controllare che compaia una riga in `device_tokens`, poi
`curl -X POST "$SUPABASE_URL/functions/v1/push" -H "x-push-secret: $PUSH_CRON_SECRET"` → `{"sent":0,"failed":0}` a coda vuota, e `{"sent":1,...}` con una riga accodata a mano via `notifications_enqueue`.

- [ ] **Step 5: Commit**

```
git add supabase/migrations/20260912090000_notifications.sql tool/sql/smoke_notifications.sql supabase/functions/push/lib.ts supabase/functions/push/index.ts supabase/functions/push/lib_test.ts supabase/config.toml tool/add_push_capability.rb ios/Runner/Runner.entitlements ios/Runner/RunnerRelease.entitlements ios/Runner/AppDelegate.swift ios/Runner.xcodeproj/project.pbxproj lib/platform/push_notifications.dart lib/data/push/push_repository.dart test/platform/push_notifications_test.dart test/data/push_repository_test.dart
git commit -m "feat(push): infrastruttura notifiche APNs — capability, device_tokens, outbox, Edge Function push (N47)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E10.8: Alert vento — soglia per spot, job orario e consegna push

**Chiude:** N49
**Files:**
- Create: `supabase/migrations/20260913090000_wind_alerts.sql`
- Create: `tool/sql/smoke_wind_alerts.sql`
- Create: `supabase/functions/wind_alerts/lib.ts`
- Create: `supabase/functions/wind_alerts/index.ts`
- Create: `supabase/functions/wind_alerts/lib_test.ts`
- Create: `lib/data/alerts/wind_alert_repository.dart`
- Create: `lib/ui/screens/spot/wind_alert_sheet.dart`
- Create: `lib/ui/screens/alerts/wind_alerts_screen.dart`
- Modify: `lib/ui/shell/router.dart:38-63` (costante di route), `:120-160` (nuova `GoRoute`), `lib/ui/screens/spot/spot_screen.dart` (riga "Avvisami quando c'è vento" sotto la card previsioni), `lib/ui/screens/profile/profile_screen.dart:788-834` (riga `Alert vento` nella `_SettingsCard`)
- Modify: `supabase/config.toml` (in coda, `[functions.wind_alerts]`)
- Test: `supabase/functions/wind_alerts/lib_test.ts`, `test/data/wind_alert_repository_test.dart` (nuovo), `test/ui/wind_alert_sheet_test.dart` (nuovo), `tool/sql/smoke_wind_alerts.sql`
**Interfaces:**
- Consumes: da **E10.7** `public.notifications_enqueue(uuid, text, text, text, jsonb, text)`, l'endpoint `POST /functions/v1/push` con header `x-push-secret`, il secret `PUSH_CRON_SECRET`, `enablePushAction(WidgetRef)` e `PushPermission`; `public.spots` (`20260804113544_core.sql:14-25`); `public.weather_cache` e `cacheKey`/`isFresh`/`mapOpenMeteoResponse` da `supabase/functions/weather/lib.ts:18-115` (la function `wind_alerts` importa quel modulo, non lo duplica); `compassLabelFor` (`lib/domain/weather_utils.dart`) lato client; `spotInfoRealProvider`, `authUserProvider`, `ensureSignedIn`, `KiteLog.w`, `_SettingsRow` (`lib/ui/screens/profile/profile_screen.dart:855`).
- Produces:
  - `public.wind_alerts(id uuid pk, user_id uuid, spot_id uuid, min_kn smallint, max_kn smallint, dirs text[], quiet_from smallint, quiet_to smallint, enabled boolean, last_notified_at timestamptz, created_at, updated_at)` con `unique (user_id, spot_id)`, RLS own-only e trigger che limita a 5 alert per utente.
  - `public.wind_alerts_due() returns table (alert_id uuid, user_id uuid, spot_id uuid, spot_name text, lat double precision, lon double precision, min_kn smallint, max_kn smallint, dirs text[], quiet_from smallint, quiet_to smallint)` (solo `service_role`).
  - `public.wind_alert_mark_notified(p_alert uuid)` (solo `service_role`).
  - Cron `wind-alerts-hourly` (`7 * * * *`) che chiama `POST /functions/v1/wind_alerts` via `pg_net`, con URL e secret letti da Vault.
  - Edge Function `wind_alerts`. `lib.ts` esporta `MIN_RUN_HOURS = 2`, `HORIZON_HOURS = 12`, `interface AlertRow`, `interface ForecastHour`, `compassLabel(deg: number): string`, `dirMatches(deg: number, dirs: string[]): boolean`, `isQuietHour(localHour: number, quietFrom: number, quietTo: number): boolean`, `findWindow(hours: ForecastHour[], alert: AlertRow, nowIsoUtc: string): WindowMatch | null`, `buildAlertMessage(spotName: string, m: WindowMatch): {title: string; body: string}`, `dedupKey(alertId: string, m: WindowMatch): string`.
  - `lib/data/alerts/wind_alert_repository.dart` → `class WindAlert`, `abstract interface class WindAlertApi`, `SupabaseWindAlertApi`, `WindAlertRepository`, provider `windAlertApiProvider`, `windAlertRepositoryProvider`, `windAlertsProvider` (`FutureProvider.autoDispose<List<WindAlert>>`), `windAlertForSpotProvider` (`FutureProvider.autoDispose.family<WindAlert?, String>`), azioni `saveWindAlertAction(WidgetRef, WindAlert)` e `deleteWindAlertAction(WidgetRef, String alertId)`.
  - `showWindAlertSheet(BuildContext, WidgetRef, {required String spotId, required String spotName})` → `Future<bool>`.
  - `KiteRoutes.alerts = '/alerts'` + `WindAlertsScreen`.

**Prerequisito [UTENTE]:** dopo il commit:
1. `supabase functions deploy wind_alerts --project-ref $SUPABASE_PROJECT_REF`.
2. Registrare in Vault i due valori che il cron legge (una volta sola, dal SQL editor del progetto o via `tool/db.sh psql`):
   `select vault.create_secret('https://<project-ref>.supabase.co/functions/v1/wind_alerts', 'wind_alerts_function_url');`
   `select vault.create_secret('<lo stesso PUSH_CRON_SECRET di E10.7>', 'push_cron_secret');`
   Finché non esistono, il job orario gira e fallisce (lo si vede in `cron.job_run_details`): nessun dato viene perso, semplicemente non parte alcuna notifica.
Niente di tutto questo serve per compilare o per far passare i test.

**Gate premium: nessuno (decisione).** L'audit proponeva "gate premium secondo spec §9", ma la griglia dei benefit del paywall decisa in E5.1 è AI Coach / Deep trends / Spot intelligence / GPX export: l'alert vento non c'è, e metterlo dietro l'abbonamento contraddirebbe la copy che l'utente legge al momento dell'acquisto. È inoltre "meteo base" — che il BRIEF elenca fra le cose che restano gratis — consegnato in anticipo invece che su richiesta. Il costo è contenuto da tre limiti nello schema, non dal prezzo: massimo 5 alert per utente (trigger), massimo un avviso ogni 6 ore per alert (`last_notified_at`), e ore di silenzio 22–07 locali.

- [ ] **Step 1: Scrivi il test che fallisce**

Crea `supabase/functions/wind_alerts/lib_test.ts`:

```ts
import { assert, assertEquals } from 'jsr:@std/assert@1';
import {
  buildAlertMessage,
  compassLabel,
  dedupKey,
  dirMatches,
  findWindow,
  isQuietHour,
  type AlertRow,
  type ForecastHour,
} from './lib.ts';

const baseAlert: AlertRow = {
  alert_id: 'alert-1',
  user_id: 'user-1',
  spot_id: 'spot-1',
  spot_name: 'Lo Stagnone',
  lat: 37.86,
  lon: 12.46,
  min_kn: 18,
  max_kn: null,
  dirs: [],
  quiet_from: 22,
  quiet_to: 7,
};

function hour(localHour: number, windKn: number, dirDeg = 157): ForecastHour {
  const hh = String(localHour).padStart(2, '0');
  return {
    time: `2026-09-05T${hh}:00:00Z`,
    localTime: `2026-09-05T${hh}:00`,
    windKn,
    gustKn: windKn + 5,
    dirDeg,
  };
}

Deno.test('compassLabel: 16 settori, confini inclusi', () => {
  assertEquals(compassLabel(0), 'N');
  assertEquals(compassLabel(157), 'SSE');
  assertEquals(compassLabel(180), 'S');
  assertEquals(compassLabel(359), 'N');
});

Deno.test('dirMatches: lista vuota accetta tutto, altrimenti solo i settori scelti', () => {
  assert(dirMatches(157, []));
  assert(dirMatches(157, ['SSE', 'S']));
  assert(!dirMatches(0, ['SSE', 'S']));
});

Deno.test('isQuietHour: finestra che scavalca la mezzanotte', () => {
  assert(isQuietHour(23, 22, 7));
  assert(isQuietHour(3, 22, 7));
  assert(!isQuietHour(21, 22, 7));
  assert(!isQuietHour(7, 22, 7));
  // Finestra che non scavalca.
  assert(isQuietHour(13, 12, 15));
  assert(!isQuietHour(16, 12, 15));
});

Deno.test('findWindow: serve una corsa di almeno 2 ore sopra soglia', () => {
  const hours = [hour(12, 12), hour(13, 20), hour(14, 12), hour(15, 22), hour(16, 24), hour(17, 10)];
  const match = findWindow(hours, baseAlert, '2026-09-05T09:00:00Z');
  assert(match, 'la corsa 15-16 doveva essere trovata');
  assertEquals(match!.startLocal, '2026-09-05T15:00');
  assertEquals(match!.endLocal, '2026-09-05T17:00');
  assertEquals(match!.peakKn, 24);
  assertEquals(match!.dirLabel, 'SSE');
});

Deno.test('findWindow: niente sopra soglia -> null', () => {
  const hours = [hour(12, 10), hour(13, 11), hour(14, 9)];
  assertEquals(findWindow(hours, baseAlert, '2026-09-05T09:00:00Z'), null);
});

Deno.test('findWindow: max_kn esclude le raffiche fuori range', () => {
  const hours = [hour(12, 34), hour(13, 35)];
  const alert = { ...baseAlert, max_kn: 30 as number | null };
  assertEquals(findWindow(hours, alert, '2026-09-05T09:00:00Z'), null);
});

Deno.test('findWindow: la direzione sbagliata non conta', () => {
  const hours = [hour(12, 22, 0), hour(13, 23, 0)];
  const alert = { ...baseAlert, dirs: ['SSE'] };
  assertEquals(findWindow(hours, alert, '2026-09-05T09:00:00Z'), null);
});

Deno.test('findWindow: le ore già passate e quelle oltre l\'orizzonte non contano', () => {
  const past = [hour(6, 25), hour(7, 26)];
  assertEquals(findWindow(past, baseAlert, '2026-09-05T09:00:00Z'), null);

  const tooFar = [
    { ...hour(12, 25), time: '2026-09-06T12:00:00Z', localTime: '2026-09-06T12:00' },
    { ...hour(13, 26), time: '2026-09-06T13:00:00Z', localTime: '2026-09-06T13:00' },
  ];
  assertEquals(findWindow(tooFar, baseAlert, '2026-09-05T09:00:00Z'), null);
});

Deno.test('findWindow: una finestra che cade nelle ore di silenzio non genera nulla', () => {
  const hours = [hour(23, 25), { ...hour(23, 26), time: '2026-09-05T23:30:00Z', localTime: '2026-09-05T23:30' }];
  assertEquals(findWindow(hours, baseAlert, '2026-09-05T20:00:00Z'), null);
});

Deno.test('buildAlertMessage e dedupKey: testo reale, chiave stabile', () => {
  const hours = [hour(15, 22), hour(16, 24)];
  const match = findWindow(hours, baseAlert, '2026-09-05T09:00:00Z')!;
  const msg = buildAlertMessage('Lo Stagnone', match);
  assertEquals(msg.title, 'Vento a Lo Stagnone');
  assertEquals(msg.body, '22–24 kt da SSE dalle 15:00 alle 17:00');
  assertEquals(dedupKey('alert-1', match), 'alert-1:2026-09-05T15:00');
});
```

Crea `tool/sql/smoke_wind_alerts.sql`:

```sql
-- Smoke test per 20260913090000_wind_alerts.sql.
-- tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_wind_alerts.sql

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('44444444-0000-0000-0000-000000000001', 'wa-a@smoke.test'),
  ('44444444-0000-0000-0000-000000000002', 'wa-b@smoke.test');

insert into public.spots (id, name, lat, lon, country, source, attribution)
select ('55555555-0000-0000-0000-00000000000' || i)::uuid,
       'Smoke Spot ' || i, 37.8 + i, 12.4, 'IT', 'community', 'smoke'
from generate_series(1, 6) as i;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"44444444-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- ============================================================
-- 1. Un alert proprio si crea; uno per conto d'altri no.
-- ============================================================
insert into public.wind_alerts (user_id, spot_id, min_kn)
values ('44444444-0000-0000-0000-000000000001', '55555555-0000-0000-0000-000000000001', 18);

do $$
begin
  insert into public.wind_alerts (user_id, spot_id, min_kn)
  values ('44444444-0000-0000-0000-000000000002', '55555555-0000-0000-0000-000000000002', 18);
  raise exception 'wind_alerts: A ha creato un alert per B';
exception
  when insufficient_privilege then
    raise notice 'OK: wind_alerts nega la scrittura per conto di altri';
end $$;

-- ============================================================
-- 2. Un solo alert per (utente, spot).
-- ============================================================
do $$
begin
  insert into public.wind_alerts (user_id, spot_id, min_kn)
  values ('44444444-0000-0000-0000-000000000001', '55555555-0000-0000-0000-000000000001', 25);
  raise exception 'wind_alerts: due alert per lo stesso spot';
exception
  when unique_violation then
    raise notice 'OK: un solo alert per spot';
end $$;

-- ============================================================
-- 3. Massimo 5 alert per utente.
-- ============================================================
insert into public.wind_alerts (user_id, spot_id, min_kn)
select '44444444-0000-0000-0000-000000000001',
       ('55555555-0000-0000-0000-00000000000' || i)::uuid, 18
from generate_series(2, 5) as i;

do $$
begin
  insert into public.wind_alerts (user_id, spot_id, min_kn)
  values ('44444444-0000-0000-0000-000000000001', '55555555-0000-0000-0000-000000000006', 18);
  raise exception 'wind_alerts: sesto alert accettato';
exception
  when others then
    if sqlerrm not like '%wind_alerts_limit%' then raise; end if;
    raise notice 'OK: massimo 5 alert per utente';
end $$;

-- ============================================================
-- 4. B non vede gli alert di A.
-- ============================================================
select set_config('request.jwt.claims', '{"sub":"44444444-0000-0000-0000-000000000002","role":"authenticated"}', true);
do $$
declare n integer;
begin
  select count(*) into n from public.wind_alerts;
  if n <> 0 then raise exception 'wind_alerts: B vede % alert di A', n; end if;
  raise notice 'OK: wind_alerts invisibili agli altri utenti';
end $$;

-- ============================================================
-- 5. wind_alerts_due: solo service_role, e rispetta la finestra di 6 ore.
-- ============================================================
do $$
begin
  perform public.wind_alerts_due();
  raise exception 'wind_alerts_due: un authenticated ha potuto chiamarla';
exception
  when insufficient_privilege then
    raise notice 'OK: wind_alerts_due nega EXECUTE ad authenticated';
end $$;

reset role;

do $$
declare n integer; v_alert uuid;
begin
  select count(*) into n from public.wind_alerts_due();
  if n <> 5 then raise exception 'wind_alerts_due: attesi 5 alert, trovati %', n; end if;

  select alert_id into v_alert from public.wind_alerts_due() limit 1;
  perform public.wind_alert_mark_notified(v_alert);
  select count(*) into n from public.wind_alerts_due();
  if n <> 4 then raise exception 'wind_alerts_due: dopo la notifica attesi 4, trovati %', n; end if;
  raise notice 'OK: wind_alerts_due rispetta la finestra di silenzio di 6 ore';
end $$;

rollback;

\echo 'SMOKE WIND ALERTS: tutti i controlli superati.'
```

Crea `test/data/wind_alert_repository_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/alerts/wind_alert_repository.dart';

class _FakeWindAlertApi implements WindAlertApi {
  _FakeWindAlertApi({this.rows = const []});

  List<Map<String, dynamic>> rows;
  final List<Map<String, dynamic>> upserts = [];
  final List<String> deletes = [];

  @override
  Future<List<Map<String, dynamic>>> fetchAll(String userId) async => rows;

  @override
  Future<Map<String, dynamic>> upsert(Map<String, dynamic> row) async {
    upserts.add(row);
    return {...row, 'id': row['id'] ?? 'new-id'};
  }

  @override
  Future<void> delete(String id) async => deletes.add(id);
}

void main() {
  Map<String, dynamic> row({String id = 'a1', int minKn = 18, List<String> dirs = const []}) => {
    'id': id,
    'user_id': 'u1',
    'spot_id': 'spot-1',
    'min_kn': minKn,
    'max_kn': null,
    'dirs': dirs,
    'quiet_from': 22,
    'quiet_to': 7,
    'enabled': true,
    'last_notified_at': null,
    'spots': {'name': 'Lo Stagnone'},
  };

  test('fromRow legge lo spot annidato e le direzioni', () async {
    final WindAlertRepository repo = WindAlertRepository(
      _FakeWindAlertApi(rows: [row(dirs: const ['SSE', 'S'])]),
    );

    final List<WindAlert> alerts = await repo.all('u1');

    expect(alerts.single.id, 'a1');
    expect(alerts.single.spotName, 'Lo Stagnone');
    expect(alerts.single.minKn, 18);
    expect(alerts.single.dirs, ['SSE', 'S']);
    expect(alerts.single.enabled, isTrue);
  });

  test('save manda solo i campi scrivibili dal client', () async {
    final _FakeWindAlertApi api = _FakeWindAlertApi();
    final WindAlertRepository repo = WindAlertRepository(api);

    await repo.save(
      const WindAlert(
        id: null,
        userId: 'u1',
        spotId: 'spot-1',
        spotName: 'Lo Stagnone',
        minKn: 20,
        maxKn: 35,
        dirs: ['SSE'],
        quietFrom: 22,
        quietTo: 7,
        enabled: true,
        lastNotifiedAt: null,
      ),
    );

    final Map<String, dynamic> sent = api.upserts.single;
    expect(sent['user_id'], 'u1');
    expect(sent['spot_id'], 'spot-1');
    expect(sent['min_kn'], 20);
    expect(sent['max_kn'], 35);
    expect(sent['dirs'], ['SSE']);
    expect(sent['enabled'], isTrue);
    // `last_notified_at` è del server: il client non lo tocca mai.
    expect(sent.containsKey('last_notified_at'), isFalse);
    expect(sent.containsKey('spots'), isFalse);
  });

  test('forSpot ritorna null quando non esiste un alert su quello spot', () async {
    final WindAlertRepository repo = WindAlertRepository(_FakeWindAlertApi(rows: [row()]));
    expect(await repo.forSpot('u1', 'spot-2'), isNull);
    expect((await repo.forSpot('u1', 'spot-1'))?.id, 'a1');
  });
}
```

Crea `test/ui/wind_alert_sheet_test.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/alerts/wind_alert_repository.dart';
import 'package:kite/data/push/push_repository.dart';
import 'package:kite/data/remote/auth_repository.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:kite/platform/push_notifications.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/screens/spot/wind_alert_sheet.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeWindAlertApi implements WindAlertApi {
  final List<Map<String, dynamic>> upserts = [];

  @override
  Future<List<Map<String, dynamic>>> fetchAll(String userId) async => const [];

  @override
  Future<Map<String, dynamic>> upsert(Map<String, dynamic> row) async {
    upserts.add(row);
    return {...row, 'id': 'a1'};
  }

  @override
  Future<void> delete(String id) async {}
}

class _FakeDeviceTokenApi implements DeviceTokenApi {
  final List<String> tokens = [];

  @override
  Future<void> upsert({
    required String userId,
    required String token,
    required String platform,
    required String environment,
  }) async => tokens.add(token);

  @override
  Future<void> delete(String token) async => tokens.remove(token);
}

class _FakeAuthClient implements AuthClient {
  @override
  User? get currentUser => User(
    id: 'u1',
    appMetadata: const {},
    userMetadata: const {},
    aud: 'authenticated',
    createdAt: '2026-09-01T00:00:00.000Z',
  );

  @override
  Stream<AuthState> get onAuthStateChange => Stream.value(
    AuthState(
      AuthChangeEvent.signedIn,
      Session(accessToken: 't', tokenType: 'bearer', user: currentUser!),
    ),
  );

  @override
  Future<AuthResponse> signInWithIdToken({
    required OAuthProvider provider,
    required String idToken,
    String? nonce,
  }) => throw UnimplementedError();

  @override
  Future<void> signOut() async {}
}

void main() {
  testWidgets('salvando un alert si chiede il permesso push e si scrive la soglia', (tester) async {
    final _FakeWindAlertApi api = _FakeWindAlertApi();
    final FakePushNotifications push = FakePushNotifications(
      registration: const PushRegistration(
        permission: PushPermission.granted,
        token: 'abc',
        environment: 'sandbox',
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(_FakeAuthClient())),
          windAlertApiProvider.overrideWithValue(api),
          pushNotificationsProvider.overrideWithValue(push),
          deviceTokenApiProvider.overrideWithValue(_FakeDeviceTokenApi()),
        ],
        child: MaterialApp(
          theme: kiteDarkTheme,
          home: Consumer(
            builder: (BuildContext context, WidgetRef ref, Widget? child) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showWindAlertSheet(
                    context,
                    ref,
                    spotId: 'spot-1',
                    spotName: 'Lo Stagnone',
                  ),
                  child: const Text('apri'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();

    expect(find.text('Avvisami a Lo Stagnone'), findsOneWidget);
    expect(find.text('18 KT'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('wind-alert-plus')));
    await tester.pumpAndSettle();
    expect(find.text('19 KT'), findsOneWidget);

    await tester.tap(find.text('ATTIVA'));
    await tester.pumpAndSettle();

    expect(push.requestCount, 1);
    expect(api.upserts.single['min_kn'], 19);
    expect(api.upserts.single['spot_id'], 'spot-1');
  });

  testWidgets('permesso negato: lo dice, e non finge di aver attivato nulla', (tester) async {
    final _FakeWindAlertApi api = _FakeWindAlertApi();
    final FakePushNotifications push = FakePushNotifications(
      registration: const PushRegistration(
        permission: PushPermission.denied,
        token: null,
        environment: 'sandbox',
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(_FakeAuthClient())),
          windAlertApiProvider.overrideWithValue(api),
          pushNotificationsProvider.overrideWithValue(push),
          deviceTokenApiProvider.overrideWithValue(_FakeDeviceTokenApi()),
        ],
        child: MaterialApp(
          theme: kiteDarkTheme,
          home: Consumer(
            builder: (BuildContext context, WidgetRef ref, Widget? child) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showWindAlertSheet(
                    context,
                    ref,
                    spotId: 'spot-1',
                    spotName: 'Lo Stagnone',
                  ),
                  child: const Text('apri'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ATTIVA'));
    await tester.pumpAndSettle();

    expect(
      find.text('Le notifiche sono disattivate per Kite in Impostazioni iOS.'),
      findsOneWidget,
    );
    expect(api.upserts, isEmpty);
  });
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```
deno test supabase/functions/wind_alerts/lib_test.ts
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_wind_alerts.sql
flutter test test/data/wind_alert_repository_test.dart test/ui/wind_alert_sheet_test.dart
```

Atteso: `Module not found …/wind_alerts/lib.ts`; `ERROR: relation "public.wind_alerts" does not exist`; `Couldn't resolve the package 'kite/data/alerts/wind_alert_repository.dart'`.

- [ ] **Step 3: Implementazione minima**

Crea `supabase/migrations/20260913090000_wind_alerts.sql`:

```sql
-- Alert vento (fase 3, E10.8): una soglia per spot, un job orario che
-- confronta la previsione con le soglie e accoda la notifica.
--
-- Nessun gate premium: la griglia dei benefit del paywall non elenca gli
-- alert e il meteo di base resta gratis. Il costo e' contenuto da tre
-- limiti nello schema: 5 alert per utente (trigger sotto), un avviso ogni 6
-- ore per alert (wind_alerts_due), ore di silenzio 22-07 locali (applicate
-- nella Edge Function, dove si conosce l'ora locale dello spot).

create extension if not exists pg_net;

create table public.wind_alerts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  spot_id uuid not null references public.spots(id) on delete cascade,
  min_kn smallint not null check (min_kn between 5 and 60),
  max_kn smallint check (max_kn is null or max_kn between 10 and 80),
  -- Etichette a 16 settori ('SSE', 'N', ...). Lista vuota = qualsiasi
  -- direzione va bene.
  dirs text[] not null default '{}',
  quiet_from smallint not null default 22 check (quiet_from between 0 and 23),
  quiet_to smallint not null default 7 check (quiet_to between 0 and 23),
  enabled boolean not null default true,
  last_notified_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, spot_id),
  check (max_kn is null or max_kn > min_kn),
  check (array_length(dirs, 1) is null or array_length(dirs, 1) <= 16)
);
create index wind_alerts_enabled_idx on public.wind_alerts (enabled) where enabled;

-- Il limite sta qui e non nel client: un'app modificata non puo' aggirarlo.
create or replace function public.wind_alerts_limit() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_count integer;
begin
  select count(*) into v_count from public.wind_alerts where user_id = new.user_id;
  if v_count >= 5 then
    raise exception 'wind_alerts_limit: massimo 5 alert per utente' using errcode = '23514';
  end if;
  return new;
end $$;

create trigger wind_alerts_limit_trg
  before insert on public.wind_alerts
  for each row execute function public.wind_alerts_limit();

alter table public.wind_alerts enable row level security;

create policy wind_alerts_select_own on public.wind_alerts for select to authenticated
  using (user_id = auth.uid());
create policy wind_alerts_insert_own on public.wind_alerts for insert to authenticated
  with check (user_id = auth.uid());
create policy wind_alerts_update_own on public.wind_alerts for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy wind_alerts_delete_own on public.wind_alerts for delete to authenticated
  using (user_id = auth.uid());

-- Alert da valutare adesso: attivi e non gia' avvisati nelle ultime 6 ore.
create or replace function public.wind_alerts_due()
returns table (
  alert_id uuid,
  user_id uuid,
  spot_id uuid,
  spot_name text,
  lat double precision,
  lon double precision,
  min_kn smallint,
  max_kn smallint,
  dirs text[],
  quiet_from smallint,
  quiet_to smallint
) language sql stable security definer set search_path = public as $$
  select a.id, a.user_id, a.spot_id, s.name, s.lat, s.lon,
         a.min_kn, a.max_kn, a.dirs, a.quiet_from, a.quiet_to
  from public.wind_alerts a
  join public.spots s on s.id = a.spot_id
  where a.enabled
    and (a.last_notified_at is null or a.last_notified_at < now() - interval '6 hours')
  order by a.created_at
  limit 500;
$$;

create or replace function public.wind_alert_mark_notified(p_alert uuid)
returns void language sql security definer set search_path = public as $$
  update public.wind_alerts set last_notified_at = now(), updated_at = now() where id = p_alert;
$$;

revoke execute on function public.wind_alerts_due() from public, anon, authenticated;
revoke execute on function public.wind_alert_mark_notified(uuid) from public, anon, authenticated;
grant execute on function public.wind_alerts_due() to service_role;
grant execute on function public.wind_alert_mark_notified(uuid) to service_role;

-- Job orario. URL e secret vengono da Vault: nessuna credenziale nel file
-- di migration (che e' versionato). Finche' i due segreti non esistono il
-- job gira e fallisce, visibile in cron.job_run_details — nessun dato perso,
-- semplicemente nessuna notifica.
select cron.schedule('wind-alerts-hourly', '7 * * * *', $cron$
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name = 'wind_alerts_function_url'),
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-push-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'push_cron_secret')
    ),
    body := '{}'::jsonb
  );
$cron$);
```

Crea `supabase/functions/wind_alerts/lib.ts`:

```ts
// Logica pura dell'alert vento (E10.8): dalla previsione oraria alla
// finestra che merita una notifica. Nessuna rete qui dentro (sta in
// index.ts), cosi' `deno test` copre soglie, direzioni, ore di silenzio e
// deduplica.

/// Una raffica isolata non e' una sessione: serve una corsa di almeno due
/// ore consecutive sopra soglia.
export const MIN_RUN_HOURS = 2;

/// Oltre 12 ore l'avviso non serve a organizzarsi oggi e la previsione e'
/// meno affidabile.
export const HORIZON_HOURS = 12;

export interface AlertRow {
  alert_id: string;
  user_id: string;
  spot_id: string;
  spot_name: string;
  lat: number;
  lon: number;
  min_kn: number;
  max_kn: number | null;
  dirs: string[];
  quiet_from: number;
  quiet_to: number;
}

/// Una riga oraria del payload della function `weather` (E1): `time` e' UTC
/// ISO, `localTime` e' l'ora locale *dello spot* senza offset.
export interface ForecastHour {
  time: string;
  localTime: string;
  windKn: number;
  gustKn: number;
  dirDeg: number;
}

export interface WindowMatch {
  startLocal: string;
  endLocal: string;
  startKn: number;
  peakKn: number;
  dirLabel: string;
}

const COMPASS = [
  'N', 'NNE', 'NE', 'ENE', 'E', 'ESE', 'SE', 'SSE',
  'S', 'SSW', 'SW', 'WSW', 'W', 'WNW', 'NW', 'NNW',
];

export function compassLabel(deg: number): string {
  const normalized = ((deg % 360) + 360) % 360;
  return COMPASS[Math.round(normalized / 22.5) % 16];
}

/// Lista vuota = qualunque direzione va bene (e' l'impostazione di partenza
/// dello sheet: chi non sceglie non vuole un filtro).
export function dirMatches(deg: number, dirs: string[]): boolean {
  if (dirs.length === 0) return true;
  return dirs.includes(compassLabel(deg));
}

/// Finestra di silenzio, eventualmente a cavallo della mezzanotte
/// (`22 -> 7`). Estremo iniziale incluso, finale escluso.
export function isQuietHour(localHour: number, quietFrom: number, quietTo: number): boolean {
  if (quietFrom === quietTo) return false;
  if (quietFrom < quietTo) return localHour >= quietFrom && localHour < quietTo;
  return localHour >= quietFrom || localHour < quietTo;
}

function localHourOf(localTime: string): number {
  return Number(localTime.slice(11, 13));
}

/// Prima corsa di almeno [MIN_RUN_HOURS] ore consecutive, dentro
/// l'orizzonte, che soddisfa soglia minima, tetto massimo e direzioni, e che
/// non inizia in un'ora di silenzio. `null` = niente da annunciare.
export function findWindow(
  hours: ForecastHour[],
  alert: AlertRow,
  nowIsoUtc: string,
): WindowMatch | null {
  const nowMs = Date.parse(nowIsoUtc);
  const horizonMs = nowMs + HORIZON_HOURS * 3600_000;

  const inRange = hours
    .filter((h) => {
      const t = Date.parse(h.time);
      return t >= nowMs && t <= horizonMs;
    })
    .sort((a, b) => Date.parse(a.time) - Date.parse(b.time));

  let run: ForecastHour[] = [];
  for (const h of inRange) {
    const ok = h.windKn >= alert.min_kn &&
      (alert.max_kn === null || h.windKn <= alert.max_kn) &&
      dirMatches(h.dirDeg, alert.dirs);
    if (!ok) {
      run = [];
      continue;
    }
    run.push(h);
    if (run.length < MIN_RUN_HOURS) continue;

    const first = run[0];
    if (isQuietHour(localHourOf(first.localTime), alert.quiet_from, alert.quiet_to)) {
      // La finestra parte quando l'utente non vuole essere disturbato: non
      // si sposta l'orario, si rinuncia (il job rigira fra un'ora).
      run = [];
      continue;
    }
    const last = run[run.length - 1];
    const endHour = (localHourOf(last.localTime) + 1) % 24;
    return {
      startLocal: first.localTime,
      endLocal: `${last.localTime.slice(0, 11)}${String(endHour).padStart(2, '0')}:00`,
      startKn: Math.round(first.windKn),
      peakKn: Math.round(run.reduce((max, h) => (h.windKn > max ? h.windKn : max), 0)),
      dirLabel: compassLabel(first.dirDeg),
    };
  }
  return null;
}

export function buildAlertMessage(
  spotName: string,
  m: WindowMatch,
): { title: string; body: string } {
  const from = m.startLocal.slice(11, 16);
  const to = m.endLocal.slice(11, 16);
  const range = m.startKn === m.peakKn ? `${m.peakKn} kt` : `${m.startKn}–${m.peakKn} kt`;
  return {
    title: `Vento a ${spotName}`,
    body: `${range} da ${m.dirLabel} dalle ${from} alle ${to}`,
  };
}

/// Stabile sull'inizio della finestra: se il job rigira e trova la stessa
/// finestra, `notifications_enqueue` non crea un secondo messaggio.
export function dedupKey(alertId: string, m: WindowMatch): string {
  return `${alertId}:${m.startLocal}`;
}
```

Crea `supabase/functions/wind_alerts/index.ts`:

```ts
// Edge Function `wind_alerts` (E10.8): chiamata dal cron orario, confronta
// la previsione di ogni spot con le soglie degli alert e accoda le
// notifiche. Non invia nulla direttamente: l'invio e' della function `push`
// (E10.7), che viene svegliata alla fine.
//
// Stesso guscio di sicurezza di `push`: header `x-push-secret`, mai
// esposta ai client.
import { createClient } from 'jsr:@supabase/supabase-js@2';
import { cacheKey, isFresh, mapOpenMeteoResponse, type OpenMeteoResponse } from '../weather/lib.ts';
import {
  buildAlertMessage,
  dedupKey,
  findWindow,
  type AlertRow,
  type ForecastHour,
} from './lib.ts';

const OPEN_METEO_URL = 'https://api.open-meteo.com/v1/forecast';

function jsonResponse(body: unknown, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

Deno.serve(async (req: Request) => {
  const cronSecret = Deno.env.get('PUSH_CRON_SECRET');
  if (!cronSecret || req.headers.get('x-push-secret') !== cronSecret) {
    return jsonResponse({ error: 'forbidden' }, 403);
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!supabaseUrl || !serviceRoleKey) {
    console.error('wind_alerts: SUPABASE_URL/SERVICE_ROLE_KEY mancanti');
    return jsonResponse({ error: 'server misconfigured' }, 500);
  }
  const supabase = createClient(supabaseUrl, serviceRoleKey);

  const { data: due, error: dueError } = await supabase.rpc('wind_alerts_due');
  if (dueError) {
    console.error('wind_alerts: wind_alerts_due fallita', dueError);
    return jsonResponse({ error: 'due failed' }, 500);
  }
  const alerts = (due ?? []) as AlertRow[];
  if (alerts.length === 0) return jsonResponse({ checked: 0, queued: 0 }, 200);

  // Una sola lettura di previsione per coordinate: piu' alert sullo stesso
  // spot condividono la risposta (e la cache di `weather_cache`).
  const forecastByKey = new Map<string, ForecastHour[]>();

  async function hoursFor(lat: number, lon: number): Promise<ForecastHour[]> {
    const key = cacheKey(lat, lon);
    const cachedInMemory = forecastByKey.get(key);
    if (cachedInMemory) return cachedInMemory;

    const { data: cached, error: selectError } = await supabase
      .from('weather_cache')
      .select('payload, fetched_at')
      .eq('cache_key', key)
      .maybeSingle();
    if (selectError) console.error('wind_alerts: lettura weather_cache fallita', selectError);

    if (cached && isFresh(cached.fetched_at)) {
      const hours = (cached.payload as { hourly: ForecastHour[] }).hourly ?? [];
      forecastByKey.set(key, hours);
      return hours;
    }

    const url = new URL(OPEN_METEO_URL);
    url.searchParams.set('latitude', String(lat));
    url.searchParams.set('longitude', String(lon));
    url.searchParams.set('hourly', 'wind_speed_10m,wind_gusts_10m,wind_direction_10m,temperature_2m');
    url.searchParams.set('wind_speed_unit', 'kn');
    url.searchParams.set('forecast_days', '3');
    url.searchParams.set('timezone', 'auto');

    let raw: OpenMeteoResponse;
    try {
      const upstream = await fetch(url.toString());
      if (!upstream.ok) throw new Error(`status ${upstream.status}`);
      raw = await upstream.json();
    } catch (e) {
      console.error('wind_alerts: Open-Meteo non risponde', lat, lon, e);
      forecastByKey.set(key, []);
      return [];
    }

    let normalized;
    try {
      normalized = mapOpenMeteoResponse(raw);
    } catch (e) {
      console.error('wind_alerts: payload Open-Meteo inatteso', e);
      forecastByKey.set(key, []);
      return [];
    }

    const { error: upsertError } = await supabase.from('weather_cache').upsert(
      { cache_key: key, payload: normalized, fetched_at: normalized.fetchedAt },
      { onConflict: 'cache_key' },
    );
    if (upsertError) console.error('wind_alerts: upsert weather_cache fallito', upsertError);

    const hours = normalized.hourly as ForecastHour[];
    forecastByKey.set(key, hours);
    return hours;
  }

  const nowIso = new Date().toISOString();
  let queued = 0;

  for (const alert of alerts) {
    const hours = await hoursFor(alert.lat, alert.lon);
    if (hours.length === 0) continue;

    const match = findWindow(hours, alert, nowIso);
    if (match === null) continue;

    const message = buildAlertMessage(alert.spot_name, match);
    const { error: enqueueError } = await supabase.rpc('notifications_enqueue', {
      p_user: alert.user_id,
      p_kind: 'wind_alert',
      p_title: message.title,
      p_body: message.body,
      p_payload: { spotId: alert.spot_id, alertId: alert.alert_id },
      p_dedup_key: dedupKey(alert.alert_id, match),
    });
    if (enqueueError) {
      console.error('wind_alerts: enqueue fallito', alert.alert_id, enqueueError);
      continue;
    }
    queued++;

    const { error: markError } = await supabase.rpc('wind_alert_mark_notified', {
      p_alert: alert.alert_id,
    });
    if (markError) console.error('wind_alerts: mark_notified fallito', alert.alert_id, markError);
  }

  if (queued > 0) {
    try {
      const pushResponse = await fetch(`${supabaseUrl}/functions/v1/push`, {
        method: 'POST',
        headers: { 'x-push-secret': cronSecret, 'Content-Type': 'application/json' },
        body: '{}',
      });
      if (!pushResponse.ok) {
        console.error('wind_alerts: la function push ha risposto', pushResponse.status);
      }
    } catch (e) {
      // Le notifiche restano in outbox: il prossimo giro le riprende.
      console.error('wind_alerts: impossibile svegliare la function push', e);
    }
  }

  return jsonResponse({ checked: alerts.length, queued }, 200);
});
```

In coda a `supabase/config.toml`:

```toml
# Come `push`: chiamata solo dal cron, autorizzata dall'header
# `x-push-secret`, mai dai client.
[functions.wind_alerts]
verify_jwt = false
```

Crea `lib/data/alerts/wind_alert_repository.dart`:

```dart
/// Alert vento (E10.8) — CRUD sulla tabella `wind_alerts`. Il client scrive
/// solo i campi che gli appartengono (soglia, direzioni, silenzio, on/off):
/// `last_notified_at` è del job server e non viene mai mandato indietro.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/kite_log.dart';
import '../remote/supabase_providers.dart';

/// Valori di partenza dello sheet: 18 kt è la soglia sotto la quale né kite
/// né wing stanno davvero in piedi per un rider intermedio, e nessun filtro
/// di direzione (chi non sceglie non vuole un filtro).
const int kWindAlertDefaultMinKn = 18;
const int kWindAlertMinKn = 5;
const int kWindAlertMaxKn = 60;

class WindAlert {
  const WindAlert({
    required this.id,
    required this.userId,
    required this.spotId,
    required this.spotName,
    required this.minKn,
    required this.maxKn,
    required this.dirs,
    required this.quietFrom,
    required this.quietTo,
    required this.enabled,
    required this.lastNotifiedAt,
  });

  /// `null` = non ancora salvato sul server.
  final String? id;
  final String userId;
  final String spotId;

  /// Dal join su `spots` — `'—'` se il server non lo manda, mai un nome
  /// inventato.
  final String spotName;
  final int minKn;
  final int? maxKn;
  final List<String> dirs;
  final int quietFrom;
  final int quietTo;
  final bool enabled;
  final DateTime? lastNotifiedAt;

  WindAlert copyWith({int? minKn, int? maxKn, List<String>? dirs, bool? enabled}) => WindAlert(
    id: id,
    userId: userId,
    spotId: spotId,
    spotName: spotName,
    minKn: minKn ?? this.minKn,
    maxKn: maxKn ?? this.maxKn,
    dirs: dirs ?? this.dirs,
    quietFrom: quietFrom,
    quietTo: quietTo,
    enabled: enabled ?? this.enabled,
    lastNotifiedAt: lastNotifiedAt,
  );

  /// Solo i campi scrivibili dal client (RLS a parte, il server ignora il
  /// resto).
  Map<String, dynamic> toWriteRow() => {
    if (id != null) 'id': id,
    'user_id': userId,
    'spot_id': spotId,
    'min_kn': minKn,
    'max_kn': maxKn,
    'dirs': dirs,
    'quiet_from': quietFrom,
    'quiet_to': quietTo,
    'enabled': enabled,
  };

  factory WindAlert.fromRow(Map<String, dynamic> row) {
    final Object? spot = row['spots'];
    final String? name = spot is Map ? spot['name'] as String? : null;
    final Object? rawDirs = row['dirs'];
    final String? notified = row['last_notified_at'] as String?;
    return WindAlert(
      id: row['id'] as String?,
      userId: row['user_id'] as String,
      spotId: row['spot_id'] as String,
      spotName: (name != null && name.trim().isNotEmpty) ? name : '—',
      minKn: (row['min_kn'] as num).toInt(),
      maxKn: (row['max_kn'] as num?)?.toInt(),
      dirs: rawDirs is List ? [for (final Object? d in rawDirs) d as String] : const [],
      quietFrom: (row['quiet_from'] as num?)?.toInt() ?? 22,
      quietTo: (row['quiet_to'] as num?)?.toInt() ?? 7,
      enabled: (row['enabled'] as bool?) ?? true,
      lastNotifiedAt: notified == null ? null : DateTime.parse(notified).toLocal(),
    );
  }
}

abstract interface class WindAlertApi {
  Future<List<Map<String, dynamic>>> fetchAll(String userId);

  Future<Map<String, dynamic>> upsert(Map<String, dynamic> row);

  Future<void> delete(String id);
}

class SupabaseWindAlertApi implements WindAlertApi {
  SupabaseWindAlertApi(this._client);

  final SupabaseClient _client;

  static const String _select =
      'id,user_id,spot_id,min_kn,max_kn,dirs,quiet_from,quiet_to,enabled,last_notified_at,spots(name)';

  @override
  Future<List<Map<String, dynamic>>> fetchAll(String userId) async {
    final List<Map<String, dynamic>> rows = await _client
        .from('wind_alerts')
        .select(_select)
        .eq('user_id', userId)
        .order('created_at');
    return rows;
  }

  @override
  Future<Map<String, dynamic>> upsert(Map<String, dynamic> row) async {
    return await _client.from('wind_alerts').upsert(row, onConflict: 'user_id,spot_id').select(_select).single();
  }

  @override
  Future<void> delete(String id) async {
    await _client.from('wind_alerts').delete().eq('id', id);
  }
}

class WindAlertRepository {
  WindAlertRepository(this._api);

  final WindAlertApi _api;

  Future<List<WindAlert>> all(String userId) async {
    final List<Map<String, dynamic>> rows = await _api.fetchAll(userId);
    return [for (final Map<String, dynamic> row in rows) WindAlert.fromRow(row)];
  }

  Future<WindAlert?> forSpot(String userId, String spotId) async {
    final List<WindAlert> alerts = await all(userId);
    for (final WindAlert a in alerts) {
      if (a.spotId == spotId) return a;
    }
    return null;
  }

  Future<WindAlert> save(WindAlert alert) async {
    final Map<String, dynamic> row = await _api.upsert(alert.toWriteRow());
    return WindAlert.fromRow(row);
  }

  Future<void> delete(String id) => _api.delete(id);
}

final windAlertApiProvider = Provider<WindAlertApi?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  return client == null ? null : SupabaseWindAlertApi(client);
});

final windAlertRepositoryProvider = Provider<WindAlertRepository?>((ref) {
  final WindAlertApi? api = ref.watch(windAlertApiProvider);
  return api == null ? null : WindAlertRepository(api);
});

/// Lista vuota anche da sloggati/offline: la schermata mostra il proprio
/// empty state, non un errore.
final windAlertsProvider = FutureProvider.autoDispose<List<WindAlert>>((ref) async {
  final WindAlertRepository? repo = ref.watch(windAlertRepositoryProvider);
  final String? userId = ref.watch(authUserProvider).valueOrNull?.id;
  if (repo == null || userId == null) return const [];
  try {
    return await repo.all(userId);
  } catch (e, st) {
    KiteLog.w('alerts', 'lettura wind_alerts fallita', error: e, stackTrace: st);
    return const [];
  }
});

final windAlertForSpotProvider =
    FutureProvider.autoDispose.family<WindAlert?, String>((ref, spotId) async {
  final List<WindAlert> alerts = await ref.watch(windAlertsProvider.future);
  for (final WindAlert a in alerts) {
    if (a.spotId == spotId) return a;
  }
  return null;
});

Future<WindAlert?> saveWindAlertAction(WidgetRef ref, WindAlert alert) async {
  final WindAlertRepository? repo = ref.read(windAlertRepositoryProvider);
  if (repo == null) return null;
  final WindAlert saved = await repo.save(alert);
  ref.invalidate(windAlertsProvider);
  return saved;
}

Future<void> deleteWindAlertAction(WidgetRef ref, String alertId) async {
  final WindAlertRepository? repo = ref.read(windAlertRepositoryProvider);
  if (repo == null) return;
  await repo.delete(alertId);
  ref.invalidate(windAlertsProvider);
}
```

Crea `lib/ui/screens/spot/wind_alert_sheet.dart`:

```dart
/// Sheet "Avvisami quando c'è vento" (E10.8). Salvare un alert è anche il
/// momento in cui si chiede il permesso di sistema per le notifiche: prima
/// non c'è nulla da consegnare, quindi non c'è ragione di chiederlo (ed è
/// esattamente il motivo per cui E4.16 ha tolto il toggle decorativo
/// dall'onboarding).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/kite_log.dart';
import '../../../data/alerts/wind_alert_repository.dart';
import '../../../data/push/push_repository.dart';
import '../../../data/remote/supabase_providers.dart';
import '../../../platform/push_notifications.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/login_sheet.dart';
import '../../foundation/widgets/mono_label.dart';

const List<String> kWindAlertDirections = [
  'N', 'NNE', 'NE', 'ENE', 'E', 'ESE', 'SE', 'SSE',
  'S', 'SSW', 'SW', 'WSW', 'W', 'WNW', 'NW', 'NNW',
];

const String kPushDeniedText = 'Le notifiche sono disattivate per Kite in Impostazioni iOS.';
const String kPushUnsupportedText = 'Le notifiche non sono disponibili su questo dispositivo.';

/// `true` = un alert è stato salvato.
Future<bool> showWindAlertSheet(
  BuildContext context,
  WidgetRef ref, {
  required String spotId,
  required String spotName,
}) async {
  final bool signedIn = await ensureSignedIn(context, ref);
  if (!signedIn || !context.mounted) return false;
  final bool? saved = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: context.kiteColors.bgRaised,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) => _WindAlertSheet(spotId: spotId, spotName: spotName),
  );
  return saved ?? false;
}

class _WindAlertSheet extends ConsumerStatefulWidget {
  const _WindAlertSheet({required this.spotId, required this.spotName});

  final String spotId;
  final String spotName;

  @override
  ConsumerState<_WindAlertSheet> createState() => _WindAlertSheetState();
}

class _WindAlertSheetState extends ConsumerState<_WindAlertSheet> {
  int _minKn = kWindAlertDefaultMinKn;
  Set<String> _dirs = {};
  bool _busy = false;
  String? _error;
  bool _seeded = false;

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    final WindAlert? existing = ref.watch(windAlertForSpotProvider(widget.spotId)).valueOrNull;
    if (!_seeded && existing != null) {
      _seeded = true;
      _minKn = existing.minKn;
      _dirs = existing.dirs.toSet();
    }

    return Padding(
      padding: EdgeInsets.only(
        left: KiteSpacing.s5,
        right: KiteSpacing.s5,
        top: KiteSpacing.s5,
        bottom: MediaQuery.of(context).viewInsets.bottom + KiteSpacing.s5,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Avvisami a ${widget.spotName}',
            style: KiteText.titleLg(color: colors.textPrimary),
          ),
          const SizedBox(height: 8),
          Text(
            'Una notifica quando la previsione dà almeno due ore sopra la tua soglia, al massimo una ogni 6 ore. Mai fra le 22 e le 7.',
            style: KiteText.note(color: colors.textTertiary),
          ),
          const SizedBox(height: KiteSpacing.s5),
          MonoLabel('SOGLIA', color: colors.textTertiary),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _StepperButton(
                key: const ValueKey('wind-alert-minus'),
                colors: colors,
                label: '−',
                onTap: _minKn <= kWindAlertMinKn ? null : () => setState(() => _minKn--),
              ),
              Text(
                '$_minKn KT',
                style: TextStyle(
                  fontFamily: 'IBMPlexMono',
                  fontWeight: FontWeight.w600,
                  fontSize: 22,
                  color: colors.signal,
                ),
              ),
              _StepperButton(
                key: const ValueKey('wind-alert-plus'),
                colors: colors,
                label: '+',
                onTap: _minKn >= kWindAlertMaxKn ? null : () => setState(() => _minKn++),
              ),
            ],
          ),
          const SizedBox(height: KiteSpacing.s5),
          MonoLabel('DIREZIONI (VUOTO = TUTTE)', color: colors.textTertiary),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final String dir in kWindAlertDirections)
                _DirChip(
                  colors: colors,
                  label: dir,
                  selected: _dirs.contains(dir),
                  onTap: () => setState(() {
                    if (!_dirs.remove(dir)) _dirs.add(dir);
                  }),
                ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: KiteSpacing.s4),
            Text(_error!, style: KiteText.note(color: colors.alert)),
          ],
          const SizedBox(height: KiteSpacing.s5),
          KitePrimaryButton(
            colors: colors,
            label: _busy ? 'Attivo…' : 'Attiva',
            onPressed: _busy ? null : _save,
          ),
          if (existing?.id != null) ...[
            const SizedBox(height: KiteSpacing.s3),
            KiteOutlineButton(
              colors: colors,
              label: 'Disattiva',
              onPressed: _busy ? null : () => _delete(existing!.id!),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final PushRegistration? reg = await enablePushAction(ref);
      if (!mounted) return;
      if (reg == null || reg.permission == PushPermission.unsupported) {
        setState(() => _error = kPushUnsupportedText);
        return;
      }
      if (reg.permission != PushPermission.granted) {
        setState(() => _error = kPushDeniedText);
        return;
      }
      final String? userId = ref.read(authUserProvider).valueOrNull?.id;
      if (userId == null) return;
      await saveWindAlertAction(
        ref,
        WindAlert(
          id: null,
          userId: userId,
          spotId: widget.spotId,
          spotName: widget.spotName,
          minKn: _minKn,
          maxKn: null,
          dirs: _dirs.toList()..sort(),
          quietFrom: 22,
          quietTo: 7,
          enabled: true,
          lastNotifiedAt: null,
        ),
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e, st) {
      KiteLog.w('alerts', 'salvataggio wind alert fallito', error: e, stackTrace: st);
      if (mounted) setState(() => _error = 'Non è stato possibile salvare l\'alert. Riprova.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(String id) async {
    setState(() => _busy = true);
    try {
      await deleteWindAlertAction(ref, id);
      if (mounted) Navigator.of(context).pop(false);
    } catch (e, st) {
      KiteLog.w('alerts', 'cancellazione wind alert fallita', error: e, stackTrace: st);
      if (mounted) setState(() => _error = 'Non è stato possibile disattivare l\'alert. Riprova.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

class _StepperButton extends StatelessWidget {
  const _StepperButton({super.key, required this.colors, required this.label, required this.onTap});

  final KiteColors colors;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label == '+' ? 'Aumenta soglia' : 'Diminuisci soglia',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          width: 56,
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border.all(color: colors.hairlineStrong),
            borderRadius: BorderRadius.circular(KiteRadii.r1),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontWeight: FontWeight.w600,
              fontSize: 18,
              color: onTap == null ? colors.textTertiary : colors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

class _DirChip extends StatelessWidget {
  const _DirChip({
    required this.colors,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final KiteColors colors;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: selected ? colors.bgSurface : Colors.transparent,
            border: Border.all(color: selected ? colors.signal : colors.hairline),
            borderRadius: BorderRadius.circular(KiteRadii.r1),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontWeight: FontWeight.w600,
              fontSize: 9.5,
              color: selected ? colors.signal : colors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
```

Crea `lib/ui/screens/alerts/wind_alerts_screen.dart`:

```dart
/// Elenco degli alert vento attivi (route `/alerts`, E10.8). Si crea un
/// alert dalla pagina di uno spot: qui si vedono, si spengono e si
/// cancellano.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../data/alerts/wind_alert_repository.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/back_chevron.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../shell/router.dart';

final class WindAlertsScreen extends ConsumerWidget {
  const WindAlertsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final KiteColors colors = context.kiteColors;
    final List<WindAlert> alerts = ref.watch(windAlertsProvider).valueOrNull ?? const [];

    return Scaffold(
      backgroundColor: colors.bgInk,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(KiteSpacing.s5, KiteSpacing.s3, KiteSpacing.s5, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  BackChevron(
                    colors: colors,
                    onTap: () => context.canPop() ? context.pop() : context.go(KiteRoutes.profile),
                  ),
                  const SizedBox(width: 12),
                  Text('Alert vento', style: KiteText.titleLg(color: colors.textPrimary)),
                ],
              ),
              const SizedBox(height: KiteSpacing.s5),
              if (alerts.isEmpty)
                Expanded(
                  child: Center(
                    child: Text(
                      'Nessun alert. Aprine uno dalla pagina di uno spot.',
                      textAlign: TextAlign.center,
                      style: KiteText.note(color: colors.textTertiary),
                    ),
                  ),
                )
              else
                Expanded(
                  child: ListView.separated(
                    itemCount: alerts.length,
                    separatorBuilder: (_, _) => const SizedBox(height: KiteSpacing.s2),
                    itemBuilder: (BuildContext context, int i) =>
                        _AlertRow(colors: colors, alert: alerts[i]),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AlertRow extends ConsumerWidget {
  const _AlertRow({required this.colors, required this.alert});

  final KiteColors colors;
  final WindAlert alert;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String dirs = alert.dirs.isEmpty ? 'tutte le direzioni' : alert.dirs.join(' · ');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  alert.spotName,
                  style: TextStyle(
                    fontFamily: 'Archivo',
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                MonoLabel('DA ${alert.minKn} KT · $dirs'.toUpperCase(), color: colors.textTertiary),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Semantics(
            button: true,
            label: 'Elimina alert',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: alert.id == null ? null : () => deleteWindAlertAction(ref, alert.id!),
              child: Container(
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                alignment: Alignment.center,
                child: Text(
                  'ELIMINA',
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontWeight: FontWeight.w600,
                    fontSize: 9,
                    letterSpacing: 0.1 * 9,
                    color: colors.alert,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
```

`router.dart` — costante (dentro `KiteRoutes`, accanto a `gear`/`paywall`, righe 47-48):

```dart
  static const String alerts = '/alerts';
```

e la route, accanto a `/gear` fra le rotte non-shell:

```dart
      GoRoute(
        path: KiteRoutes.alerts,
        builder: (context, state) => const WindAlertsScreen(),
      ),
```

con l'import `import '../screens/alerts/wind_alerts_screen.dart';`.

`spot_screen.dart` — sotto `_ForecastCard` (riga 181), la riga d'accesso allo sheet:

```dart
                  const SizedBox(height: KiteSpacing.s3),
                  Consumer(
                    builder: (BuildContext context, WidgetRef ref, Widget? child) {
                      final WindAlert? alert =
                          ref.watch(windAlertForSpotProvider(widget.spotId)).valueOrNull;
                      return _WindAlertRow(
                        colors: colors,
                        active: alert != null,
                        minKn: alert?.minKn,
                        onTap: () => showWindAlertSheet(
                          context,
                          ref,
                          spotId: widget.spotId,
                          spotName: spot.name,
                        ),
                      );
                    },
                  ),
```

con, in coda al file:

```dart
/// Riga d'accesso all'alert vento: dice lo stato reale (attivo a N kt o
/// spento), mai un interruttore che non comanda nulla.
class _WindAlertRow extends StatelessWidget {
  const _WindAlertRow({
    required this.colors,
    required this.active,
    required this.minKn,
    required this.onTap,
  });

  final KiteColors colors;
  final bool active;
  final int? minKn;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final String trailing = active ? 'DA $minKn KT' : 'ATTIVA';
    return Semantics(
      button: true,
      label: 'Avvisami quando c\'è vento',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            border: Border.all(color: colors.hairline),
            borderRadius: BorderRadius.circular(KiteRadii.r2),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Avvisami quando c\'è vento',
                  style: TextStyle(
                    fontFamily: 'Archivo',
                    fontWeight: FontWeight.w500,
                    fontSize: 13,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              MonoLabel(trailing, color: active ? colors.signal : colors.textTertiary),
            ],
          ),
        ),
      ),
    );
  }
}
```

e gli import `import '../../../data/alerts/wind_alert_repository.dart';` e `import 'wind_alert_sheet.dart';`.

`profile_screen.dart` — nella `_SettingsCard` (dopo la riga `Measurement & tolerance`, riga 822):

```dart
      _SettingsRow(
        key: const ValueKey('profile-alerts-row'),
        colors: colors,
        label: 'Alert vento',
        subtitle: 'Quando il vento sale ai tuoi spot',
        onTap: () => context.push(KiteRoutes.alerts),
      ),
```

- [ ] **Step 4: Esegui e verifica che passi**

```
deno test supabase/functions/wind_alerts/lib_test.ts
tool/db.sh psql -v ON_ERROR_STOP=1 -c 'begin' -f supabase/migrations/20260913090000_wind_alerts.sql -c 'rollback'
tool/db.sh push
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_wind_alerts.sql
flutter test test/data/wind_alert_repository_test.dart test/ui/wind_alert_sheet_test.dart
flutter analyze && flutter test
```

Atteso: `deno test` 10 test verdi; la prova in transazione stampa `CREATE TABLE`, `CREATE TRIGGER`, `CREATE POLICY`×4, `CREATE FUNCTION`×3, la riga di `cron.schedule` e `ROLLBACK`; lo smoke stampa i 5 `OK:` e `SMOKE WIND ALERTS: tutti i controlli superati.`; 3+2 test Flutter verdi; analyze 0 issue, suite completa verde. Dopo i passi [UTENTE], verifica end-to-end: creare un alert a 5 kt su uno spot ventoso, forzare il job con `curl -X POST "$SUPABASE_URL/functions/v1/wind_alerts" -H "x-push-secret: $PUSH_CRON_SECRET"` → `{"checked":1,"queued":1}` e la notifica sul telefono entro pochi secondi; una seconda chiamata subito dopo deve rispondere `{"checked":0,...}` (finestra di 6 ore).

- [ ] **Step 5: Commit**

```
git add supabase/migrations/20260913090000_wind_alerts.sql tool/sql/smoke_wind_alerts.sql supabase/functions/wind_alerts/lib.ts supabase/functions/wind_alerts/index.ts supabase/functions/wind_alerts/lib_test.ts supabase/config.toml lib/data/alerts/wind_alert_repository.dart lib/ui/screens/spot/wind_alert_sheet.dart lib/ui/screens/alerts/wind_alerts_screen.dart lib/ui/screens/spot/spot_screen.dart lib/ui/screens/profile/profile_screen.dart lib/ui/shell/router.dart test/data/wind_alert_repository_test.dart test/ui/wind_alert_sheet_test.dart
git commit -m "feat(alerts): alert vento — soglia per spot, job orario e consegna push (N49)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E10.9: Gruppi spot — decisione di rinvio documentata e UI allineata a ciò che esiste

**Chiude:** N52
**Files:**
- Create: `docs/notes/2026-09-05-gruppi-spot-scope.md`
- Modify: `docs/design/ui-spec.md:255-259` (§7.1: layout, sample values e data class)
- Modify: `lib/domain/community_models.dart:184-186` (parametri `groupName`/`onWaterCount` del costruttore) e `:224-227` (campi + doc)
- Modify: `lib/data/mock/mock_data.dart:131,133` (argomenti corrispondenti in `mockSpotInfo`)
- Modify: `lib/ui/screens/spot/spot_screen.dart:8-13` (doc di libreria), `:540-547` (`_GroupRowState.build`: stato di caricamento onesto), `:571-580` (etichetta membri singolare/plurale)
- Test: `test/ui/spot_test.dart` (2 test nuovi nel gruppo "spot groups"), `test/ui/tokens_test.dart` (nessuna modifica: citato solo per dire che non serve toccarlo)
**Interfaces:**
- Consumes: `SpotGroupInfo`/`spotGroupProvider` (`lib/data/community/spot_repository.dart:198-207,305-314`), invariati.
- Produces: nessuna nuova API. `SpotInfo` perde i campi morti `groupName` e `onWaterCount`; `docs/design/ui-spec.md` §7.1 descrive la schermata che esiste davvero; `docs/notes/2026-09-05-gruppi-spot-scope.md` è il documento a cui rimandare quando la domanda "e gli avatar dei membri?" tornerà.

**Questo task non implementa la feature: la chiude come rinvio deciso.** Avatar dei membri, feed filtrato per gruppo e azioni di moderazione **restano fuori dal perimetro** della fase 3, che il founder ha approvato come: paywall/IAP nativi, Edge Function `coach`, trend avanzati, spot intelligence, export GPX, alert vento, signOut, preparazione App Store, Android, restyling watch. Nessuna di quelle voci è "gruppi spot". Il difetto resta comunque chiuso perché la parte dannosa — una promessa nella UI e nella spec che il prodotto non mantiene — viene rimossa: la spec smette di descrivere avatar impilati e contatori "on water" che non esistono, il modello dati smette di trasportare campi che nessuno popola, e la card gruppo dice il vero anche mentre carica. Ciò che resta (nome spot, numero membri, JOIN/LEAVE) è reale da T12 e continua a funzionare.

- [ ] **Step 1: Scrivi il test che fallisce**

In `test/ui/spot_test.dart`, nel gruppo che copre la card gruppo, aggiungi:

```dart
    testWidgets('card gruppo in caricamento: — e non "0 MEMBRI"', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final _FakeSpotGroupApi groupApi = _FakeSpotGroupApi();
      final Completer<void> hold = Completer<void>();
      // Repository che non risponde finché il test non lo sblocca: è il
      // frame di caricamento, quello in cui prima si leggeva "0 MEMBRI".
      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: [
            ...onlineOverrides(spotRow: spotRow(), hourly: [_hourAtLocal(DateTime.now())]),
            spotGroupRepositoryProvider.overrideWithValue(_SlowSpotGroupRepository(groupApi, hold.future)),
            ..._signedInOverrides('me'),
          ],
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('— MEMBRI'), findsOneWidget);
      expect(find.text('0 MEMBRI'), findsNothing);

      hold.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('un solo membro: singolare, e nessuna fila di avatar', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final _FakeSpotGroupApi groupApi = _FakeSpotGroupApi();
      await groupApi.joinGroup(_kSpotUuid);

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: [
            ...onlineOverrides(spotRow: spotRow(), hourly: [_hourAtLocal(DateTime.now())]),
            spotGroupRepositoryProvider.overrideWithValue(SpotGroupRepository(groupApi)),
            ..._signedInOverrides('me'),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1 MEMBRO'), findsOneWidget);
      expect(find.text('1 MEMBRI'), findsNothing);
      // Nessuna promessa di avatar: la card ha solo nome, conteggio e bottone.
      expect(find.byType(CircleAvatar), findsNothing);
    });
```

con, in cima al file, il repository lento e gli import `import 'dart:async';`:

```dart
/// [SpotGroupRepository] che sospende la prima `fetch` finché il test non
/// completa il future: serve a osservare il frame di caricamento della card
/// gruppo, quello in cui il conteggio non è ancora noto.
class _SlowSpotGroupRepository extends SpotGroupRepository {
  // Niente super-parametro: il campo del genitore è privato (`_api`), quindi
  // si passa esplicitamente al costruttore posizionale.
  _SlowSpotGroupRepository(SpotGroupApi api, this._gate) : super(api);

  final Future<void> _gate;

  @override
  Future<SpotGroupInfo?> fetch(String spotId, {String? userId}) async {
    await _gate;
    return super.fetch(spotId, userId: userId);
  }
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/ui/spot_test.dart` → `Found 0 widgets with text "— MEMBRI"` (oggi la card scrive `0 MEMBRI` già dal primo frame) e, sul secondo test, `Found 0 widgets with text "1 MEMBRO"` (oggi è sempre `MEMBRI`).

- [ ] **Step 3: Implementazione minima**

Crea `docs/notes/2026-09-05-gruppi-spot-scope.md`:

```markdown
# Gruppi spot — perimetro deciso (2026-09-05)

**Decisione:** i gruppi spot restano *iscrizione e contatore*. Avatar dei
membri, feed filtrato per gruppo e strumenti di moderazione **non** entrano
nella fase 3 e non hanno una data. Difetto d'audit chiuso: N52.

## Che cosa esiste davvero

- Tabelle `spot_groups` / `group_members` (`supabase/migrations/20260804114313_social.sql:27-42`),
  con `role` `member`/`admin`.
- RPC `join_spot_group` (`20260804160613_spot_groups_rpc.sql`): il primo che
  entra crea il gruppo e diventa `admin`; ogni join successivo è un insert
  bloccato a `role = 'member'` dalla policy.
- `SpotGroupApi`/`SpotGroupRepository` (`lib/data/community/spot_repository.dart:210-289`):
  `fetchGroupBySpot`, `countMembers`, `isMember`, `joinGroup`, `leaveGroup`.
- Card gruppo sulla pagina spot: nome dello spot, numero di membri,
  bottone JOIN/LEAVE.

## Che cosa NON esiste (e non è in programma)

| Promessa | Dove appariva | Stato |
| --- | --- | --- |
| Avatar impilati dei membri + `+8` | ui-spec §3 7.1 (layout) | rimossa dalla spec in E10.9 |
| Contatore "11 ON WATER" | ui-spec §3 7.1 (sample values), `SpotInfo.onWaterCount` | rimossa: nessuna sorgente di presenza in tempo reale |
| Nome di gruppo proprio ("Stagnone Riders") | `SpotInfo.groupName` | rimossa: il nome è sempre quello dello spot |
| Feed filtrato per gruppo | nessuna UI, solo l'aspettativa | non implementato |
| Azioni admin (rimuovi membro) | `group_members.role = 'admin'` | non implementato |

## Perché il rinvio

1. **Fuori dal perimetro approvato.** La fase 3 concordata è: IAP nativi,
   Coach, trend avanzati, spot intelligence, export GPX, alert vento,
   signOut, preparazione App Store, Android, restyling watch. I gruppi non
   ci sono.
2. **Costo di moderazione.** Un feed di gruppo è contenuto pubblico
   aggiuntivo: richiede segnalazione, blocco e un moderatore per gruppo.
   Oggi la moderazione è una tabella `reports` senza destinatario umano.
   Apple 1.2 (contenuti generati dagli utenti) chiede strumenti proporzionati
   a *tutte* le superfici di contenuto: aggiungerne una prima del lancio
   allarga la superficie da difendere alla prima review.
3. **Nessun valore senza densità.** Con pochi utenti per spot, un feed di
   gruppo è una pagina vuota accanto a un feed generale già vuoto. Ha senso
   dopo il primo migliaio di sessioni pubblicate, non prima.
4. **Il valore vero dello spot è già altrove.** "Chi c'è stato oggi" e le
   statistiche dello spot (E10.6) danno la stessa informazione sociale senza
   introdurre una seconda gerarchia di contenuti.

## Che cosa servirebbe per farlo (quando avrà senso)

- RPC `group_members_list(p_group uuid)` con `k`-anonimato sui gruppi
  piccolissimi (stessa soglia di `spot_stats`).
- Schermata gruppo: membri + sessioni pubbliche recenti dei membri a quello
  spot (nessuna tabella nuova: basta un filtro su `sessions`).
- Azione admin minima `group_remove_member(p_group, p_user)` con la sola
  regola "l'admin non può rimuovere sé stesso se è l'unico".
- Voce di segnalazione sul gruppo dentro il flusso `reports` esistente.

Fino ad allora: la UI non promette nulla di tutto questo, e questo documento
è la risposta alla domanda "e gli avatar dei membri?".
```

`docs/design/ui-spec.md` — sostituisci le tre righe di §7.1 (255-259) con:

```markdown
### 7.1 Spot page ("forecast, best windows, group")
- **Purpose**: single-spot detail — live + hourly forecast, wind alert threshold, local rider group, today's sessions there, spot intelligence.
- **Layout**: back + `HOME SPOT` label → title + `COUNTRY · FLAT · SSE BEST` caption → amber "NOW" hero card (numeral + gust/dir caption + wind rose) → hourly forecast card (TODAY/TUE/WED day tabs, hourly wind bars with the best window in amber) → wind-alert row ("Avvisami quando c'è vento", trailing `DA N KT` or `ATTIVA`) → local group row (spot name, member count, `JOIN`/`LEAVE` button) → `OGGI A QUESTO SPOT` list (mini session rows from public sessions) → Intelligence section (premium: busiest hour window and month, spot records; suppressed under 5 public riders) → OpenStreetMap attribution footnote.
- **Sample values**: `22 KT`, `GUST 27 · SSE 152°`; group "Lo Stagnone · 12 MEMBRI"; Intelligence `15:00–18:00`, `LUGLIO`, record `9.50` m / `31.2` kt.
- **Data class**: REAL — forecast from the `weather` Edge Function (Open-Meteo), group from `spot_groups`/`group_members`, today's sessions and aggregates from `spot_sessions_today`/`spot_stats`. Deliberately absent, see `docs/notes/2026-09-05-gruppi-spot-scope.md`: member avatars, an "on water" live counter, a per-group feed and admin tools. `★ SAVED` has no backend and isn't drawn.
```

`lib/domain/community_models.dart` — togli dal costruttore `this.groupName,` e `this.onWaterCount,` (righe 184, 186) e i due campi con il loro doc comment (righe 224-227; `memberCount` resta: lo usa la lista onboarding 1.3). `lib/data/mock/mock_data.dart` — togli gli argomenti `groupName: 'Stagnone Riders',` (riga 131) e `onWaterCount: 11,` (riga 133).

`spot_screen.dart` — nel doc di libreria sostituisci la frase su `groupName` con:

```dart
/// La card gruppo mostra il nome dello spot, il numero di membri e
/// JOIN/LEAVE: è tutto ciò che il backend sa fare oggi. Avatar dei membri,
/// contatore "on water" e feed di gruppo sono un rinvio deciso, non un
/// pezzo mancante — le ragioni stanno in
/// `docs/notes/2026-09-05-gruppi-spot-scope.md`.
```

`_GroupRowState.build` (righe 540-547):

```dart
  @override
  Widget build(BuildContext context) {
    if (ref.watch(spotGroupRepositoryProvider) == null) return const SizedBox.shrink();
    final KiteColors colors = widget.colors;
    final AsyncValue<SpotGroupInfo?> groupAsync = ref.watch(spotGroupProvider(widget.spotId));
    final SpotGroupInfo? group = groupAsync.valueOrNull;
    // Finché il conteggio non è arrivato è `—`, non `0`: "nessun membro" e
    // "non lo so ancora" sono due cose diverse (data honesty).
    final String memberLabel = groupAsync.isLoading && group == null
        ? '— MEMBRI'
        : _memberLabel(group?.memberCount ?? 0);
    final bool isMember = group?.isMember ?? false;
```

e l'etichetta (righe 571-580) usa `memberLabel`:

```dart
                Text(
                  memberLabel,
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontWeight: FontWeight.w400,
                    fontSize: 9.5,
                    color: colors.textTertiary,
                  ),
                ),
```

con, accanto alle altre funzioni di file:

```dart
/// `1 MEMBRO` / `N MEMBRI` — l'italiano ha il singolare e la card lo usa.
String _memberLabel(int count) => count == 1 ? '1 MEMBRO' : '$count MEMBRI';
```

- [ ] **Step 4: Esegui e verifica che passi**

```
flutter test test/ui/spot_test.dart
flutter analyze && flutter test
```

Atteso: i due test nuovi verdi e i test esistenti sulla card gruppo verdi dopo l'aggiornamento delle stringhe attese (`2 MEMBRI` resta `2 MEMBRI`; solo il caso da un membro cambia); `flutter analyze` 0 issue (se `groupName`/`onWaterCount` fossero ancora riferiti da qualche parte, l'analyzer lo direbbe qui); suite completa verde. Controllo manuale del documento: `docs/notes/2026-09-05-gruppi-spot-scope.md` esiste ed è linkato dal doc di libreria di `spot_screen.dart` e dalla data class di ui-spec §7.1.

- [ ] **Step 5: Commit**

```
git add docs/notes/2026-09-05-gruppi-spot-scope.md docs/design/ui-spec.md lib/domain/community_models.dart lib/data/mock/mock_data.dart lib/ui/screens/spot/spot_screen.dart test/ui/spot_test.dart
git commit -m "docs(community): gruppi spot — rinvio documentato di avatar e feed, UI e spec allineate al reale (N52)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E10.13: App Store Server Notifications V2 — rinnovi, scadenze, rimborsi e grace period sull'entitlement

**Chiude:** — (nessun difetto d'audit dedicato: N95 è già spuntato in E10.11. Senza questo endpoint però l'entitlement scritto da E10.12 resta fermo alla prima transazione — un rinnovo, una scadenza, un rimborso o un cambio piano non arrivano mai al nostro database, e `has_premium()` mentirebbe fino alla successiva apertura dell'app)
**Files:**
- Create: `supabase/migrations/20260911090000_app_store_notifications.sql`
- Create: `tool/sql/smoke_app_store_notifications.sql`
- Create: `supabase/functions/app_store_notifications/lib.ts`
- Create: `supabase/functions/app_store_notifications/index.ts`
- Create: `supabase/functions/app_store_notifications/deno.json`
- Modify: `supabase/config.toml:413` (in coda al file, dopo la sezione `[functions.verify_purchase]` aggiunta da E10.12)
- Test: `supabase/functions/app_store_notifications/lib_test.ts`, `tool/sql/smoke_app_store_notifications.sql`
**Interfaces:**
- Consumes: da **E10.12** `decodeJwsPayloadUnsafe(jws: string): Record<string, unknown> | null`, `entitlementFromTransaction(tx: AppleTransaction, userId: string, nowMs: number): {ok: true; value: EntitlementUpsert} | {ok: false; error: string}`, `isActiveAt(e: EntitlementUpsert, nowMs: number): boolean`, `interface AppleTransaction`, `interface EntitlementUpsert`, `KITE_PRODUCT_IDS` (importati da `../verify_purchase/lib.ts`) e `APPLE_ROOT_CERTS_B64` (`../verify_purchase/apple_root_certs.ts`, generato da `tool/fetch_apple_root_certs.sh`); da **E10.11** `public.upsert_entitlement(p_original_transaction_id text, p_user_id uuid, p_product_id text, p_environment text, p_purchased_at timestamptz, p_expires_at timestamptz, p_revoked_at timestamptz, p_auto_renew boolean, p_latest_transaction_id text, p_latest_signed_date timestamptz) returns public.entitlements` e la tabella `public.entitlements`; `tool/db.sh psql|push` (E0.6); stile `weather/index.ts` (`jsonResponse`, `console.error` su ogni ramo d'errore, service_role solo lato server).
- Produces:
  - `POST /functions/v1/app_store_notifications` (**`verify_jwt = false`**: la chiama Apple, che non ha alcun JWT Supabase; l'autenticità viene dalla firma del payload) con body `{"signedPayload": "<JWS>"}` → `200 {"status":"applied"|"duplicate"|"ignored","notificationType":string}`, `400 {"error":"bad_request"}`, `401 {"error":"invalid_signature"}`, `503 {"error":"unknown_subscription"}` (Apple riprova), `500 {"error":"server"}`.
  - `supabase/functions/app_store_notifications/lib.ts`: `interface AppleNotificationEnvelope`, `interface AppleRenewalInfo`, `ENTITLEMENT_NOTIFICATION_TYPES: ReadonlySet<string>`, `isEntitlementAffecting(type: string): boolean`, `notificationEnvironmentFromJws(jws: string): 'Sandbox' | 'Production'`, `autoRenewFrom(renewal: AppleRenewalInfo | null): boolean | null`, `entitlementFromNotification(args: {envelope: AppleNotificationEnvelope; transaction: AppleTransaction; renewal: AppleRenewalInfo | null; userId: string; nowMs: number}): {ok: true; value: EntitlementUpsert} | {ok: false; error: string}`.
  - Tabella `public.app_store_notifications(notification_uuid text pk, notification_type text not null, subtype text, original_transaction_id text, signed_date timestamptz, received_at timestamptz not null default now(), applied_at timestamptz)`, RLS attiva **senza alcuna policy** (nessun accesso dal client).
  - `public.claim_app_store_notification(p_notification_uuid text, p_notification_type text, p_subtype text, p_original_transaction_id text, p_signed_date timestamptz) returns boolean` (solo `service_role`) — `true` se la notifica va ancora elaborata, `false` se è già stata applicata.
  - `public.mark_app_store_notification_applied(p_notification_uuid text) returns void` (solo `service_role`).
  - `public.entitlement_owner(p_original_transaction_id text) returns uuid` (solo `service_role`) — l'utente Kite a cui è già legata quella catena di abbonamento, `null` se sconosciuta.
**Prerequisito [UTENTE]:** in App Store Connect → *App → General → App Information → App Store Server Notifications*, impostare **Version 2** e incollare in **Production Server URL** e **Sandbox Server URL** lo stesso indirizzo `https://<SUPABASE_PROJECT_REF>.supabase.co/functions/v1/app_store_notifications`. Poi *Request a Test Notification*: il log della function deve mostrare `notificationType=TEST` e la risposta `200 {"status":"ignored"}`. Nulla di questo serve per compilare o far passare i test.

- [ ] **Step 1: Scrivi il test che fallisce**

`supabase/functions/app_store_notifications/lib_test.ts` (Deno, zero rete: la verifica crittografica sta in `index.ts`, qui si prova tutta la logica che decide *cosa diventa* l'entitlement dopo una notifica):

```ts
import { assertEquals } from 'jsr:@std/assert@1';
import {
  autoRenewFrom,
  ENTITLEMENT_NOTIFICATION_TYPES,
  entitlementFromNotification,
  isEntitlementAffecting,
  notificationEnvironmentFromJws,
  type AppleNotificationEnvelope,
  type AppleRenewalInfo,
} from './lib.ts';
import { isActiveAt, type AppleTransaction } from '../verify_purchase/lib.ts';

const NOW = Date.parse('2026-09-11T12:00:00Z');

function jwsWith(payload: Record<string, unknown>): string {
  const b64url = (s: string) =>
    btoa(s).replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', '');
  return `${b64url('{"alg":"ES256"}')}.${b64url(JSON.stringify(payload))}.c2ln`;
}

function envelope(
  overrides: Partial<AppleNotificationEnvelope> = {},
): AppleNotificationEnvelope {
  return {
    notificationType: 'DID_RENEW',
    notificationUUID: '9f1a0e4c-0000-4000-8000-000000000001',
    signedDate: Date.parse('2026-09-11T11:00:00Z'),
    environment: 'Sandbox',
    bundleId: 'com.enzocorsiero.kite',
    ...overrides,
  };
}

function tx(overrides: Partial<AppleTransaction> = {}): AppleTransaction {
  return {
    transactionId: '2000000100000009',
    originalTransactionId: '2000000100000001',
    productId: 'com.enzocorsiero.kite.pro.yearly',
    bundleId: 'com.enzocorsiero.kite',
    environment: 'Sandbox',
    purchaseDate: Date.parse('2026-09-11T10:00:00Z'),
    expiresDate: Date.parse('2027-09-11T10:00:00Z'),
    signedDate: Date.parse('2026-09-11T10:00:01Z'),
    ...overrides,
  };
}

function renewal(overrides: Partial<AppleRenewalInfo> = {}): AppleRenewalInfo {
  return {
    autoRenewStatus: 1,
    autoRenewProductId: 'com.enzocorsiero.kite.pro.yearly',
    originalTransactionId: '2000000100000001',
    ...overrides,
  };
}

Deno.test('allowlist notifiche: solo i tipi che cambiano davvero lo stato', () => {
  assertEquals([...ENTITLEMENT_NOTIFICATION_TYPES].sort(), [
    'DID_CHANGE_RENEWAL_PREF',
    'DID_CHANGE_RENEWAL_STATUS',
    'DID_FAIL_TO_RENEW',
    'DID_RENEW',
    'EXPIRED',
    'GRACE_PERIOD_EXPIRED',
    'OFFER_REDEEMED',
    'PRICE_INCREASE',
    'REFUND',
    'REFUND_REVERSED',
    'RENEWAL_EXTENDED',
    'REVOKE',
    'SUBSCRIBED',
  ]);
  assertEquals(isEntitlementAffecting('TEST'), false);
  assertEquals(isEntitlementAffecting('CONSUMPTION_REQUEST'), false);
  assertEquals(isEntitlementAffecting('REFUND_DECLINED'), false);
  assertEquals(isEntitlementAffecting('SUBSCRIBED'), true);
});

Deno.test('notificationEnvironmentFromJws legge data.environment, default Production', () => {
  assertEquals(
    notificationEnvironmentFromJws(jwsWith({ data: { environment: 'Sandbox' } })),
    'Sandbox',
  );
  assertEquals(
    notificationEnvironmentFromJws(jwsWith({ data: { environment: 'Production' } })),
    'Production',
  );
  // Il claim `environment` di primo livello NON è quello delle notifiche: se
  // lo leggessimo per errore, una notifica di produzione verrebbe verificata
  // con le regole sandbox.
  assertEquals(notificationEnvironmentFromJws(jwsWith({ environment: 'Sandbox' })), 'Production');
  assertEquals(notificationEnvironmentFromJws(jwsWith({})), 'Production');
  assertEquals(notificationEnvironmentFromJws('spazzatura'), 'Production');
});

Deno.test('autoRenewFrom: 1 → true, 0 → false, assente → null (non tocchiamo il valore in tabella)', () => {
  assertEquals(autoRenewFrom(renewal({ autoRenewStatus: 1 })), true);
  assertEquals(autoRenewFrom(renewal({ autoRenewStatus: 0 })), false);
  assertEquals(autoRenewFrom(renewal({ autoRenewStatus: undefined })), null);
  assertEquals(autoRenewFrom(null), null);
});

Deno.test('DID_RENEW: nuova scadenza, auto-rinnovo attivo, premium vivo', () => {
  const result = entitlementFromNotification({
    envelope: envelope(),
    transaction: tx(),
    renewal: renewal(),
    userId: 'u-1',
    nowMs: NOW,
  });
  assertEquals(result.ok, true);
  if (!result.ok) return;
  assertEquals(result.value.originalTransactionId, '2000000100000001');
  assertEquals(result.value.userId, 'u-1');
  assertEquals(result.value.expiresAt, '2027-09-11T10:00:00.000Z');
  assertEquals(result.value.revokedAt, null);
  assertEquals(result.value.autoRenew, true);
  assertEquals(isActiveAt(result.value, NOW), true);
});

Deno.test('ordine dei messaggi: latestSignedDate è quello della NOTIFICA, non della transazione', () => {
  // Due notifiche sulla stessa transazione portano la stessa signedDate di
  // transazione: senza questo, la seconda verrebbe scartata dall'upsert
  // monotono di E10.11 e il rimborso non toglierebbe il premium.
  const result = entitlementFromNotification({
    envelope: envelope({ signedDate: Date.parse('2026-09-11T11:30:00Z') }),
    transaction: tx({ signedDate: Date.parse('2026-09-11T10:00:01Z') }),
    renewal: renewal(),
    userId: 'u-1',
    nowMs: NOW,
  });
  assertEquals(result.ok, true);
  if (result.ok) assertEquals(result.value.latestSignedDate, '2026-09-11T11:30:00.000Z');
});

Deno.test('REFUND: revokedAt dalla revocationDate, premium spento subito', () => {
  const result = entitlementFromNotification({
    envelope: envelope({ notificationType: 'REFUND' }),
    transaction: tx({
      revocationDate: Date.parse('2026-09-11T11:15:00Z'),
      revocationReason: 1,
    }),
    renewal: renewal({ autoRenewStatus: 0 }),
    userId: 'u-1',
    nowMs: NOW,
  });
  assertEquals(result.ok, true);
  if (!result.ok) return;
  assertEquals(result.value.revokedAt, '2026-09-11T11:15:00.000Z');
  assertEquals(result.value.autoRenew, false);
  assertEquals(isActiveAt(result.value, NOW), false);
});

Deno.test('REVOKE senza revocationDate: si usa la data della notifica, mai now()', () => {
  const result = entitlementFromNotification({
    envelope: envelope({
      notificationType: 'REVOKE',
      signedDate: Date.parse('2026-09-11T11:45:00Z'),
    }),
    transaction: tx(),
    renewal: null,
    userId: 'u-1',
    nowMs: NOW,
  });
  assertEquals(result.ok, true);
  if (!result.ok) return;
  assertEquals(result.value.revokedAt, '2026-09-11T11:45:00.000Z');
  assertEquals(isActiveAt(result.value, NOW), false);
});

Deno.test('REFUND_REVERSED: Apple annulla il rimborso, il premium torna', () => {
  const result = entitlementFromNotification({
    envelope: envelope({ notificationType: 'REFUND_REVERSED' }),
    transaction: tx({ revocationDate: Date.parse('2026-09-11T11:15:00Z') }),
    renewal: renewal(),
    userId: 'u-1',
    nowMs: NOW,
  });
  assertEquals(result.ok, true);
  if (!result.ok) return;
  assertEquals(result.value.revokedAt, null);
  assertEquals(isActiveAt(result.value, NOW), true);
});

Deno.test('DID_FAIL_TO_RENEW/GRACE_PERIOD: la scadenza si sposta a fine grace period', () => {
  const grace = Date.parse('2026-09-25T10:00:00Z');
  const result = entitlementFromNotification({
    envelope: envelope({ notificationType: 'DID_FAIL_TO_RENEW', subtype: 'GRACE_PERIOD' }),
    transaction: tx({ expiresDate: Date.parse('2026-09-11T09:00:00Z') }),
    renewal: renewal({ autoRenewStatus: 1, gracePeriodExpiresDate: grace }),
    userId: 'u-1',
    nowMs: NOW,
  });
  assertEquals(result.ok, true);
  if (!result.ok) return;
  assertEquals(result.value.expiresAt, '2026-09-25T10:00:00.000Z');
  // Il rider paganti in retry di fatturazione NON perde il Coach a metà
  // sessione: è esattamente ciò che il grace period serve a evitare.
  assertEquals(isActiveAt(result.value, NOW), true);
});

Deno.test('DID_FAIL_TO_RENEW/GRACE_PERIOD: un grace period già passato non allunga nulla', () => {
  const result = entitlementFromNotification({
    envelope: envelope({ notificationType: 'DID_FAIL_TO_RENEW', subtype: 'GRACE_PERIOD' }),
    transaction: tx({ expiresDate: Date.parse('2026-09-11T09:00:00Z') }),
    renewal: renewal({ gracePeriodExpiresDate: Date.parse('2026-09-01T10:00:00Z') }),
    userId: 'u-1',
    nowMs: NOW,
  });
  assertEquals(result.ok, true);
  if (!result.ok) return;
  assertEquals(result.value.expiresAt, '2026-09-11T09:00:00.000Z');
  assertEquals(isActiveAt(result.value, NOW), false);
});

Deno.test('EXPIRED e GRACE_PERIOD_EXPIRED: premium finito e auto-rinnovo spento anche senza renewalInfo', () => {
  for (const type of ['EXPIRED', 'GRACE_PERIOD_EXPIRED']) {
    const result = entitlementFromNotification({
      envelope: envelope({ notificationType: type, subtype: 'VOLUNTARY' }),
      transaction: tx({ expiresDate: Date.parse('2026-09-11T09:00:00Z') }),
      renewal: null,
      userId: 'u-1',
      nowMs: NOW,
    });
    assertEquals(result.ok, true, type);
    if (!result.ok) continue;
    assertEquals(result.value.autoRenew, false, type);
    assertEquals(isActiveAt(result.value, NOW), false, type);
  }
});

Deno.test('DID_CHANGE_RENEWAL_STATUS/AUTO_RENEW_DISABLED: premium ancora vivo fino a scadenza', () => {
  const result = entitlementFromNotification({
    envelope: envelope({
      notificationType: 'DID_CHANGE_RENEWAL_STATUS',
      subtype: 'AUTO_RENEW_DISABLED',
    }),
    transaction: tx(),
    renewal: renewal({ autoRenewStatus: 0 }),
    userId: 'u-1',
    nowMs: NOW,
  });
  assertEquals(result.ok, true);
  if (!result.ok) return;
  assertEquals(result.value.autoRenew, false);
  // Ha disdetto, non è scaduto: paga fino al 2027, il premium resta.
  assertEquals(isActiveAt(result.value, NOW), true);
});

Deno.test('DID_CHANGE_RENEWAL_PREF: il cambio piano aggiorna il productId sulla stessa catena', () => {
  const result = entitlementFromNotification({
    envelope: envelope({ notificationType: 'DID_CHANGE_RENEWAL_PREF', subtype: 'UPGRADE' }),
    transaction: tx({ productId: 'com.enzocorsiero.kite.pro.monthly' }),
    renewal: renewal({ autoRenewProductId: 'com.enzocorsiero.kite.pro.yearly' }),
    userId: 'u-1',
    nowMs: NOW,
  });
  assertEquals(result.ok, true);
  if (!result.ok) return;
  assertEquals(result.value.productId, 'com.enzocorsiero.kite.pro.monthly');
  assertEquals(result.value.originalTransactionId, '2000000100000001');
});

Deno.test('tipo non gestito → ignored_notification, nessuna scrittura', () => {
  const result = entitlementFromNotification({
    envelope: envelope({ notificationType: 'TEST' }),
    transaction: tx(),
    renewal: null,
    userId: 'u-1',
    nowMs: NOW,
  });
  assertEquals(result, { ok: false, error: 'ignored_notification' });
});

Deno.test('prodotto fuori allowlist → unknown_product (arriva dritto da E10.12)', () => {
  const result = entitlementFromNotification({
    envelope: envelope(),
    transaction: tx({ productId: 'com.altro.app.pro' }),
    renewal: renewal(),
    userId: 'u-1',
    nowMs: NOW,
  });
  assertEquals(result, { ok: false, error: 'unknown_product' });
});

Deno.test('notifica senza notificationUUID → invalid_notification (niente idempotenza possibile)', () => {
  const result = entitlementFromNotification({
    envelope: envelope({ notificationUUID: '' }),
    transaction: tx(),
    renewal: renewal(),
    userId: 'u-1',
    nowMs: NOW,
  });
  assertEquals(result, { ok: false, error: 'invalid_notification' });
});
```

`tool/sql/smoke_app_store_notifications.sql` (stessa tecnica di `tool/sql/smoke_entitlements.sql` di E10.11: transazione + rollback, `set local role` per impersonare, blocchi `do/exception` per ciò che DEVE fallire):

```sql
-- Smoke test per 20260911090000_app_store_notifications.sql.
-- tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_app_store_notifications.sql

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('bbbbbbbb-0000-0000-0000-000000000001', 'asn-a@smoke.test');

set local role service_role;

-- Un abbonamento già verificato da verify_purchase (E10.12): è la riga che
-- dà un proprietario alle notifiche che arriveranno dopo.
do $$
declare v_row public.entitlements;
begin
  v_row := public.upsert_entitlement(
    '2000000100000001', 'bbbbbbbb-0000-0000-0000-000000000001',
    'com.enzocorsiero.kite.pro.yearly', 'Sandbox',
    now() - interval '1 hour', now() + interval '365 days', null, true,
    '2000000100000001', now() - interval '1 hour');
  if v_row.user_id is null then
    raise exception 'setup: entitlement non creato';
  end if;
end $$;

-- ============================================================
-- 1. entitlement_owner risolve l'utente da originalTransactionId.
-- ============================================================
do $$
begin
  if public.entitlement_owner('2000000100000001')
     <> 'bbbbbbbb-0000-0000-0000-000000000001' then
    raise exception 'entitlement_owner: proprietario sbagliato';
  end if;
  if public.entitlement_owner('non-esiste') is not null then
    raise exception 'entitlement_owner: catena sconosciuta non restituisce null';
  end if;
end $$;

-- ============================================================
-- 2. claim: prima consegna = true; riconsegna prima di mark = ancora true
--    (Apple riprova perché avevamo risposto 5xx: la notifica NON deve
--    essere persa); dopo mark = false.
-- ============================================================
do $$
begin
  if not public.claim_app_store_notification(
       'uuid-1', 'DID_RENEW', null, '2000000100000001', now()) then
    raise exception 'claim: prima consegna rifiutata';
  end if;

  if not public.claim_app_store_notification(
       'uuid-1', 'DID_RENEW', null, '2000000100000001', now()) then
    raise exception 'claim: riconsegna non ancora applicata rifiutata (notifica persa)';
  end if;

  perform public.mark_app_store_notification_applied('uuid-1');

  if public.claim_app_store_notification(
       'uuid-1', 'DID_RENEW', null, '2000000100000001', now()) then
    raise exception 'claim: notifica già applicata riaccettata (doppia applicazione)';
  end if;
end $$;

-- La riga di log resta una sola, con i metadati della prima consegna.
do $$
declare v_n int; v_type text;
begin
  select count(*), min(notification_type) into v_n, v_type
    from public.app_store_notifications where notification_uuid = 'uuid-1';
  if v_n <> 1 then
    raise exception 'app_store_notifications: % righe per lo stesso uuid', v_n;
  end if;
  if v_type <> 'DID_RENEW' then
    raise exception 'app_store_notifications: notification_type non salvato';
  end if;
end $$;

-- mark su un uuid mai visto non deve creare righe fantasma.
do $$
declare v_n int;
begin
  perform public.mark_app_store_notification_applied('uuid-mai-vista');
  select count(*) into v_n from public.app_store_notifications
    where notification_uuid = 'uuid-mai-vista';
  if v_n <> 0 then
    raise exception 'mark_app_store_notification_applied ha inventato una riga';
  end if;
end $$;

-- ============================================================
-- 3. Il client non tocca nulla: né lettura né esecuzione.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"bbbbbbbb-0000-0000-0000-000000000001","role":"authenticated"}', true);

do $$
declare v_n int;
begin
  select count(*) into v_n from public.app_store_notifications;
  if v_n <> 0 then
    raise exception 'app_store_notifications: un utente autenticato vede % righe', v_n;
  end if;
end $$;

do $$
begin
  perform public.claim_app_store_notification('uuid-2', 'REFUND', null, '2000000100000001', now());
  raise exception 'claim_app_store_notification: eseguibile da authenticated';
exception
  when insufficient_privilege then null;
end $$;

do $$
begin
  perform public.entitlement_owner('2000000100000001');
  raise exception 'entitlement_owner: eseguibile da authenticated (svela a chi appartiene un abbonamento)';
exception
  when insufficient_privilege then null;
end $$;

do $$
begin
  perform public.mark_app_store_notification_applied('uuid-1');
  raise exception 'mark_app_store_notification_applied: eseguibile da authenticated';
exception
  when insufficient_privilege then null;
end $$;

set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
do $$
declare v_n int;
begin
  select count(*) into v_n from public.app_store_notifications;
  if v_n <> 0 then
    raise exception 'app_store_notifications: anon vede % righe', v_n;
  end if;
end $$;

rollback;
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
deno test supabase/functions/app_store_notifications/lib_test.ts
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_app_store_notifications.sql
```

Atteso: `error: Module not found "file:///…/supabase/functions/app_store_notifications/lib.ts"` per il primo comando; `ERROR:  function public.entitlement_owner(unknown) does not exist` (il primo oggetto mancante incontrato) per il secondo.

- [ ] **Step 3: Implementazione minima**

`supabase/migrations/20260911090000_app_store_notifications.sql`:

```sql
-- Fase 3 — ricezione delle App Store Server Notifications V2 (E10.13).
--
-- Perché serve: `verify_purchase` (E10.12) scrive l'entitlement una volta,
-- al momento dell'acquisto. Tutto ciò che succede dopo — rinnovo mensile,
-- disdetta, scadenza, rimborso, upgrade da mensile ad annuale, grace period
-- per un problema di fatturazione — Apple lo comunica solo qui. Senza questo
-- endpoint `has_premium()` continuerebbe a dire "sì" a chi ha chiesto il
-- rimborso e "no" a chi ha appena rinnovato fuori dall'app.
--
-- Questa migration NON contiene logica di dominio: la mappatura
-- notifica → stato vive nella Edge Function ed è testata con `deno test`.
-- Qui c'è solo ciò che il database deve garantire: idempotenza (una notifica
-- applicata una sola volta) e attribuzione (da quale catena di abbonamento
-- si risale a quale utente Kite).

create table public.app_store_notifications (
  -- `notificationUUID`: identificativo che Apple mantiene identico su tutte
  -- le riconsegne della STESSA notifica (fino a 5 tentativi in 3 giorni).
  notification_uuid text primary key check (char_length(notification_uuid) between 1 and 64),
  notification_type text not null check (char_length(notification_type) between 1 and 64),
  subtype text check (subtype is null or char_length(subtype) between 1 and 64),
  original_transaction_id text
    check (original_transaction_id is null or char_length(original_transaction_id) between 1 and 64),
  signed_date timestamptz,
  received_at timestamptz not null default now(),
  -- Valorizzata solo quando l'entitlement è stato effettivamente aggiornato.
  -- Finché è null la notifica va rielaborata: se avessimo dedotto "già vista"
  -- dalla sola presenza della riga, una consegna finita in errore (database
  -- irraggiungibile, utente non ancora noto) verrebbe scartata al retry e lo
  -- stato dell'abbonamento resterebbe indietro per sempre.
  applied_at timestamptz
);

create index app_store_notifications_txn_idx
  on public.app_store_notifications (original_transaction_id, signed_date desc);

alter table public.app_store_notifications enable row level security;
-- Nessuna policy, di proposito: è un log interno di eventi Apple, non
-- contiene niente che serva al client. RLS deny-by-default lo rende
-- invisibile ad `anon` e `authenticated`; ci scrive solo il service_role
-- attraverso le funzioni qui sotto.

-- ============================================================
-- Idempotenza
-- ============================================================
-- Ritorna `true` se il chiamante deve elaborare la notifica: o è la prima
-- consegna, o una riconsegna di qualcosa che non era andato a buon fine.
-- `false` solo quando l'entitlement è già stato aggiornato con questa
-- notifica.
create or replace function public.claim_app_store_notification(
  p_notification_uuid text,
  p_notification_type text,
  p_subtype text,
  p_original_transaction_id text,
  p_signed_date timestamptz
) returns boolean
language plpgsql security definer set search_path = public as $$
declare
  v_applied_at timestamptz;
begin
  insert into public.app_store_notifications (
    notification_uuid, notification_type, subtype, original_transaction_id, signed_date
  ) values (
    p_notification_uuid, p_notification_type, p_subtype, p_original_transaction_id, p_signed_date
  )
  on conflict (notification_uuid) do nothing;

  select applied_at into v_applied_at
    from public.app_store_notifications
   where notification_uuid = p_notification_uuid;

  return v_applied_at is null;
end $$;

revoke execute on function public.claim_app_store_notification(text, text, text, text, timestamptz)
  from public, anon, authenticated;
grant execute on function public.claim_app_store_notification(text, text, text, text, timestamptz)
  to service_role;

create or replace function public.mark_app_store_notification_applied(p_notification_uuid text)
returns void
language sql security definer set search_path = public as $$
  update public.app_store_notifications
     set applied_at = now()
   where notification_uuid = p_notification_uuid
     and applied_at is null;
$$;

revoke execute on function public.mark_app_store_notification_applied(text)
  from public, anon, authenticated;
grant execute on function public.mark_app_store_notification_applied(text) to service_role;

-- ============================================================
-- Attribuzione
-- ============================================================
-- Una notifica Apple non contiene l'utente Kite: contiene la catena di
-- abbonamento. Il legame con `auth.users` esiste solo perché `verify_purchase`
-- l'ha creato quando il client ha inviato la transazione firmata. Questa
-- funzione è quindi la sola via per sapere a chi applicare l'aggiornamento —
-- ed è service_role-only perché altrimenti chiunque potrebbe scoprire a quale
-- account appartiene un dato abbonamento.
create or replace function public.entitlement_owner(p_original_transaction_id text)
returns uuid
language sql stable security definer set search_path = public as $$
  select e.user_id
    from public.entitlements e
   where e.original_transaction_id = p_original_transaction_id;
$$;

revoke execute on function public.entitlement_owner(text) from public, anon, authenticated;
grant execute on function public.entitlement_owner(text) to service_role;
```

`supabase/functions/app_store_notifications/lib.ts`:

```ts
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
}): { ok: true; value: EntitlementUpsert } | { ok: false; error: string } {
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
  const value: EntitlementUpsert = { ...base.value };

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
      // Apple ha annullato il rimborso: l'abbonamento torna valido.
      value.revokedAt = null;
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
      // SUBSCRIBED, DID_RENEW, DID_CHANGE_RENEWAL_PREF,
      // DID_CHANGE_RENEWAL_STATUS, RENEWAL_EXTENDED, OFFER_REDEEMED,
      // PRICE_INCREASE: la transazione firmata contiene già lo stato
      // corretto (prodotto e scadenza), il renewalInfo l'auto-rinnovo.
      break;
  }

  return { ok: true, value };
}
```

`supabase/functions/app_store_notifications/deno.json` (stesse versioni pinnate di `verify_purchase`, così le due function verificano con la stessa libreria):

```json
{
  "imports": {
    "@apple/app-store-server-library": "npm:@apple/app-store-server-library@3.1.0",
    "@supabase/supabase-js": "jsr:@supabase/supabase-js@2"
  }
}
```

`supabase/functions/app_store_notifications/index.ts`:

```ts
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
// `verify_purchase`, e al tentativo successivo la riga esisterà.
import { createClient } from '@supabase/supabase-js';
import { Buffer } from 'node:buffer';
import {
  Environment,
  SignedDataVerifier,
  type JWSRenewalInfoDecodedPayload,
  type JWSTransactionDecodedPayload,
  type ResponseBodyV2DecodedPayload,
} from '@apple/app-store-server-library';
import { APPLE_ROOT_CERTS_B64 } from '../verify_purchase/apple_root_certs.ts';
import { type AppleTransaction } from '../verify_purchase/lib.ts';
import {
  autoRenewFrom,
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
  const appAppleId = appAppleIdRaw ? Number(appAppleIdRaw) : undefined;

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
  const verifier = verifierFor(environment, bundleId, appAppleId);

  let payload: ResponseBodyV2DecodedPayload;
  try {
    payload = await verifier.verifyAndDecodeNotification(signedPayload);
  } catch (e) {
    console.error('app_store_notifications: notifica rifiutata', {
      environment,
      error: String(e),
    });
    return jsonResponse({ error: 'invalid_signature' }, 401);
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
  // che deve fallire in 401, non in 500.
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
    console.error('app_store_notifications: payload interno rifiutato', {
      notificationType: envelope.notificationType,
      error: String(e),
    });
    return jsonResponse({ error: 'invalid_signature' }, 401);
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
  });
  if (rpcError) {
    console.error('app_store_notifications: upsert fallito', rpcError);
    return jsonResponse({ error: 'server' }, 500);
  }

  await markApplied();
  return jsonResponse({ status: 'applied', notificationType: envelope.notificationType }, 200);
});
```

Nota su `autoRenewFrom`: è importato in `index.ts` solo attraverso `entitlementFromNotification`; se l'analizzatore Deno segnala l'import inutilizzato, toglilo dalla lista di `./lib.ts` in `index.ts` (le altre tre restano usate).

`supabase/config.toml` — in coda al file, subito dopo la sezione `[functions.verify_purchase]` di E10.12:

```toml
# Endpoint delle App Store Server Notifications V2 (E10.13). verify_jwt OFF
# perché a chiamare è Apple: non esiste alcun JWT Supabase da mandare.
# L'autenticità non viene dall'header ma dalla firma del payload, verificata
# contro le root CA Apple — un POST non firmato riceve 401.
[functions.app_store_notifications]
verify_jwt = false
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
deno test supabase/functions/app_store_notifications/lib_test.ts
deno check supabase/functions/app_store_notifications/index.ts
# 1. prova a vuoto della migration
tool/db.sh psql -v ON_ERROR_STOP=1 -c 'begin' -f supabase/migrations/20260911090000_app_store_notifications.sql -c 'rollback'
# 2. push definitivo (da qui il file non si tocca più)
tool/db.sh push
# 3. smoke
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_app_store_notifications.sql
# 4. deploy
supabase functions deploy app_store_notifications --project-ref $SUPABASE_PROJECT_REF
```

Atteso: `deno test` 15 test verdi; `deno check` senza errori; (1) `ROLLBACK` senza errori; (2) `Applying migration 20260911090000_app_store_notifications.sql... Finished supabase db push.`; (3) lo smoke arriva a `ROLLBACK` senza sollevare — claim idempotente ma non distruttivo sui retry, log invisibile al client, `entitlement_owner` service_role-only; (4) `Deployed Functions on project`. Verifica manuale del rifiuto:

```bash
curl -s -o /dev/null -w '%{http_code}\n' -X POST \
  "$SUPABASE_URL/functions/v1/app_store_notifications" \
  -H 'Content-Type: application/json' \
  -d '{"signedPayload":"aaaa.bbbb.cccc-non-firmato-da-apple"}'
```

deve stampare `401`. Se stampasse `200`, la firma non viene verificata e chiunque potrebbe regalarsi il premium.

- [ ] **Step 5: Commit**

```bash
git add supabase/migrations/20260911090000_app_store_notifications.sql \
        tool/sql/smoke_app_store_notifications.sql \
        supabase/functions/app_store_notifications/lib.ts \
        supabase/functions/app_store_notifications/index.ts \
        supabase/functions/app_store_notifications/lib_test.ts \
        supabase/functions/app_store_notifications/deno.json \
        supabase/config.toml
git commit -m "$(cat <<'EOF'
feat(functions): App Store Server Notifications V2 sull'entitlement

Endpoint firmato (verify_jwt off, autenticità dalla catena di certificati
Apple) che tiene aggiornato public.entitlements dopo l'acquisto: rinnovo,
disdetta, scadenza, rimborso, revoca, cambio piano e grace period. Idempotenza
per notificationUUID con retry non distruttivi, ordinamento sulla signedDate
della notifica, attribuzione all'utente Kite via entitlement_owner. La
mappatura notifica -> stato e' pura e testata con deno.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task E10.14: client IAP — acquisto, ripristino acquisti, verifica server e `premiumEntitlementProvider`

**Chiude:** — (parte client di N95, spuntato in E10.11; N128 lo chiude E10.15, che monta questo controller nel paywall. Qui nasce `premiumEntitlementProvider`, il gate che E10.4–E10.8 consumano)
**Files:**
- Create: `lib/data/iap/entitlement_api.dart`
- Create: `lib/data/iap/purchase_controller.dart`
- Modify: `lib/data/iap/iap_providers.dart` (file creato da E10.10 — in coda, dopo `iapCatalogProvider`)
- Create: `test/support/fake_entitlement_api.dart`
- Test: `test/data/purchase_controller_test.dart`
**Interfaces:**
- Consumes: da **E10.10** `abstract interface class IapStore { Future<bool> isAvailable(); Future<IapCatalog> queryProducts(Set<String> ids); Stream<List<PurchaseDetails>> get purchaseStream; Future<bool> buy(ProductDetails product); Future<void> restorePurchases(); Future<void> completePurchase(PurchaseDetails purchase); }`, `IapCatalog`, `KiteProducts.all`, `StoreUnavailableException`/`StoreUnavailableReason`, `iapStoreProvider` (`Provider<IapStore?>`), `iapCatalogProvider` (`FutureProvider<IapCatalog>`), e in test `FakeIapStore`, `fakeMonthly()`, `fakeYearly()`, `fakePurchase({String productId, String jws, PurchaseStatus status, String purchaseId, bool pendingComplete})` da `test/support/fake_iap_store.dart`. Da **E10.11** la RPC `public.has_premium() returns boolean`. Da **E10.12** `POST /functions/v1/verify_purchase` con body `{"jws": "<signedTransaction>"}` → `200 {"active": bool, "productId": string, "expiresAt": string|null, "environment": string, "originalTransactionId": string}`, `401 {"error":"auth_required"}`, `403 {"error":"invalid_transaction"|"unknown_product"}`, `409 {"error":"already_linked"}`, `502 {"error":"apple_unavailable"}`. Inoltre `supabaseClientProvider` (`lib/data/remote/supabase_providers.dart:19`), `authUserProvider` (`:37`), `KiteLog.w/e(String tag, String message, {Object? error, StackTrace? stackTrace})` (`lib/core/kite_log.dart`, E0.7).
- Produces:
  - `lib/data/iap/entitlement_api.dart` → `class PremiumStatus { const PremiumStatus({required this.active, this.productId, this.expiresAt}); final bool active; final String? productId; final DateTime? expiresAt; static const PremiumStatus none; }`; `enum EntitlementFailure { authRequired, invalidTransaction, unknownProduct, alreadyLinked, network, server }`; `class EntitlementVerificationException implements Exception { const EntitlementVerificationException(this.failure, [this.detail]); final EntitlementFailure failure; final String? detail; }`; `abstract interface class EntitlementApi { Future<bool> hasPremium(); Future<PremiumStatus> verify(String jws); }`; `class SupabaseEntitlementApi implements EntitlementApi { SupabaseEntitlementApi(SupabaseClient client); }`.
  - `lib/data/iap/purchase_controller.dart` → `enum PurchasePhase { idle, buying, pending, verifying, restoring, success, cancelled, failed }`; `enum PurchaseFailure { storeUnavailable, notSignedIn, storeError, network, invalidTransaction, alreadyLinked, server, notActive, nothingToRestore }`; `class PurchaseState { const PurchaseState({required this.phase, this.failure, this.storeMessage, this.productId}); final PurchasePhase phase; final PurchaseFailure? failure; final String? storeMessage; final String? productId; bool get isBusy; static const PurchaseState idle; }`; `class PurchaseController extends Notifier<PurchaseState> { Future<void> buy(ProductDetails product); Future<void> restore(); void reset(); }`; `final purchaseControllerProvider = NotifierProvider<PurchaseController, PurchaseState>(PurchaseController.new)`.
  - In `lib/data/iap/iap_providers.dart` → `final entitlementApiProvider = Provider<EntitlementApi?>(...)`, `final premiumEntitlementProvider = FutureProvider<bool>(...)` (la firma dichiarata da E10.4/E10.5/E10.6/E10.8: `false` per anonimo, backend non configurato o chiamata fallita), `final iapRestoreWindowProvider = Provider<Duration>(...)`.
  - `class FakeEntitlementApi implements EntitlementApi` in `test/support/fake_entitlement_api.dart` (riusata da E10.15).
**Prerequisito [UTENTE]:** nessuno per compilare e far passare i test. Per provare l'acquisto vero servono l'accordo *Paid Applications* firmato in App Store Connect e un *Sandbox Apple Account* (Users and Access → Sandbox → Test Accounts) da usare in *Impostazioni → App Store → Sandbox Account* sul device; è lo stesso prerequisito elencato in E10.15.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/support/fake_entitlement_api.dart` (fake condivisa, nessuna rete; stessa convenzione di `FakeWeatherApi` in `test/data/weather_providers_test.dart`, qui in `test/support/` perché la usano sia E10.14 sia E10.15):

```dart
import 'package:kite/data/iap/entitlement_api.dart';

/// [EntitlementApi] finta guidata dal test. Le liste pubbliche registrano
/// cosa è stato mandato al server, così i test possono asserire *che il JWS
/// giusto è arrivato a verify_purchase*, non solo l'esito.
class FakeEntitlementApi implements EntitlementApi {
  FakeEntitlementApi({
    this.premium = false,
    this.verifyResult = const PremiumStatus(active: true, productId: 'com.enzocorsiero.kite.pro.yearly'),
    this.verifyError,
    this.hasPremiumError,
  });

  bool premium;
  PremiumStatus verifyResult;

  /// Se valorizzato, [verify] lo rilancia (rete assente, 403, 409…).
  Object? verifyError;

  /// Se valorizzato, [hasPremium] lo rilancia (backend irraggiungibile).
  Object? hasPremiumError;

  final List<String> verifiedJws = <String>[];
  int hasPremiumCalls = 0;

  @override
  Future<bool> hasPremium() async {
    hasPremiumCalls++;
    final Object? err = hasPremiumError;
    if (err != null) throw err;
    return premium;
  }

  @override
  Future<PremiumStatus> verify(String jws) async {
    verifiedJws.add(jws);
    final Object? err = verifyError;
    if (err != null) throw err;
    return verifyResult;
  }
}
```

`test/data/purchase_controller_test.dart`:

```dart
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:kite/data/iap/entitlement_api.dart';
import 'package:kite/data/iap/iap_providers.dart';
import 'package:kite/data/iap/purchase_controller.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show User;

import '../support/fake_entitlement_api.dart';
import '../support/fake_iap_store.dart';

/// Stesso fixture utente di `test/ui/profile_paywall_test.dart:95`.
User _fakeUser(String id) => User(
  id: id,
  appMetadata: const {},
  userMetadata: const {},
  aud: 'authenticated',
  createdAt: '2026-08-04T00:00:00.000Z',
);

ProviderContainer _container({
  required FakeIapStore store,
  required FakeEntitlementApi api,
  User? user,
  Duration restoreWindow = Duration.zero,
}) {
  final ProviderContainer container = ProviderContainer(
    overrides: [
      iapStoreProvider.overrideWithValue(store),
      entitlementApiProvider.overrideWithValue(api),
      authUserProvider.overrideWith((ref) => Stream<User?>.value(user)),
      iapRestoreWindowProvider.overrideWithValue(restoreWindow),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

/// Lascia girare i microtask che lo stream di StoreKit mette in coda.
Future<void> _drain() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  group('premiumEntitlementProvider', () {
    test('false senza utente: nessuna chiamata al server', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final FakeEntitlementApi api = FakeEntitlementApi(premium: true);
      final ProviderContainer container = _container(store: store, api: api);

      expect(await container.read(premiumEntitlementProvider.future), isFalse);
      expect(api.hasPremiumCalls, 0);
    });

    test('true quando has_premium() dice true', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final FakeEntitlementApi api = FakeEntitlementApi(premium: true);
      final ProviderContainer container =
          _container(store: store, api: api, user: _fakeUser('u1'));

      expect(await container.read(premiumEntitlementProvider.future), isTrue);
      expect(api.hasPremiumCalls, 1);
    });

    test('offline: false, non un errore (il premium non deve rompere schermate)', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final FakeEntitlementApi api =
          FakeEntitlementApi(hasPremiumError: Exception('network down'));
      final ProviderContainer container =
          _container(store: store, api: api, user: _fakeUser('u1'));

      expect(await container.read(premiumEntitlementProvider.future), isFalse);
    });

    test('senza backend configurato (entitlementApiProvider null) → false', () async {
      final ProviderContainer container = ProviderContainer(
        overrides: [
          entitlementApiProvider.overrideWithValue(null),
          authUserProvider.overrideWith((ref) => Stream<User?>.value(_fakeUser('u1'))),
        ],
      );
      addTearDown(container.dispose);

      expect(await container.read(premiumEntitlementProvider.future), isFalse);
    });
  });

  group('PurchaseController.buy', () {
    test('sloggato: nessun acquisto avviato, failure notSignedIn', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final ProviderContainer container =
          _container(store: store, api: FakeEntitlementApi());

      await container.read(purchaseControllerProvider.notifier).buy(fakeYearly());

      expect(store.boughtProductIds, isEmpty);
      expect(container.read(purchaseControllerProvider).failure, PurchaseFailure.notSignedIn);
    });

    test('avvia l’acquisto del prodotto scelto', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final ProviderContainer container = _container(
        store: store,
        api: FakeEntitlementApi(),
        user: _fakeUser('u1'),
      );

      await container.read(purchaseControllerProvider.notifier).buy(fakeYearly());

      expect(store.boughtProductIds, ['com.enzocorsiero.kite.pro.yearly']);
      expect(container.read(purchaseControllerProvider).phase, PurchasePhase.buying);
    });

    test('StoreKit rifiuta di aprire il foglio di pagamento → failure storeError', () async {
      final FakeIapStore store = FakeIapStore()..buySucceeds = false;
      addTearDown(store.dispose);
      final ProviderContainer container = _container(
        store: store,
        api: FakeEntitlementApi(),
        user: _fakeUser('u1'),
      );

      await container.read(purchaseControllerProvider.notifier).buy(fakeMonthly());

      expect(container.read(purchaseControllerProvider).failure, PurchaseFailure.storeError);
    });
  });

  group('PurchaseController — stream delle transazioni', () {
    test('acquisto riuscito: JWS a verify_purchase, transazione chiusa, premium aggiornato', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final FakeEntitlementApi api = FakeEntitlementApi();
      final ProviderContainer container = _container(
        store: store,
        api: api,
        user: _fakeUser('u1'),
      );
      // Il controller si iscrive allo stream alla prima lettura.
      container.read(purchaseControllerProvider);
      expect(await container.read(premiumEntitlementProvider.future), isFalse);

      api.premium = true;
      store.controller.add([fakePurchase(jws: 'header.payload.firma')]);
      await _drain();

      expect(api.verifiedJws, ['header.payload.firma']);
      expect(store.completedPurchaseIds, ['2000000900000001']);
      expect(container.read(purchaseControllerProvider).phase, PurchasePhase.success);
      expect(await container.read(premiumEntitlementProvider.future), isTrue);
    });

    test('pending (Ask to Buy): nessuna verifica, nessuna chiusura, stato pending', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final FakeEntitlementApi api = FakeEntitlementApi();
      final ProviderContainer container = _container(
        store: store,
        api: api,
        user: _fakeUser('u1'),
      );
      container.read(purchaseControllerProvider);

      store.controller.add([fakePurchase(status: PurchaseStatus.pending)]);
      await _drain();

      expect(api.verifiedJws, isEmpty);
      expect(store.completedPurchaseIds, isEmpty);
      expect(container.read(purchaseControllerProvider).phase, PurchasePhase.pending);
    });

    test('annullato dall’utente: transazione chiusa, nessun messaggio d’errore', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final ProviderContainer container = _container(
        store: store,
        api: FakeEntitlementApi(),
        user: _fakeUser('u1'),
      );
      container.read(purchaseControllerProvider);

      store.controller.add([fakePurchase(status: PurchaseStatus.canceled)]);
      await _drain();

      final PurchaseState state = container.read(purchaseControllerProvider);
      expect(state.phase, PurchasePhase.cancelled);
      expect(state.failure, isNull);
      expect(store.completedPurchaseIds, ['2000000900000001']);
    });

    test('rete assente durante la verifica: transazione NON chiusa (StoreKit la riproporrà)', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final FakeEntitlementApi api = FakeEntitlementApi(
        verifyError: const EntitlementVerificationException(EntitlementFailure.network),
      );
      final ProviderContainer container = _container(
        store: store,
        api: api,
        user: _fakeUser('u1'),
      );
      container.read(purchaseControllerProvider);

      store.controller.add([fakePurchase()]);
      await _drain();

      expect(container.read(purchaseControllerProvider).failure, PurchaseFailure.network);
      expect(store.completedPurchaseIds, isEmpty);
    });

    test('403 invalid_transaction: transazione chiusa (riproporla non servirebbe a nulla)', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final FakeEntitlementApi api = FakeEntitlementApi(
        verifyError: const EntitlementVerificationException(EntitlementFailure.invalidTransaction),
      );
      final ProviderContainer container = _container(
        store: store,
        api: api,
        user: _fakeUser('u1'),
      );
      container.read(purchaseControllerProvider);

      store.controller.add([fakePurchase()]);
      await _drain();

      expect(container.read(purchaseControllerProvider).failure, PurchaseFailure.invalidTransaction);
      expect(store.completedPurchaseIds, ['2000000900000001']);
    });

    test('409 already_linked: failure dedicata, transazione chiusa', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final FakeEntitlementApi api = FakeEntitlementApi(
        verifyError: const EntitlementVerificationException(EntitlementFailure.alreadyLinked),
      );
      final ProviderContainer container = _container(
        store: store,
        api: api,
        user: _fakeUser('u1'),
      );
      container.read(purchaseControllerProvider);

      store.controller.add([fakePurchase()]);
      await _drain();

      expect(container.read(purchaseControllerProvider).failure, PurchaseFailure.alreadyLinked);
      expect(store.completedPurchaseIds, ['2000000900000001']);
    });

    test('transazione in errore da StoreKit: messaggio dello store conservato', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final ProviderContainer container = _container(
        store: store,
        api: FakeEntitlementApi(),
        user: _fakeUser('u1'),
      );
      container.read(purchaseControllerProvider);

      final PurchaseDetails errored = fakePurchase(status: PurchaseStatus.error)
        ..error = IAPError(
          source: 'app_store',
          code: 'storekit_generic',
          message: 'Impossibile connettersi ad iTunes Store',
        );
      store.controller.add([errored]);
      await _drain();

      final PurchaseState state = container.read(purchaseControllerProvider);
      expect(state.failure, PurchaseFailure.storeError);
      expect(state.storeMessage, 'Impossibile connettersi ad iTunes Store');
      expect(store.completedPurchaseIds, ['2000000900000001']);
    });

    test('verifica ok ma abbonamento non attivo (scaduto) → failure notActive', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final FakeEntitlementApi api = FakeEntitlementApi(
        verifyResult: const PremiumStatus(active: false, productId: 'com.enzocorsiero.kite.pro.yearly'),
      );
      final ProviderContainer container = _container(
        store: store,
        api: api,
        user: _fakeUser('u1'),
      );
      container.read(purchaseControllerProvider);

      store.controller.add([fakePurchase(status: PurchaseStatus.restored)]);
      await _drain();

      expect(container.read(purchaseControllerProvider).failure, PurchaseFailure.notActive);
    });
  });

  group('PurchaseController.restore', () {
    test('ripristina un abbonamento: restorePurchases chiamata, JWS verificato, success', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final FakeEntitlementApi api = FakeEntitlementApi();
      final ProviderContainer container = _container(
        store: store,
        api: api,
        user: _fakeUser('u1'),
        restoreWindow: const Duration(seconds: 2),
      );
      container.read(purchaseControllerProvider);

      final Future<void> restoring =
          container.read(purchaseControllerProvider.notifier).restore();
      await _drain();
      api.premium = true;
      store.controller.add([
        fakePurchase(status: PurchaseStatus.restored, jws: 'restored.jws.firma'),
      ]);
      await restoring;

      expect(store.restoreCalls, 1);
      expect(api.verifiedJws, ['restored.jws.firma']);
      expect(container.read(purchaseControllerProvider).phase, PurchasePhase.success);
    });

    test('niente da ripristinare: messaggio onesto, non un finto successo', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final ProviderContainer container = _container(
        store: store,
        api: FakeEntitlementApi(),
        user: _fakeUser('u1'),
      );
      container.read(purchaseControllerProvider);

      await container.read(purchaseControllerProvider.notifier).restore();

      expect(store.restoreCalls, 1);
      expect(container.read(purchaseControllerProvider).failure, PurchaseFailure.nothingToRestore);
    });

    test('sloggato: nessun ripristino tentato', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final ProviderContainer container =
          _container(store: store, api: FakeEntitlementApi());

      await container.read(purchaseControllerProvider.notifier).restore();

      expect(store.restoreCalls, 0);
      expect(container.read(purchaseControllerProvider).failure, PurchaseFailure.notSignedIn);
    });
  });
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
flutter test test/data/purchase_controller_test.dart
```

Atteso: fallimento in compilazione — `Error: Error when reading 'lib/data/iap/entitlement_api.dart': No such file or directory` e `Error: Error when reading 'lib/data/iap/purchase_controller.dart': No such file or directory`; creati i due file vuoti, `Error: Undefined name 'entitlementApiProvider'` / `'premiumEntitlementProvider'` / `'iapRestoreWindowProvider'`.

- [ ] **Step 3: Implementazione minima**

`lib/data/iap/entitlement_api.dart`:

```dart
/// Il ponte fra StoreKit e la nostra fonte di verità. Due sole operazioni:
/// chiedere al server se l'utente è premium (`public.has_premium()`, E10.11)
/// e consegnargli una transazione firmata perché la verifichi
/// (`verify_purchase`, E10.12).
///
/// Regola che vale per tutto E10: **StoreKit non decide chi è premium**. Dice
/// solo che una transazione esiste; se è valida, a chi appartiene e fino a
/// quando vale lo stabilisce il server, che è l'unico posto in cui anche le
/// notifiche Apple (E10.13) scrivono. Il client non ha mai una via per
/// concedersi il premium da solo.
library;

import 'dart:io' show SocketException;

import 'package:http/http.dart' show ClientException;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/kite_log.dart';

/// Stato dell'abbonamento come lo racconta il server dopo una verifica.
class PremiumStatus {
  const PremiumStatus({required this.active, this.productId, this.expiresAt});

  final bool active;
  final String? productId;

  /// Ora locale, `null` per un abbonamento senza scadenza nota. Non viene mai
  /// inventata: se il server non la manda, resta `null` e la UI mostra `—`.
  final DateTime? expiresAt;

  static const PremiumStatus none = PremiumStatus(active: false);
}

/// Perché la verifica non è andata a buon fine. Serve al chiamante per
/// decidere l'unica cosa che conta davvero: se la transazione StoreKit va
/// chiusa (fallimento definitivo) o lasciata aperta perché venga riproposta
/// (fallimento temporaneo).
enum EntitlementFailure {
  /// 401: sessione Supabase assente o scaduta.
  authRequired,

  /// 403 `invalid_transaction`: firma non valida, bundle id diverso.
  invalidTransaction,

  /// 403 `unknown_product`: prodotto fuori dall'allowlist server.
  unknownProduct,

  /// 409: lo stesso abbonamento Apple è già legato a un altro account Kite.
  alreadyLinked,

  /// Rete assente o irraggiungibile: temporaneo, si riproverà.
  network,

  /// 5xx o risposta illeggibile: temporaneo.
  server,
}

class EntitlementVerificationException implements Exception {
  const EntitlementVerificationException(this.failure, [this.detail]);

  final EntitlementFailure failure;
  final String? detail;

  @override
  String toString() =>
      'EntitlementVerificationException(${failure.name}${detail == null ? '' : ', $detail'})';
}

abstract interface class EntitlementApi {
  /// Verità server: `public.has_premium()`.
  Future<bool> hasPremium();

  /// Manda a `verify_purchase` il `serverVerificationData` della transazione
  /// (per StoreKit 2 è la sua `jwsRepresentation`) e restituisce lo stato
  /// appena scritto su `public.entitlements`.
  Future<PremiumStatus> verify(String jws);
}

class SupabaseEntitlementApi implements EntitlementApi {
  SupabaseEntitlementApi(this._client);

  final SupabaseClient _client;

  @override
  Future<bool> hasPremium() async {
    final dynamic result = await _client.rpc('has_premium');
    return result == true;
  }

  @override
  Future<PremiumStatus> verify(String jws) async {
    final FunctionResponse response;
    try {
      response = await _client.functions.invoke('verify_purchase', body: {'jws': jws});
    } on FunctionException catch (e, st) {
      final EntitlementFailure failure = _failureFor(e);
      KiteLog.e(
        'iap',
        'verify_purchase ha risposto ${e.status} (${failure.name})',
        error: e,
        stackTrace: st,
      );
      throw EntitlementVerificationException(failure, 'HTTP ${e.status}');
    } on SocketException catch (e, st) {
      KiteLog.w('iap', 'verify_purchase irraggiungibile', error: e, stackTrace: st);
      throw const EntitlementVerificationException(EntitlementFailure.network);
    } on ClientException catch (e, st) {
      KiteLog.w('iap', 'verify_purchase: chiamata interrotta', error: e, stackTrace: st);
      throw const EntitlementVerificationException(EntitlementFailure.network);
    } catch (e, st) {
      KiteLog.e('iap', 'verify_purchase: errore inatteso', error: e, stackTrace: st);
      throw const EntitlementVerificationException(EntitlementFailure.server);
    }

    final dynamic data = response.data;
    if (data is! Map) {
      KiteLog.e('iap', 'verify_purchase: corpo inatteso (${data.runtimeType})');
      throw const EntitlementVerificationException(EntitlementFailure.server);
    }
    final dynamic expiresAt = data['expiresAt'];
    return PremiumStatus(
      active: data['active'] == true,
      productId: data['productId'] is String ? data['productId'] as String : null,
      expiresAt: expiresAt is String ? DateTime.tryParse(expiresAt)?.toLocal() : null,
    );
  }

  /// I codici sono quelli del contratto di E10.12. Il corpo d'errore serve a
  /// distinguere i due 403, che portano a messaggi diversi.
  EntitlementFailure _failureFor(FunctionException e) {
    final dynamic details = e.details;
    final String code = details is Map && details['error'] is String
        ? details['error'] as String
        : '';
    return switch (e.status) {
      401 => EntitlementFailure.authRequired,
      403 when code == 'unknown_product' => EntitlementFailure.unknownProduct,
      403 => EntitlementFailure.invalidTransaction,
      409 => EntitlementFailure.alreadyLinked,
      >= 500 => EntitlementFailure.server,
      _ => EntitlementFailure.server,
    };
  }
}
```

`lib/data/iap/purchase_controller.dart`:

```dart
/// Macchina a stati dell'acquisto e del ripristino. Vive qui e non nel
/// paywall perché lo stream di StoreKit non è legato a una schermata: una
/// transazione approvata da un genitore con "Ask to Buy", o rimasta in sospeso
/// dall'avvio precedente, arriva anche se il paywall è chiuso.
///
/// Due invarianti da non rompere mai:
///
/// 1. **`completePurchase` solo dopo che il server ha concesso l'entitlement,
///    o quando riprovare è inutile.** Finché una transazione non è chiusa,
///    StoreKit la ripropone a ogni avvio: è la nostra rete di sicurezza
///    contro le verifiche perse per rete assente. Chiuderla prima significa
///    un utente che ha pagato e non ha il premium.
/// 2. **Nessuna copy in questo file.** Lo stato espone un `PurchaseFailure`;
///    la frase da mostrare la sceglie la UI (E10.15). Così la stessa
///    condizione può essere raccontata in modo diverso nel paywall e altrove
///    senza duplicare logica.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../../core/kite_log.dart';
import '../remote/supabase_providers.dart';
import 'entitlement_api.dart';
import 'iap_providers.dart';
import 'iap_store.dart';

enum PurchasePhase {
  idle,

  /// Foglio di pagamento aperto.
  buying,

  /// In attesa di approvazione esterna (Ask to Buy, conferma bancaria).
  pending,

  /// Transazione ottenuta, in corso la verifica lato server.
  verifying,

  restoring,
  success,

  /// L'utente ha chiuso il foglio di pagamento: non è un errore.
  cancelled,

  failed,
}

enum PurchaseFailure {
  /// Nessuno store su questa piattaforma, o backend non configurato.
  storeUnavailable,

  /// L'abbonamento è legato a un account Kite: senza login non c'è dove
  /// scriverlo.
  notSignedIn,

  /// StoreKit ha rifiutato o interrotto l'operazione.
  storeError,

  /// Verifica non riuscita per rete: la transazione resta aperta.
  network,

  /// Verifica rifiutata dal server in modo definitivo.
  invalidTransaction,

  /// Lo stesso abbonamento Apple è già di un altro account Kite.
  alreadyLinked,

  /// Errore lato server: la transazione resta aperta.
  server,

  /// Transazione valida ma abbonamento scaduto o rimborsato.
  notActive,

  /// `restorePurchases` non ha restituito alcun abbonamento.
  nothingToRestore,
}

class PurchaseState {
  const PurchaseState({required this.phase, this.failure, this.storeMessage, this.productId});

  final PurchasePhase phase;
  final PurchaseFailure? failure;

  /// Messaggio grezzo di StoreKit, già localizzato da Apple. Mostrato solo
  /// come dettaglio secondario: è testo di sistema, non copy nostra.
  final String? storeMessage;

  final String? productId;

  bool get isBusy =>
      phase == PurchasePhase.buying ||
      phase == PurchasePhase.pending ||
      phase == PurchasePhase.verifying ||
      phase == PurchasePhase.restoring;

  static const PurchaseState idle = PurchaseState(phase: PurchasePhase.idle);
}

final purchaseControllerProvider =
    NotifierProvider<PurchaseController, PurchaseState>(PurchaseController.new);

class PurchaseController extends Notifier<PurchaseState> {
  StreamSubscription<List<PurchaseDetails>>? _subscription;

  /// Completato dalla prima transazione ripristinata, così [restore] sa se
  /// c'era davvero qualcosa da ripristinare invece di indovinarlo.
  Completer<void>? _restoreSignal;

  @override
  PurchaseState build() {
    final IapStore? store = ref.watch(iapStoreProvider);
    if (store != null) {
      _subscription = store.purchaseStream.listen(
        (List<PurchaseDetails> purchases) => unawaited(_handle(purchases)),
        onError: (Object e, StackTrace st) {
          KiteLog.e('iap', 'purchaseStream in errore', error: e, stackTrace: st);
          state = const PurchaseState(
            phase: PurchasePhase.failed,
            failure: PurchaseFailure.storeError,
          );
        },
      );
    }
    ref.onDispose(() {
      unawaited(_subscription?.cancel());
      _subscription = null;
    });
    return PurchaseState.idle;
  }

  /// Torna allo stato neutro dopo che la UI ha mostrato esito o errore.
  void reset() => state = PurchaseState.idle;

  Future<void> buy(ProductDetails product) async {
    final IapStore? store = ref.read(iapStoreProvider);
    if (store == null) {
      state = const PurchaseState(
        phase: PurchasePhase.failed,
        failure: PurchaseFailure.storeUnavailable,
      );
      return;
    }
    if (ref.read(authUserProvider).valueOrNull == null) {
      state = const PurchaseState(
        phase: PurchasePhase.failed,
        failure: PurchaseFailure.notSignedIn,
      );
      return;
    }

    state = PurchaseState(phase: PurchasePhase.buying, productId: product.id);
    try {
      final bool started = await store.buy(product);
      if (!started) {
        KiteLog.w('iap', 'StoreKit non ha aperto il foglio di pagamento per ${product.id}');
        state = PurchaseState(
          phase: PurchasePhase.failed,
          failure: PurchaseFailure.storeError,
          productId: product.id,
        );
      }
    } catch (e, st) {
      KiteLog.e('iap', 'buy(${product.id}) ha sollevato', error: e, stackTrace: st);
      state = PurchaseState(
        phase: PurchasePhase.failed,
        failure: PurchaseFailure.storeError,
        productId: product.id,
      );
    }
  }

  /// Obbligatorio per App Review (guideline 3.1.1): senza questo, chi cambia
  /// iPhone o reinstalla non ha modo di riavere ciò che ha già pagato.
  Future<void> restore() async {
    final IapStore? store = ref.read(iapStoreProvider);
    if (store == null) {
      state = const PurchaseState(
        phase: PurchasePhase.failed,
        failure: PurchaseFailure.storeUnavailable,
      );
      return;
    }
    if (ref.read(authUserProvider).valueOrNull == null) {
      // Il ripristino lega l'abbonamento Apple a un account Kite: senza
      // account non c'è nulla da legare.
      state = const PurchaseState(
        phase: PurchasePhase.failed,
        failure: PurchaseFailure.notSignedIn,
      );
      return;
    }

    final Completer<void> signal = Completer<void>();
    _restoreSignal = signal;
    state = const PurchaseState(phase: PurchasePhase.restoring);
    try {
      await store.restorePurchases();
    } catch (e, st) {
      KiteLog.e('iap', 'restorePurchases ha sollevato', error: e, stackTrace: st);
      _restoreSignal = null;
      state = const PurchaseState(
        phase: PurchasePhase.failed,
        failure: PurchaseFailure.storeError,
      );
      return;
    }

    // `restorePurchases` ritorna appena StoreKit ha accettato la richiesta:
    // le transazioni arrivano dopo, sullo stream. Aspettiamo una finestra
    // limitata e poi diciamo la verità — mai un "ripristinato!" senza che
    // nulla sia stato ripristinato.
    await signal.future.timeout(ref.read(iapRestoreWindowProvider), onTimeout: () {});
    _restoreSignal = null;
    if (!signal.isCompleted && state.phase == PurchasePhase.restoring) {
      state = const PurchaseState(
        phase: PurchasePhase.failed,
        failure: PurchaseFailure.nothingToRestore,
      );
    }
  }

  Future<void> _handle(List<PurchaseDetails> purchases) async {
    for (final PurchaseDetails purchase in purchases) {
      await switch (purchase.status) {
        PurchaseStatus.pending => _onPending(purchase),
        PurchaseStatus.canceled => _onCancelled(purchase),
        PurchaseStatus.error => _onStoreError(purchase),
        PurchaseStatus.purchased || PurchaseStatus.restored => _verify(purchase),
      };
    }
  }

  Future<void> _onPending(PurchaseDetails purchase) async {
    state = PurchaseState(phase: PurchasePhase.pending, productId: purchase.productID);
  }

  Future<void> _onCancelled(PurchaseDetails purchase) async {
    state = PurchaseState(phase: PurchasePhase.cancelled, productId: purchase.productID);
    await _finish(purchase);
  }

  Future<void> _onStoreError(PurchaseDetails purchase) async {
    final IAPError? error = purchase.error;
    KiteLog.w('iap', 'transazione in errore: ${error?.code} ${error?.message}');
    state = PurchaseState(
      phase: PurchasePhase.failed,
      failure: PurchaseFailure.storeError,
      storeMessage: error?.message,
      productId: purchase.productID,
    );
    // Una transazione in errore va comunque chiusa, altrimenti StoreKit la
    // ripropone a ogni avvio e l'utente vede lo stesso errore per sempre.
    await _finish(purchase);
  }

  Future<void> _verify(PurchaseDetails purchase) async {
    final EntitlementApi? api = ref.read(entitlementApiProvider);
    if (api == null) {
      // Backend non configurato: non chiudiamo la transazione, così quando
      // l'app avrà di nuovo un backend la ritroverà.
      KiteLog.e('iap', 'transazione da verificare ma nessun backend configurato');
      state = PurchaseState(
        phase: PurchasePhase.failed,
        failure: PurchaseFailure.storeUnavailable,
        productId: purchase.productID,
      );
      _signalRestore();
      return;
    }

    state = PurchaseState(phase: PurchasePhase.verifying, productId: purchase.productID);
    try {
      final PremiumStatus status = await api.verify(purchase.verificationData.serverVerificationData);
      await _finish(purchase);
      ref.invalidate(premiumEntitlementProvider);
      state = status.active
          ? PurchaseState(phase: PurchasePhase.success, productId: purchase.productID)
          : PurchaseState(
              phase: PurchasePhase.failed,
              failure: PurchaseFailure.notActive,
              productId: purchase.productID,
            );
    } on EntitlementVerificationException catch (e, st) {
      KiteLog.w('iap', 'verifica rifiutata (${e.failure.name})', error: e, stackTrace: st);
      final PurchaseFailure failure = switch (e.failure) {
        EntitlementFailure.authRequired => PurchaseFailure.notSignedIn,
        EntitlementFailure.invalidTransaction ||
        EntitlementFailure.unknownProduct => PurchaseFailure.invalidTransaction,
        EntitlementFailure.alreadyLinked => PurchaseFailure.alreadyLinked,
        EntitlementFailure.network => PurchaseFailure.network,
        EntitlementFailure.server => PurchaseFailure.server,
      };
      // Definitivo → chiudiamo (riproporla darebbe lo stesso esito per
      // sempre). Temporaneo → la lasciamo aperta: StoreKit la riproporrà al
      // prossimo avvio e allora l'entitlement verrà concesso.
      const Set<PurchaseFailure> permanent = {
        PurchaseFailure.invalidTransaction,
        PurchaseFailure.alreadyLinked,
      };
      if (permanent.contains(failure)) {
        await _finish(purchase);
      }
      state = PurchaseState(
        phase: PurchasePhase.failed,
        failure: failure,
        productId: purchase.productID,
      );
    } catch (e, st) {
      KiteLog.e('iap', 'verifica fallita in modo inatteso', error: e, stackTrace: st);
      state = PurchaseState(
        phase: PurchasePhase.failed,
        failure: PurchaseFailure.server,
        productId: purchase.productID,
      );
    }
    _signalRestore();
  }

  void _signalRestore() {
    final Completer<void>? signal = _restoreSignal;
    if (signal != null && !signal.isCompleted) signal.complete();
  }

  Future<void> _finish(PurchaseDetails purchase) async {
    if (!purchase.pendingCompletePurchase) return;
    final IapStore? store = ref.read(iapStoreProvider);
    if (store == null) return;
    try {
      await store.completePurchase(purchase);
    } catch (e, st) {
      // Non rialziamo: l'entitlement è già stato concesso, e una transazione
      // non chiusa verrà semplicemente riproposta (e riverificata, il che è
      // idempotente lato server). Ma va vista nei log.
      KiteLog.e('iap', 'completePurchase fallita', error: e, stackTrace: st);
    }
  }
}
```

`lib/data/iap/iap_providers.dart` — in coda al file creato da E10.10 (dopo `iapCatalogProvider`), aggiungendo in testa l'import `import '../remote/supabase_providers.dart';` e `import 'entitlement_api.dart';`:

```dart
/// `null` quando il backend non è configurato (stesso contratto offline-first
/// di `syncApiProvider`/`authRepositoryProvider`): senza Supabase non
/// esiste alcun entitlement da leggere né da scrivere.
final entitlementApiProvider = Provider<EntitlementApi?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  return client == null ? null : SupabaseEntitlementApi(client);
});

/// Il gate premium di tutta la fase 3 (Coach E10.4, trend E10.5, spot
/// intelligence E10.6, alert vento E10.8).
///
/// La fonte è `public.has_premium()`: la verità sta sul server, dove
/// scrivono `verify_purchase` (E10.12) e le notifiche Apple (E10.13). Il
/// client non ha nessun modo di dirsi premium da solo.
///
/// `false` — non un errore — per l'utente sloggato, senza backend e quando la
/// chiamata fallisce: il premium è un di più, la sua indisponibilità non deve
/// mai far esplodere una schermata. Ogni fallimento resta però nei log, così
/// un backend rotto non passa inosservato.
final premiumEntitlementProvider = FutureProvider<bool>((ref) async {
  final EntitlementApi? api = ref.watch(entitlementApiProvider);
  final User? user = ref.watch(authUserProvider).valueOrNull;
  if (api == null || user == null) return false;
  try {
    return await api.hasPremium();
  } catch (e, st) {
    KiteLog.w(
      'iap',
      'has_premium() non raggiungibile: premium considerato assente',
      error: e,
      stackTrace: st,
    );
    return false;
  }
});

/// Quanto `PurchaseController.restore` aspetta le transazioni sullo stream
/// prima di dire che non c'era nulla da ripristinare. È un provider e non una
/// costante perché i test lo azzerano: nessun test deve attendere secondi
/// reali. Sei secondi coprono con margine la latenza di StoreKit anche in
/// rete lenta.
final iapRestoreWindowProvider = Provider<Duration>((ref) => const Duration(seconds: 6));
```

L'import di `supabase_flutter` in `iap_providers.dart` serve per `SupabaseClient` e `User`: `import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient, User;`.

- [ ] **Step 4: Esegui e verifica che passi**

```bash
flutter test test/data/purchase_controller_test.dart
flutter analyze
flutter test
```

Atteso: 16 test verdi nel file nuovo; `flutter analyze` 0 issue; l'intera suite verde. Verifica manuale sul simulatore (facoltativa, richiede E10.15 per avere un bottone da premere): con `ios/Kite.storekit` collegato allo scheme (E10.10), un acquisto sandbox porta lo stato a `PurchasePhase.success` e `premiumEntitlementProvider` a `true`; disattivando la rete a metà, lo stato diventa `PurchaseFailure.network` e alla riapertura dell'app StoreKit ripropone la stessa transazione, che stavolta viene verificata.

- [ ] **Step 5: Commit**

```bash
git add lib/data/iap/entitlement_api.dart lib/data/iap/purchase_controller.dart \
        lib/data/iap/iap_providers.dart test/support/fake_entitlement_api.dart \
        test/data/purchase_controller_test.dart
git commit -m "$(cat <<'EOF'
feat(iap): acquisto, ripristino e premiumEntitlementProvider

PurchaseController copre lo stream StoreKit per intero: acquisto, pending
(Ask to Buy), annullamento, errore, ripristino acquisti. Ogni transazione
viene inoltrata a verify_purchase e chiusa con completePurchase solo dopo che
il server ha concesso l'entitlement, o quando riprovare e' inutile: un
fallimento di rete lascia la transazione aperta perche' StoreKit la riproponga.
premiumEntitlementProvider legge has_premium() ed e' il gate che consumano
Coach, trend, spot intelligence e alert vento.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task E10.15: paywall reale — prezzi dallo store, ripristino acquisti, link legali, niente ANTEPRIMA

**Chiude:** N128
**Files:**
- Modify: `lib/ui/screens/paywall/paywall_screen.dart:1-545` (riscrittura completa del file)
- Modify: `lib/data/mock/mock_data.dart:541-634` (blocco `── 10.1 Profile / 11.1 Paywall — subscription ──` eliminato per intero: `SubscriptionStatus`, `mockSubscriptionStatus`, `PaywallBenefit`, `mockPaywallBenefits`, `PaywallPricing`, `mockPaywallPricing`, `mockPaywallFreeFeatures` — sono gli stessi identificatori che E5.1 aveva reso onesti in attesa di questo task)
- Modify: `lib/data/mock/mock_providers.dart:94-110` (blocco omonimo eliminato per intero: `subscriptionStatusProvider`, `paywallBenefitsProvider`, `paywallPricingProvider`, `paywallFreeFeaturesProvider`)
- Modify: `lib/ui/screens/profile/profile_screen.dart:5-13` (doc di libreria), `:64` (import `mock_providers.dart` rimosso; resta quello di `mock_data.dart`, usato dai mock spot alle righe 112-113), `:165-167` (`ref.watch(subscriptionStatusProvider)` rimosso), `:205-207` (banner `PreviewBanner` + costante `kProfileBillingPreviewText` introdotti da E5.1 rimossi), `:954-1022` (`_SubscriptionCard` da `StatelessWidget` a `ConsumerWidget` su `premiumEntitlementProvider`)
- Modify: `test/ui/profile_paywall_test.dart:328-334` (asserzioni della card abbonamento), `:614-711` (gruppo `PaywallScreen` eliminato: si sposta nel file nuovo)
- Modify: `test/data/mock_providers_test.dart:37-49` (i due test su `subscriptionStatusProvider`/`paywallPricingProvider` eliminati — i provider non esistono più)
- Test: `test/ui/paywall_test.dart` (nuovo)
**Interfaces:**
- Consumes: da **E10.10** `IapCatalog` (`ProductDetails? get monthly`, `? get yearly`, `ProductDetails? byId(String)`, `bool get isComplete`), `KiteProducts.monthlyId/yearlyId`, `StoreUnavailableException(StoreUnavailableReason reason, [String? detail])`, `StoreUnavailableReason.{unsupportedPlatform,storeDisabled,productsMissing}`, `iapStoreProvider`, `iapCatalogProvider` (`FutureProvider<IapCatalog>`), e in test `FakeIapStore`, `fakeMonthly()`, `fakeYearly()`. Da **E10.14** `premiumEntitlementProvider` (`FutureProvider<bool>`), `purchaseControllerProvider` (`NotifierProvider<PurchaseController, PurchaseState>`), `PurchaseState`/`PurchasePhase`/`PurchaseFailure`, `PurchaseController.buy(ProductDetails)`, `.restore()`, `.reset()`, `entitlementApiProvider`, `iapRestoreWindowProvider`, e in test `FakeEntitlementApi`. Da **E9.1** `LegalUrls.terms`, `LegalUrls.privacy`, `LegalUrls.supportEmail`, `LegalUrls.published`; da **E9.5** `typedef UrlOpener = Future<bool> Function(Uri url)` e `final urlOpenerProvider = Provider<UrlOpener>` (`lib/ui/foundation/widgets/legal_links.dart`). Da **E5.1**: i mock resi onesti (`mockPaywallPricing` 4,99/34,99/−42%, `mockPaywallFreeFeatures` senza GPX, benefit allineati alla spec §9, CTA `Go Pro` senza promessa di trial, `mockSubscriptionStatus.isActive == false` dietro `PreviewBanner`) — **questo task li sostituisce con i dati reali dello store e cancella i provider mock**: la copy dei benefici e della fascia gratuita, che è testo e non dato, si trasferisce in costanti dentro `paywall_screen.dart`; i prezzi non si trasferiscono affatto, arrivano da `ProductDetails.price`. Inoltre `ensureSignedIn(BuildContext, WidgetRef)` (`lib/ui/foundation/widgets/login_sheet.dart:38`), `KitePrimaryButton`/`KiteOutlineButton` (`lib/ui/foundation/widgets/kite_buttons.dart:26,69`), `PreviewBanner` (non più usato qui), `MonoLabel`, `KiteIcon.coach/.trends/.wind/.jump/.close`, `KiteRoutes.profile` (`lib/ui/shell/router.dart:44`), `KiteLog.w` (E0.7).
- Produces: `int? yearlySavingPct(IapCatalog catalog)` (pubblica in `paywall_screen.dart`, testata direttamente); key di widget `paywall-monthly-card`, `paywall-yearly-card`, `paywall-cta`, `paywall-restore`, `paywall-terms`, `paywall-privacy`, `paywall-store-error`, `paywall-status`, `paywall-active-banner`, `paywall-manage`; `PaywallScreen` resta con lo stesso nome e costruttore (`router.dart:165-167` non cambia). `_SubscriptionCard` del Profilo diventa `ConsumerWidget` e mostra `ACTIVE`/`NOT ACTIVE`/`—` letti da `premiumEntitlementProvider`.
**Prerequisito [UTENTE]:** in App Store Connect: (a) firmare l'accordo **Paid Applications** (*Business → Agreements*), senza il quale StoreKit non restituisce alcun prodotto e il paywall mostrerà per sempre "prezzi non disponibili"; (b) creare il gruppo di abbonamento `kite_pro` e i due prodotti auto-renewable `com.enzocorsiero.kite.pro.monthly` (4,99 €, 1 mese) e `com.enzocorsiero.kite.pro.yearly` (34,99 €, 1 anno) con nome, descrizione e screenshot di revisione, **senza alcuna introductory offer** (nessun trial è promesso da nessuna parte nella UI); (c) creare un *Sandbox Apple Account* (*Users and Access → Sandbox*) e usarlo in *Impostazioni → App Store → Account sandbox* sul device di prova. Nulla di questo serve per compilare o far passare i test: sul simulatore i prezzi arrivano da `ios/Kite.storekit` (E10.10).

- [ ] **Step 1: Scrivi il test che fallisce**

Crea `test/ui/paywall_test.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:kite/config/legal_urls.dart';
import 'package:kite/data/iap/iap_providers.dart';
import 'package:kite/data/iap/iap_store.dart';
import 'package:kite/data/iap/purchase_controller.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/foundation/widgets/legal_links.dart';
import 'package:kite/ui/screens/paywall/paywall_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show User;

import '../support/fake_entitlement_api.dart';
import '../support/fake_iap_store.dart';

User _fakeUser(String id) => User(
  id: id,
  appMetadata: const {},
  userMetadata: const {},
  aud: 'authenticated',
  createdAt: '2026-08-04T00:00:00.000Z',
);

/// Registra gli URL aperti dal paywall invece di lanciarli davvero: nessun
/// canale di piattaforma in un widget test (stesso seam di E9.5).
class _RecordingOpener {
  final List<Uri> opened = <Uri>[];

  Future<bool> call(Uri url) async {
    opened.add(url);
    return true;
  }
}

/// La superficie di default 800×600 non basta al paywall (banner + griglia
/// 2×2 + footer): stessa tecnica di `_useTallSurface` in
/// `test/ui/profile_paywall_test.dart:247`.
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(402, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  group('yearlySavingPct — lo sconto si calcola dai prezzi dello store', () {
    test('4,99 €/mese vs 34,99 €/anno → 42%', () {
      final IapCatalog catalog = IapCatalog(
        products: <ProductDetails>[fakeMonthly(), fakeYearly()],
        notFoundIds: const <String>{},
      );
      expect(yearlySavingPct(catalog), 42);
    });

    test('catalogo incompleto → null (nessuno sconto inventato)', () {
      final IapCatalog catalog = IapCatalog(
        products: <ProductDetails>[fakeMonthly()],
        notFoundIds: <String>{KiteProducts.yearlyId},
      );
      expect(yearlySavingPct(catalog), isNull);
    });

    test('valute diverse → null (il confronto non avrebbe senso)', () {
      final ProductDetails yearlyUsd = ProductDetails(
        id: KiteProducts.yearlyId,
        title: 'Kite Pro yearly',
        description: 'AI coach, deep trends, spot intelligence, GPX export.',
        price: r'$39.99',
        rawPrice: 39.99,
        currencyCode: 'USD',
        currencySymbol: r'$',
      );
      final IapCatalog catalog = IapCatalog(
        products: <ProductDetails>[fakeMonthly(), yearlyUsd],
        notFoundIds: const <String>{},
      );
      expect(yearlySavingPct(catalog), isNull);
    });
  });

  group('PaywallScreen (ui-spec §3 11.1, N128)', () {
    late FakeIapStore store;
    late FakeEntitlementApi api;
    late _RecordingOpener opener;

    setUp(() {
      store = FakeIapStore();
      api = FakeEntitlementApi();
      opener = _RecordingOpener();
    });

    tearDown(() => store.dispose());

    Widget wrap({User? user, List<Override> extra = const []}) {
      return ProviderScope(
        overrides: [
          iapStoreProvider.overrideWithValue(store),
          entitlementApiProvider.overrideWithValue(api),
          authUserProvider.overrideWith((ref) => Stream<User?>.value(user ?? _fakeUser('u1'))),
          iapRestoreWindowProvider.overrideWithValue(Duration.zero),
          urlOpenerProvider.overrideWithValue(opener.call),
          ...extra,
        ],
        child: MaterialApp(theme: kiteDarkTheme, home: const PaywallScreen()),
      );
    }

    testWidgets('i prezzi arrivano dallo store, non dal codice', (tester) async {
      _useTallSurface(tester);
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();

      // Formattati e localizzati da StoreKit (`ProductDetails.price`).
      expect(find.text('4,99 €'), findsOneWidget);
      expect(find.text('34,99 €'), findsOneWidget);
      // Il vecchio listino mock non esiste più da nessuna parte.
      expect(find.text('39 €'), findsNothing);
      expect(find.textContaining('−42%'), findsOneWidget);

      // Il banner ANTEPRIMA se ne va con il mock.
      expect(find.textContaining('ANTEPRIMA'), findsNothing);
      // Nessuna promessa di trial: nessuna introductory offer è configurata.
      expect(find.textContaining('FREE FOR'), findsNothing);
      expect(find.textContaining('TRIAL'), findsNothing);
      // La riga che prometteva una gestione inesistente dentro l'app.
      expect(find.textContaining('Cancel in two taps'), findsNothing);
      // Obbligo App Review 3.1.2: durata e rinnovo dichiarati.
      expect(find.textContaining('Auto-renewing subscription'), findsOneWidget);
    });

    testWidgets('il CTA compra il piano selezionato (annuale di default)', (tester) async {
      _useTallSurface(tester);
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('paywall-cta')));
      await tester.pumpAndSettle();

      expect(store.boughtProductIds, [KiteProducts.yearlyId]);
    });

    testWidgets('selezionando il mensile il CTA compra il mensile', (tester) async {
      _useTallSurface(tester);
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('paywall-monthly-card')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('paywall-cta')));
      await tester.pumpAndSettle();

      expect(store.boughtProductIds, [KiteProducts.monthlyId]);
    });

    testWidgets('"Restore purchases" esiste e chiama davvero lo store (App Review 3.1.1)', (
      tester,
    ) async {
      _useTallSurface(tester);
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('paywall-restore')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('paywall-restore')));
      await tester.pumpAndSettle();

      expect(store.restoreCalls, 1);
      // Niente da ripristinare: lo si dice, non si finge un successo.
      expect(
        find.text('No purchase to restore on this Apple ID.'),
        findsOneWidget,
      );
    });

    testWidgets('Termini e Privacy aprono gli URL di LegalUrls', (tester) async {
      _useTallSurface(tester);
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('paywall-terms')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('paywall-privacy')));
      await tester.pumpAndSettle();

      expect(opener.opened, [LegalUrls.terms, LegalUrls.privacy]);
    });

    testWidgets('store senza prodotti: messaggio onesto, nessun prezzo, nessun CTA', (
      tester,
    ) async {
      store.products = <ProductDetails>[fakeMonthly()];
      store.notFoundIds = <String>{KiteProducts.yearlyId};
      _useTallSurface(tester);
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('paywall-store-error')), findsOneWidget);
      expect(
        find.text('Prices are not available right now. Try again in a moment.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('paywall-cta')), findsNothing);
      expect(find.text('4,99 €'), findsNothing);
      expect(find.text('34,99 €'), findsNothing);
      // La fascia "gratis per sempre" resta: è vera anche senza store.
      expect(find.text('Tracking stays free. Forever.'), findsOneWidget);
    });

    testWidgets('con abbonamento attivo il paywall dice cosa hai, non cosa comprare', (
      tester,
    ) async {
      api.premium = true;
      _useTallSurface(tester);
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('paywall-active-banner')), findsOneWidget);
      expect(find.text('You’re on Kite Pro.'), findsOneWidget);
      expect(find.byKey(const ValueKey('paywall-cta')), findsNothing);
      expect(find.byKey(const ValueKey('paywall-restore')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('paywall-manage')));
      await tester.pumpAndSettle();
      expect(opener.opened.single.toString(), 'https://apps.apple.com/account/subscriptions');
    });

    testWidgets('acquisto verificato: il footer lo dice', (tester) async {
      _useTallSurface(tester);
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();

      store.controller.add([fakePurchase()]);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('paywall-status')), findsOneWidget);
      expect(find.text('You’re on Kite Pro.'), findsOneWidget);
    });

    testWidgets('errore di rete durante la verifica: lo stato lo dice', (tester) async {
      api.verifyError =
          const EntitlementVerificationException(EntitlementFailure.network);
      _useTallSurface(tester);
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();

      store.controller.add([fakePurchase()]);
      await tester.pumpAndSettle();

      expect(
        find.text(
          'No connection. Nothing is lost: we finish the purchase as soon as you are back online.',
        ),
        findsOneWidget,
      );
    });
  });
}
```

Aggiungi in testa a `test/ui/paywall_test.dart` l'import usato dagli ultimi due test:

```dart
import 'package:kite/data/iap/entitlement_api.dart';
```

In `test/ui/profile_paywall_test.dart` sostituisci le righe 328-334 (asserzioni della card abbonamento, nella forma lasciata da E5.1) con:

```dart
        // Subscription card — stato reale (E10.15): `premiumEntitlementProvider`
        // senza backend configurato risolve a `false`, quindi NOT ACTIVE.
        // Mai una data di rinnovo o un prezzo: quelli li conosce solo lo store.
        expect(
          find.byKey(const ValueKey('profile-subscription-card')),
          findsOneWidget,
        );
        expect(find.text('Kite Pro'), findsOneWidget);
        expect(find.text('NOT ACTIVE'), findsOneWidget);
        expect(find.textContaining('RENEWS'), findsNothing);
        expect(find.textContaining('€/YR'), findsNothing);
        expect(find.textContaining('ANTEPRIMA'), findsNothing);
```

ed elimina per intero il gruppo `group('PaywallScreen (ui-spec §3 11.1)', () { … });` (righe 614-711 nel file attuale): quei tre test sono sostituiti da `test/ui/paywall_test.dart`. Il test `subscription card navigates to the Paywall` (riga 383) resta invariato: `Tracking stays free. Forever.` continua a comparire anche senza store.

In `test/data/mock_providers_test.dart` elimina i due test alle righe 37-49 (`subscriptionStatusProvider matches the Kite Pro sample` e `paywallPricingProvider matches the sample`, nella forma lasciata da E5.1): quei provider non esistono più.

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
flutter test test/ui/paywall_test.dart test/ui/profile_paywall_test.dart test/data/mock_providers_test.dart
```

Atteso: `test/ui/paywall_test.dart` fallisce in compilazione con `Error: Undefined name 'yearlySavingPct'` (la funzione non esiste ancora in `paywall_screen.dart`); definita a mano una versione vuota, i test falliscono su `Found 0 widgets with key [<'paywall-cta'>]` e su `Expected: exactly one matching candidate … Actual: Found 0 widgets with text "34,99 €"` (il paywall legge ancora `paywallPricingProvider`). `profile_paywall_test.dart` fallisce su `Found 0 widgets with text "NOT ACTIVE"`.

- [ ] **Step 3: Implementazione minima**

`lib/data/mock/mock_data.dart` — elimina l'intero blocco da `// ── 10.1 Profile / 11.1 Paywall — subscription ──` (riga 541) fino a fine file (riga 634). Il resto del file (spot, feed, leaderboard) resta.

`lib/data/mock/mock_providers.dart` — elimina l'intero blocco da `// ── 10.1 Profile / 11.1 Paywall ──` (riga 94) fino a fine file (riga 110).

`lib/ui/screens/paywall/paywall_screen.dart` — file riscritto per intero:

```dart
/// S11 Paywall (ui-spec §3 11.1). Il nome della classe è congelato:
/// `router.dart` lo monta sulla route `/paywall` come `MaterialPage`
/// fullscreen-dialog, raggiunta dalla card abbonamento del Profilo.
///
/// **Non è più un mock (N128).** Ogni cifra su questa schermata viene da
/// StoreKit: `ProductDetails.price` è già formattato e localizzato da Apple
/// per lo storefront dell'utente, quindi non esiste alcuna costante di
/// prezzo nel codice — 4,99 €/mese e 34,99 €/anno sono valori configurati in
/// App Store Connect, non qui. Anche lo sconto dell'annuale è calcolato dai
/// due `rawPrice` ([yearlySavingPct]) invece di essere scritto a mano. Se il
/// catalogo non arriva, questa schermata mostra il perché e **nessun prezzo**:
/// mai una cifra di ripiego.
///
/// Cosa serve ad App Review, e sta qui perché senza rifiuterebbero la build:
/// acquisto reale (3.1.1), **ripristino acquisti** (3.1.1: chi cambia iPhone
/// deve riavere ciò che ha pagato), durata e rinnovo dichiarati, link a
/// Termini e Privacy (3.1.2). Nessuna promessa di trial: non esiste alcuna
/// introductory offer configurata.
///
/// La copy dei benefici e della fascia gratuita vive qui sotto come costante:
/// è testo, non dato, e non ha più senso che stia in `data/mock/` — quel
/// blocco è stato cancellato con questo task.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../../../config/legal_urls.dart';
import '../../../core/kite_log.dart';
import '../../../data/iap/iap_providers.dart';
import '../../../data/iap/iap_store.dart';
import '../../../data/iap/purchase_controller.dart';
import '../../foundation/icons.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/legal_links.dart';
import '../../foundation/widgets/login_sheet.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../shell/router.dart';

/// Pagina di gestione degli abbonamenti dell'App Store. È l'unico posto in
/// cui Apple consente di disdire: dirlo apertamente è più onesto della vecchia
/// riga "Cancel in two taps, in this app.", che prometteva una gestione che
/// non è mai esistita (N128).
final Uri _kManageSubscriptions = Uri.parse('https://apps.apple.com/account/subscriptions');

/// Ciò che resta gratis per sempre (spec §3/§9). GPX export NON è qui: è un
/// beneficio Pro.
const List<String> _kFreeFeatures = <String>[
  'Jumps',
  'Height',
  'Airtime',
  'Foil time',
  'Speed',
  'Full history',
];

class _Benefit {
  const _Benefit(this.title, this.body);

  final String title;
  final String body;
}

/// Griglia 2×2, allineata a spec §9 (coach, trend, spot intelligence, GPX).
const List<_Benefit> _kBenefits = <_Benefit>[
  _Benefit('AI Coach', 'Patterns and progression pulled from your own sessions.'),
  _Benefit('Deep trends', 'Season-long charts beyond the free 30-day window.'),
  _Benefit(
    'Spot intelligence',
    'Best periods at your spots, from your history and the community.',
  ),
  _Benefit('GPX export', 'Take any track with you, in the format every tool reads.'),
];

/// Sconto dell'annuale rispetto a dodici mensilità, **calcolato dai prezzi
/// dello store**. Se domani il listino cambia in App Store Connect, o l'utente
/// è su un altro storefront, la percentuale segue da sola. `null` quando non è
/// calcolabile (un piano manca, valute diverse, prezzi non positivi): in quel
/// caso l'etichetta non mostra sconto, mai uno inventato.
int? yearlySavingPct(IapCatalog catalog) {
  final ProductDetails? monthly = catalog.monthly;
  final ProductDetails? yearly = catalog.yearly;
  if (monthly == null || yearly == null) return null;
  if (monthly.currencyCode != yearly.currencyCode) return null;
  final double twelveMonths = monthly.rawPrice * 12;
  if (twelveMonths <= 0 || yearly.rawPrice <= 0) return null;
  final double saving = (twelveMonths - yearly.rawPrice) / twelveMonths * 100;
  if (saving <= 0) return null;
  return saving.round();
}

void _goBack(BuildContext context) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(KiteRoutes.profile);
  }
}

/// Perché non ci sono prezzi. Nessuno di questi rami produce una cifra.
String _storeErrorMessage(Object error) {
  if (error is StoreUnavailableException) {
    return switch (error.reason) {
      StoreUnavailableReason.unsupportedPlatform =>
        'In-app purchases are not available on this device.',
      StoreUnavailableReason.storeDisabled =>
        'In-app purchases are turned off on this device. Check Screen Time restrictions, then try again.',
      StoreUnavailableReason.productsMissing =>
        'Prices are not available right now. Try again in a moment.',
    };
  }
  return 'Prices are not available right now. Try again in a moment.';
}

/// La copy dei fallimenti vive qui e non nel controller (E10.14): il
/// controller espone una condizione, la schermata sceglie come raccontarla.
String _failureMessage(PurchaseState state) {
  final String base = switch (state.failure) {
    PurchaseFailure.storeUnavailable => 'The App Store is not available on this device.',
    PurchaseFailure.notSignedIn =>
      'Sign in first: your subscription is tied to your Kite account.',
    PurchaseFailure.storeError => 'The App Store could not complete the purchase.',
    PurchaseFailure.network =>
      'No connection. Nothing is lost: we finish the purchase as soon as you are back online.',
    PurchaseFailure.invalidTransaction => 'We could not confirm this purchase with Apple.',
    PurchaseFailure.alreadyLinked =>
      'This subscription is already linked to another Kite account.',
    PurchaseFailure.server =>
      'We could not reach Kite. The purchase will be confirmed automatically.',
    PurchaseFailure.notActive => 'That subscription is no longer active.',
    PurchaseFailure.nothingToRestore => 'No purchase to restore on this Apple ID.',
    null => 'Something went wrong.',
  };
  final String? store = state.storeMessage;
  return store == null || store.isEmpty ? base : '$base $store';
}

/// `null` quando non c'è niente da dire (idle, o annullato dall'utente:
/// chiudere il foglio di pagamento non è un errore e non merita un messaggio).
String? _statusMessage(PurchaseState state) => switch (state.phase) {
  PurchasePhase.idle || PurchasePhase.cancelled => null,
  PurchasePhase.buying => 'Opening the App Store…',
  PurchasePhase.pending => 'Waiting for approval. Nothing has been charged yet.',
  PurchasePhase.verifying => 'Confirming your purchase…',
  PurchasePhase.restoring => 'Looking for previous purchases…',
  PurchasePhase.success => 'You’re on Kite Pro.',
  PurchasePhase.failed => _failureMessage(state),
};

final class PaywallScreen extends ConsumerStatefulWidget {
  const PaywallScreen({super.key});

  @override
  ConsumerState<PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends ConsumerState<PaywallScreen> {
  /// Annuale preselezionato: è il piano consigliato (ui-spec §3 11.1).
  String _selectedId = KiteProducts.yearlyId;

  Future<void> _goPro(IapCatalog catalog) async {
    final ProductDetails? product = catalog.byId(_selectedId);
    if (product == null) return;
    // L'abbonamento vive su un account Kite (E10.11): senza login non c'è
    // dove scriverlo, e un ripristino su un altro iPhone non troverebbe nulla.
    if (!await ensureSignedIn(context, ref)) return;
    if (!mounted) return;
    await ref.read(purchaseControllerProvider.notifier).buy(product);
  }

  Future<void> _restore() async {
    if (!await ensureSignedIn(context, ref)) return;
    if (!mounted) return;
    await ref.read(purchaseControllerProvider.notifier).restore();
  }

  Future<void> _open(Uri url) async {
    bool ok = false;
    try {
      ok = await ref.read(urlOpenerProvider)(url);
    } catch (e, st) {
      KiteLog.w('paywall', 'apertura di $url non riuscita', error: e, stackTrace: st);
    }
    if (ok || !mounted) return;
    // Mai un tap che non fa niente: se il browser non si apre, l'indirizzo
    // resta almeno copiabile.
    final KiteColors colors = context.kiteColors;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(url.toString(), style: KiteText.note(color: colors.textPrimary)),
          backgroundColor: colors.bgRaised,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    final AsyncValue<IapCatalog> catalog = ref.watch(iapCatalogProvider);
    final bool premium = ref.watch(premiumEntitlementProvider).valueOrNull ?? false;
    final PurchaseState purchase = ref.watch(purchaseControllerProvider);

    return Scaffold(
      backgroundColor: colors.bgInk,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(KiteSpacing.s5, KiteSpacing.s1, KiteSpacing.s5, 0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [_CloseButton(colors: colors, onTap: () => _goBack(context))],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  KiteSpacing.s5,
                  KiteSpacing.s2,
                  KiteSpacing.s5,
                  KiteSpacing.s4,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _FreeBanner(colors: colors, features: _kFreeFeatures),
                    const SizedBox(height: 22),
                    Text(
                      "Pro is for riders who want the why, not just the what.",
                      style: TextStyle(
                        fontFamily: 'Archivo',
                        fontWeight: FontWeight.w700,
                        fontSize: 27,
                        height: 1.14,
                        letterSpacing: -0.03 * 27,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      "Four things raw numbers can't give you.",
                      style: TextStyle(
                        fontFamily: 'Archivo',
                        fontWeight: FontWeight.w400,
                        fontSize: 12.5,
                        height: 1.55,
                        color: colors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 18),
                    _BenefitGrid(colors: colors, benefits: _kBenefits),
                  ],
                ),
              ),
            ),
            _Footer(
              colors: colors,
              catalog: catalog,
              premium: premium,
              purchase: purchase,
              selectedId: _selectedId,
              onSelect: (String id) => setState(() => _selectedId = id),
              onGoPro: _goPro,
              onRestore: _restore,
              onOpen: _open,
            ),
          ],
        ),
      ),
    );
  }
}

// ── Close button ─────────────────────────────────────────────────────────

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.colors, required this.onTap});

  final KiteColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Close',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border.all(color: colors.hairlineStrong),
                borderRadius: BorderRadius.circular(4),
              ),
              child: KiteIcon.close(color: colors.textSecondary, size: 15),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Free-tier reassurance banner ────────────────────────────────────────

/// Minuscolizza l'iniziale per l'uso a metà frase, lasciando stare gli
/// acronimi (`GPX export` resta tale, non diventa `gPX export`).
bool _looksLikeAcronymStart(String s) {
  if (s.length < 2) return false;
  bool isUpper(String ch) => ch.toUpperCase() == ch && ch.toLowerCase() != ch;
  return isUpper(s[0]) && isUpper(s[1]);
}

String _sentenceCaseFeature(String feature) {
  if (feature.isEmpty || _looksLikeAcronymStart(feature)) return feature;
  return feature[0].toLowerCase() + feature.substring(1);
}

String _freeFeaturesSentence(List<String> features) {
  if (features.isEmpty) return '';
  final String first = features.first;
  final String rest = features.skip(1).map(_sentenceCaseFeature).join(', ');
  return rest.isEmpty ? '$first.' : '$first, $rest.';
}

class _FreeBanner extends StatelessWidget {
  const _FreeBanner({required this.colors, required this.features});

  final KiteColors colors;
  final List<String> features;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: colors.ok.withValues(alpha: 0.07),
        border: Border.all(color: colors.ok.withValues(alpha: 0.45)),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '✓',
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontWeight: FontWeight.w600,
              fontSize: 13,
              color: colors.ok,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Tracking stays free. Forever.',
                  style: TextStyle(
                    fontFamily: 'Archivo',
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                    height: 1.3,
                    color: colors.ok,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  '${_freeFeaturesSentence(features)} No trial, no limits, no card.',
                  style: TextStyle(
                    fontFamily: 'Archivo',
                    fontWeight: FontWeight.w400,
                    fontSize: 12,
                    height: 1.5,
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── 2×2 benefit grid ────────────────────────────────────────────────────

class _BenefitVisual {
  const _BenefitVisual(this.icon, this.borderColor);

  final Widget icon;
  final Color borderColor;
}

/// Amber resta riservato al solo CTA (ui-spec §1.3 "one signal"): le icone dei
/// benefici sono violet (Coach) o cyan.
_BenefitVisual _benefitVisual(String title, KiteColors colors) {
  switch (title) {
    case 'AI Coach':
      return _BenefitVisual(
        KiteIcon.coach(color: colors.coach, size: 19),
        colors.coach.withValues(alpha: 0.35),
      );
    case 'Deep trends':
      return _BenefitVisual(KiteIcon.trends(color: colors.measure, size: 19), colors.hairline);
    case 'Spot intelligence':
      return _BenefitVisual(KiteIcon.wind(color: colors.measure, size: 19), colors.hairline);
    case 'GPX export':
      return _BenefitVisual(KiteIcon.jump(color: colors.measure, size: 19), colors.hairline);
    default:
      return _BenefitVisual(
        KiteIcon.coach(color: colors.textSecondary, size: 19),
        colors.hairline,
      );
  }
}

class _BenefitGrid extends StatelessWidget {
  const _BenefitGrid({required this.colors, required this.benefits});

  final KiteColors colors;
  final List<_Benefit> benefits;

  @override
  Widget build(BuildContext context) {
    final List<Widget> cards = [
      for (final _Benefit b in benefits) _BenefitCard(colors: colors, benefit: b),
    ];
    final List<Widget> rows = [];
    for (var i = 0; i < cards.length; i += 2) {
      if (i > 0) rows.add(const SizedBox(height: 8));
      final bool hasSecond = i + 1 < cards.length;
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: cards[i]),
            const SizedBox(width: 8),
            Expanded(child: hasSecond ? cards[i + 1] : const SizedBox.shrink()),
          ],
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
  }
}

class _BenefitCard extends StatelessWidget {
  const _BenefitCard({required this.colors, required this.benefit});

  final KiteColors colors;
  final _Benefit benefit;

  @override
  Widget build(BuildContext context) {
    final _BenefitVisual visual = _benefitVisual(benefit.title, colors);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
      decoration: BoxDecoration(
        border: Border.all(color: visual.borderColor),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          visual.icon,
          const SizedBox(height: 11),
          Text(
            benefit.title,
            style: TextStyle(
              fontFamily: 'Archivo',
              fontWeight: FontWeight.w600,
              fontSize: 13.5,
              height: 1.2,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            benefit.body,
            style: TextStyle(
              fontFamily: 'Archivo',
              fontWeight: FontWeight.w400,
              fontSize: 11.5,
              height: 1.45,
              color: colors.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Sticky footer ───────────────────────────────────────────────────────

class _Footer extends StatelessWidget {
  const _Footer({
    required this.colors,
    required this.catalog,
    required this.premium,
    required this.purchase,
    required this.selectedId,
    required this.onSelect,
    required this.onGoPro,
    required this.onRestore,
    required this.onOpen,
  });

  final KiteColors colors;
  final AsyncValue<IapCatalog> catalog;
  final bool premium;
  final PurchaseState purchase;
  final String selectedId;
  final ValueChanged<String> onSelect;
  final Future<void> Function(IapCatalog catalog) onGoPro;
  final Future<void> Function() onRestore;
  final Future<void> Function(Uri url) onOpen;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.bgInk,
        border: Border(top: BorderSide(color: colors.hairline)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(KiteSpacing.s5, 14, KiteSpacing.s5, KiteSpacing.s2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (premium) ..._activeBlock() else ..._purchaseBlock(),
            const SizedBox(height: 10),
            _LegalRow(colors: colors, onOpen: onOpen),
          ],
        ),
      ),
    );
  }

  /// Abbonamento attivo: qui non c'è niente da vendere. Si dice cosa si ha e
  /// dove si gestisce.
  List<Widget> _activeBlock() {
    return [
      Container(
        key: const ValueKey('paywall-active-banner'),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: colors.coach.withValues(alpha: 0.1),
          border: Border.all(color: colors.coach.withValues(alpha: 0.55)),
          borderRadius: BorderRadius.circular(KiteRadii.r2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'You’re on Kite Pro.',
              style: TextStyle(
                fontFamily: 'Archivo',
                fontWeight: FontWeight.w600,
                fontSize: 13.5,
                height: 1.3,
                color: colors.coach,
              ),
            ),
            const SizedBox(height: 8),
            _LinkText(
              key: const ValueKey('paywall-manage'),
              colors: colors,
              label: 'Manage subscription',
              onTap: () => onOpen(_kManageSubscriptions),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _purchaseBlock() {
    final String? status = _statusMessage(purchase);
    final Widget? statusLine = status == null
        ? null
        : Padding(
            key: const ValueKey('paywall-status'),
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              status,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Archivo',
                fontWeight: FontWeight.w400,
                fontSize: 11.5,
                height: 1.45,
                color: purchase.phase == PurchasePhase.failed ? colors.alert : colors.textSecondary,
              ),
            ),
          );

    return catalog.when(
      loading: () => [
        MonoLabel('Loading prices…', color: colors.textTertiary, textAlign: TextAlign.center),
        if (statusLine != null) statusLine,
      ],
      error: (Object error, StackTrace _) => [
        Text(
          _storeErrorMessage(error),
          key: const ValueKey('paywall-store-error'),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'Archivo',
            fontWeight: FontWeight.w400,
            fontSize: 12,
            height: 1.5,
            color: colors.textSecondary,
          ),
        ),
        if (statusLine != null) statusLine,
      ],
      data: (IapCatalog value) {
        final int? saving = yearlySavingPct(value);
        final ProductDetails? monthly = value.monthly;
        final ProductDetails? yearly = value.yearly;
        return [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _PriceCard(
                  cardKey: const ValueKey('paywall-monthly-card'),
                  colors: colors,
                  label: 'MONTHLY',
                  // Mai `null`: `iapCatalogProvider` fallisce se un piano
                  // manca, quindi qui entrambi ci sono.
                  price: monthly!.price,
                  selected: selectedId == KiteProducts.monthlyId,
                  recommended: false,
                  onTap: () => onSelect(KiteProducts.monthlyId),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: _PriceCard(
                  cardKey: const ValueKey('paywall-yearly-card'),
                  colors: colors,
                  label: saving == null ? 'YEARLY' : 'YEARLY · −$saving%',
                  price: yearly!.price,
                  selected: selectedId == KiteProducts.yearlyId,
                  recommended: true,
                  onTap: () => onSelect(KiteProducts.yearlyId),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // L'unico elemento amber della schermata (ui-spec §1.3).
          KitePrimaryButton(
            key: const ValueKey('paywall-cta'),
            colors: colors,
            label: 'Go Pro',
            onPressed: purchase.isBusy ? null : () => onGoPro(value),
          ),
          const SizedBox(height: 8),
          KiteOutlineButton(
            key: const ValueKey('paywall-restore'),
            colors: colors,
            label: 'Restore purchases',
            onPressed: purchase.isBusy ? null : onRestore,
          ),
          if (statusLine != null) statusLine,
          const SizedBox(height: 10),
          // Requisito App Review 3.1.2: durata, rinnovo automatico e dove si
          // disdice, detti esplicitamente.
          Text(
            'Auto-renewing subscription. It renews unless you cancel at least 24 h before the '
            'end of the period. Manage or cancel in the App Store.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontWeight: FontWeight.w400,
              fontSize: 10,
              height: 1.5,
              color: colors.textTertiary,
            ),
          ),
        ];
      },
    );
  }
}

/// Termini e Privacy: obbligatori accanto a un abbonamento (App Review
/// 3.1.2). Se in questa build i documenti non sono pubblicati, mostriamo
/// l'indirizzo di contatto invece di due link che darebbero 404.
class _LegalRow extends StatelessWidget {
  const _LegalRow({required this.colors, required this.onOpen});

  final KiteColors colors;
  final Future<void> Function(Uri url) onOpen;

  @override
  Widget build(BuildContext context) {
    if (!LegalUrls.published) {
      return MonoLabel(
        'Terms and privacy: ${LegalUrls.supportEmail}',
        color: colors.textTertiary,
        textAlign: TextAlign.center,
      );
    }
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _LinkText(
          key: const ValueKey('paywall-terms'),
          colors: colors,
          label: 'Terms',
          onTap: () => onOpen(LegalUrls.terms),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KiteSpacing.s3),
          child: Text(
            '·',
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontSize: 10,
              color: colors.textTertiary,
            ),
          ),
        ),
        _LinkText(
          key: const ValueKey('paywall-privacy'),
          colors: colors,
          label: 'Privacy',
          onTap: () => onOpen(LegalUrls.privacy),
        ),
      ],
    );
  }
}

/// Tap target ≥48 (ui-spec §4) con etichetta piccola: il padding verticale fa
/// il lavoro, il testo resta della dimensione del footer.
class _LinkText extends StatelessWidget {
  const _LinkText({super.key, required this.colors, required this.label, required this.onTap});

  final KiteColors colors;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      link: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 4),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontWeight: FontWeight.w500,
              fontSize: 10,
              letterSpacing: 0.08 * 10,
              decoration: TextDecoration.underline,
              decorationColor: colors.textTertiary,
              color: colors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _PriceCard extends StatelessWidget {
  const _PriceCard({
    required this.cardKey,
    required this.colors,
    required this.label,
    required this.price,
    required this.selected,
    required this.recommended,
    required this.onTap,
  });

  final Key cardKey;
  final KiteColors colors;
  final String label;

  /// Già formattato e localizzato da StoreKit: non lo tocchiamo.
  final String price;

  final bool selected;

  /// Annuale: violet come piano consigliato (ui-spec §3 11.1).
  final bool recommended;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color accent = recommended ? colors.coach : colors.textTertiary;
    return Semantics(
      button: true,
      selected: selected,
      label: '$label, $price',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          key: cardKey,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: recommended ? colors.coach.withValues(alpha: 0.1) : colors.bgSurface,
            border: Border.all(
              color: selected
                  ? (recommended ? colors.coach : colors.textSecondary)
                  : colors.hairline,
              width: selected ? 1.6 : 1,
            ),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'IBMPlexMono',
                  fontWeight: FontWeight.w500,
                  fontSize: 9,
                  letterSpacing: 0.12 * 9,
                  color: accent,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                price,
                style: TextStyle(
                  fontFamily: 'IBMPlexMono',
                  fontWeight: FontWeight.w600,
                  fontSize: 19,
                  color: recommended ? colors.coach : colors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
```

`lib/ui/screens/profile/profile_screen.dart`:

1. Doc di libreria (righe 5-13): sostituisci il paragrafo che dichiara la card abbonamento come MOCK con

```dart
/// MIXED per ui-spec §3 10.1's own classification: identity, PB stats,
/// units/language/appearance/privacy/export settings values and Watch
/// pairing status are all REAL (local) — `profileStatsProvider`
/// (`data/session_providers.dart`) for the PB grid, `preferencesProvider`
/// (`data/providers.dart`) for the identity caption + Units/Lingua row
/// values. La card "Kite Pro" è REALE da E10.15: legge
/// `premiumEntitlementProvider` (`data/iap/iap_providers.dart`), cioè la RPC
/// `public.has_premium()`. Nessun prezzo e nessuna data di rinnovo: quelli
/// li conosce solo lo store, e stanno nel Paywall.
```

2. Riga 64: elimina `import '../../../data/mock/mock_providers.dart';` e aggiungi `import '../../../data/iap/iap_providers.dart';` in ordine alfabetico fra `data/community/profile_repository.dart` e `data/mock/mock_data.dart`. L'import di `mock_data.dart` **resta**: lo usano ancora `mockSpotLoStagnone`/`mockSpotsById` (righe 112-113).

3. Righe 165-167: elimina

```dart
    final SubscriptionStatus subscription = ref.watch(
      subscriptionStatusProvider,
    );
```

4. Righe 205-207 (nella forma lasciata da E5.1: `PreviewBanner` + `_SubscriptionCard`): tornano a

```dart
              const SizedBox(height: KiteSpacing.s4),
              _SubscriptionCard(colors: colors),
```

ed elimina la costante `kProfileBillingPreviewText` e l'import `preview_banner.dart` introdotti da E5.1 (nessun altro punto del file li usa).

5. `_SubscriptionCard` (righe 954-1022) diventa un `ConsumerWidget`:

```dart
/// Stato reale dell'abbonamento (E10.15): `premiumEntitlementProvider` è la
/// RPC `public.has_premium()`. Finché non ha risposto la riga è `—`, mai un
/// "NOT ACTIVE" indovinato — un abbonato che apre il Profilo offline non deve
/// leggere che non è abbonato.
class _SubscriptionCard extends ConsumerWidget {
  const _SubscriptionCard({required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool? premium = ref.watch(premiumEntitlementProvider).valueOrNull;
    final String statusWord = switch (premium) {
      true => 'ACTIVE',
      false => 'NOT ACTIVE',
      null => '—',
    };
    return Semantics(
      button: true,
      label: 'Kite Pro, $statusWord',
      child: InkWell(
        onTap: () => context.push(KiteRoutes.paywall),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
        child: Container(
          key: const ValueKey('profile-subscription-card'),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
          decoration: BoxDecoration(
            border: Border.all(color: colors.coach.withValues(alpha: 0.4)),
            borderRadius: BorderRadius.circular(KiteRadii.r2),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              KiteIcon.coach(color: colors.coach, size: 18),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Kite Pro',
                      style: TextStyle(
                        fontFamily: 'Archivo',
                        fontWeight: FontWeight.w600,
                        fontSize: 12.5,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      statusWord,
                      style: TextStyle(
                        fontFamily: 'IBMPlexMono',
                        fontWeight: FontWeight.w400,
                        fontSize: 10,
                        color: colors.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                '›',
                style: TextStyle(
                  fontFamily: 'Archivo',
                  fontSize: 13,
                  color: colors.textTertiary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
flutter test test/ui/paywall_test.dart test/ui/profile_paywall_test.dart test/data/mock_providers_test.dart
flutter analyze
flutter test
```

Atteso: 12 test verdi nel file nuovo, `profile_paywall_test.dart` e `mock_providers_test.dart` verdi con i blocchi aggiornati; `flutter analyze` 0 issue (in particolare nessun `unused_import` su `mock_providers.dart` in `profile_screen.dart` e nessun riferimento residuo a `PaywallPricing`); l'intera suite verde. Verifica manuale sul simulatore con `ios/Kite.storekit` collegato allo scheme (E10.10):

```bash
flutter run --dart-define-from-file=.env.app
```

Profilo → card "Kite Pro" → il paywall mostra `4,99 €` e `34,99 €` con `YEARLY · −42%` (storefront ITA del file StoreKit), nessun banner ANTEPRIMA, "Restore purchases" e i due link legali in fondo. Toccando "Go Pro" si apre il foglio di pagamento di StoreKit; completato l'acquisto sandbox il footer diventa "You're on Kite Pro." e la card del Profilo passa a `ACTIVE`. Da Xcode, *Debug → StoreKit → Manage Transactions → Refund* sulla transazione: dopo la notifica di E10.13 e un pull-to-refresh, il Profilo torna `NOT ACTIVE`.

- [ ] **Step 5: Commit**

```bash
git add lib/ui/screens/paywall/paywall_screen.dart lib/ui/screens/profile/profile_screen.dart \
        lib/data/mock/mock_data.dart lib/data/mock/mock_providers.dart \
        test/ui/paywall_test.dart test/ui/profile_paywall_test.dart test/data/mock_providers_test.dart
git commit -m "$(cat <<'EOF'
feat(paywall): paywall reale su StoreKit, ripristino acquisti e link legali

Chiude N128.

I prezzi arrivano da ProductDetails.price (formattati e localizzati da Apple):
nessuna cifra nel codice, e lo sconto dell'annuale si calcola dai due rawPrice.
Aggiunti "Restore purchases" (obbligatorio per App Review 3.1.1), i link a
Termini e Privacy, la dichiarazione di rinnovo automatico e gli stati onesti di
acquisto in corso, annullamento, rete assente e store non disponibile. Via il
banner ANTEPRIMA, il CTA che rispondeva "Fase 2 - billing in arrivo", la
promessa di trial e la riga "Cancel in two taps, in this app.". La card
abbonamento del Profilo legge ora has_premium(); i provider mock del paywall
sono stati cancellati.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>
EOF
)"
```
