-- Smoke: ciclo di vita di uno spot proposto (approva / rifiuta / unisci).
-- Gira sul progetto reale come service_role, in transazione, e fa rollback:
-- non lascia righe. Uso: tool/db.sh psql -f tool/sql/smoke_spot_lifecycle.sql
begin;

-- U1 propone lo spot e possiede la sessione; U2 è il secondo utente che
-- serve a rendere discriminante il caso cattivo del merge (fix round 1: con
-- un solo utente coinvolto in entrambi i gruppi/allerte, i conteggi finali
-- coincidevano sia che la fusione avvenisse sia che le righe del pending
-- venissero semplicemente distrutte dal cascade).
insert into auth.users (id, email) values
  ('cccccccc-cccc-4ccc-8ccc-cccccccccccc', 'smoke-spot@test.local'),
  ('a9a9a9a9-a9a9-4a9a-8a9a-a9a9a9a9a9a9', 'smoke-spot-u2@test.local');
-- Il trigger on_auth_user_created ha già creato la riga profiles per questi
-- id (username null): un insert semplice qui violerebbe profiles_pkey, come
-- documentato in 40_rls_spots_test.sql. Upsert sullo username voluto.
insert into public.profiles (id, username) values
  ('cccccccc-cccc-4ccc-8ccc-cccccccccccc', 'smoke_spot'),
  ('a9a9a9a9-a9a9-4a9a-8a9a-a9a9a9a9a9a9', 'smoke_spot_u2')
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
-- Entrambi gli spot hanno un gruppo E un'allerta: è dove l'unique di
-- spot_groups (20260908110000) e i cascade si scontrano. U1 è admin del
-- gruppo pending e semplice member di quello canonico; U2 è già admin del
-- gruppo canonico. Così la fusione dev'essere osservabile su due fronti
-- distinti: U1 arriva da fuori e non va promosso, U2 c'era già e non va
-- retrocesso. Stesso schema per le allerte: U1 sul pending, U2 sul
-- canonico, utenti diversi così il ripuntamento di U1 non collide con
-- l'unique (user_id, spot_id) e resta visibile nel conteggio finale.
update public.spots set status = 'pending'
 where id = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';

-- `spot_groups.name` e' NOT NULL, fra 3 e 60 caratteri, e dal 2026-09-08
-- esiste `spot_groups_spot_uniq unique (spot_id)`: un solo gruppo per spot.
insert into public.spot_groups (id, spot_id, name, created_by) values
  ('f1111111-1111-4111-8111-111111111111', 'dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'Gruppo Pending',  'cccccccc-cccc-4ccc-8ccc-cccccccccccc'),
  ('f2222222-2222-4222-8222-222222222222', 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee', 'Gruppo Canonico', 'a9a9a9a9-a9a9-4a9a-8a9a-a9a9a9a9a9a9');
insert into public.group_members (group_id, user_id, role) values
  ('f1111111-1111-4111-8111-111111111111', 'cccccccc-cccc-4ccc-8ccc-cccccccccccc', 'admin'),
  ('f1111111-1111-4111-8111-111111111111', 'a9a9a9a9-a9a9-4a9a-8a9a-a9a9a9a9a9a9', 'member'),
  ('f2222222-2222-4222-8222-222222222222', 'a9a9a9a9-a9a9-4a9a-8a9a-a9a9a9a9a9a9', 'admin');

-- Colonne `min_kn`/`max_kn` (nodi), non `_kt`. E c'e' `unique (user_id,
-- spot_id)`: e' il vincolo che fa fallire una spot_merge ingenua.
insert into public.wind_alerts (user_id, spot_id, min_kn, max_kn) values
  ('cccccccc-cccc-4ccc-8ccc-cccccccccccc', 'dddddddd-dddd-4ddd-8ddd-dddddddddddd', 12, 25),
  ('a9a9a9a9-a9a9-4a9a-8a9a-a9a9a9a9a9a9', 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee', 12, 25);

insert into public.sessions
  (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values
  ('smoke-spot-sess-0001', 'cccccccc-cccc-4ccc-8ccc-cccccccccccc', 'kite',
   'dddddddd-dddd-4ddd-8ddd-dddddddddddd', now() - interval '2 hours', 1800, 'public', now());

select public.spot_merge('dddddddd-dddd-4ddd-8ddd-dddddddddddd',
                         'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee');

-- Le ultime quattro colonne sono quelle che una "fusione finta" (solo
-- `delete from spots where id = pending`, senza alcun ripuntamento) non
-- supererebbe: col cascade il gruppo pending si porta via anche U1 e U2
-- resterebbe solo (1 membro, non 2) e l'allerta di U1 sparirebbe con lui
-- (1 allerta sul canonico, non 2). `un_solo_gruppo` da sola non basta a
-- smascherarla (resta vera in entrambi i casi: il gruppo pending sparisce
-- comunque), per questo serve il conteggio dei membri.
select 'merge' as caso,
       (select count(*) from public.spots
         where id = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd') = 0 as pending_cancellato,
       (select spot_id from public.sessions where id = 'smoke-spot-sess-0001')
         = 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee' as sessione_ripuntata,
       (select count(*) from public.spot_groups
         where spot_id = 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee') = 1 as un_solo_gruppo,
       (select count(*) from public.group_members
         where group_id = 'f2222222-2222-4222-8222-222222222222') = 2 as due_membri_gruppo_canonico,
       (select role from public.group_members
         where group_id = 'f2222222-2222-4222-8222-222222222222'
           and user_id = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc')
         is not distinct from 'member' as u1_arriva_come_member,
       (select role from public.group_members
         where group_id = 'f2222222-2222-4222-8222-222222222222'
           and user_id = 'a9a9a9a9-a9a9-4a9a-8a9a-a9a9a9a9a9a9')
         is not distinct from 'admin' as u2_resta_admin,
       (select count(*) from public.wind_alerts
         where spot_id = 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee') = 2 as due_allerte_sul_canonico;

rollback;
