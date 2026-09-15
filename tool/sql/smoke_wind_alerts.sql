-- Smoke test per 20260914090000_wind_alerts.sql +
-- 20260914100000_wind_alerts_limit_upsert.sql.
-- tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_wind_alerts.sql

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('44444444-0000-0000-0000-000000000001', 'wa-a@smoke.test'),
  ('44444444-0000-0000-0000-000000000002', 'wa-b@smoke.test');

insert into public.spots (id, name, lat, lon, country, source, attribution)
select ('55555555-0000-0000-0000-00000000000' || i)::uuid,
       'Smoke Spot ' || i, 37.8 + i, 12.4, 'IT', 'community', 'smoke'
from generate_series(1, 6) as i;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"44444444-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- ============================================================
-- 1. Un alert proprio si crea; uno per conto d'altri no.
-- ============================================================
insert into public.wind_alerts (user_id, spot_id, min_kn)
values ('44444444-0000-0000-0000-000000000001', '55555555-0000-0000-0000-000000000001', 18);

do $$
begin
  insert into public.wind_alerts (user_id, spot_id, min_kn)
  values ('44444444-0000-0000-0000-000000000002', '55555555-0000-0000-0000-000000000002', 18);
  raise exception 'wind_alerts: A ha creato un alert per B';
exception
  when insufficient_privilege then
    raise notice 'OK: wind_alerts nega la scrittura per conto di altri';
end $$;

-- ============================================================
-- 2. Un solo alert per (utente, spot).
-- ============================================================
do $$
begin
  insert into public.wind_alerts (user_id, spot_id, min_kn)
  values ('44444444-0000-0000-0000-000000000001', '55555555-0000-0000-0000-000000000001', 25);
  raise exception 'wind_alerts: due alert per lo stesso spot';
exception
  when unique_violation then
    raise notice 'OK: un solo alert per spot';
end $$;

-- ============================================================
-- 3. Massimo 5 alert per utente.
-- ============================================================
insert into public.wind_alerts (user_id, spot_id, min_kn)
select '44444444-0000-0000-0000-000000000001',
       ('55555555-0000-0000-0000-00000000000' || i)::uuid, 18
from generate_series(2, 5) as i;

do $$
begin
  insert into public.wind_alerts (user_id, spot_id, min_kn)
  values ('44444444-0000-0000-0000-000000000001', '55555555-0000-0000-0000-000000000006', 18);
  raise exception 'wind_alerts: sesto alert accettato';
exception
  when others then
    if sqlerrm not like '%wind_alerts_limit%' then raise; end if;
    raise notice 'OK: massimo 5 alert per utente';
end $$;

-- ============================================================
-- 4. Al massimo dei 5 alert si modifica ancora quelli che si hanno:
--    l'upsert sullo stesso spot non conta se stesso (trigger BEFORE INSERT
--    su `on conflict do update`).
-- ============================================================
do $$
declare v_min smallint;
begin
  insert into public.wind_alerts (user_id, spot_id, min_kn)
  values ('44444444-0000-0000-0000-000000000001', '55555555-0000-0000-0000-000000000001', 25)
  on conflict (user_id, spot_id) do update set min_kn = excluded.min_kn;

  select min_kn into v_min from public.wind_alerts
   where user_id = '44444444-0000-0000-0000-000000000001'
     and spot_id = '55555555-0000-0000-0000-000000000001';
  if v_min <> 25 then raise exception 'wind_alerts: soglia non aggiornata (%)', v_min; end if;
  raise notice 'OK: con 5 alert attivi la soglia di uno esistente si aggiorna ancora';
end $$;

-- ============================================================
-- 5. B non vede gli alert di A.
-- ============================================================
select set_config('request.jwt.claims', '{"sub":"44444444-0000-0000-0000-000000000002","role":"authenticated"}', true);
do $$
declare n integer;
begin
  select count(*) into n from public.wind_alerts;
  if n <> 0 then raise exception 'wind_alerts: B vede % alert di A', n; end if;
  raise notice 'OK: wind_alerts invisibili agli altri utenti';
end $$;

-- ============================================================
-- 6. wind_alerts_due: solo service_role, e rispetta la finestra di 6 ore.
-- ============================================================
do $$
begin
  perform public.wind_alerts_due();
  raise exception 'wind_alerts_due: un authenticated ha potuto chiamarla';
exception
  when insufficient_privilege then
    raise notice 'OK: wind_alerts_due nega EXECUTE ad authenticated';
end $$;

reset role;

do $$
declare n integer; v_alert uuid;
begin
  select count(*) into n from public.wind_alerts_due();
  if n <> 5 then raise exception 'wind_alerts_due: attesi 5 alert, trovati %', n; end if;

  select alert_id into v_alert from public.wind_alerts_due() limit 1;
  perform public.wind_alert_mark_notified(v_alert);
  select count(*) into n from public.wind_alerts_due();
  if n <> 4 then raise exception 'wind_alerts_due: dopo la notifica attesi 4, trovati %', n; end if;
  raise notice 'OK: wind_alerts_due rispetta la finestra di silenzio di 6 ore';
end $$;

rollback;

\echo 'SMOKE WIND ALERTS: tutti i controlli superati.'
