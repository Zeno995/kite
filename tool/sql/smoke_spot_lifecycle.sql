-- Smoke: ciclo di vita di uno spot proposto (approva / rifiuta / unisci).
-- Gira sul progetto reale come service_role, in transazione, e fa rollback:
-- non lascia righe. Uso: tool/db.sh psql -f tool/sql/smoke_spot_lifecycle.sql
begin;

insert into auth.users (id, email) values
  ('cccccccc-cccc-4ccc-8ccc-cccccccccccc', 'smoke-spot@test.local');
-- Il trigger on_auth_user_created ha già creato la riga profiles per questo
-- id (username null): un insert semplice qui violerebbe profiles_pkey, come
-- documentato in 40_rls_spots_test.sql. Upsert sullo username voluto.
insert into public.profiles (id, username) values
  ('cccccccc-cccc-4ccc-8ccc-cccccccccccc', 'smoke_spot')
on conflict (id) do update set username = excluded.username;

insert into public.spots (id, name, lat, lon, source, attribution, status, kind, created_by, proposed_at)
values
  ('dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'Smoke Pending', 45.0, 9.0,
   'community', 'smoke', 'pending', 'spot', 'cccccccc-cccc-4ccc-8ccc-cccccccccccc', now()),
  ('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee', 'Smoke Canonico', 45.0, 9.0,
   'curated', 'smoke', 'public', 'spot', null, null);

-- ── 1. approva ───────────────────────────────────────────────────────
select public.spot_approve('dddddddd-dddd-4ddd-8ddd-dddddddddddd');
select 'approve' as caso,
       status = 'public' as ok_status,
       rejected_reason is null as ok_reason
  from public.spots where id = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';

-- ── 2. rifiuta ───────────────────────────────────────────────────────
select public.spot_reject('dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'esiste gia'' come Smoke Canonico');
select 'reject' as caso,
       status = 'rejected' as ok_status,
       rejected_reason is not null as ok_reason
  from public.spots where id = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';

-- ── 3. merge nel caso cattivo ────────────────────────────────────────
-- Entrambi gli spot hanno un gruppo E un'allerta dello stesso utente: è dove
-- l'unique di spot_groups (20260908110000) e i cascade si scontrano.
update public.spots set status = 'pending'
 where id = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';

-- `spot_groups.name` e' NOT NULL, fra 3 e 60 caratteri, e dal 2026-09-08
-- esiste `spot_groups_spot_uniq unique (spot_id)`: un solo gruppo per spot.
insert into public.spot_groups (id, spot_id, name, created_by) values
  ('f1111111-1111-4111-8111-111111111111', 'dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'Gruppo Pending',  'cccccccc-cccc-4ccc-8ccc-cccccccccccc'),
  ('f2222222-2222-4222-8222-222222222222', 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee', 'Gruppo Canonico', 'cccccccc-cccc-4ccc-8ccc-cccccccccccc');
insert into public.group_members (group_id, user_id, role) values
  ('f1111111-1111-4111-8111-111111111111', 'cccccccc-cccc-4ccc-8ccc-cccccccccccc', 'admin'),
  ('f2222222-2222-4222-8222-222222222222', 'cccccccc-cccc-4ccc-8ccc-cccccccccccc', 'admin');

-- Colonne `min_kn`/`max_kn` (nodi), non `_kt`. E c'e' `unique (user_id,
-- spot_id)`: e' il vincolo che fa fallire una spot_merge ingenua.
insert into public.wind_alerts (user_id, spot_id, min_kn, max_kn) values
  ('cccccccc-cccc-4ccc-8ccc-cccccccccccc', 'dddddddd-dddd-4ddd-8ddd-dddddddddddd', 12, 25),
  ('cccccccc-cccc-4ccc-8ccc-cccccccccccc', 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee', 12, 25);

insert into public.sessions
  (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values
  ('smoke-spot-sess-0001', 'cccccccc-cccc-4ccc-8ccc-cccccccccccc', 'kite',
   'dddddddd-dddd-4ddd-8ddd-dddddddddddd', now() - interval '2 hours', 1800, 'public', now());

select public.spot_merge('dddddddd-dddd-4ddd-8ddd-dddddddddddd',
                         'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee');

select 'merge' as caso,
       (select count(*) from public.spots
         where id = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd') = 0 as pending_cancellato,
       (select spot_id from public.sessions where id = 'smoke-spot-sess-0001')
         = 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee' as sessione_ripuntata,
       (select count(*) from public.spot_groups
         where spot_id = 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee') = 1 as un_solo_gruppo,
       (select count(*) from public.group_members
         where group_id = 'f2222222-2222-4222-8222-222222222222') = 1 as membri_fusi_senza_duplicati,
       (select count(*) from public.wind_alerts
         where user_id = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc') = 1 as una_sola_allerta;

rollback;
