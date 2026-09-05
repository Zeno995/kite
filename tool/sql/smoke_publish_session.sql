-- Smoke post-push: la funzione esiste, è security definer, anon non può eseguirla.
select proname, prosecdef from pg_proc where proname = 'publish_session';
select has_function_privilege('anon', 'public.publish_session(jsonb,jsonb,jsonb,text[])', 'execute') as anon_can_exec;
select has_function_privilege('authenticated', 'public.publish_session(jsonb,jsonb,jsonb,text[])', 'execute') as auth_can_exec;
