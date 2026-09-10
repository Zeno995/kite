-- Chiude due buchi lasciati aperti da 20260909090000_coach.sql (review E10.1):
--
-- 1. `coach_insights.body` era l'unica colonna della tabella senza un bound,
--    mentre `scope_key` (1-120), `prompt_hash` (regex a 64 hex) e `model`
--    (1-60) ce l'hanno tutte. Il vincolo globale del progetto è esplicito:
--    sul free tier Supabase nessun jsonb illimitato. Il writer è una sola
--    Edge Function e oggi scrive righe piccole, ma un check a DB è ciò che
--    resta vero anche se domani la function cambia (o sbaglia).
--
-- 2. `coach_insights` e `coach_quota` crescevano per sempre: nessun TTL
--    fisico, nessun purge. Stessa forma già affrontata per la cache meteo e
--    per il rate limit in 20260908120000_weather_cache_gc_rate_limit.sql,
--    stesso rimedio: due job cron di cancellazione.
--
-- Nessuna riga della migration precedente viene modificata: quella è già
-- pushata sul DB live.

-- ============================================================
-- 1. Bound sul corpo dell'insight
-- ============================================================
-- Dimensionamento, non un numero a caso: il contratto della Edge Function
-- `coach` (E10.2) è `body = {insights: [...]}` con **al massimo 3** elementi,
-- ciascuno `{kind, headline, body}` con headline troncata a 120 caratteri e
-- body a 900 (`clamp(...)` in supabase/functions/coach/lib.ts). Nel caso
-- peggiore — tutti caratteri multibyte a 3 byte in UTF-8 — sono
-- 3 * (1020 * 3 + ~60 byte di chiavi e punteggiatura) ≈ 9,4 KB. 16 KB lascia
-- oltre il 70% di margine sopra il massimo legittimo: nessuna risposta valida
-- può essere rifiutata, e una risposta fuori contratto non entra.
--
-- `octet_length(body::text)` e non `pg_column_size(body)`: il primo misura la
-- rappresentazione logica (quella che il vincolo vuole limitare), il secondo
-- misura i byte dopo l'eventuale compressione TOAST, quindi lascerebbe
-- passare payload enormi purché comprimibili.
alter table public.coach_insights
  add constraint coach_insights_body_size_chk
  check (octet_length(body::text) <= 16384);

-- ============================================================
-- 2. Pulizia fisica delle due tabelle che crescono
-- ============================================================
-- Indice a supporto del purge (e di qualunque scansione per data): senza,
-- il delete notturno è un seq scan sull'intera tabella.
create index if not exists coach_quota_day_idx on public.coach_quota (day);
-- Per coach_insights l'indice c'è già: coach_insights_user_created_idx è su
-- (user_id, created_at desc) e non serve il purge; ne aggiungiamo uno sulla
-- sola data, che è la colonna di filtro del job.
create index if not exists coach_insights_created_at_idx
  on public.coach_insights (created_at);

-- 30 giorni. `coach_insights` è **solo** una cache: nessun client la legge
-- (RLS select own esiste per trasparenza verso l'utente, ma l'app passa
-- sempre dalla Edge Function, che rilegge per `user_id + scope_key +
-- prompt_hash`). Una riga più vecchia di un mese ha per costruzione un
-- prompt_hash che nessuna richiesta futura riprodurrà — le metriche
-- dell'utente nel frattempo sono cambiate — quindi è spazio morto.
-- Cancellarla non perde nulla di visibile: al più costa una chiamata a
-- DeepSeek che sarebbe comunque servita.
select cron.unschedule(jobid) from cron.job where jobname = 'purge-coach-insights';
select cron.schedule(
  'purge-coach-insights',
  '40 3 * * *',
  $$delete from public.coach_insights where created_at < now() - interval '30 days'$$
);

-- `coach_quota` viene letta solo per `current_date` (coach_quota_consume
-- inserisce/incrementa la riga di oggi). I 30 giorni di storico servono a
-- poter guardare indietro se il budget DeepSeek esplode; oltre non servono a
-- nessuno e restano una riga per utente per giorno di utilizzo, per sempre.
select cron.unschedule(jobid) from cron.job where jobname = 'purge-coach-quota';
select cron.schedule(
  'purge-coach-quota',
  '45 3 * * *',
  $$delete from public.coach_quota where day < current_date - 30$$
);
