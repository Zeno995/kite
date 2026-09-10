-- Correzione del limite "5 alert per utente" (E10.8, autorevisione).
--
-- 20260914090000_wind_alerts.sql conta *tutti* gli alert dell'utente in un
-- trigger BEFORE INSERT. Su `insert ... on conflict (user_id, spot_id) do
-- update` — cioe' esattamente cio' che fa `SupabaseWindAlertApi.upsert`
-- quando si cambia la soglia di un alert gia' esistente — Postgres esegue i
-- trigger BEFORE INSERT *prima* di accorgersi del conflitto: con 5 alert
-- attivi la count valeva 5 e la modifica veniva respinta. Un utente al
-- massimo dei suoi alert non poteva piu' toccarne nessuno.
--
-- La count esclude lo spot della riga in arrivo. Essendo (user_id, spot_id)
-- unico, "al massimo 4 alert su altri spot" equivale a "al massimo 5 in
-- totale", ma un upsert sullo stesso spot non conta se stesso e passa.
--
-- Il file di migration gia' applicato non si tocca: qui c'e' solo il nuovo
-- corpo della funzione, il trigger resta quello.

create or replace function public.wind_alerts_limit() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_count integer;
begin
  select count(*) into v_count
    from public.wind_alerts
   where user_id = new.user_id
     and spot_id is distinct from new.spot_id;
  if v_count >= 5 then
    raise exception 'wind_alerts_limit: massimo 5 alert per utente' using errcode = '23514';
  end if;
  return new;
end $$;
