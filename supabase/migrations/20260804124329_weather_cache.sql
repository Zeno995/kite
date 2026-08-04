-- Cache per la Edge Function `weather` (proxy Open-Meteo, T7). Nessuna
-- policy: la tabella e' letta/scritta solo dal client service_role dentro
-- la Edge Function, mai direttamente dal client Flutter (anon/authenticated
-- restano senza accesso grazie a RLS deny-by-default).
create table public.weather_cache (
  cache_key text primary key,
  payload jsonb not null,
  fetched_at timestamptz not null default now()
);
alter table public.weather_cache enable row level security; -- nessuna policy: solo service_role
