-- Smoke test per 20260908120000_weather_cache_gc_rate_limit.sql.
-- Gira come "postgres" via `tool/db.sh psql -f tool/sql/smoke_weather_rate_limit.sql`.
-- Verifica: 1) il contatore conta e sfonda al limite, 2) finestre diverse
-- sono indipendenti, 3) authenticated non vede righe della tabella (RLS) e
-- ne anon ne authenticated possono chiamare la funzione (EXECUTE revocata),
-- 4) l'indice su fetched_at esiste e i job cron sono registrati.

\set ON_ERROR_STOP on

begin;

-- ============================================================
-- 1. Contatore: 3 hit ammesse su un limite di 3, la quarta no.
-- ============================================================
do $$
declare
  ok boolean;
begin
  for i in 1..3 loop
    select public.weather_rate_hit('smoke:key-a', 3, 3600) into ok;
    if not ok then
      raise exception 'weather_rate_hit: hit % rifiutata sotto il limite', i;
    end if;
  end loop;

  select public.weather_rate_hit('smoke:key-a', 3, 3600) into ok;
  if ok then
    raise exception 'weather_rate_hit: la 4a hit doveva essere rifiutata';
  end if;

  if (select hits from public.weather_rate_limit where bucket_key = 'smoke:key-a') <> 4 then
    raise exception 'weather_rate_hit: il contatore non ha registrato tutte le hit';
  end if;
end $$;

-- ============================================================
-- 2. Chiavi diverse sono indipendenti.
-- ============================================================
do $$
declare
  ok boolean;
begin
  select public.weather_rate_hit('smoke:key-b', 3, 3600) into ok;
  if not ok then
    raise exception 'weather_rate_hit: una chiave nuova non deve ereditare il conteggio di un altra';
  end if;
end $$;

-- ============================================================
-- 3. La tabella e la funzione sono chiuse ai ruoli client.
-- ============================================================
do $$
declare
  n int;
begin
  set local role authenticated;
  perform set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);
  select count(*) into n from public.weather_rate_limit;
  if n <> 0 then
    raise exception 'RLS: authenticated vede % righe di weather_rate_limit', n;
  end if;
  reset role;
end $$;

-- L'EXECUTE va provata su ENTRAMBI i ruoli client: la migration revoca
-- esplicitamente anche da `authenticated` (le default privileges di Supabase
-- lo concedono a ogni create function in public) e un futuro
-- `create or replace` ripristinerebbe quei default. Senza questa guardia la
-- RPC tornerebbe chiamabile da chiunque abbia una sessione, senza che nessuno
-- smoke se ne accorga.
do $$
declare
  r text;
begin
  foreach r in array array['anon', 'authenticated'] loop
    execute format('set local role %I', r);
    begin
      perform public.weather_rate_hit('smoke:key-c', 3, 3600);
      reset role;
      raise exception 'GRANT: % non deve poter chiamare weather_rate_hit', r;
    exception
      when insufficient_privilege then
        reset role; -- atteso
    end;
  end loop;
end $$;

-- ============================================================
-- 4. Indice e job cron.
-- ============================================================
do $$
begin
  if not exists (
    select 1 from pg_indexes
    where schemaname = 'public' and indexname = 'weather_cache_fetched_at_idx'
  ) then
    raise exception 'manca weather_cache_fetched_at_idx';
  end if;
  if not exists (select 1 from cron.job where jobname = 'purge-weather-cache') then
    raise exception 'manca il job purge-weather-cache';
  end if;
  if not exists (select 1 from cron.job where jobname = 'purge-weather-rate-limit') then
    raise exception 'manca il job purge-weather-rate-limit';
  end if;
end $$;

rollback;
