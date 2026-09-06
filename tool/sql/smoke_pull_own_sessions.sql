-- Smoke post-push: la funzione esiste, NON è security definer (le RLS devono
-- restare in vigore) e anon non può eseguirla.
select proname, prosecdef from pg_proc where proname = 'get_own_sessions';
select has_function_privilege('anon', 'public.get_own_sessions(timestamptz,text,int)', 'execute') as anon_can_exec;
select has_function_privilege('authenticated', 'public.get_own_sessions(timestamptz,text,int)', 'execute') as auth_can_exec;
select indexname from pg_indexes where tablename = 'sessions' and indexname = 'sessions_user_started_id_idx';
