-- Backfill di spots.country='IT' — da rieseguire SEMPRE dopo
-- `tool/import_spots.dart` (vedi DEPLOY.md, sezione "Spot: import e
-- moderazione").
--
-- Perché un file a sé e non "rilanciare la migration": le migration già
-- applicate non si ri-eseguono con `tool/db.sh push` (vengono saltate), e
-- rilanciare `20260917093000_spots_seed_it.sql` per intero — come la
-- versione precedente di questa procedura suggeriva — riapplicherebbe anche
-- l'insert del seed curato, azzerando le 12 coordinate marcate "da rifinire
-- a mano" nella spec (Appendice A). Questo file esegue SOLO l'UPDATE, usa la
-- funzione `public.spots_looks_italian` installata da
-- `20260917094000_spots_country_geo_backfill.sql` (che va quindi già
-- pushata) ed è idempotente (`where country is null`).
--
-- Uso: tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/backfill_country_it.sql
update public.spots
   set country = 'IT'
 where country is null
   and source = 'osm'
   and public.spots_looks_italian(lat, lon);
