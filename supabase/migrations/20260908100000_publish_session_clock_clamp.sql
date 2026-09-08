-- publish_session: anche il primo `client_updated_at` passa dal clamp
-- (review E8.1 round 2, rilievo 2).
--
-- 20260906150000 ha messo il clamp a `now() + 5 minutes` dentro le due firme
-- di `update_session_meta`, ma non dentro `publish_session`, che è l'ALTRO
-- writer di `sessions.client_updated_at`. Il buco che restava:
--
--   1. un telefono con l'orologio un'ora avanti pubblica → il server
--      memorizza `client_updated_at = T + 1h` così com'è;
--   2. l'orologio viene corretto, l'utente modifica le note → il client manda
--      un timestamp che la RPC clampa a `now() + 5 min`, cioè molto prima di
--      `T + 1h`;
--   3. la LWW rifiuta, e il client non ha modo di sapere che quel valore
--      remoto l'aveva scritto lui stesso: la modifica dell'utente viene
--      scambiata per la perdente di un conflitto con un altro dispositivo.
--
-- Con il clamp su ogni writer vale l'invariante che il client usa per
-- risolvere il conflitto senza guardare il proprio orologio: qualunque
-- `client_updated_at` memorizzato è <= `now() + 5 min` dell'istante in cui è
-- stato scritto, quindi una scrittura successiva dello stesso dispositivo
-- (che manda sempre un timestamp maggiore del proprio, vedi
-- `SyncService._stampAfter`) non può mai essere rifiutata. Un rifiuto
-- significa allora una sola cosa: **un altro dispositivo ha scritto dopo**.
--
-- Stesso trattamento per `published_at`, per il motivo opposto: senza clamp
-- un orologio avanti di più di un giorno fa fallire il CHECK
-- `sessions_published_at_plausible` (20260906150000) e la pubblicazione non
-- passa più, per sempre. `started_at` NON viene clampato: è un dato misurato,
-- non un timestamp di servizio, e falsificarlo sarebbe una bugia sui dati.
--
-- Il resto del corpo è identico a 20260905140000 (migration già pushata: non
-- si modifica, si sostituisce con un `create or replace` in un file nuovo).
-- Il blocco revoke/grant è ripetuto perché `create or replace function`
-- ripristina il default `execute to public`.
create or replace function public.publish_session(
  p_session jsonb,
  p_metrics jsonb,
  p_gear jsonb default '[]'::jsonb,
  p_gear_ids text[] default '{}'::text[]
) returns text
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  v_id text := p_session->>'id';
  v_owner uuid;
  v_inserted boolean := false;
  v_gear_ids text[] := coalesce(p_gear_ids, '{}'::text[]);
  v_bad text;
  -- Tetto unico per i due timestamp di servizio scritti dal client.
  v_cap timestamptz := now() + interval '5 minutes';
begin
  if v_uid is null then
    raise exception 'auth required' using errcode = '42501';
  end if;
  if v_id is null or (p_session->>'user_id')::uuid is distinct from v_uid then
    raise exception 'user_id mismatch' using errcode = '42501';
  end if;

  select s.user_id into v_owner from public.sessions s where s.id = v_id;
  if v_owner is not null and v_owner <> v_uid then
    raise exception 'session % owned by another user', v_id using errcode = '42501';
  end if;

  -- Gear di un altro utente: rumoroso, mai silenzioso.
  select string_agg(g.id, ', ' order by g.id) into v_bad
    from public.gear g
   where g.user_id <> v_uid
     and (g.id = any(v_gear_ids)
          or g.id in (select e->>'id'
                        from jsonb_array_elements(coalesce(p_gear, '[]'::jsonb)) e));
  if v_bad is not null then
    raise exception 'gear % already owned by another user', v_bad using errcode = 'P0001';
  end if;

  if v_owner is null then
    insert into public.sessions (
      id, user_id, sport, spot_id, started_at, duration_s, visibility, notes, feeling,
      conditions, published_at, client_updated_at
    ) values (
      v_id, v_uid, p_session->>'sport', nullif(p_session->>'spot_id', '')::uuid,
      (p_session->>'started_at')::timestamptz, (p_session->>'duration_s')::integer,
      p_session->>'visibility', p_session->>'notes', (p_session->>'feeling')::smallint,
      nullif(p_session->'conditions', 'null'::jsonb),
      least(coalesce((p_session->>'published_at')::timestamptz, now()), v_cap),
      least((p_session->>'client_updated_at')::timestamptz, v_cap)
    ) on conflict (id) do nothing;
    v_inserted := true;
  end if;

  insert into public.session_metrics (
    session_id, metrics_version, distance_m, max_speed_kn, avg_speed_kn, jump_count,
    max_jump_m, total_airtime_s, foil_time_s, metrics, track_ref, track_version
  ) values (
    v_id, coalesce((p_metrics->>'metrics_version')::integer, 1),
    (p_metrics->>'distance_m')::double precision, (p_metrics->>'max_speed_kn')::double precision,
    (p_metrics->>'avg_speed_kn')::double precision, (p_metrics->>'jump_count')::integer,
    (p_metrics->>'max_jump_m')::double precision, (p_metrics->>'total_airtime_s')::double precision,
    (p_metrics->>'foil_time_s')::double precision, p_metrics->'metrics',
    p_metrics->>'track_ref', coalesce((p_metrics->>'track_version')::integer, 1)
  ) on conflict (session_id) do nothing;

  -- Dopo il controllo sopra, l'unico conflitto possibile è su gear già mio.
  insert into public.gear (id, user_id, kind, name, size_label)
  select g->>'id', v_uid, g->>'kind', g->>'name', coalesce(g->>'size_label', '')
    from jsonb_array_elements(coalesce(p_gear, '[]'::jsonb)) g
  on conflict (id) do nothing;

  -- Un id da linkare che non esiste a mio nome (gear cancellato in locale,
  -- payload incompleto) è anch'esso un errore, non un link da saltare.
  select string_agg(gid, ', ' order by gid) into v_bad
    from unnest(v_gear_ids) gid
   where not exists (select 1 from public.gear g where g.id = gid and g.user_id = v_uid);
  if v_bad is not null then
    raise exception 'gear % unknown for this user', v_bad using errcode = 'P0001';
  end if;

  delete from public.session_gear where session_id = v_id;
  insert into public.session_gear (session_id, gear_id)
  select v_id, gid from unnest(v_gear_ids) gid;

  return case when v_inserted then 'inserted' else 'exists' end;
end $$;

revoke execute on function public.publish_session(jsonb, jsonb, jsonb, text[]) from public, anon;
grant execute on function public.publish_session(jsonb, jsonb, jsonb, text[]) to authenticated;
