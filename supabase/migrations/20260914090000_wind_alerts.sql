-- Alert vento (fase 3, E10.8): una soglia per spot, un job orario che
-- confronta la previsione con le soglie e accoda la notifica.
--
-- Nessun gate premium: la griglia dei benefit del paywall non elenca gli
-- alert e il meteo di base resta gratis. Il costo e' contenuto da tre
-- limiti nello schema: 5 alert per utente (trigger sotto), un avviso ogni 6
-- ore per alert (wind_alerts_due), ore di silenzio 22-07 locali (applicate
-- nella Edge Function, dove si conosce l'ora locale dello spot).

create extension if not exists pg_net;

create table public.wind_alerts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  spot_id uuid not null references public.spots(id) on delete cascade,
  min_kn smallint not null check (min_kn between 5 and 60),
  max_kn smallint check (max_kn is null or max_kn between 10 and 80),
  -- Etichette a 16 settori ('SSE', 'N', ...). Lista vuota = qualsiasi
  -- direzione va bene.
  dirs text[] not null default '{}',
  quiet_from smallint not null default 22 check (quiet_from between 0 and 23),
  quiet_to smallint not null default 7 check (quiet_to between 0 and 23),
  enabled boolean not null default true,
  last_notified_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, spot_id),
  check (max_kn is null or max_kn > min_kn),
  check (array_length(dirs, 1) is null or array_length(dirs, 1) <= 16)
);
create index wind_alerts_enabled_idx on public.wind_alerts (enabled) where enabled;

-- Il limite sta qui e non nel client: un'app modificata non puo' aggirarlo.
create or replace function public.wind_alerts_limit() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_count integer;
begin
  select count(*) into v_count from public.wind_alerts where user_id = new.user_id;
  if v_count >= 5 then
    raise exception 'wind_alerts_limit: massimo 5 alert per utente' using errcode = '23514';
  end if;
  return new;
end $$;

create trigger wind_alerts_limit_trg
  before insert on public.wind_alerts
  for each row execute function public.wind_alerts_limit();

alter table public.wind_alerts enable row level security;

create policy wind_alerts_select_own on public.wind_alerts for select to authenticated
  using (user_id = auth.uid());
create policy wind_alerts_insert_own on public.wind_alerts for insert to authenticated
  with check (user_id = auth.uid());
create policy wind_alerts_update_own on public.wind_alerts for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy wind_alerts_delete_own on public.wind_alerts for delete to authenticated
  using (user_id = auth.uid());

-- Alert da valutare adesso: attivi e non gia' avvisati nelle ultime 6 ore.
create or replace function public.wind_alerts_due()
returns table (
  alert_id uuid,
  user_id uuid,
  spot_id uuid,
  spot_name text,
  lat double precision,
  lon double precision,
  min_kn smallint,
  max_kn smallint,
  dirs text[],
  quiet_from smallint,
  quiet_to smallint
) language sql stable security definer set search_path = public as $$
  select a.id, a.user_id, a.spot_id, s.name, s.lat, s.lon,
         a.min_kn, a.max_kn, a.dirs, a.quiet_from, a.quiet_to
  from public.wind_alerts a
  join public.spots s on s.id = a.spot_id
  where a.enabled
    and (a.last_notified_at is null or a.last_notified_at < now() - interval '6 hours')
  order by a.created_at
  limit 500;
$$;

create or replace function public.wind_alert_mark_notified(p_alert uuid)
returns void language sql security definer set search_path = public as $$
  update public.wind_alerts set last_notified_at = now(), updated_at = now() where id = p_alert;
$$;

revoke execute on function public.wind_alerts_due() from public, anon, authenticated;
revoke execute on function public.wind_alert_mark_notified(uuid) from public, anon, authenticated;
grant execute on function public.wind_alerts_due() to service_role;
grant execute on function public.wind_alert_mark_notified(uuid) to service_role;

-- Job orario. URL e secret vengono da Vault: nessuna credenziale nel file
-- di migration (che e' versionato). Finche' i due segreti non esistono il
-- job gira e fallisce, visibile in cron.job_run_details — nessun dato perso,
-- semplicemente nessuna notifica.
select cron.schedule('wind-alerts-hourly', '7 * * * *', $cron$
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name = 'wind_alerts_function_url'),
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-push-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'push_cron_secret')
    ),
    body := '{}'::jsonb
  );
$cron$);
