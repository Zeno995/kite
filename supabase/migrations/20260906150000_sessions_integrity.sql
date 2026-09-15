-- E8.1 — Integrità della tabella sessions (audit N96, A112, N148).
--
-- 1. sessions non aveva alcun limite su started_at/duration_s: una sessione
--    datata 2099 resta in cima al feed (order by started_at desc) e dentro
--    la finestra 'week'/'month' della leaderboard per sempre.
-- 2. I due jsonb (sessions.conditions, session_metrics.metrics) erano senza
--    tetto: poche centinaia di insert riempiono i 500 MB del free tier.
-- 3. update_session_meta accettava il clock del client così com'era e non
--    diceva se avesse aggiornato qualcosa: un telefono con la data avanti
--    bloccava per sempre ogni modifica successiva, in silenzio.
--
-- Nota su now() dentro un CHECK: Postgres lo accetta (a differenza degli
-- indici, che pretendono espressioni IMMUTABLE) e qui è voluto — il vincolo
-- limita solo la direzione "futuro", quindi una riga valida oggi resta
-- valida domani e un restore da backup non può fallire per colpa sua.

-- ============================================================
-- 1. Plausibilità temporale delle sessioni
-- ============================================================
alter table public.sessions
  add constraint sessions_started_at_plausible
  check (started_at >= timestamptz '2020-01-01' and started_at <= now() + interval '1 day')
  not valid;

alter table public.sessions
  add constraint sessions_duration_plausible
  check (duration_s <= 86400)
  not valid;

alter table public.sessions
  add constraint sessions_published_at_plausible
  check (published_at <= now() + interval '1 day')
  not valid;

-- ============================================================
-- 2. Tetto ai due jsonb scritti direttamente dal client
-- ============================================================
alter table public.sessions
  add constraint sessions_conditions_size
  check (conditions is null or pg_column_size(conditions) <= 2048)
  not valid;

alter table public.session_metrics
  add constraint session_metrics_metrics_size
  check (pg_column_size(metrics) <= 65536)
  not valid;

-- Promozione immediata: verificato il 2026-09-08 che sessions e
-- session_metrics hanno 0 righe sul DB live. Se in futuro girasse su un DB
-- popolato, il blocco si ferma con un messaggio invece di fallire a metà.
do $$
declare
  bad integer;
begin
  select count(*) into bad
    from public.sessions
   where started_at < timestamptz '2020-01-01'
      or started_at > now() + interval '1 day'
      or duration_s > 86400
      or published_at > now() + interval '1 day'
      or (conditions is not null and pg_column_size(conditions) > 2048);
  if bad > 0 then
    raise exception 'sessions_integrity: % righe di sessions fuori range — bonificarle prima di validare', bad;
  end if;
  select count(*) into bad from public.session_metrics where pg_column_size(metrics) > 65536;
  if bad > 0 then
    raise exception 'sessions_integrity: % righe di session_metrics con metrics oltre 64 KB', bad;
  end if;
end $$;

alter table public.sessions validate constraint sessions_started_at_plausible;
alter table public.sessions validate constraint sessions_duration_plausible;
alter table public.sessions validate constraint sessions_published_at_plausible;
alter table public.sessions validate constraint sessions_conditions_size;
alter table public.session_metrics validate constraint session_metrics_metrics_size;

-- ============================================================
-- 3. update_session_meta: clamp del clock, dominio della visibilità,
--    numero di righe aggiornate come valore di ritorno.
-- ============================================================
-- Il tipo di ritorno cambia (void -> integer), quindi serve un DROP: CREATE
-- OR REPLACE non può cambiarlo. I GRANT vengono ricreati subito sotto (il
-- drop se li porta via) esattamente come in 20260804121955_core_hardening.
--
-- Gli overload sono due e vanno trattati insieme: quello a 5 argomenti è la
-- firma storica che le build già in mano ai tester chiamano
-- (20260804113544_core), quello a 7 è quello che l'app attuale usa e che
-- porta anche spot_id/conditions (20260906090000_session_meta_annotations).
-- Il difetto N148 — clock del client preso per buono, esito muto — è
-- identico nei due, quindi la correzione è identica nei due. Restituire
-- `integer` invece di `void` non rompe le build vecchie: ignorano il corpo
-- della risposta.
drop function if exists public.update_session_meta(text, text, smallint, text, timestamptz);
drop function if exists public.update_session_meta(text, text, smallint, text, text, jsonb, timestamptz);

create function public.update_session_meta(
  p_session_id text, p_notes text, p_feeling smallint,
  p_visibility text, p_client_updated_at timestamptz
) returns integer language plpgsql security definer set search_path = public as $$
declare
  -- Un client con l'orologio avanti non può più "prenotare" il futuro: al
  -- massimo scrive now()+5 min, così una modifica successiva fatta con il
  -- clock corretto torna a vincere entro pochi minuti.
  v_ts timestamptz := least(p_client_updated_at, now() + interval '5 minutes');
  v_rows integer;
begin
  if p_visibility is null or p_visibility not in ('private','followers','public') then
    raise exception 'update_session_meta: visibility % non valida', p_visibility
      using errcode = 'invalid_parameter_value';
  end if;

  update public.sessions
     set notes = p_notes, feeling = p_feeling, visibility = p_visibility,
         client_updated_at = v_ts
   where id = p_session_id and user_id = auth.uid()
     and client_updated_at <= v_ts;

  get diagnostics v_rows = row_count;
  return v_rows;
end $$;

create function public.update_session_meta(
  p_session_id text,
  p_notes text,
  p_feeling smallint,
  p_visibility text,
  p_spot_id text,
  p_conditions jsonb,
  p_client_updated_at timestamptz
) returns integer language plpgsql security definer set search_path = public as $$
declare
  v_ts timestamptz := least(p_client_updated_at, now() + interval '5 minutes');
  v_rows integer;
begin
  if p_visibility is null or p_visibility not in ('private','followers','public') then
    raise exception 'update_session_meta: visibility % non valida', p_visibility
      using errcode = 'invalid_parameter_value';
  end if;

  -- Stato completo dell'ultimo scrittore, non un patch parziale: il client
  -- manda sempre la riga locale corrente, e il LWW decide chi vince. Una
  -- chiamata con `client_updated_at` più vecchio di quello memorizzato non
  -- aggiorna nulla — ma adesso lo dice, invece di restare un no-op muto.
  update public.sessions
     set notes = p_notes,
         feeling = p_feeling,
         visibility = p_visibility,
         spot_id = nullif(p_spot_id, '')::uuid,
         conditions = nullif(p_conditions, 'null'::jsonb),
         client_updated_at = v_ts
   where id = p_session_id
     and user_id = auth.uid()
     and client_updated_at <= v_ts;

  get diagnostics v_rows = row_count;
  return v_rows;
end $$;

revoke execute on function public.update_session_meta(text, text, smallint, text, timestamptz) from public, anon;
grant execute on function public.update_session_meta(text, text, smallint, text, timestamptz) to authenticated;
revoke execute on function public.update_session_meta(text, text, smallint, text, text, jsonb, timestamptz) from public, anon;
grant execute on function public.update_session_meta(text, text, smallint, text, text, jsonb, timestamptz) to authenticated;
