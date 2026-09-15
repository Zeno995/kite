-- "Pull own sessions" (audit N141): dopo un reinstall o un cambio iPhone
-- senza ripristino da backup, il DB Drift locale è vuoto mentre sessions/
-- session_metrics/tracks esistono sul server. Finora nessun metodo di
-- lettura esisteva nel client (sync_api.dart aveva solo scritture), quindi
-- storico, PB, statistiche 30 giorni e gear restavano vuoti per sempre:
-- la promessa "zero perdita dati" (spec §8) non era soddisfatta.
--
-- Una sola RPC keyset-paginata invece di N richieste REST: sessione +
-- metriche + id del gear collegato in una riga. `security invoker`: le RLS
-- (`sessions_select_own`, `metrics_visible`, `session_gear_visible`)
-- restano in vigore, il filtro `user_id = auth.uid()` è ridondante ma
-- esplicito.
create index if not exists sessions_user_started_id_idx
  on public.sessions (user_id, started_at desc, id desc);

create or replace function public.get_own_sessions(
  p_before_started_at timestamptz default null,
  p_before_id text default null,
  p_limit int default 50
) returns table (
  id text,
  sport text,
  spot_id uuid,
  started_at timestamptz,
  duration_s integer,
  visibility text,
  notes text,
  feeling smallint,
  conditions jsonb,
  published_at timestamptz,
  client_updated_at timestamptz,
  metrics jsonb,
  metrics_version integer,
  track_ref text,
  track_version integer,
  gear_ids text[]
) language sql stable security invoker set search_path = public as $$
  select s.id, s.sport, s.spot_id, s.started_at, s.duration_s, s.visibility, s.notes,
         s.feeling, s.conditions, s.published_at, s.client_updated_at,
         m.metrics, m.metrics_version, m.track_ref, m.track_version,
         coalesce(
           array(select sg.gear_id from public.session_gear sg where sg.session_id = s.id),
           '{}'::text[]
         ) as gear_ids
    from public.sessions s
    left join public.session_metrics m on m.session_id = s.id
   where s.user_id = auth.uid()
     and (
       p_before_started_at is null
       or s.started_at < p_before_started_at
       or (s.started_at = p_before_started_at and s.id < coalesce(p_before_id, ''))
     )
   order by s.started_at desc, s.id desc
   limit least(coalesce(p_limit, 50), 200);
$$;

revoke execute on function public.get_own_sessions(timestamptz, text, int) from public, anon;
grant execute on function public.get_own_sessions(timestamptz, text, int) to authenticated;
