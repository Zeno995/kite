-- Smoke test per 20260908180000_account_privacy.sql e per il suo fix
-- 20260908190000_reports_resolved_at_and_consent_read.sql.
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

-- Quattro sessioni del target: `reports_uniq` è UNIQUE (reporter_id,
-- target_kind, target_id), quindi le segnalazioni sotto hanno bisogno di
-- altrettanti bersagli distinti.
insert into public.sessions
  (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values
  ('sess-privacy-smoke01', 'b0000000-0000-0000-0000-0000000000b1', 'kite',
   'c0000000-0000-0000-0000-0000000000c1', now(), 900, 'public', now()),
  ('sess-privacy-smoke02', 'b0000000-0000-0000-0000-0000000000b1', 'kite',
   'c0000000-0000-0000-0000-0000000000c1', now(), 900, 'public', now()),
  ('sess-privacy-smoke03', 'b0000000-0000-0000-0000-0000000000b1', 'wing',
   'c0000000-0000-0000-0000-0000000000c1', now(), 900, 'public', now()),
  ('sess-privacy-smoke04', 'b0000000-0000-0000-0000-0000000000b1', 'wing',
   'c0000000-0000-0000-0000-0000000000c1', now(), 900, 'public', now());

-- Gruppo creato dal target: dopo la sua cancellazione deve sopravvivere con
-- created_by = null.
insert into public.spot_groups (id, spot_id, name, created_by)
values ('d0000000-0000-0000-0000-0000000000d1', 'c0000000-0000-0000-0000-0000000000c1',
        'Smoke Group Privacy', 'b0000000-0000-0000-0000-0000000000b1');

-- Quattro segnalazioni del reporter: una aperta, una risolta ieri, una risolta
-- da 100 giorni (l'unica che la retention deve rimuovere) e una CREATA da 100
-- giorni ma risolta ieri — quest'ultima è il caso che la retention contata da
-- `created_at` faceva sparire in anticipo.
insert into public.reports (id, reporter_id, target_kind, target_id, reason, status, created_at)
values
  ('e0000000-0000-0000-0000-0000000000e1', 'a0000000-0000-0000-0000-0000000000a1',
   'session', 'sess-privacy-smoke01', 'spam', 'open', now()),
  ('e0000000-0000-0000-0000-0000000000e2', 'a0000000-0000-0000-0000-0000000000a1',
   'session', 'sess-privacy-smoke02', 'abuse', 'resolved', now() - interval '1 day'),
  ('e0000000-0000-0000-0000-0000000000e3', 'a0000000-0000-0000-0000-0000000000a1',
   'session', 'sess-privacy-smoke03', 'other', 'resolved', now() - interval '100 days'),
  ('e0000000-0000-0000-0000-0000000000e5', 'a0000000-0000-0000-0000-0000000000a1',
   'session', 'sess-privacy-smoke04', 'spam', 'resolved', now() - interval '100 days');

-- Il trigger `reports_stamp_resolved_at` ha appena stampigliato `now()` su
-- tutte e tre le risolte: qui si retrodata la data di risoluzione (l'UPDATE di
-- una riga già `resolved` lascia passare il valore, per progetto).
update public.reports set resolved_at = now() - interval '1 day'
 where id in ('e0000000-0000-0000-0000-0000000000e2',
              'e0000000-0000-0000-0000-0000000000e5');
update public.reports set resolved_at = now() - interval '100 days'
 where id = 'e0000000-0000-0000-0000-0000000000e3';

-- Quinta segnalazione, sul PROFILO del target: finché il profilo esiste la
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

-- Consenso raccolto (lo scriverà E9.6; qui lo simula il ruolo postgres).
update public.profiles
   set consent_at = timestamptz '2026-09-01 10:00:00+00',
       age_confirmed_at = timestamptz '2026-09-01 10:00:01+00'
 where id = 'a0000000-0000-0000-0000-0000000000a1';

-- 1b. Il proprietario RILEGGE il proprio consenso: senza questo, E9.6 può solo
--     riscriverlo alla cieca. Passa da get_my_profile(), non da un grant per
--     colonna (profiles_select è `using (true)`: esporrebbe a tutti le date di
--     consenso di tutti).
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"a0000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);

do $$
declare c timestamptz; a timestamptz;
begin
  select consent_at, age_confirmed_at into c, a from public.get_my_profile();
  if c is distinct from timestamptz '2026-09-01 10:00:00+00' then
    raise exception 'get_my_profile.consent_at atteso 2026-09-01 10:00:00+00, trovato %', c;
  end if;
  if a is distinct from timestamptz '2026-09-01 10:00:01+00' then
    raise exception 'get_my_profile.age_confirmed_at atteso 2026-09-01 10:00:01+00, trovato %', a;
  end if;
end $$;

-- Le stesse colonne restano fuori dalla portata di una SELECT diretta, anche
-- sulla propria riga: il grant per colonna di 20260906105000 non le include.
do $$
begin
  perform consent_at from public.profiles where id = auth.uid();
  raise exception 'profiles.consent_at leggibile via REST da authenticated';
exception
  when insufficient_privilege then null;  -- 42501: atteso
end $$;

-- Un altro utente non ottiene la riga altrui: get_my_profile filtra su auth.uid().
select set_config('request.jwt.claims',
  '{"sub":"b0000000-0000-0000-0000-0000000000b1","role":"authenticated"}', true);
do $$
declare c timestamptz; n int;
begin
  select count(*), max(consent_at) into n, c from public.get_my_profile();
  if n <> 1 then raise exception 'get_my_profile: attesa 1 riga (la propria), trovate %', n; end if;
  if c is not null then
    raise exception 'get_my_profile ha ritornato il consenso di un altro utente (%)', c;
  end if;
end $$;

reset role;

-- 1c. `reports.resolved_at` esiste ed è stampigliata dal trigger, non a mano.
do $$
declare r timestamptz; st text;
begin
  select resolved_at into r from public.reports
   where id = 'e0000000-0000-0000-0000-0000000000e1';
  if r is not null then
    raise exception 'una segnalazione aperta non deve avere resolved_at (%)', r;
  end if;

  -- Risoluzione: il trigger stampiglia la data del passaggio di stato.
  update public.reports set status = 'resolved'
   where id = 'e0000000-0000-0000-0000-0000000000e1';
  select resolved_at into r from public.reports
   where id = 'e0000000-0000-0000-0000-0000000000e1';
  if r is null or r < now() - interval '1 minute' then
    raise exception 'resolved_at non stampigliata alla risoluzione (%)', r;
  end if;

  -- Riapertura: la data se ne va con lo stato.
  update public.reports set status = 'open'
   where id = 'e0000000-0000-0000-0000-0000000000e1';
  select resolved_at, status into r, st from public.reports
   where id = 'e0000000-0000-0000-0000-0000000000e1';
  if r is not null or st <> 'open' then
    raise exception 'riaprendo la segnalazione resolved_at doveva tornare null (% / %)', st, r;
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
  if n <> 5 then
    raise exception 'il reporter dovrebbe vedere le proprie 5 segnalazioni, ne vede %', n;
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
-- 3. Retention: solo le risolte da oltre 90 giorni DALLA RISOLUZIONE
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
  -- Il caso del fix: creata 100 giorni fa, risolta ieri. Con la retention
  -- contata da created_at spariva subito; contata da resolved_at ha ancora 89
  -- giorni davanti.
  select count(*) into remaining from public.reports
   where id = 'e0000000-0000-0000-0000-0000000000e5';
  if remaining <> 1 then
    raise exception 'una segnalazione risolta ieri non deve sparire per la sola età della creazione';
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
