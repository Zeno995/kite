-- pgTAP — visibilità degli spot: colonne, vincoli, RLS, nearby_spots.
begin;
create extension if not exists pgtap;
select plan(32);

-- ── Colonne e default ────────────────────────────────────────────────
select has_column('public', 'spots', 'status', 'spots.status esiste');
select has_column('public', 'spots', 'created_by', 'spots.created_by esiste');
select has_column('public', 'spots', 'kind', 'spots.kind esiste');
select has_column('public', 'spots', 'admin_area', 'spots.admin_area esiste');
select has_column('public', 'spots', 'name_norm', 'spots.name_norm esiste');

-- Una riga inserita da service_role senza status nasce pubblica: è ciò che
-- tiene in piedi le 290 righe esistenti e il seed senza backfill.
insert into public.spots (id, name, lat, lon, source, attribution)
values ('11111111-1111-4111-8111-111111111111', 'pgTAP Default', 45.0, 9.0, 'community', 'pgtap');

select is(
  (select status from public.spots where id = '11111111-1111-4111-8111-111111111111'),
  'public',
  'una riga senza status esplicito nasce public'
);

-- ── Dati di scena ────────────────────────────────────────────────────
-- C è dedicata al limite di 5 pending (fix round 1): parte da zero proposte
-- per non dover tenere conto delle righe di scena già assegnate ad A.
insert into auth.users (id, email) values
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'pgtap-spot-a@test.local'),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'pgtap-spot-b@test.local'),
  ('cccccccc-cccc-4ccc-8ccc-cccccccccccc', 'pgtap-spot-c@test.local');
-- Il trigger on_auth_user_created (public.handle_new_user) ha già creato la
-- riga profiles per ciascun id appena inserito in auth.users (con username
-- null): un insert semplice qui violerebbe profiles_pkey. L'upsert imposta
-- lo username voluto sulla riga già esistente.
insert into public.profiles (id, username) values
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'pgtap_spot_a'),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'pgtap_spot_b'),
  ('cccccccc-cccc-4ccc-8ccc-cccccccccccc', 'pgtap_spot_c')
on conflict (id) do update set username = excluded.username;

