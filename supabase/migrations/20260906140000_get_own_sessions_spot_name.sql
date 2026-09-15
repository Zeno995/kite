-- Fix round 1 di N141: `get_own_sessions` restituiva `spot_id` ma non il
-- nome dello spot, e il client non ha nessun altro percorso che lo colmi
-- (`SessionEnricher` scrive `spotName` solo all'ingest dal watch). Dopo un
-- reinstall ogni sessione recuperata mostrava quindi "—" in Home e
-- "Unnamed spot" nello Storico pur avendo lo spot noto sul server: lo
-- storico si ripopolava solo a metà.
--
-- `sessions.spot_id` è nullable e lo spot può essere stato cancellato: il
-- join è `left join`, `spot_name` resta null e il client mostra il suo
-- empty state onesto invece di un nome inventato.
--
-- Migration nuova invece di una modifica a 20260906100000 (già pushata).
-- `create or replace` non basta: cambia la lista di colonne del `returns
-- table`, che Postgres considera un cambio di tipo di ritorno — serve il
-- drop esplicito. Nessun altro oggetto dipende dalla funzione (il client la
-- chiama via RPC), quindi il drop è sicuro; index e RLS restano com'erano.
drop function if exists public.get_own_sessions(timestamptz, text, int);

create function public.get_own_sessions(
  p_before_started_at timestamptz default null,
  p_before_id text default null,
  p_limit int default 50
) returns table (
  id text,
  sport text,
  spot_id uuid,
  spot_name text,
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
  select s.id, s.sport, s.spot_id, sp.name as spot_name,
         s.started_at, s.duration_s, s.visibility, s.notes,
         s.feeling, s.conditions, s.published_at, s.client_updated_at,
         m.metrics, m.metrics_version, m.track_ref, m.track_version,
         coalesce(
           array(select sg.gear_id from public.session_gear sg where sg.session_id = s.id),
           '{}'::text[]
         ) as gear_ids
    from public.sessions s
    left join public.session_metrics m on m.session_id = s.id
    left join public.spots sp on sp.id = s.spot_id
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
