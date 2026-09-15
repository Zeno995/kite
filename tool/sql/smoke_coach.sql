-- Smoke test per la migration 20260909090000_coach.sql.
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
