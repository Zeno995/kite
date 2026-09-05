-- Integrità di leaderboard e blocco (audit 2026-08-28).
--
-- 1. session_metrics non aveva un solo CHECK: il client scrive le metriche
--    con la propria anon key, quindi qualunque valore era accettato — NaN
--    compreso, che in Postgres ordina come il più grande di tutti e
--    schiaccerebbe la leaderboard per tutti gli utenti.
-- 2. blocked_users non toccava le follow: dopo un blocco la riga in follows
--    restava, e `sessions_followers_select` la leggeva ancora — chi era
--    stato bloccato continuava a vedere le sessioni "followers".
--
-- I CHECK sono NOT VALID: valgono su ogni INSERT/UPDATE futuro senza
-- fallire su eventuali righe storiche fuori range. Dopo aver bonificato i
-- dati esistenti, promuoverli con `ALTER TABLE ... VALIDATE CONSTRAINT`.

-- ============================================================
-- 1. Plausibilità fisica delle metriche
-- ============================================================
-- Limiti superiori volutamente larghi: superano i record mondiali attuali
-- (velocità kite ~65 kn, salto ~35 m) e restano coerenti con
-- kMaxPlausibleSpeedMs = 40 m/s (~78 kn) in lib/metrics/thresholds.dart.
-- I confronti di range rifiutano già NaN e Infinity, ma il termine <> 'NaN'
-- rende esplicito l'intento: NaN è il valore che rompe l'ordinamento.

alter table public.session_metrics
  add constraint session_metrics_distance_plausible
  check (
    distance_m is null
    or (distance_m >= 0 and distance_m <= 500000 and distance_m <> 'NaN'::double precision)
  ) not valid;

alter table public.session_metrics
  add constraint session_metrics_max_speed_plausible
  check (
    max_speed_kn is null
    or (max_speed_kn >= 0 and max_speed_kn <= 80 and max_speed_kn <> 'NaN'::double precision)
  ) not valid;

alter table public.session_metrics
  add constraint session_metrics_avg_speed_plausible
  check (
    avg_speed_kn is null
    or (avg_speed_kn >= 0 and avg_speed_kn <= 80 and avg_speed_kn <> 'NaN'::double precision)
  ) not valid;

-- La media non può superare il picco (quando entrambi sono noti).
alter table public.session_metrics
  add constraint session_metrics_avg_le_max
  check (avg_speed_kn is null or max_speed_kn is null or avg_speed_kn <= max_speed_kn)
  not valid;

alter table public.session_metrics
  add constraint session_metrics_jump_count_plausible
  check (jump_count is null or (jump_count >= 0 and jump_count <= 10000))
  not valid;

alter table public.session_metrics
  add constraint session_metrics_max_jump_plausible
  check (
    max_jump_m is null
    or (max_jump_m >= 0 and max_jump_m <= 40 and max_jump_m <> 'NaN'::double precision)
  ) not valid;

-- Airtime e tempo sul foil: non negativi e non oltre le 24 h di sessione.
alter table public.session_metrics
  add constraint session_metrics_airtime_plausible
  check (
    total_airtime_s is null
    or (total_airtime_s >= 0 and total_airtime_s <= 86400 and total_airtime_s <> 'NaN'::double precision)
  ) not valid;

alter table public.session_metrics
  add constraint session_metrics_foil_time_plausible
  check (
    foil_time_s is null
    or (foil_time_s >= 0 and foil_time_s <= 86400 and foil_time_s <> 'NaN'::double precision)
  ) not valid;

-- ============================================================
-- 2. Il blocco recide la relazione di follow
-- ============================================================
-- Alla radice: bloccare qualcuno cancella la follow in entrambe le
-- direzioni, così nessuna sessione "followers" resta leggibile. Il DELETE
-- gira security definer perché la RLS di follows non permetterebbe al
-- blocker di cancellare la riga in cui è lui il seguito.
create or replace function public.sever_follows_on_block()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  delete from public.follows
   where (follower_id = new.blocker_id and followee_id = new.blocked_id)
      or (follower_id = new.blocked_id and followee_id = new.blocker_id);
  return new;
end;
$$;

drop trigger if exists blocked_users_sever_follows on public.blocked_users;
create trigger blocked_users_sever_follows
  after insert on public.blocked_users
  for each row execute function public.sever_follows_on_block();

-- Cintura e bretelle: una follow non può essere (ri)creata fra due utenti
-- se esiste un blocco in una delle due direzioni.
--   - "il followee mi ha bloccato" passa da public.is_blocked_by, helper
--     security definer già introdotto in 20260804120041_social_hardening:
--     la RLS di blocked_users nasconde al bloccato le righe in cui è
--     vittima, quindi un exists diretto non le vedrebbe mai;
--   - "io ho bloccato il followee" è invece visibile alla propria RLS
--     (blocked_own è `using (blocker_id = auth.uid())`).
drop policy if exists follows_own on public.follows;
create policy follows_own on public.follows for insert to authenticated
  with check (
    follower_id = auth.uid()
    and not public.is_blocked_by(followee_id)
    and not exists (
      select 1 from public.blocked_users b
       where b.blocker_id = auth.uid() and b.blocked_id = followee_id
    )
  );

-- E la lettura delle sessioni "followers" esclude comunque chi è bloccato,
-- anche se una follow sopravvivesse a entrambe le difese sopra.
drop policy if exists sessions_followers_select on public.sessions;
create policy sessions_followers_select on public.sessions for select to authenticated
  using (
    visibility = 'followers'
    and exists (
      select 1 from public.follows f
       where f.followee_id = user_id and f.follower_id = auth.uid()
    )
    and not public.is_blocked_by(user_id)
  );
