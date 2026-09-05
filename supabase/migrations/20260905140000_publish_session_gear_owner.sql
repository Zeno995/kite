-- publish_session: i link gear non spariscono più in silenzio (review E1.4, rilievo 1).
--
-- Prima (20260905120000): `insert into public.gear ... on conflict (id) do
-- nothing` più `insert into session_gear ... where exists (... g.user_id =
-- v_uid)`. Se un id gear era già registrato da un ALTRO utente, l'insert non
-- faceva nulla, il filtro `where exists` scartava il link e la sessione veniva
-- pubblicata con zero gear: la RPC rispondeva comunque 'inserted', il client
-- marcava la riga `synced`, nessun errore e nessun log. Non è ipotetico: gli id
-- gear sono testo client-generated non namespaced e lib/dev/dev_seed.dart usa
-- letterali fissi identici su ogni installazione ('dev-seed-gear-wing-60', …),
-- quindi il secondo utente che pubblica con quel gear lo perdeva.
--
-- Ora: prima di scrivere, la funzione verifica che nessun id in p_gear /
-- p_gear_ids appartenga a un altro utente e che ogni id in p_gear_ids esista a
-- nome del chiamante; in caso contrario `raise ... errcode = 'P0001'`, che
-- PostgREST restituisce come codice 'P0001' → SyncPermanentException lato
-- client (kSyncPermanentCodes) → errore visibile, riga NON marcata synced.
-- La transazione della RPC si annulla per intero: meglio una sessione non
-- pubblicata di una sessione pubblicata monca.
--
-- Il resto del corpo è identico a 20260905120000 (migration già pushata: non
-- si modifica, si sostituisce con un create or replace in un file nuovo).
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
      coalesce((p_session->>'published_at')::timestamptz, now()),
      (p_session->>'client_updated_at')::timestamptz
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