insert into public.spots (id, name, lat, lon, country, source, attribution, status, kind, created_by)
values
  ('22222222-2222-4222-8222-222222222222', 'pgTAP Pubblico', 45.10, 9.10, 'IT', 'community', 'pgtap', 'public',  'spot',   null),
  ('33333333-3333-4333-8333-333333333333', 'pgTAP Pending A', 45.11, 9.11, 'IT', 'community', 'pgtap', 'pending', 'spot',   'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
  ('44444444-4444-4444-8444-444444444444', 'pgTAP Scuola',   45.12, 9.12, 'IT', 'osm',       'pgtap', 'public',  'school', null),
  ('55555555-5555-4555-8555-555555555551', 'pgTAP Frejus Cafe', 45.13, 9.13, 'IT', 'community', 'pgtap', 'public', 'spot', null),
  -- Rifiutato dal founder (I2): deve restare fuori da nearby_spots anche
  -- per il suo stesso autore, a differenza del pending qui sopra.
  ('66666666-6666-4666-8666-666666666666', 'pgTAP Rifiutato A', 45.14, 9.14, 'IT', 'community', 'pgtap', 'rejected', 'spot', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
update public.spots set name = 'pgTAP Fréjus Café'
 where id = '55555555-5555-4555-8555-555555555551';

-- ── Utente A: vede il proprio pending ────────────────────────────────
select set_config('request.jwt.claims',
  '{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","role":"authenticated"}', true);
set local role authenticated;

select ok(auth.uid() = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'::uuid,
          'la sezione gira davvero come utente A');
select isnt_empty(
  $$select 1 from public.spots where id = '33333333-3333-4333-8333-333333333333'$$,
  'A vede il proprio spot pending');
select isnt_empty(
  $$select 1 from public.spots where id = '22222222-2222-4222-8222-222222222222'$$,
  'A vede gli spot pubblici');

-- ── I2: nearby_spots non espone i propri RIFIUTATI, ma resta a mostrare i
-- propri pending ─────────────────────────────────────────────────────────
-- `nearby_spots` è security definer (bypassa la RLS): senza il predicato
-- corretto uno spot che il founder ha esplicitamente rifiutato continuerebbe
-- ad agganciarsi alle sessioni del suo stesso autore e a comparire fra i
-- candidati anti-duplicato.
select is_empty(
  $$select 1 from public.nearby_spots(45.14, 9.14, 5000, 25)
     where id = '66666666-6666-4666-8666-666666666666'$$,
  'nearby_spots non espone il proprio spot rifiutato, nemmeno al suo autore (I2)');
select isnt_empty(
  $$select 1 from public.nearby_spots(45.11, 9.11, 5000, 25)
     where id = '33333333-3333-4333-8333-333333333333'$$,
  'nearby_spots continua a esporre il proprio spot pending (I2, non una regressione)');

-- L'insert legale passa e nasce pending.
insert into public.spots (name, lat, lon, source, kind, status, created_by, proposed_at)
values ('pgTAP Proposta A', 45.20, 9.20, 'community', 'spot', 'pending',
        'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', now());
select is(
  (select status from public.spots where name = 'pgTAP Proposta A'),
  'pending', 'la proposta di A nasce pending');

-- Nessuno si auto-approva.
select throws_ok(
  $$insert into public.spots (name, lat, lon, source, kind, status, created_by)
    values ('pgTAP Auto', 45.3, 9.3, 'community', 'spot', 'public',
            'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa')$$,
  '42501', null, 'insert con status=public rifiutato');

-- Nessuno si finge OSM.
select throws_ok(
  $$insert into public.spots (name, lat, lon, source, kind, status, created_by)
    values ('pgTAP Finto OSM', 45.3, 9.3, 'osm', 'spot', 'pending',
            'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa')$$,
  '42501', null, 'insert con source=osm rifiutato');

-- Nessuno si marca scuola (kind decide chi entra in ricerca).
select throws_ok(
  $$insert into public.spots (name, lat, lon, source, kind, status, created_by)
    values ('pgTAP Finta Scuola', 45.3, 9.3, 'community', 'school', 'pending',
            'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa')$$,
  '42501', null, 'insert con kind=school rifiutato');

-- Nessuno propone a nome di un altro.
select throws_ok(
  $$insert into public.spots (name, lat, lon, source, kind, status, created_by)
    values ('pgTAP Per B', 45.3, 9.3, 'community', 'spot', 'pending',
            'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb')$$,
  '42501', null, 'insert con created_by altrui rifiutato');

-- ── I4: la policy limitava il nome trimmato ma non altro ─────────────────
-- Ciascuno di questi insert è altrimenti legale (stesso utente, pending,
-- community, kind spot, nessuna banned word): cambia un solo campo rispetto
-- a un insert che passerebbe, isolando esattamente il predicato nuovo.

-- Imbottire di spazi un nome valido aggirava il limite di 60: il CHECK
-- esistente guarda solo `char_length(trim(name))`.
select throws_ok(
  $$insert into public.spots (name, lat, lon, source, kind, status, created_by, proposed_at)
    values (repeat(' ', 100) || 'ab', 45.3, 9.3, 'community', 'spot', 'pending',
            'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', now())$$,
  '42501', null, 'nome imbottito di spazi (trim valido, grezzo oltre 60) rifiutato');

-- `country` non aveva alcun limite: fino a 1 GB.
select throws_ok(
  $$insert into public.spots (name, lat, lon, source, kind, status, created_by, proposed_at, country)
    values ('pgTAP Country Lungo', 45.3, 9.3, 'community', 'spot', 'pending',
            'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', now(), 'ITA')$$,
  '42501', null, 'country oltre 2 caratteri (ISO-3166-1 alpha-2) rifiutato');

-- `attribution` non aveva alcun limite: fino a 1 GB.
select throws_ok(
  $$insert into public.spots (name, lat, lon, source, kind, status, created_by, proposed_at, attribution)
    values ('pgTAP Attribution Lunga', 45.3, 9.3, 'community', 'spot', 'pending',
            'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', now(), repeat('x', 201))$$,
  '42501', null, 'attribution oltre 200 caratteri rifiutata');

-- `proposed_at` arrivava dal client (o mancava): la coda di moderazione
-- ordina proprio su quel campo, quindi NULL la manda fuori posto.
select throws_ok(
  $$insert into public.spots (name, lat, lon, source, kind, status, created_by)
    values ('pgTAP Senza Data', 45.3, 9.3, 'community', 'spot', 'pending',
            'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa')$$,
  '42501', null, 'proposed_at NULL rifiutato');

-- Update e delete diretti restano chiusi. Attenzione: senza alcuna policy di
-- UPDATE la riga non alza 42501, sparisce e basta (stesso comportamento
-- documentato in 10_rls_sessions_test.sql per lo stesso scenario). Si conta
-- quindi quante righe l'UPDATE ha davvero toccato: zero.
select results_eq(
  $$with u as (update public.spots set status = 'public'
                where id = '33333333-3333-4333-8333-333333333333' returning 1)
    select count(*)::bigint from u$$,
  $$values (0::bigint)$$,
  'update diretto rifiutato');

-- Le RPC di moderazione (20260917092000) sono riservate a service_role: il
-- revoke esplicito da authenticated/anon deve valere davvero, non solo sulla
-- carta.
select throws_ok(
  $$select public.spot_approve('33333333-3333-4333-8333-333333333333')$$,
  '42501', null, 'spot_approve non e'' eseguibile da authenticated');

-- ── Utente C: il limite di 5 pending non si bypassa (fix round 1) ─────
-- Il with check di spots_propose conta i pending con la subquery della
-- policy, che usa lo snapshot dell'istruzione e NON vede le righe sorelle
-- inserite dallo stesso comando: un insert multi-riga con 8 pending passava
-- (esattamente ciò che genera `supabase-js .insert([...])`). Il trigger
-- AFTER INSERT su spots chiude il buco perché, da constraint trigger, scatta
-- a fine istruzione: a quel punto tutte le righe del batch esistono già e il
-- conteggio le vede tutte.
select set_config('request.jwt.claims',
  '{"sub":"cccccccc-cccc-4ccc-8ccc-cccccccccccc","role":"authenticated"}', true);
set local role authenticated;

select throws_ok(
  $$insert into public.spots (name, lat, lon, source, kind, status, created_by, proposed_at)
    select 'pgTAP Bulk ' || g, 45.30, 9.30, 'community', 'spot', 'pending',
           'cccccccc-cccc-4ccc-8ccc-cccccccccccc', now()
      from generate_series(1, 8) g$$,
  'P0001', null, 'insert multi-riga con 8 pending rifiutato dal trigger');

-- Cinque proposte a riga singola (istruzioni separate, non un batch): il
-- limite non deve mordere prima del dovuto.
insert into public.spots (name, lat, lon, source, kind, status, created_by, proposed_at)
values ('pgTAP Limite 1', 45.30, 9.30, 'community', 'spot', 'pending', 'cccccccc-cccc-4ccc-8ccc-cccccccccccc', now());
insert into public.spots (name, lat, lon, source, kind, status, created_by, proposed_at)
values ('pgTAP Limite 2', 45.30, 9.30, 'community', 'spot', 'pending', 'cccccccc-cccc-4ccc-8ccc-cccccccccccc', now());
insert into public.spots (name, lat, lon, source, kind, status, created_by, proposed_at)
values ('pgTAP Limite 3', 45.30, 9.30, 'community', 'spot', 'pending', 'cccccccc-cccc-4ccc-8ccc-cccccccccccc', now());
insert into public.spots (name, lat, lon, source, kind, status, created_by, proposed_at)
values ('pgTAP Limite 4', 45.30, 9.30, 'community', 'spot', 'pending', 'cccccccc-cccc-4ccc-8ccc-cccccccccccc', now());
insert into public.spots (name, lat, lon, source, kind, status, created_by, proposed_at)
values ('pgTAP Limite 5', 45.30, 9.30, 'community', 'spot', 'pending', 'cccccccc-cccc-4ccc-8ccc-cccccccccccc', now());
select is(
  (select count(*)::int from public.spots
    where created_by = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc' and status = 'pending'),
  5, 'cinque proposte a riga singola passano: il limite non morde prima del dovuto');

-- L'invariante originale (a riga singola) continua a valere dopo il fix.
-- Qui a fermare l'insert è ancora il WITH CHECK (42501): per un insert a
-- riga singola il conteggio pre-esistente è già corretto (istruzioni
-- sequenziali, non righe sorelle dello stesso comando), quindi il filtro a
-- buon mercato intercetta il caso comune prima ancora che il trigger giri.
select throws_ok(
  $$insert into public.spots (name, lat, lon, source, kind, status, created_by, proposed_at)
    values ('pgTAP Limite 6', 45.30, 9.30, 'community', 'spot', 'pending',
            'cccccccc-cccc-4ccc-8ccc-cccccccccccc', now())$$,
  '42501', null, 'il sesto pending a riga singola viene rifiutato');

-- ── Utente B: non vede il pending di A ───────────────────────────────
select set_config('request.jwt.claims',
  '{"sub":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb","role":"authenticated"}', true);
set local role authenticated;

select is_empty(
  $$select 1 from public.spots where id = '33333333-3333-4333-8333-333333333333'$$,
  'B non vede il pending di A');
select is_empty(
  $$select 1 from public.nearby_spots(45.11, 9.11, 50000, 25)
     where id = '33333333-3333-4333-8333-333333333333'$$,
  'nearby_spots non espone il pending di A a B (e'' security definer: bypassa la RLS)');

-- ── Guest ────────────────────────────────────────────────────────────
select set_config('request.jwt.claims', '', true);
set local role anon;
select ok(auth.uid() is null, 'la sezione guest gira davvero da anon');
select is_empty(
  $$select 1 from public.spots where status = 'pending'$$,
  'anon non vede alcun pending');

-- ── spots_search ─────────────────────────────────────────────────────
select is_empty(
  $$select 1 from public.spots_search('pgTAP Scuola', 20)$$,
  'spots_search esclude kind=school');
select isnt_empty(
  $$select 1 from public.spots_search('frejus', 20)$$,
  'spots_search e'' accent-insensitive: "frejus" trova "Fréjus"');

-- ── M3: escape dei metacaratteri LIKE ────────────────────────────────────
-- `%` è un metacarattere di LIKE: senza l'escape, `spots_search('%', 50)`
-- restituisce fino a 50 righe qualsiasi, rompendo l'invariante "mai
-- sfogliare tutto" che `spot_repository.dart` dichiara esplicitamente. Gira
-- da anon (nessun pending visibile): ogni riga pubblica esistente nel DB
-- reale, dentro questa stessa transazione, sarebbe un falso positivo se
-- l'escape mancasse.
select is_empty(
  $$select 1 from public.spots_search('%', 50)$$,
  'spots_search fa l''escape di %: non restituisce tutto (M3)');

select * from finish();
rollback;
