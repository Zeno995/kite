-- Smoke test per 20260908180000_account_privacy.sql.
-- `tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_account_privacy.sql`
--
-- Tecnica identica a smoke_social.sql: transazione + rollback, utenti finti in
-- auth.users dentro la transazione (il trigger on_auth_user_created crea i
-- profili), `set local role` + set_config('request.jwt.claims', ...) per
-- impersonare authenticated/anon, blocchi `do $$ ... $$` come assert (un
-- `raise exception` fa uscire psql con exit code != 0 grazie a ON_ERROR_STOP).
\set ON_ERROR_STOP on

begin;

-- ============================================================
-- Setup (ruolo postgres)
-- ============================================================
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-0000000000a1', 'reporter@smoke.test'),
  ('b0000000-0000-0000-0000-0000000000b1', 'target@smoke.test');

insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('c0000000-0000-0000-0000-0000000000c1', 'Smoke Spot Privacy', 45.4, 9.2, 'IT', 'community', 'smoke');

-- Tre sessioni del target: `reports_uniq` è UNIQUE (reporter_id, target_kind,
-- target_id), quindi le tre segnalazioni sotto hanno bisogno di tre bersagli
-- distinti.
insert into public.sessions
  (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values
  ('sess-privacy-smoke01', 'b0000000-0000-0000-0000-0000000000b1', 'kite',
   'c0000000-0000-0000-0000-0000000000c1', now(), 900, 'public', now()),
  ('sess-privacy-smoke02', 'b0000000-0000-0000-0000-0000000000b1', 'kite',
   'c0000000-0000-0000-0000-0000000000c1', now(), 900, 'public', now()),
  ('sess-privacy-smoke03', 'b0000000-0000-0000-0000-0000000000b1', 'wing',
   'c0000000-0000-0000-0000-0000000000c1', now(), 900, 'public', now());

-- Gruppo creato dal target: dopo la sua cancellazione deve sopravvivere con
-- created_by = null.
insert into public.spot_groups (id, spot_id, name, created_by)
values ('d0000000-0000-0000-0000-0000000000d1', 'c0000000-0000-0000-0000-0000000000c1',
        'Smoke Group Privacy', 'b0000000-0000-0000-0000-0000000000b1');

-- Tre segnalazioni del reporter: una aperta, una risolta di ieri, una
-- risolta da 100 giorni (l'unica che la retention deve rimuovere).
insert into public.reports (id, reporter_id, target_kind, target_id, reason, status, created_at)
values
  ('e0000000-0000-0000-0000-0000000000e1', 'a0000000-0000-0000-0000-0000000000a1',
   'session', 'sess-privacy-smoke01', 'spam', 'open', now()),
  ('e0000000-0000-0000-0000-0000000000e2', 'a0000000-0000-0000-0000-0000000000a1',
   'session', 'sess-privacy-smoke02', 'abuse', 'resolved', now() - interval '1 day'),
  ('e0000000-0000-0000-0000-0000000000e3', 'a0000000-0000-0000-0000-0000000000a1',
   'session', 'sess-privacy-smoke03', 'other', 'resolved', now() - interval '100 days');

-- Quarta segnalazione, sul PROFILO del target: finché il profilo esiste la
-- retention non la tocca; quando il profilo sparisce (blocco 4) sì.
insert into public.reports (id, reporter_id, target_kind, target_id, reason, status, created_at)
values
  ('e0000000-0000-0000-0000-0000000000e4', 'a0000000-0000-0000-0000-0000000000a1',
   'profile', 'b0000000-0000-0000-0000-0000000000b1', 'abuse', 'open', now());

-- ============================================================
-- 1. Colonne di consenso su profiles
-- ============================================================
do $$
begin
  if not exists (select 1 from information_schema.columns
                 where table_schema = 'public' and table_name = 'profiles'
                   and column_name = 'consent_at') then
    raise exception 'profiles.consent_at mancante';
  end if;
  if not exists (select 1 from information_schema.columns
                 where table_schema = 'public' and table_name = 'profiles'
                   and column_name = 'age_confirmed_at') then
    raise exception 'profiles.age_confirmed_at mancante';
  end if;
end $$;

-- ============================================================
-- 2. Il reporter legge e ritira solo le proprie segnalazioni aperte
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"a0000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);

do $$
declare n int;
begin
  select count(*) into n from public.reports;
  if n <> 4 then
    raise exception 'il reporter dovrebbe vedere le proprie 4 segnalazioni, ne vede %', n;
  end if;
end $$;

-- Ritiro di una segnalazione aperta: consentito.
delete from public.reports where id = 'e0000000-0000-0000-0000-0000000000e1';
do $$
declare n int;
begin
  select count(*) into n from public.reports where id = 'e0000000-0000-0000-0000-0000000000e1';
  if n <> 0 then raise exception 'ritiro della segnalazione aperta non riuscito'; end if;
end $$;

-- Ritiro di una segnalazione già risolta: la policy non la seleziona, 0 righe.
do $$
declare n int;
begin
  delete from public.reports where id = 'e0000000-0000-0000-0000-0000000000e2';
  get diagnostics n = row_count;
  if n <> 0 then raise exception 'una segnalazione risolta non deve essere cancellabile'; end if;
end $$;

-- Un altro utente non vede le segnalazioni altrui.
select set_config('request.jwt.claims',
  '{"sub":"b0000000-0000-0000-0000-0000000000b1","role":"authenticated"}', true);
do $$
declare n int;
begin
  select count(*) into n from public.reports;
  if n <> 0 then raise exception 'segnalazioni altrui visibili (%)', n; end if;
end $$;

-- anon non vede nulla.
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
do $$
declare n int;
begin
  select count(*) into n from public.reports;
  if n <> 0 then raise exception 'anon vede le segnalazioni (%)', n; end if;
end $$;

reset role;

-- ============================================================
-- 3. Retention: solo le risolte da oltre 90 giorni spariscono
-- ============================================================
do $$
declare removed int; remaining int;
begin
  removed := public.purge_expired_reports();
  if removed <> 1 then
    raise exception 'purge_expired_reports doveva rimuovere 1 riga, ne ha rimosse %', removed;
  end if;
  select count(*) into remaining from public.reports
   where id = 'e0000000-0000-0000-0000-0000000000e2';
  if remaining <> 1 then raise exception 'la risolta di ieri non doveva essere toccata'; end if;
  select count(*) into remaining from public.reports
   where id = 'e0000000-0000-0000-0000-0000000000e4';
  if remaining <> 1 then
    raise exception 'la segnalazione su un profilo ancora esistente non doveva essere toccata';
  end if;
end $$;

-- Il job pg_cron esiste.
do $$
begin
  if not exists (select 1 from cron.job where jobname = 'purge-expired-reports') then
    raise exception 'job pg_cron purge-expired-reports non registrato';
  end if;
end $$;

-- ============================================================
-- 4. La cancellazione dell'utente non è più bloccata da spot_groups
-- ============================================================
delete from auth.users where id = 'b0000000-0000-0000-0000-0000000000b1';
do $$
declare owner uuid; n int;
begin
  select created_by into owner from public.spot_groups
   where id = 'd0000000-0000-0000-0000-0000000000d1';
  if owner is not null then
    raise exception 'spot_groups.created_by doveva diventare null, è %', owner;
  end if;
  select count(*) into n from public.profiles where id = 'b0000000-0000-0000-0000-0000000000b1';
  if n <> 0 then raise exception 'profilo non cancellato'; end if;
  select count(*) into n from public.sessions where id = 'sess-privacy-smoke01';
  if n <> 0 then raise exception 'sessioni non cascatate'; end if;
end $$;

-- La segnalazione sul profilo cancellato non gli sopravvive.
do $$
declare removed int; n int;
begin
  removed := public.purge_expired_reports();
  if removed <> 1 then
    raise exception 'la segnalazione sul profilo cancellato doveva sparire, righe rimosse: %', removed;
  end if;
  select count(*) into n from public.reports where id = 'e0000000-0000-0000-0000-0000000000e4';
  if n <> 0 then raise exception 'segnalazione orfana ancora presente'; end if;
end $$;

rollback;
