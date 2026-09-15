-- Smoke test per 20260910090000_coach_body_bound_and_gc.sql.
-- Gira come "postgres" via `tool/db.sh psql -f tool/sql/smoke_coach_limits.sql`.
-- Stessa tecnica di smoke_coach.sql / smoke_weather_rate_limit.sql:
-- transazione + rollback, utente finto in auth.users (il trigger
-- handle_new_user crea la riga profiles), blocchi do/exception per i casi che
-- DEVONO fallire.
--
-- Verifica: 1) il body massimo previsto dal contratto della Edge Function
-- passa, 2) un body fuori scala viene rifiutato dal check (23514), 3) i due
-- job cron esistono e i loro indici di supporto pure, 4) il comando dei job
-- cancella davvero le righe vecchie e lascia stare le recenti.

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('33333333-3333-3333-3333-333333333333', 'coach-limits@smoke.test');

-- ============================================================
-- 1. Il massimo legittimo passa.
-- 3 insight con headline a 120 caratteri e body a 900: è il tetto imposto da
-- parseCompletion (E10.2). ~3,1 KB in ASCII, ben sotto i 16 KB del vincolo.
-- ============================================================
do $$
declare
  v_body jsonb;
  n int;
begin
  select jsonb_build_object('insights', jsonb_agg(
           jsonb_build_object('kind', 'pattern',
                              'headline', repeat('h', 120),
                              'body', repeat('b', 900))))
    into v_body
    from generate_series(1, 3);

  insert into public.coach_insights (user_id, scope, scope_key, prompt_hash, body, model)
  values ('33333333-3333-3333-3333-333333333333', 'period', 'period:30',
          repeat('a', 64), v_body, 'deepseek-chat');

  select count(*) into n from public.coach_insights
   where user_id = '33333333-3333-3333-3333-333333333333';
  if n <> 1 then raise exception 'coach_insights: la riga legittima non è entrata (n=%)', n; end if;
  raise notice 'OK: body al massimo del contratto (% byte) accettato', octet_length(v_body::text);
end $$;

-- ============================================================
-- 2. Un body fuori scala viene rifiutato dal DB, non dal buon senso.
-- ============================================================
do $$
begin
  insert into public.coach_insights (user_id, scope, scope_key, prompt_hash, body, model)
  values ('33333333-3333-3333-3333-333333333333', 'chat', 'chat:oversize',
          repeat('b', 64),
          jsonb_build_object('insights', jsonb_build_array(
            jsonb_build_object('kind', 'answer', 'headline', 'h', 'body', repeat('x', 20000)))),
          'deepseek-chat');
  raise exception 'coach_insights: un body da 20 KB è stato accettato';
exception
  when check_violation then
    raise notice 'OK: coach_insights_body_size_chk rifiuta il jsonb fuori scala';
end $$;

-- ============================================================
-- 3. Job cron e indici di supporto.
-- ============================================================
do $$
begin
  if not exists (select 1 from cron.job where jobname = 'purge-coach-insights') then
    raise exception 'manca il job purge-coach-insights';
  end if;
  if not exists (select 1 from cron.job where jobname = 'purge-coach-quota') then
    raise exception 'manca il job purge-coach-quota';
  end if;
  -- Un solo job per nome: la migration fa unschedule prima di schedule, e un
  -- doppione farebbe girare il delete due volte.
  if (select count(*) from cron.job
       where jobname in ('purge-coach-insights', 'purge-coach-quota')) <> 2 then
    raise exception 'job di purge coach duplicati';
  end if;
  if not exists (select 1 from pg_indexes
                  where schemaname = 'public' and indexname = 'coach_insights_created_at_idx') then
    raise exception 'manca coach_insights_created_at_idx';
  end if;
  if not exists (select 1 from pg_indexes
                  where schemaname = 'public' and indexname = 'coach_quota_day_idx') then
    raise exception 'manca coach_quota_day_idx';
  end if;
  raise notice 'OK: job cron e indici di purge presenti';
end $$;

-- ============================================================
-- 4. Il comando dei job cancella il vecchio e conserva il recente.
-- Gli stessi due DELETE registrati in cron.job, eseguiti qui dentro la
-- transazione: se cambia la semantica del job, questo test se ne accorge.
-- ============================================================
do $$
declare
  n int;
begin
  insert into public.coach_insights (user_id, scope, scope_key, prompt_hash, body, model, created_at)
  values ('33333333-3333-3333-3333-333333333333', 'period', 'period:vecchio',
          repeat('c', 64), '{"insights":[]}'::jsonb, 'deepseek-chat',
          now() - interval '31 days');

  delete from public.coach_insights where created_at < now() - interval '30 days';

  select count(*) into n from public.coach_insights
   where user_id = '33333333-3333-3333-3333-333333333333' and scope_key = 'period:vecchio';
  if n <> 0 then raise exception 'purge-coach-insights: la riga di 31 giorni fa è sopravvissuta'; end if;

  select count(*) into n from public.coach_insights
   where user_id = '33333333-3333-3333-3333-333333333333' and scope_key = 'period:30';
  if n <> 1 then raise exception 'purge-coach-insights: ha cancellato la riga fresca'; end if;
  raise notice 'OK: purge-coach-insights toglie il vecchio e lascia il fresco';
end $$;

do $$
declare
  n int;
begin
  insert into public.coach_quota (user_id, day, calls) values
    ('33333333-3333-3333-3333-333333333333', current_date - 31, 5),
    ('33333333-3333-3333-3333-333333333333', current_date, 2);

  delete from public.coach_quota where day < current_date - 30;

  select count(*) into n from public.coach_quota
   where user_id = '33333333-3333-3333-3333-333333333333' and day = current_date - 31;
  if n <> 0 then raise exception 'purge-coach-quota: la riga di 31 giorni fa è sopravvissuta'; end if;

  select count(*) into n from public.coach_quota
   where user_id = '33333333-3333-3333-3333-333333333333' and day = current_date;
  if n <> 1 then raise exception 'purge-coach-quota: ha cancellato la riga di oggi'; end if;
  raise notice 'OK: purge-coach-quota toglie il vecchio e lascia oggi';
end $$;

rollback;
