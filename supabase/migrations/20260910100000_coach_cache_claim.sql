-- Chiude la race sull'indice unico di cache `coach_insights_cache_uidx`
-- (review E10.2, rilievo 3), lasciata aperta nei round 1 e 2.
--
-- Il problema: `supabase/functions/coach/index.ts` fa cache-miss → quota →
-- **fetch a DeepSeek** → insert. Due richieste identiche dello stesso utente
-- (stesso `scope_key`, stesso `prompt_hash`) davvero concorrenti superano
-- entrambe il miss, pagano entrambe la chiamata upstream, e la seconda
-- fallisce l'insert con 23505. Nessun dato sbagliato e nessuna PII: si paga
-- due volte lo stesso insight e si scrive un errore fasullo nei log.
--
-- Perché NON `pg_advisory_xact_lock` (la strada indicata dalla review):
-- un advisory lock **xact** vive quanto la transazione che lo prende, e una
-- RPC chiamata via PostgREST è una transazione a sé, che committa prima che
-- la Edge Function torni dal `rpc()`. Il lock sarebbe già rilasciato quando
-- parte il `fetch` verso DeepSeek — cioè esattamente nella finestra da
-- proteggere. La variante `pg_advisory_lock` (livello sessione) non aiuta:
-- PostgREST non garantisce che due richieste HTTP successive finiscano sulla
-- stessa connessione del pool, quindi il lock resterebbe orfano su una
-- connessione a caso. Serializzare fra due processi HTTP separati richiede
-- uno **stato persistente**, non un lock di transazione.
--
-- La forma che funziona: un claim con TTL. Chi vince l'insert nella tabella
-- dei claim è l'unico che chiama DeepSeek; chi lo perde aspetta e rilegge la
-- cache, e nel caso normale trova la riga scritta dal vincitore. Il TTL
-- copre il caso in cui il vincitore muoia a metà (isolate riciclato, timeout
-- upstream): dopo `p_ttl_seconds` il claim è riprendibile, quindi una
-- richiesta bloccata non può congelare quella coppia (utente, prompt) per
-- sempre.
--
-- Nessuna riga delle due migration coach precedenti viene modificata: sono
-- già pushate sul DB live.

-- ============================================================
-- 1. Tabella dei claim
-- ============================================================
-- Righe effimere: vivono i secondi della chiamata a DeepSeek e vengono
-- cancellate dalla function appena la risposta è in cache. La chiave primaria
-- è la stessa terna di `coach_insights_cache_uidx`, così "chi sta generando
-- questa risposta" e "quale risposta è in cache" si esprimono con la stessa
-- identità.
create table public.coach_cache_claims (
  user_id uuid not null references public.profiles(id) on delete cascade,
  scope_key text not null check (char_length(scope_key) between 1 and 120),
  prompt_hash text not null check (prompt_hash ~ '^[0-9a-f]{64}$'),
  claimed_at timestamptz not null default now(),
  primary key (user_id, scope_key, prompt_hash)
);

-- RLS deny-by-default e **nessuna policy**: come `coach_quota`, questa tabella
-- è scritta e letta esclusivamente dalla Edge Function `coach` con
-- service_role. Il client non ha nulla da farci.
alter table public.coach_cache_claims enable row level security;

-- Indice di supporto al purge dei claim orfani (vedi punto 3).
create index coach_cache_claims_claimed_at_idx
  on public.coach_cache_claims (claimed_at);

-- ============================================================
-- 2. Claim e rilascio
-- ============================================================
-- `coach_cache_claim` ritorna true a **una sola** delle richieste concorrenti
-- sulla stessa terna: è quella autorizzata a chiamare DeepSeek. Le altre
-- ricevono false e devono aspettare la cache invece di pagare.
--
-- Atomicità: delete dello scaduto + insert stanno nella stessa transazione
-- (la funzione). Due chiamate simultanee possono entrambe cancellare lo
-- stesso claim scaduto, ma solo una vince la primary key: l'altra cade su
-- `on conflict do nothing`, `row_count` vale 0 e la funzione ritorna false.
create or replace function public.coach_cache_claim(
  p_user uuid,
  p_scope_key text,
  p_prompt_hash text,
  p_ttl_seconds integer
) returns boolean
language plpgsql security definer set search_path = public as $$
declare
  v_rows integer;
begin
  -- Bound esplicito: il TTL viene da una costante della Edge Function
  -- (CACHE_CLAIM_TTL_S), non dall'utente, ma un valore assurdo qui
  -- significherebbe o claim eterni (blocco) o claim inutili (nessuna
  -- serializzazione). Meglio rifiutare che degradare in silenzio.
  if p_ttl_seconds is null or p_ttl_seconds < 5 or p_ttl_seconds > 300 then
    raise exception 'coach_cache_claim: ttl fuori range (5-300), ricevuto %', p_ttl_seconds
      using errcode = '22023';
  end if;

  delete from public.coach_cache_claims c
   where c.user_id = p_user
     and c.scope_key = p_scope_key
     and c.prompt_hash = p_prompt_hash
     and c.claimed_at < now() - make_interval(secs => p_ttl_seconds);

  insert into public.coach_cache_claims (user_id, scope_key, prompt_hash)
       values (p_user, p_scope_key, p_prompt_hash)
  on conflict do nothing;

  get diagnostics v_rows = row_count;
  return v_rows = 1;
end $$;

revoke execute on function public.coach_cache_claim(uuid, text, text, integer)
  from public, anon, authenticated;
grant execute on function public.coach_cache_claim(uuid, text, text, integer) to service_role;

-- Rilascio esplicito: la Edge Function lo chiama in `finally`, quindi anche
-- quando la chiamata upstream fallisce. Idempotente (un delete che non trova
-- nulla non è un errore), così un doppio rilascio non rompe niente.
create or replace function public.coach_cache_release(
  p_user uuid,
  p_scope_key text,
  p_prompt_hash text
) returns void
language sql security definer set search_path = public as $$
  delete from public.coach_cache_claims c
   where c.user_id = p_user
     and c.scope_key = p_scope_key
     and c.prompt_hash = p_prompt_hash;
$$;

revoke execute on function public.coach_cache_release(uuid, text, text)
  from public, anon, authenticated;
grant execute on function public.coach_cache_release(uuid, text, text) to service_role;

-- ============================================================
-- 3. Purge dei claim orfani
-- ============================================================
-- Il TTL dentro `coach_cache_claim` basta alla correttezza: un claim scaduto
-- viene ripreso alla richiesta successiva sulla stessa terna. Ma se quella
-- richiesta non arriva più (l'utente ha cambiato metriche, quindi
-- prompt_hash), la riga resta lì per sempre. Stessa disciplina di
-- 20260910090000_coach_body_bound_and_gc.sql: niente tabella che cresce senza
-- limite sul free tier. Un'ora è due ordini di grandezza sopra il TTL: nessun
-- claim vivo può essere cancellato da qui.
select cron.unschedule(jobid) from cron.job where jobname = 'purge-coach-cache-claims';
select cron.schedule(
  'purge-coach-cache-claims',
  '50 3 * * *',
  $$delete from public.coach_cache_claims where claimed_at < now() - interval '1 hour'$$
);
