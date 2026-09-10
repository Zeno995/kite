-- Smoke test per 20260910100000_coach_cache_claim.sql.
-- Gira come "postgres" via `tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_coach_cache_claim.sql`.
-- Stessa tecnica di smoke_coach.sql / smoke_coach_limits.sql: transazione +
-- rollback, utente finto in auth.users (il trigger handle_new_user crea la
-- riga profiles), `set local role` per impersonare, blocchi do/exception per
-- ciò che DEVE fallire.
--
-- Verifica: 1) il primo claim vince e il secondo sulla stessa terna perde,
-- 2) terne diverse (altro prompt_hash, altro utente) non si bloccano a
-- vicenda, 3) il rilascio libera la terna ed è idempotente, 4) un claim più
-- vecchio del TTL viene ripreso (nessun blocco permanente), 5) il TTL fuori
-- range è rifiutato, 6) il client (anon/authenticated) non vede la tabella e
-- non può chiamare le due funzioni, 7) job cron e indice di purge esistono e
-- il comando del job cancella l'orfano lasciando il claim vivo.

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('44444444-4444-4444-4444-444444444444', 'claim-a@smoke.test'),
  ('55555555-5555-5555-5555-555555555555', 'claim-b@smoke.test');

-- ============================================================
-- 1. Uno solo vince la stessa terna.
-- ============================================================
do $$
declare
  v_first boolean;
  v_second boolean;
begin
  select public.coach_cache_claim(
    '44444444-4444-4444-4444-444444444444', 'period:30', repeat('a', 64), 30) into v_first;
  select public.coach_cache_claim(
    '44444444-4444-4444-4444-444444444444', 'period:30', repeat('a', 64), 30) into v_second;

  if not v_first then
    raise exception 'coach_cache_claim: il primo claim non ha vinto';
  end if;
  if v_second then
    raise exception 'coach_cache_claim: due claim concorrenti hanno vinto entrambi';
  end if;
  raise notice 'OK: un solo claim per (utente, scope_key, prompt_hash)';
end $$;

-- ============================================================
-- 2. Terne diverse sono indipendenti: il claim serializza la singola
--    risposta, non l'utente né la function.
-- ============================================================
do $$
declare
  v_other_hash boolean;
  v_other_key boolean;
  v_other_user boolean;
begin
  select public.coach_cache_claim(
    '44444444-4444-4444-4444-444444444444', 'period:30', repeat('b', 64), 30) into v_other_hash;
  select public.coach_cache_claim(
    '44444444-4444-4444-4444-444444444444', 'period:90', repeat('a', 64), 30) into v_other_key;
  select public.coach_cache_claim(
    '55555555-5555-5555-5555-555555555555', 'period:30', repeat('a', 64), 30) into v_other_user;

  if not (v_other_hash and v_other_key and v_other_user) then
    raise exception 'coach_cache_claim: una terna diversa è stata bloccata (hash=% key=% user=%)',
      v_other_hash, v_other_key, v_other_user;
  end if;
  raise notice 'OK: prompt_hash, scope_key e utente diversi non si bloccano';
end $$;

-- ============================================================
-- 3. Il rilascio libera la terna ed è idempotente.
-- ============================================================
do $$
declare
  v_again boolean;
begin
  perform public.coach_cache_release(
    '44444444-4444-4444-4444-444444444444', 'period:30', repeat('a', 64));
  -- Secondo rilascio: la Edge Function può arrivarci due volte (retry, doppio
  -- finally). Non deve sollevare.
  perform public.coach_cache_release(
    '44444444-4444-4444-4444-444444444444', 'period:30', repeat('a', 64));

  select public.coach_cache_claim(
    '44444444-4444-4444-4444-444444444444', 'period:30', repeat('a', 64), 30) into v_again;
  if not v_again then
    raise exception 'coach_cache_release: la terna è rimasta bloccata dopo il rilascio';
  end if;
  raise notice 'OK: release libera la terna ed è idempotente';
end $$;

-- ============================================================
-- 4. Un claim più vecchio del TTL viene ripreso: una Edge Function morta a
--    metà non congela quella coppia (utente, prompt) per sempre.
-- ============================================================
do $$
declare
  v_taken boolean;
  n int;
