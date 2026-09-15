-- Ri-dichiarazione idempotente degli 8 CHECK di public.session_metrics
-- introdotti da 20260828090000_integrity_hardening (N122).
--
-- Perché serve: quella migration mescola due stili. Trigger e policy usano
-- `drop … if exists` prima della create, quindi si possono riapplicare a
-- mano; gli otto `alter table … add constraint … not valid` no (Postgres
-- non ha ADD CONSTRAINT IF NOT EXISTS). Su un DB dove il primo ALTER era
-- già passato — un `tool/db.sh psql -f` interrotto a metà, o semplicemente
-- lanciato due volte — l'esecuzione si ferma con 42710 e tutto ciò che
-- viene dopo (trigger, follows_own, sessions_followers_select) resta alla
-- versione precedente, in silenzio.
--
-- La migration di agosto è già pushata e non si tocca (regola di casa:
-- mai modificare una migration dopo il push). Da qui in avanti la
-- dichiarazione ri-eseguibile di quei vincoli è QUESTO file, e ogni CHECK
-- aggiunto dalle migration successive usa la stessa forma guardata.
--
-- Comportamento atteso:
--   - DB già allineato (20260828090000 + 20260905090000 applicate): no-op
--     puro, i vincoli esistono e restano VALID;
--   - DB dove l'ALTER si era fermato a metà: aggiunge solo i mancanti,
--     NOT VALID come gli altri (la promozione resta compito di
--     20260905090000_integrity_validate, che su un'applicazione da zero
--     gira prima di questo file);
--   - applicazione ripetuta: sempre no-op.

do $$
declare
  c record;
begin
  for c in
    select *
      from (values
        ('session_metrics_distance_plausible',
         'distance_m is null or (distance_m >= 0 and distance_m <= 500000 and distance_m <> ''NaN''::double precision)'),
        ('session_metrics_max_speed_plausible',
         'max_speed_kn is null or (max_speed_kn >= 0 and max_speed_kn <= 80 and max_speed_kn <> ''NaN''::double precision)'),
        ('session_metrics_avg_speed_plausible',
         'avg_speed_kn is null or (avg_speed_kn >= 0 and avg_speed_kn <= 80 and avg_speed_kn <> ''NaN''::double precision)'),
        ('session_metrics_avg_le_max',
         'avg_speed_kn is null or max_speed_kn is null or avg_speed_kn <= max_speed_kn'),
        ('session_metrics_jump_count_plausible',
         'jump_count is null or (jump_count >= 0 and jump_count <= 10000)'),
        ('session_metrics_max_jump_plausible',
         'max_jump_m is null or (max_jump_m >= 0 and max_jump_m <= 40 and max_jump_m <> ''NaN''::double precision)'),
        ('session_metrics_airtime_plausible',
         'total_airtime_s is null or (total_airtime_s >= 0 and total_airtime_s <= 86400 and total_airtime_s <> ''NaN''::double precision)'),
        ('session_metrics_foil_time_plausible',
         'foil_time_s is null or (foil_time_s >= 0 and foil_time_s <= 86400 and foil_time_s <> ''NaN''::double precision)')
      ) as t(conname, expr)
  loop
    if not exists (
      select 1 from pg_constraint
       where conname = c.conname
         and conrelid = 'public.session_metrics'::regclass
    ) then
      execute format(
        'alter table public.session_metrics add constraint %I check (%s) not valid',
        c.conname, c.expr
      );
      raise notice 'session_metrics: aggiunto il CHECK mancante %', c.conname;
    end if;
  end loop;
end $$;

-- Cintura: al termine gli otto vincoli devono esserci tutti. Se qualcuno li
-- ha rimossi a mano, questa migration si ferma qui invece di lasciar
-- credere che l'integrità sia a posto.
do $$
declare
  missing text;
begin
  select string_agg(t.name, ', ' order by t.name) into missing
    from (values
      ('session_metrics_distance_plausible'),
      ('session_metrics_max_speed_plausible'),
      ('session_metrics_avg_speed_plausible'),
      ('session_metrics_avg_le_max'),
      ('session_metrics_jump_count_plausible'),
      ('session_metrics_max_jump_plausible'),
      ('session_metrics_airtime_plausible'),
      ('session_metrics_foil_time_plausible')
    ) as t(name)
   where not exists (
     select 1 from pg_constraint c
      where c.conname = t.name
        and c.conrelid = 'public.session_metrics'::regclass
   );
  if missing is not null then
    raise exception 'session_metrics_checks_idempotent: CHECK ancora mancanti dopo il loop: %', missing;
  end if;
end $$;
