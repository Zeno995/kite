-- Bonifica una tantum delle metriche fuori range PRIMA di 20260905090000_integrity_validate.
-- Uso: tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/bonifica_session_metrics.sql
-- Azzeramento a NULL (data honesty: in UI compare "—"), mai un valore corretto a mano.
begin;

update public.session_metrics set distance_m = null
 where distance_m is not null and not (distance_m >= 0 and distance_m <= 500000 and distance_m <> 'NaN'::double precision);
update public.session_metrics set max_speed_kn = null
 where max_speed_kn is not null and not (max_speed_kn >= 0 and max_speed_kn <= 80 and max_speed_kn <> 'NaN'::double precision);
update public.session_metrics set avg_speed_kn = null
 where avg_speed_kn is not null and not (avg_speed_kn >= 0 and avg_speed_kn <= 80 and avg_speed_kn <> 'NaN'::double precision);
update public.session_metrics set avg_speed_kn = null
 where avg_speed_kn is not null and max_speed_kn is not null and avg_speed_kn > max_speed_kn;
update public.session_metrics set jump_count = null
 where jump_count is not null and not (jump_count >= 0 and jump_count <= 10000);
update public.session_metrics set max_jump_m = null
 where max_jump_m is not null and not (max_jump_m >= 0 and max_jump_m <= 40 and max_jump_m <> 'NaN'::double precision);
update public.session_metrics set total_airtime_s = null
 where total_airtime_s is not null and not (total_airtime_s >= 0 and total_airtime_s <= 86400 and total_airtime_s <> 'NaN'::double precision);
update public.session_metrics set foil_time_s = null
 where foil_time_s is not null and not (foil_time_s >= 0 and foil_time_s <= 86400 and foil_time_s <> 'NaN'::double precision);

-- Il refresh sta dentro la transazione di proposito: bonifica e leaderboard
-- ricadono nello stesso commit. `refresh materialized view concurrently` NON e'
-- fra i comandi vietati da PreventInTransactionBlock (lo sono CREATE/REINDEX INDEX
-- CONCURRENTLY, VACUUM, CLUSTER): e' DML transazionale su una MV popolata con
-- unique index. Verificato sul DB live, PostgreSQL 17.6, in begin/commit.
refresh materialized view concurrently public.leaderboard_mv;
commit;
