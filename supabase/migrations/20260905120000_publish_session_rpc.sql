-- Pubblicazione atomica di una sessione (audit N150/N149).
--
-- Prima: 4 richieste REST separate (sessions, session_metrics, gear,
-- session_gear delete+insert). Una caduta di rete fra la prima e la seconda
-- lasciava una sessione pubblica senza metriche nel feed di tutti; un
-- insert-or-ignore su un id già preso da un altro utente rispondeva 201
-- vuoto e il client marcava la riga "synced" senza che esistesse a suo nome.
-- Ora: una sola RPC security definer, tutto in una transazione, che verifica
-- che l'id non appartenga a un altro utente e restituisce l'esito.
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

  insert into public.gear (id, user_id, kind, name, size_label)
  select g->>'id', v_uid, g->>'kind', g->>'name', coalesce(g->>'size_label', '')
    from jsonb_array_elements(coalesce(p_gear, '[]'::jsonb)) g
  on conflict (id) do nothing;

  delete from public.session_gear where session_id = v_id;
  insert into public.session_gear (session_id, gear_id)
  select v_id, gid
    from unnest(coalesce(p_gear_ids, '{}'::text[])) gid
   where exists (select 1 from public.gear g where g.id = gid and g.user_id = v_uid);

  return case when v_inserted then 'inserted' else 'exists' end;
end $$;

revoke execute on function public.publish_session(jsonb, jsonb, jsonb, text[]) from public, anon;
grant execute on function public.publish_session(jsonb, jsonb, jsonb, text[]) to authenticated;
