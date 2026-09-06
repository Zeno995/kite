-- Smoke post-push: la funzione esiste ancora una sola volta, restituisce
-- anche `spot_name`, NON è security definer (le RLS devono restare in
-- vigore) e i grant sono quelli di prima (anon no, authenticated sì).
select count(*) as overloads from pg_proc where proname = 'get_own_sessions';
select proname, prosecdef, pg_get_function_result(oid) like '%spot_name text%' as has_spot_name
  from pg_proc where proname = 'get_own_sessions';
select has_function_privilege('anon', 'public.get_own_sessions(timestamptz,text,int)', 'execute') as anon_can_exec;
select has_function_privilege('authenticated', 'public.get_own_sessions(timestamptz,text,int)', 'execute') as auth_can_exec;
select indexname from pg_indexes where tablename = 'sessions' and indexname = 'sessions_user_started_id_idx';