begin
  update public.coach_cache_claims
     set claimed_at = now() - interval '10 minutes'
   where user_id = '44444444-4444-4444-4444-444444444444'
     and scope_key = 'period:30'
     and prompt_hash = repeat('a', 64);

  select public.coach_cache_claim(
    '44444444-4444-4444-4444-444444444444', 'period:30', repeat('a', 64), 30) into v_taken;
  if not v_taken then
    raise exception 'coach_cache_claim: un claim scaduto non è stato ripreso';
  end if;

  select count(*) into n from public.coach_cache_claims
   where user_id = '44444444-4444-4444-4444-444444444444'
     and scope_key = 'period:30' and prompt_hash = repeat('a', 64);
  if n <> 1 then
    raise exception 'coach_cache_claim: la ripresa ha lasciato % righe invece di 1', n;
  end if;
  raise notice 'OK: il claim scaduto viene ripreso, senza duplicati';
end $$;

-- ============================================================
-- 5. TTL fuori range: rifiutato, non degradato in silenzio.
-- ============================================================
do $$
begin
  perform public.coach_cache_claim(
    '44444444-4444-4444-4444-444444444444', 'period:ttl', repeat('c', 64), 0);
  raise exception 'coach_cache_claim: ttl 0 è stato accettato';
exception
  when sqlstate '22023' then
    raise notice 'OK: ttl 0 rifiutato';
end $$;

do $$
begin
  perform public.coach_cache_claim(
    '44444444-4444-4444-4444-444444444444', 'period:ttl', repeat('c', 64), 3600);
  raise exception 'coach_cache_claim: ttl 3600 è stato accettato';
exception
  when sqlstate '22023' then
    raise notice 'OK: ttl 3600 rifiutato';
end $$;

-- ============================================================
-- 6. Il client non tocca né la tabella né le funzioni.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"44444444-4444-4444-4444-444444444444"}', true);

do $$
declare
  n int;
begin
  -- RLS abilitata e nessuna policy: zero righe anche sulle proprie.
  select count(*) into n from public.coach_cache_claims;
  if n <> 0 then
    raise exception 'coach_cache_claims: authenticated vede % righe', n;
  end if;
  raise notice 'OK: authenticated non vede coach_cache_claims';
end $$;

do $$
begin
  perform public.coach_cache_claim(
    '44444444-4444-4444-4444-444444444444', 'period:hack', repeat('d', 64), 30);
  raise exception 'coach_cache_claim: authenticated è riuscito a chiamarla';
exception
  when insufficient_privilege then
    raise notice 'OK: EXECUTE su coach_cache_claim negata ad authenticated';
end $$;

do $$
begin
  perform public.coach_cache_release(
    '44444444-4444-4444-4444-444444444444', 'period:30', repeat('a', 64));
  raise exception 'coach_cache_release: authenticated è riuscito a chiamarla';
exception
  when insufficient_privilege then
    raise notice 'OK: EXECUTE su coach_cache_release negata ad authenticated';
end $$;

reset role;

-- ============================================================
-- 7. Purge: job registrato una volta sola, indice presente, e il comando del
--    job cancella l'orfano lasciando vivo il claim in corso.
-- ============================================================
do $$
declare
  n int;
begin
  if (select count(*) from cron.job where jobname = 'purge-coach-cache-claims') <> 1 then
    raise exception 'purge-coach-cache-claims: job assente o duplicato';
  end if;
  if not exists (select 1 from pg_indexes
                  where schemaname = 'public' and indexname = 'coach_cache_claims_claimed_at_idx') then
    raise exception 'manca coach_cache_claims_claimed_at_idx';
  end if;

  insert into public.coach_cache_claims (user_id, scope_key, prompt_hash, claimed_at)
  values ('44444444-4444-4444-4444-444444444444', 'period:orfano', repeat('e', 64),
          now() - interval '2 hours');

  delete from public.coach_cache_claims where claimed_at < now() - interval '1 hour';

  select count(*) into n from public.coach_cache_claims
   where scope_key = 'period:orfano';
  if n <> 0 then
    raise exception 'purge-coach-cache-claims: il claim orfano è sopravvissuto';
  end if;

  select count(*) into n from public.coach_cache_claims
   where user_id = '44444444-4444-4444-4444-444444444444'
     and scope_key = 'period:30' and prompt_hash = repeat('a', 64);
  if n <> 1 then
    raise exception 'purge-coach-cache-claims: ha cancellato un claim vivo (n=%)', n;
  end if;
  raise notice 'OK: purge toglie l''orfano e lascia il claim vivo';
end $$;

rollback;
