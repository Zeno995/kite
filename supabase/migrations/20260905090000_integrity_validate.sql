-- Promozione dei CHECK introdotti NOT VALID in 20260828090000_integrity_hardening.
-- Verificato il 2026-09-05: session_metrics ha 0 righe sul DB live, quindi non
-- c'è nulla da bonificare. Il blocco `do` è la cintura: se in futuro questa
-- migration girasse su un DB con righe fuori range, si ferma con un messaggio
-- che rimanda a tool/sql/bonifica_session_metrics.sql invece di fallire a metà
-- su un VALIDATE anonimo.

do $$
declare
  bad integer;
begin
  select count(*) into bad
    from public.session_metrics
   where (distance_m is not null and not (distance_m >= 0 and distance_m <= 500000 and distance_m <> 'NaN'::double precision))
      or (max_speed_kn is not null and not (max_speed_kn >= 0 and max_speed_kn <= 80 and max_speed_kn <> 'NaN'::double precision))
      or (avg_speed_kn is not null and not (avg_speed_kn >= 0 and avg_speed_kn <= 80 and avg_speed_kn <> 'NaN'::double precision))
      or (avg_speed_kn is not null and max_speed_kn is not null and avg_speed_kn > max_speed_kn)
      or (jump_count is not null and not (jump_count >= 0 and jump_count <= 10000))
      or (max_jump_m is not null and not (max_jump_m >= 0 and max_jump_m <= 40 and max_jump_m <> 'NaN'::double precision))
      or (total_airtime_s is not null and not (total_airtime_s >= 0 and total_airtime_s <= 86400 and total_airtime_s <> 'NaN'::double precision))
      or (foil_time_s is not null and not (foil_time_s >= 0 and foil_time_s <= 86400 and foil_time_s <> 'NaN'::double precision));
  if bad > 0 then
    raise exception 'integrity_validate: % righe di session_metrics fuori range — eseguire prima tool/sql/bonifica_session_metrics.sql', bad;
  end if;
end $$;

alter table public.session_metrics validate constraint session_metrics_distance_plausible;
alter table public.session_metrics validate constraint session_metrics_max_speed_plausible;
alter table public.session_metrics validate constraint session_metrics_avg_speed_plausible;
alter table public.session_metrics validate constraint session_metrics_avg_le_max;
alter table public.session_metrics validate constraint session_metrics_jump_count_plausible;
alter table public.session_metrics validate constraint session_metrics_max_jump_plausible;
alter table public.session_metrics validate constraint session_metrics_airtime_plausible;
alter table public.session_metrics validate constraint session_metrics_foil_time_plausible;
