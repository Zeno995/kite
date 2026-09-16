# Spot: copertura italiana e proposte degli utenti — piano di implementazione

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** dare all'app una copertura reale degli spot italiani e permettere agli utenti di proporre quelli mancanti, visibili subito a loro e pubblicabili dal founder con un UPDATE dal dashboard Supabase.

**Architecture:** la visibilità vive in colonne su `public.spots` (`status`, `created_by`, `kind`), non in una tabella di proposte separata: le FK esistenti puntano già a `spots.id`, quindi l'approvazione è un solo UPDATE e nulla va ripuntato. La RLS di lettura diventa `status='public' or created_by = auth.uid()`, che da sola produce "pubblici più i miei pending". La ricerca passa da una RPC `spots_search` che centralizza accenti, ranking e filtri. Le operazioni di moderazione sono tre RPC `security definer` senza grant ad `authenticated`.

**Tech Stack:** Postgres 15 su Supabase (RLS, pgTAP), PostgREST, Dart/Flutter con Riverpod, `http` per Overpass e Nominatim.

**Spec:** `docs/superpowers/specs/2026-09-15-spot-proposte-utente-design.md`

## Global Constraints

- Documenti e commenti di codice in **italiano**; le stringhe utente vivono solo negli `.arb` (`lib/l10n/app_it.arb`, `lib/l10n/app_en.arb`) — la guardia `test/l10n/no_hardcoded_strings_test.dart` è mordente e vede tutte e quattro le forme di stringa.
- Migration nominate `supabase/migrations/<AAAAMMGGhhmmss>_<nome>.sql`, applicate con `tool/db.sh push`. Ogni migration è **idempotente** dove può esserlo.
- pgTAP in `supabase/tests/database/`, girano in rollback con `tool/db.sh test`. Ogni file apre con `begin;` … `select plan(N);` e chiude con `select finish(); rollback;`.
- Smoke SQL in `tool/sql/`, eseguiti a mano con `tool/db.sh psql -f <file>` sul progetto reale.
- Test Dart con `flutter test` dalla repo root (il cwd dei test **è** la repo root: `test/tool/import_spots_test.dart` ci conta già sopra).
- `SUPABASE_SERVICE_ROLE_KEY` non compare mai nel client: solo in `tool/` e nelle edge function.
- Nessuna dipendenza nuova in `pubspec.yaml`. Geocoding e Overpass passano da `http`, già presente.
- Attribution ODbL obbligatoria su ogni riga che deriva da OSM o Nominatim: `© OpenStreetMap contributors (ODbL)`.
- Il comportamento onesto sugli errori è un invariante di questo codebase (audit 9): un errore di rete **non** diventa mai una lista vuota né un "non trovato". Si propaga e la UI lo distingue.

## File Structure

**Migration (create):**
- `supabase/migrations/<ts>_spots_proposals.sql` — colonne, vincoli, `immutable_unaccent`, `name_norm`, indici
- `supabase/migrations/<ts>_spots_rls_search.sql` — RLS select/insert, `spots_search`, `nearby_spots` aggiornata
- `supabase/migrations/<ts>_spots_moderation_rpc.sql` — `spot_approve`, `spot_reject`, `spot_merge`
- `supabase/migrations/<ts>_spots_seed_it.sql` — 89 spot curati + backfill `country='IT'`

**Test DB (create):**
- `supabase/tests/database/40_rls_spots_test.sql`
- `tool/sql/smoke_spot_lifecycle.sql`

**Tool (modify):**
- `tool/import_spots.dart` — query Overpass allargata, gestione `remark`
- `tool/src/overpass_parser.dart` — `kind`, valori `sport` multipli

**Dart client (create):**
- `lib/data/community/spot_proposal_repository.dart` — proposta, candidati vicini, geocoding
- `lib/ui/screens/spot/propose_spot_sheet.dart` — sheet di proposta

**Dart client (modify):**
- `lib/domain/community_models.dart` — `SpotInfo.status`, `SpotInfo.adminArea`
- `lib/data/community/spot_repository.dart` — ricerca via RPC
- `lib/ui/foundation/widgets/spot_search_status.dart` — nuovo ramo
- `lib/ui/foundation/widgets/spot_picker_sheet.dart` — pulsante proposta, etichetta pending
- `lib/ui/screens/onboarding/step3_home_spot.dart` — pulsante RIPROVA
- `lib/ui/screens/session/session_detail_screen.dart` — proposta da sessione senza spot
- `lib/l10n/app_it.arb`, `lib/l10n/app_en.arb`, `lib/ui/foundation/l10n_ext.dart`

**Docs (modify):**
- `DEPLOY.md` — sezione import spot e moderazione

---

## Task 1: Colonne di visibilità su `spots`

**Files:**
- Create: `supabase/migrations/20260917090000_spots_proposals.sql`
- Test: `supabase/tests/database/40_rls_spots_test.sql`

**Interfaces:**
- Consumes: niente (primo task)
- Produces: colonne `spots.status` (text, `'public'|'pending'|'rejected'`, default `'public'`), `spots.created_by` (uuid nullable), `spots.kind` (text, `'spot'|'school'`, default `'spot'`), `spots.rejected_reason` (text nullable), `spots.proposed_at` (timestamptz nullable), `spots.admin_area` (text nullable), `spots.name_norm` (text, generata); funzione `public.immutable_unaccent(text) returns text`; vincolo `spots_source_check` che accetta `'curated'`

- [ ] **Step 1: Scrivi il test pgTAP che fallisce**

Crea `supabase/tests/database/40_rls_spots_test.sql`:

```sql
-- pgTAP — visibilità degli spot: colonne, vincoli, RLS, nearby_spots.
begin;
create extension if not exists pgtap;
select plan(6);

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

select finish();
rollback;
```

- [ ] **Step 2: Esegui il test e verifica che fallisca**

Run: `tool/db.sh test`
Expected: FAIL — `has_column` rossa su `status`, `created_by`, `kind`, `admin_area`, `name_norm`.

- [ ] **Step 3: Scrivi la migration**

Crea `supabase/migrations/20260917090000_spots_proposals.sql`:

```sql
-- Spot proposti dagli utenti: colonne di visibilità su `spots`.
--
-- Perché colonne e non una tabella `spot_proposals` separata: sessions,
-- spot_groups, wind_alerts e profiles.home_spot_id hanno già una FK verso
-- `spots.id`. L'utente attacca la sessione allo spot che ha appena proposto,
-- quindi la riga deve esistere in `spots` da subito; con una tabella separata
-- la promozione cambierebbe l'id e costringerebbe a ripuntare ogni FK a ogni
-- approvazione. Così l'approvazione è un solo UPDATE.

alter table public.spots
  add column if not exists status text not null default 'public',
  add column if not exists created_by uuid,
  add column if not exists kind text not null default 'spot',
  add column if not exists rejected_reason text,
  add column if not exists proposed_at timestamptz,
  add column if not exists admin_area text;

alter table public.spots
  add constraint spots_status_valid check (status in ('public','pending','rejected'));
alter table public.spots
  add constraint spots_kind_valid check (kind in ('spot','school'));
alter table public.spots
  add constraint spots_rejected_reason_len check (char_length(rejected_reason) <= 200);
alter table public.spots
  add constraint spots_admin_area_len check (char_length(admin_area) <= 60);

-- `on delete set null`: se l'utente cancella l'account lo spot che ha
-- proposto sopravvive senza autore. Stesso trattamento di
-- `spot_groups.created_by`, verificato nel field test E13 (A82).
alter table public.spots
  add constraint spots_created_by_fk foreign key (created_by)
  references public.profiles(id) on delete set null;

-- Il seed curato è una terza provenienza: non è OSM (nessun osm_id reale) e
-- non è nato dalla community.
alter table public.spots drop constraint spots_source_check;
alter table public.spots add constraint spots_source_check
  check (source in ('osm','community','curated'));

-- ── Ricerca accent-insensitive ───────────────────────────────────────
-- `unaccent()` è STABLE, non IMMUTABLE (dipende dal dizionario installato),
-- quindi Postgres la rifiuta in una colonna generata. Il wrapper la dichiara
-- immutable con search_path fissato: è la ricetta standard, e il search_path
-- esplicito è ciò che la rende sicura da marcare così.
create extension if not exists unaccent;

create or replace function public.immutable_unaccent(p_text text)
returns text
language sql immutable strict parallel safe
set search_path = public, pg_catalog
as $$ select public.unaccent('public.unaccent', p_text) $$;

alter table public.spots
  add column if not exists name_norm text
  generated always as (lower(public.immutable_unaccent(name))) stored;

-- text_pattern_ops serve al match per PREFISSO (`name_norm like 'q%'`), che è
-- metà del ranking di spots_search. Il match per sottostringa resta un seq
-- scan: a ~380 righe è irrilevante, e va detto invece di lasciar credere che
-- l'indice risolva la ricerca.
create index if not exists spots_name_norm_idx
  on public.spots (name_norm text_pattern_ops);

create index if not exists spots_pending_idx
  on public.spots (created_by) where status = 'pending';
```

- [ ] **Step 4: Applica e ri-esegui il test**

Run: `tool/db.sh push && tool/db.sh test`
Expected: PASS — 6/6 su `40_rls_spots_test.sql`, e le altre tre suite pgTAP restano verdi.

- [ ] **Step 5: Verifica che le 290 righe esistenti siano intatte**

Run:
```bash
tool/db.sh psql -X -q -c "select status, kind, count(*) from public.spots group by 1,2;"
tool/db.sh psql -X -q -c "select name, name_norm from public.spots where name like '%é%' limit 3;"
```
Expected: tutte `public`/`spot`, 290 righe; `name_norm` senza accenti (es. `Spot de Kitesurf de Fréjus` → `spot de kitesurf de frejus`).

- [ ] **Step 6: Commit**

```bash
git add supabase/migrations/20260917090000_spots_proposals.sql supabase/tests/database/40_rls_spots_test.sql
git commit -m "feat(db): colonne di visibilita' su spots (status, created_by, kind, name_norm)"
```

---

## Task 2: RLS e RPC di ricerca

**Files:**
- Create: `supabase/migrations/20260917091000_spots_rls_search.sql`
- Modify: `supabase/tests/database/40_rls_spots_test.sql`

**Interfaces:**
- Consumes: colonne del Task 1
- Produces: policy `spots_select` (`status='public' or created_by = auth.uid()`), policy `spots_propose` (insert), funzione `public.spots_search(p_q text, p_limit integer default 20) returns table (id uuid, name text, lat double precision, lon double precision, country text, admin_area text, status text, match_rank integer)`, `public.nearby_spots` che filtra status e kind

- [ ] **Step 1: Estendi il test pgTAP**

In `supabase/tests/database/40_rls_spots_test.sql` cambia `select plan(6);` in `select plan(21);` (6 asserzioni del Task 1 + 15 aggiunte qui) e inserisci, **prima** di `select finish();`:

```sql
-- ── Dati di scena ────────────────────────────────────────────────────
insert into auth.users (id, email) values
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'pgtap-spot-a@test.local'),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'pgtap-spot-b@test.local');
insert into public.profiles (id, username) values
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'pgtap_spot_a'),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'pgtap_spot_b');

insert into public.spots (id, name, lat, lon, country, source, attribution, status, kind, created_by)
values
  ('22222222-2222-4222-8222-222222222222', 'pgTAP Pubblico', 45.10, 9.10, 'IT', 'community', 'pgtap', 'public',  'spot',   null),
  ('33333333-3333-4333-8333-333333333333', 'pgTAP Pending A', 45.11, 9.11, 'IT', 'community', 'pgtap', 'pending', 'spot',   'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
  ('44444444-4444-4444-8444-444444444444', 'pgTAP Scuola',   45.12, 9.12, 'IT', 'osm',       'pgtap', 'public',  'school', null),
  ('55555555-5555-4555-8555-555555555551', 'pgTAP Frejus Cafe', 45.13, 9.13, 'IT', 'community', 'pgtap', 'public', 'spot', null);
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

-- Update e delete diretti restano chiusi.
select throws_ok(
  $$update public.spots set status = 'public'
     where id = '33333333-3333-4333-8333-333333333333'$$,
  '42501', null, 'update diretto rifiutato');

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
```

- [ ] **Step 2: Esegui e verifica il fallimento**

Run: `tool/db.sh test`
Expected: FAIL — `spots_search` non esiste (`42883`), e gli `throws_ok` falliscono perché oggi non c'è alcuna policy di insert (l'insert viene respinto con un messaggio diverso, o la policy manca del tutto).

- [ ] **Step 3: Scrivi la migration**

Crea `supabase/migrations/20260917091000_spots_rls_search.sql`:

```sql
-- RLS della visibilità e RPC di ricerca.

-- ── Lettura: pubblici + i miei pending ───────────────────────────────
-- Questa policy da sola produce il risultato voluto dalla ricerca: il client
-- non deve aggiungere nessun filtro di visibilità.
drop policy if exists spots_select on public.spots;
create policy spots_select on public.spots
  for select to authenticated, anon
  using (status = 'public' or created_by = auth.uid());

-- ── Proposta ─────────────────────────────────────────────────────────
-- Il WITH CHECK è l'unica difesa: non esiste una RPC di proposta, il client
-- fa un insert diretto. Quindi ogni invariante sta qui.
drop policy if exists spots_propose on public.spots;
create policy spots_propose on public.spots
  for insert to authenticated
  with check (
    created_by = auth.uid()
    and status = 'pending'
    and kind = 'spot'
    and source = 'community'
    and osm_id is null
    and rejected_reason is null
    and char_length(trim(name)) between 2 and 60
    and not public.contains_banned_word(name)
    -- La subquery è soggetta a sua volta alla policy di SELECT qui sopra,
    -- che mostra all'utente i propri pending: il conteggio è quindi esatto.
    and (
      select count(*) from public.spots s
       where s.created_by = auth.uid() and s.status = 'pending'
    ) < 5
  );

-- Nessuna policy di UPDATE o DELETE: restano possibili solo a service_role,
-- cioè dal dashboard e dalle RPC di moderazione.

-- ── nearby_spots: filtra da sé ───────────────────────────────────────
-- È security definer, quindi BYPASSA la RLS appena scritta: senza questi due
-- predicati restituirebbe i pending di tutti a chiunque. La firma non cambia
-- (create or replace non può cambiare il tipo di ritorno, e la RPC è già
-- chiamata altrove).
create or replace function public.nearby_spots(p_lat double precision, p_lon double precision,
  p_radius_m double precision default 100000, p_limit integer default 25)
returns table (id uuid, name text, lat double precision, lon double precision,
               country text, distance_m double precision)
language sql stable security definer set search_path = public as $$
  with box as (
    select p_radius_m / 111320.0 as d_lat,
           p_radius_m / (111320.0 * greatest(cos(radians(p_lat)), 0.01)) as d_lon
  )
  select s.id, s.name, s.lat, s.lon, s.country,
         2 * 6371000 * asin(sqrt(
           pow(sin(radians((s.lat - p_lat)/2)),2) +
           cos(radians(p_lat))*cos(radians(s.lat))*pow(sin(radians((s.lon - p_lon)/2)),2)
         )) as distance_m
    from public.spots s, box b
   where s.kind = 'spot'
     and (s.status = 'public' or s.created_by = auth.uid())
     and s.lat between p_lat - b.d_lat and p_lat + b.d_lat
     and s.lon between p_lon - b.d_lon and p_lon + b.d_lon
     and 2 * 6371000 * asin(sqrt(
           pow(sin(radians((s.lat - p_lat)/2)),2) +
           cos(radians(p_lat))*cos(radians(s.lat))*pow(sin(radians((s.lon - p_lon)/2)),2)
         )) <= p_radius_m
   order by distance_m
   limit p_limit;
$$;
grant execute on function public.nearby_spots to authenticated, anon;

-- ── spots_search ─────────────────────────────────────────────────────
-- Sostituisce il `name=ilike.*q*&order=name&limit=20` che il client faceva
-- via PostgREST, e che non poteva fare né ranking né normalizzazione:
--  - accenti: `frejus` dava 0 e `fréjus` 1;
--  - troncamento: "kite" faceva 131 match in ordine alfabetico, e 13 righe
--    italiane su 16 cadevano oltre il ventesimo posto.
-- security definer per poter leggere `created_by` in modo uniforme; i due
-- predicati di visibilità sono ripetuti qui per lo stesso motivo di
-- nearby_spots.
-- `rejected_reason` fa parte del returns perché la spec §7.4 pretende che uno
-- spot rifiutato mostri il motivo a chi l'ha proposto: senza il motivo in
-- lista, l'utente lo ripropone identico la settimana dopo. Per la RLS, una
-- riga non-public che arriva fin qui è per costruzione sua.
create or replace function public.spots_search(p_q text, p_limit integer default 20)
returns table (id uuid, name text, lat double precision, lon double precision,
               country text, admin_area text, status text,
               rejected_reason text, match_rank integer)
language sql stable security definer set search_path = public as $$
  with q as (
    select lower(public.immutable_unaccent(btrim(p_q))) as needle
  )
  select s.id, s.name, s.lat, s.lon, s.country, s.admin_area, s.status,
         s.rejected_reason,
         case
           when s.name_norm = q.needle then 0            -- esatto
           when s.name_norm like q.needle || '%' then 1  -- prefisso
           else 2                                        -- sottostringa
         end as match_rank
    from public.spots s, q
   where q.needle <> ''
     and s.kind = 'spot'
     and (s.status = 'public' or s.created_by = auth.uid())
     and s.name_norm like '%' || q.needle || '%'
   order by match_rank, s.name
   limit greatest(1, least(coalesce(p_limit, 20), 50));
$$;
grant execute on function public.spots_search(text, integer) to authenticated, anon;
```

- [ ] **Step 4: Applica e ri-esegui**

Run: `tool/db.sh push && tool/db.sh test`
Expected: PASS — 18/18 su `40_rls_spots_test.sql`, le altre suite verdi.

- [ ] **Step 5: Verifica a mano il ranking e gli accenti**

Run:
```bash
tool/db.sh psql -X -q -c "select name, match_rank from public.spots_search('kite', 20);"
tool/db.sh psql -X -q -c "select name from public.spots_search('frejus', 20);"
```
Expected: i `match_rank` crescono (0/1 prima di 2); `frejus` restituisce `Spot de Kitesurf de Fréjus`.

- [ ] **Step 6: Commit**

```bash
git add supabase/migrations/20260917091000_spots_rls_search.sql supabase/tests/database/40_rls_spots_test.sql
git commit -m "feat(db): RLS della visibilita' spot e RPC spots_search"
```

---

## Task 3: RPC di moderazione

**Files:**
- Create: `supabase/migrations/20260917092000_spots_moderation_rpc.sql`
- Test: `tool/sql/smoke_spot_lifecycle.sql`

**Interfaces:**
- Consumes: colonne del Task 1, policy del Task 2
- Produces: `public.spot_approve(p_spot uuid) returns void`, `public.spot_reject(p_spot uuid, p_reason text) returns void`, `public.spot_merge(p_pending uuid, p_canonical uuid) returns void` — tutte eseguibili **solo da `service_role`**

- [ ] **Step 1: Scrivi lo smoke che fallisce**

Crea `tool/sql/smoke_spot_lifecycle.sql`:

```sql
-- Smoke: ciclo di vita di uno spot proposto (approva / rifiuta / unisci).
-- Gira sul progetto reale come service_role, in transazione, e fa rollback:
-- non lascia righe. Uso: tool/db.sh psql -f tool/sql/smoke_spot_lifecycle.sql
begin;

insert into auth.users (id, email) values
  ('cccccccc-cccc-4ccc-8ccc-cccccccccccc', 'smoke-spot@test.local');
insert into public.profiles (id, username) values
  ('cccccccc-cccc-4ccc-8ccc-cccccccccccc', 'smoke_spot');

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
```

- [ ] **Step 2: Esegui e verifica il fallimento**

Run: `tool/db.sh psql -f tool/sql/smoke_spot_lifecycle.sql`
Expected: FAIL — `ERROR: function public.spot_approve(uuid) does not exist`.

- [ ] **Step 3: Scrivi la migration**

Crea `supabase/migrations/20260917092000_spots_moderation_rpc.sql`:

```sql
-- Moderazione degli spot proposti. Approvazione da dashboard Supabase:
-- nessun ruolo admin nel DB, nessun grant ad authenticated, nessuna
-- schermata nell'app. Queste tre funzioni sono la sola superficie.

create or replace function public.spot_approve(p_spot uuid)
returns void
language sql security definer set search_path = public as $$
  update public.spots
     set status = 'public', rejected_reason = null
   where id = p_spot;
$$;

create or replace function public.spot_reject(p_spot uuid, p_reason text)
returns void
language sql security definer set search_path = public as $$
  update public.spots
     set status = 'rejected', rejected_reason = left(btrim(p_reason), 200)
   where id = p_spot;
$$;

-- `p_pending` viene fuso in `p_canonical` e poi CANCELLATO.
--
-- L'ordine non è negoziabile: spot_groups e wind_alerts hanno
-- `on delete cascade` verso spots, mentre sessions e profiles.home_spot_id
-- hanno `on delete set null`. Cancellare per primo distruggerebbe gruppi e
-- allerte invece di migrarli.
--
-- Due collisioni, entrambe reali:
--  - spot_groups ha un UNIQUE su spot_id (20260908110000): se entrambi gli
--    spot hanno un gruppo, i membri vanno fusi nel gruppo canonico e quello
--    pending cancellato, non ripuntato;
--  - wind_alerts ha un limite per utente con upsert (20260914100000): se
--    l'utente ha un'allerta su entrambi, quella sul pending si cancella.
create or replace function public.spot_merge(p_pending uuid, p_canonical uuid)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_pending_group uuid;
  v_canonical_group uuid;
begin
  if p_pending = p_canonical then
    raise exception 'spot_merge: pending e canonico coincidono (%)', p_pending;
  end if;
  if not exists (select 1 from public.spots where id = p_canonical and status = 'public') then
    raise exception 'spot_merge: il canonico % non esiste o non e'' pubblico', p_canonical;
  end if;

  -- 1. FK "set null": semplice ripuntamento.
  update public.sessions set spot_id = p_canonical where spot_id = p_pending;
  update public.profiles set home_spot_id = p_canonical where home_spot_id = p_pending;

  -- 2. Gruppi: unique su spot_id.
  select id into v_pending_group   from public.spot_groups where spot_id = p_pending;
  select id into v_canonical_group from public.spot_groups where spot_id = p_canonical;

  if v_pending_group is not null then
    if v_canonical_group is null then
      update public.spot_groups set spot_id = p_canonical where id = v_pending_group;
    else
      -- Fonde i membri senza promuovere nessuno: chi arriva entra come
      -- 'member', e chi è già dentro resta com'è.
      insert into public.group_members (group_id, user_id, role)
      select v_canonical_group, gm.user_id, 'member'
        from public.group_members gm
       where gm.group_id = v_pending_group
      on conflict (group_id, user_id) do nothing;
      delete from public.spot_groups where id = v_pending_group;
    end if;
  end if;

  -- 3. Allerte: una per utente per spot.
  delete from public.wind_alerts wa
   where wa.spot_id = p_pending
     and exists (select 1 from public.wind_alerts other
                  where other.spot_id = p_canonical and other.user_id = wa.user_id);
  update public.wind_alerts set spot_id = p_canonical where spot_id = p_pending;

  -- 4. Solo ora la riga può sparire senza portarsi via nulla.
  delete from public.spots where id = p_pending;
end;
$$;

-- Nessun grant ad authenticated o anon: solo service_role (che ha il bypass)
-- può eseguirle. Il revoke da public è esplicito perché il default di
-- Postgres su una funzione nuova è EXECUTE a public.
revoke execute on function public.spot_approve(uuid) from public, anon, authenticated;
revoke execute on function public.spot_reject(uuid, text) from public, anon, authenticated;
revoke execute on function public.spot_merge(uuid, uuid) from public, anon, authenticated;
grant execute on function public.spot_approve(uuid) to service_role;
grant execute on function public.spot_reject(uuid, text) to service_role;
grant execute on function public.spot_merge(uuid, uuid) to service_role;
```

- [ ] **Step 4: Applica e ri-esegui lo smoke**

Run: `tool/db.sh push && tool/db.sh psql -f tool/sql/smoke_spot_lifecycle.sql`
Expected: tutte le colonne booleane a `t`. In particolare `un_solo_gruppo`, `membri_fusi_senza_duplicati` e `una_sola_allerta` — sono i tre casi che una `spot_merge` ingenua sbaglia.

- [ ] **Step 5: Verifica che `authenticated` non possa chiamarle**

Aggiungi in `supabase/tests/database/40_rls_spots_test.sql` (porta il plan da 21 a 22), nella sezione dell'utente A:

```sql
select throws_ok(
  $$select public.spot_approve('33333333-3333-4333-8333-333333333333')$$,
  '42501', null, 'spot_approve non e'' eseguibile da authenticated');
```

Run: `tool/db.sh test`
Expected: PASS 19/19.

- [ ] **Step 6: Commit**

```bash
git add supabase/migrations/20260917092000_spots_moderation_rpc.sql tool/sql/smoke_spot_lifecycle.sql supabase/tests/database/40_rls_spots_test.sql
git commit -m "feat(db): spot_approve, spot_reject e spot_merge con fusione di gruppi e allerte"
```

---

## Task 4: Seed dei 89 spot italiani e backfill

**Files:**
- Create: `supabase/migrations/20260917093000_spots_seed_it.sql`
- Create: `test/data/seed_spots_it_test.dart`

**Interfaces:**
- Consumes: vincolo `spots_source_check` esteso (Task 1)
- Produces: 89 righe `source='curated'`, `status='public'`, `country='IT'`, `osm_id='seed/it/<slug>'`

- [ ] **Step 1: Scrivi il test Dart che fallisce**

Crea `test/data/seed_spots_it_test.dart`:

```dart
/// La migration del seed è l'unica fonte degli spot curati italiani: questo
/// test la legge come testo e ne verifica gli invarianti che nessun vincolo
/// SQL può esprimere (conteggio, unicità degli slug, coordinate dentro
/// l'Italia). `flutter test` ha come cwd la repo root — stessa assunzione di
/// `test/tool/import_spots_test.dart`.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final File migration = File(
    'supabase/migrations/20260917093000_spots_seed_it.sql',
  );

  late List<RegExpMatch> rows;

  setUpAll(() {
    expect(migration.existsSync(), isTrue, reason: 'manca ${migration.path}');
    // ('<nome>', <lat>, <lon>, 'IT', '<regione>', 'curated', 'seed/it/<slug>', '<attribution>')
    final RegExp row = RegExp(
      r"\('((?:[^']|'')+)',\s*(-?\d+\.\d+),\s*(-?\d+\.\d+),\s*'IT',\s*'([^']+)',\s*'curated',\s*'seed/it/([a-z0-9-]+)'",
    );
    rows = row.allMatches(migration.readAsStringSync()).toList();
  });

  test('il seed ha esattamente 89 righe', () {
    expect(rows.length, 89);
  });

  test('gli slug sono unici', () {
    final List<String> slugs = [for (final m in rows) m.group(5)!];
    expect(slugs.toSet().length, slugs.length);
  });

  test('i nomi sono unici', () {
    final List<String> nomi = [for (final m in rows) m.group(1)!];
    expect(nomi.toSet().length, nomi.length);
  });

  test('le coordinate cadono nel bounding box italiano', () {
    for (final RegExpMatch m in rows) {
      final double lat = double.parse(m.group(2)!);
      final double lon = double.parse(m.group(3)!);
      expect(lat, inInclusiveRange(35.4, 47.2), reason: m.group(1));
      expect(lon, inInclusiveRange(6.5, 18.6), reason: m.group(1));
    }
  });

  test('i grandi assenti dell indagine sono tutti coperti', () {
    final String slugs = [for (final m in rows) m.group(5)!].join(' ');
    for (final String atteso in const [
      'lo-stagnone-marsala',
      'punta-trettu',
      'porto-pollo-palau',
      'talamone',
      'gizzeria-hang-loose-beach',
      'campione-del-garda',
      'sottomarina-chioggia',
      'vada-rosignano',
      'bibione',
      'porto-garibaldi',
      'marina-di-grosseto',
      'capo-mannu',
    ]) {
      expect(slugs, contains(atteso));
    }
  });
}
```

- [ ] **Step 2: Esegui e verifica il fallimento**

Run: `flutter test test/data/seed_spots_it_test.dart`
Expected: FAIL — `manca supabase/migrations/20260917093000_spots_seed_it.sql`.

- [ ] **Step 3: Scrivi la migration**

Crea `supabase/migrations/20260917093000_spots_seed_it.sql`. L'intestazione e la coda sono queste; il blocco `values` è riportato per intero subito dopo.

```sql
-- Seed curato degli spot kite/wing italiani (89 righe).
--
-- Perché serve: in OSM, dentro i confini italiani, esistono 24 elementi con
-- sport=kitesurfing, di cui 15 con un nome — ed è esattamente quanto l'import
-- aveva già preso. Di quelle 15 righe, 14 sono scuole, negozi o club. Lo
-- Stagnone è in OSM come due nodi SENZA tag name; Talamone si chiama "Kite
-- surf beach"; Porto Pollo si chiama "Porto Liscia". Nessuna query Overpass
-- può recuperare spot che la sorgente non ha.
--
-- Coordinate da geocoding Nominatim (OSM): il dato è ODbL, quindi
-- l'attribution resta anche sulle righe curate.
--
-- Perché osm_id sintetico e non NULL: spots_osm_id_key è UNIQUE(osm_id)
-- senza NULLS NOT DISTINCT, quindi N righe con osm_id NULL sono tutte legali
-- e `on conflict (osm_id)` non le intercetta mai — un seed con osm_id NULL si
-- duplicherebbe in silenzio a ogni riesecuzione. Il prefisso 'seed/it/' non
-- può collidere con gli osm_id reali, che hanno forma 'node/<id>'/'way/<id>'.

insert into public.spots (name, lat, lon, country, admin_area, source, osm_id, attribution)
values
<<<BLOCCO VALUES QUI SOTTO>>>
on conflict (osm_id) do update
  set name        = excluded.name,
      lat         = excluded.lat,
      lon         = excluded.lon,
      country     = excluded.country,
      admin_area  = excluded.admin_area,
      attribution = excluded.attribution;

-- ── Backfill del paese sulle righe OSM italiane ──────────────────────
-- addr:country è presente su 1 elemento italiano su 32, quindi 278 righe su
-- 290 hanno country NULL e la UI mostra '—'. Il bbox Italia però contiene sei
-- righe che italiane non sono: vanno escluse a mano, per osm_id.
update public.spots
   set country = 'IT'
 where country is null
   and source = 'osm'
   and lat between 35.4 and 47.2
   and lon between 6.5 and 18.6
   and osm_id not in (
     'node/2470911317', 'node/2470903272', 'node/2470907668',  -- Francia
     'way/620080833',   'way/156002725',                        -- Svizzera
     'way/251795198'                                            -- Tunisia
   );
```

Il blocco `values` (89 righe, sostituisce `<<<BLOCCO VALUES QUI SOTTO>>>`):

```sql
  ('Lo Stagnone (Marsala)', 37.8604, 12.4809, 'IT', 'Sicilia', 'curated', 'seed/it/lo-stagnone-marsala', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Stagnone Nord - Birgi', 37.8857, 12.4985, 'IT', 'Sicilia', 'curated', 'seed/it/stagnone-nord-birgi', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Lido Marausa', 37.9404, 12.5104, 'IT', 'Sicilia', 'curated', 'seed/it/lido-marausa', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Mondello', 38.2062, 13.3246, 'IT', 'Sicilia', 'curated', 'seed/it/mondello', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Capo Peloro - Torre Faro', 38.2661, 15.6459, 'IT', 'Sicilia', 'curated', 'seed/it/capo-peloro-torre-faro', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Laghetti di Marinello (Oliveri)', 38.1422, 15.0474, 'IT', 'Sicilia', 'curated', 'seed/it/laghetti-di-marinello-oliveri', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Plaia di Catania', 37.4476, 15.0865, 'IT', 'Sicilia', 'curated', 'seed/it/plaia-di-catania', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Isola delle Correnti (Portopalo)', 36.6454, 15.0775, 'IT', 'Sicilia', 'curated', 'seed/it/isola-delle-correnti-portopalo', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Marzamemi', 36.7418, 15.1177, 'IT', 'Sicilia', 'curated', 'seed/it/marzamemi', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Punta Braccetto', 36.8167, 14.4685, 'IT', 'Sicilia', 'curated', 'seed/it/punta-braccetto', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Marina di Ragusa', 36.7840, 14.5545, 'IT', 'Sicilia', 'curated', 'seed/it/marina-di-ragusa', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Torre Salsa (Siculiana)', 37.3630, 13.3254, 'IT', 'Sicilia', 'curated', 'seed/it/torre-salsa-siculiana', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Punta Trettu', 39.1120, 8.4368, 'IT', 'Sardegna', 'curated', 'seed/it/punta-trettu', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Porto Botte', 39.0449, 8.5669, 'IT', 'Sardegna', 'curated', 'seed/it/porto-botte', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Porto Pino', 38.9655, 8.5953, 'IT', 'Sardegna', 'curated', 'seed/it/porto-pino', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Porto Pollo (Palau)', 41.1836, 9.3244, 'IT', 'Sardegna', 'curated', 'seed/it/porto-pollo-palau', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Capo Mannu', 40.0345, 8.3820, 'IT', 'Sardegna', 'curated', 'seed/it/capo-mannu', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Putzu Idu', 40.0240, 8.4098, 'IT', 'Sardegna', 'curated', 'seed/it/putzu-idu', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Su Giudeu - Chia', 38.8840, 8.8635, 'IT', 'Sardegna', 'curated', 'seed/it/su-giudeu-chia', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Poetto (Cagliari)', 39.2139, 9.1773, 'IT', 'Sardegna', 'curated', 'seed/it/poetto-cagliari', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Porto Giunco (Villasimius)', 39.1105, 9.5217, 'IT', 'Sardegna', 'curated', 'seed/it/porto-giunco-villasimius', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Torre Grande (Oristano)', 39.9067, 8.5163, 'IT', 'Sardegna', 'curated', 'seed/it/torre-grande-oristano', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Platamona - Marina di Sorso', 40.8290, 8.5542, 'IT', 'Sardegna', 'curated', 'seed/it/platamona-marina-di-sorso', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Li Junchi (Badesi)', 40.9737, 8.8534, 'IT', 'Sardegna', 'curated', 'seed/it/li-junchi-badesi', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('La Cinta (San Teodoro)', 40.7952, 9.6700, 'IT', 'Sardegna', 'curated', 'seed/it/la-cinta-san-teodoro', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Talamone', 42.5550, 11.1335, 'IT', 'Toscana', 'curated', 'seed/it/talamone', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Giannella (Orbetello)', 42.4360, 11.1672, 'IT', 'Toscana', 'curated', 'seed/it/giannella-orbetello', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Feniglia', 42.4131, 11.2191, 'IT', 'Toscana', 'curated', 'seed/it/feniglia', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Vada - Rosignano', 43.3509, 10.4582, 'IT', 'Toscana', 'curated', 'seed/it/vada-rosignano', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Marina di Cecina', 43.2996, 10.4940, 'IT', 'Toscana', 'curated', 'seed/it/marina-di-cecina', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Marina di Grosseto', 42.7178, 10.9810, 'IT', 'Toscana', 'curated', 'seed/it/marina-di-grosseto', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Castiglione della Pescaia', 42.7611, 10.8791, 'IT', 'Toscana', 'curated', 'seed/it/castiglione-della-pescaia', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Punta Ala', 42.8013, 10.7511, 'IT', 'Toscana', 'curated', 'seed/it/punta-ala', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Rimigliano - San Vincenzo', 43.0567, 10.5327, 'IT', 'Toscana', 'curated', 'seed/it/rimigliano-san-vincenzo', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Marina di Vecchiano (Bocca di Serchio)', 43.7950, 10.2674, 'IT', 'Toscana', 'curated', 'seed/it/marina-di-vecchiano-bocca-di-serchio', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Marina di Massa', 44.0095, 10.1019, 'IT', 'Toscana', 'curated', 'seed/it/marina-di-massa', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Focene', 41.8115, 12.2138, 'IT', 'Lazio', 'curated', 'seed/it/focene', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Ostia - Canale dei Pescatori', 41.7474, 12.3200, 'IT', 'Lazio', 'curated', 'seed/it/ostia-canale-dei-pescatori', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Santa Severa', 42.0218, 11.9536, 'IT', 'Lazio', 'curated', 'seed/it/santa-severa', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Sabaudia', 41.3031, 13.0081, 'IT', 'Lazio', 'curated', 'seed/it/sabaudia', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Serapo (Gaeta)', 41.2101, 13.5673, 'IT', 'Lazio', 'curated', 'seed/it/serapo-gaeta', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Trevignano Romano (Lago di Bracciano)', 42.1400, 12.2835, 'IT', 'Lazio', 'curated', 'seed/it/trevignano-romano-lago-di-bracciano', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Miseno (Bacoli)', 40.7867, 14.0841, 'IT', 'Campania', 'curated', 'seed/it/miseno-bacoli', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Lido di Paestum', 40.4283, 14.9818, 'IT', 'Campania', 'curated', 'seed/it/lido-di-paestum', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Gizzeria - Hang Loose Beach', 38.9355, 16.1913, 'IT', 'Calabria', 'curated', 'seed/it/gizzeria-hang-loose-beach', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Punta Alice (Cirò Marina)', 39.4007, 17.1566, 'IT', 'Calabria', 'curated', 'seed/it/punta-alice-ciro-marina', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Le Castella', 38.9093, 17.0236, 'IT', 'Calabria', 'curated', 'seed/it/le-castella', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Lido di Metaponto', 40.3606, 16.8352, 'IT', 'Basilicata', 'curated', 'seed/it/lido-di-metaponto', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Marina di Pisticci', 40.2966, 16.7824, 'IT', 'Basilicata', 'curated', 'seed/it/marina-di-pisticci', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Punta Prosciutto', 40.2945, 17.7661, 'IT', 'Puglia', 'curated', 'seed/it/punta-prosciutto', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Torre Lapillo', 40.2810, 17.8405, 'IT', 'Puglia', 'curated', 'seed/it/torre-lapillo', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Torre San Giovanni (Ugento)', 39.8889, 18.1140, 'IT', 'Puglia', 'curated', 'seed/it/torre-san-giovanni-ugento', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Lido Marini', 39.8515, 18.1867, 'IT', 'Puglia', 'curated', 'seed/it/lido-marini', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Alimini (Otranto)', 40.1952, 18.4630, 'IT', 'Puglia', 'curated', 'seed/it/alimini-otranto', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Torre Canne', 40.8389, 17.4655, 'IT', 'Puglia', 'curated', 'seed/it/torre-canne', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Torre Guaceto', 40.7057, 17.7830, 'IT', 'Puglia', 'curated', 'seed/it/torre-guaceto', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Margherita di Savoia', 41.3800, 16.1444, 'IT', 'Puglia', 'curated', 'seed/it/margherita-di-savoia', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Siponto (Manfredonia)', 41.6100, 15.8976, 'IT', 'Puglia', 'curated', 'seed/it/siponto-manfredonia', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Marina di Lesina', 41.9114, 15.3357, 'IT', 'Puglia', 'curated', 'seed/it/marina-di-lesina', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Scialmarino (Vieste)', 41.9188, 16.1149, 'IT', 'Puglia', 'curated', 'seed/it/scialmarino-vieste', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Punta Penna (Vasto)', 42.1742, 14.7113, 'IT', 'Abruzzo', 'curated', 'seed/it/punta-penna-vasto', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Lido Riccio (Ortona)', 42.3808, 14.3676, 'IT', 'Abruzzo', 'curated', 'seed/it/lido-riccio-ortona', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Pescara', 42.4664, 14.2285, 'IT', 'Abruzzo', 'curated', 'seed/it/pescara', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Campomarino Lido', 41.9598, 15.0548, 'IT', 'Molise', 'curated', 'seed/it/campomarino-lido', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Spiaggia di Velluto (Senigallia)', 43.7350, 13.1953, 'IT', 'Marche', 'curated', 'seed/it/spiaggia-di-velluto-senigallia', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Marina di Ravenna', 44.4608, 12.2897, 'IT', 'Emilia-Romagna', 'curated', 'seed/it/marina-di-ravenna', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Punta Marina Terme', 44.4387, 12.2904, 'IT', 'Emilia-Romagna', 'curated', 'seed/it/punta-marina-terme', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Porto Garibaldi', 44.6784, 12.2399, 'IT', 'Emilia-Romagna', 'curated', 'seed/it/porto-garibaldi', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Lido di Spina', 44.6507, 12.2477, 'IT', 'Emilia-Romagna', 'curated', 'seed/it/lido-di-spina', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Sottomarina (Chioggia)', 45.2149, 12.2939, 'IT', 'Veneto', 'curated', 'seed/it/sottomarina-chioggia', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Isola Verde (Chioggia)', 45.1745, 12.3194, 'IT', 'Veneto', 'curated', 'seed/it/isola-verde-chioggia', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Rosolina Mare', 45.1360, 12.3212, 'IT', 'Veneto', 'curated', 'seed/it/rosolina-mare', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('San Nicolò (Lido di Venezia)', 45.4300, 12.3819, 'IT', 'Veneto', 'curated', 'seed/it/san-nicolo-lido-di-venezia', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Lido di Jesolo', 45.5033, 12.6324, 'IT', 'Veneto', 'curated', 'seed/it/lido-di-jesolo', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Caorle - Spiaggia di Ponente', 45.5928, 12.8742, 'IT', 'Veneto', 'curated', 'seed/it/caorle-spiaggia-di-ponente', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Bibione', 45.6427, 13.0547, 'IT', 'Veneto', 'curated', 'seed/it/bibione', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Lignano Sabbiadoro', 45.6695, 13.1155, 'IT', 'Friuli-Venezia Giulia', 'curated', 'seed/it/lignano-sabbiadoro', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Grado', 45.6765, 13.3984, 'IT', 'Friuli-Venezia Giulia', 'curated', 'seed/it/grado', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Barcola (Trieste)', 45.6811, 13.7547, 'IT', 'Friuli-Venezia Giulia', 'curated', 'seed/it/barcola-trieste', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Campione del Garda', 45.7528, 10.7488, 'IT', 'Lombardia', 'curated', 'seed/it/campione-del-garda', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Navene (Malcesine)', 45.7991, 10.8382, 'IT', 'Veneto', 'curated', 'seed/it/navene-malcesine', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Campagnola (Malcesine)', 45.7854, 10.8207, 'IT', 'Veneto', 'curated', 'seed/it/campagnola-malcesine', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Torbole', 45.8693, 10.8764, 'IT', 'Trentino-Alto Adige', 'curated', 'seed/it/torbole', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Colico - Villatico', 46.1270, 9.3759, 'IT', 'Lombardia', 'curated', 'seed/it/colico-villatico', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Gera Lario', 46.1692, 9.3729, 'IT', 'Lombardia', 'curated', 'seed/it/gera-lario', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Domaso', 46.1510, 9.3281, 'IT', 'Lombardia', 'curated', 'seed/it/domaso', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Dervio', 46.0733, 9.2983, 'IT', 'Lombardia', 'curated', 'seed/it/dervio', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Lago di Santa Croce (Farra d''Alpago)', 46.1109, 12.3398, 'IT', 'Veneto', 'curated', 'seed/it/lago-di-santa-croce-farra-d-alpago', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Lago di Resia', 46.8017, 10.5305, 'IT', 'Trentino-Alto Adige', 'curated', 'seed/it/lago-di-resia', '© OpenStreetMap contributors (ODbL) — seed curato')
```

- [ ] **Step 4: Esegui il test e verifica che passi**

Run: `flutter test test/data/seed_spots_it_test.dart`
Expected: PASS, 5/5.

- [ ] **Step 5: Applica la migration e verifica sul DB**

Run:
```bash
tool/db.sh push
tool/db.sh psql -X -q -c "select source, count(*) from public.spots group by 1;"
tool/db.sh psql -X -q -c "select name, admin_area from public.spots_search('stagnone', 5);"
tool/db.sh psql -X -q -c "select count(*) from public.spots where country = 'IT';"
```
Expected: `curated` 89 e `osm` 290; `stagnone` restituisce *Lo Stagnone (Marsala)* con `Sicilia`; le righe `country='IT'` sono 89 + le OSM italiane del backfill.

- [ ] **Step 6: Riapplica la migration e verifica l'idempotenza**

Run: `tool/db.sh psql -f supabase/migrations/20260917093000_spots_seed_it.sql && tool/db.sh psql -X -q -c "select count(*) from public.spots where source='curated';"`
Expected: ancora 89 — è quello che il `on conflict (osm_id)` deve garantire, e che con `osm_id` NULL non garantirebbe.

- [ ] **Step 7: Commit**

```bash
git add supabase/migrations/20260917093000_spots_seed_it.sql test/data/seed_spots_it_test.dart
git commit -m "feat(db): seed di 89 spot italiani curati e backfill country=IT"
```

---

## Task 5: Import OSM allargato

**Files:**
- Modify: `tool/src/overpass_parser.dart`
- Modify: `tool/import_spots.dart:18-27` (query e costanti), `tool/import_spots.dart:48-60` (gestione risposta)
- Modify: `test/tool/import_spots_test.dart`
- Create: `tool/fixtures/overpass_multivalue.json`

**Interfaces:**
- Consumes: colonna `spots.kind` (Task 1)
- Produces: `SpotImport` con campo `kind` (`'spot'|'school'`), `toRow()` che lo include; `parseOverpass(Map<String,dynamic>)` che accetta i valori `sport` multipli e lancia `OverpassPartialResult` se la risposta ha `remark`

- [ ] **Step 1: Scrivi i test che falliscono**

Crea `tool/fixtures/overpass_multivalue.json`:

```json
{
  "elements": [
    {"type": "node", "id": 1, "lat": 44.4977, "lon": 12.2825,
     "tags": {"name": "Adriatico Wind Club", "sport": "sailing;kitesurfing;windsurfing"}},
    {"type": "way", "id": 2, "center": {"lat": 45.6500, "lon": 13.7500},
     "tags": {"name": "Kitelife", "sport": "kitesurf"}},
    {"type": "node", "id": 3, "lat": 40.0000, "lon": 18.0000,
     "tags": {"name": "Scuola Kite Salento", "sport": "kitesurfing"}},
    {"type": "node", "id": 4, "lat": 41.0000, "lon": 16.0000,
     "tags": {"name": "Punta Vera", "sport": "kite_surf", "addr:country": "IT"}},
    {"type": "node", "id": 5, "lat": 42.0000, "lon": 15.0000,
     "tags": {"sport": "kitesurfing"}}
  ]
}
```

Aggiungi in `test/tool/import_spots_test.dart`:

```dart
  group('parseOverpass — tag allargati e classificazione', () {
    late List<SpotImport> spots;

    setUpAll(() {
      final Map<String, dynamic> json =
          jsonDecode(File('tool/fixtures/overpass_multivalue.json').readAsStringSync())
              as Map<String, dynamic>;
      spots = parseOverpass(json);
    });

    test('tiene i valori sport multipli separati da ;', () {
      expect(spots.map((s) => s.name), contains('Adriatico Wind Club'));
    });

    test('tiene le varianti kitesurf e kite_surf', () {
      expect(spots.map((s) => s.name), containsAll(<String>['Kitelife', 'Punta Vera']));
    });

    test('scarta ancora gli elementi senza nome', () {
      expect(spots.length, 4);
    });

    test('classifica scuole e negozi come kind=school', () {
      final SpotImport scuola =
          spots.firstWhere((s) => s.name == 'Scuola Kite Salento');
      expect(scuola.kind, 'school');
    });

    test('uno spot normale resta kind=spot', () {
      final SpotImport spot = spots.firstWhere((s) => s.name == 'Punta Vera');
      expect(spot.kind, 'spot');
      expect(spot.country, 'IT');
    });

    test('toRow include kind', () {
      final SpotImport spot = spots.firstWhere((s) => s.name == 'Punta Vera');
      expect(spot.toRow()['kind'], 'spot');
    });
  });

  test('una risposta con remark e un risultato parziale, non un successo', () {
    expect(
      () => parseOverpass(<String, dynamic>{
        'remark': 'runtime error: Query timed out',
        'elements': <dynamic>[],
      }),
      throwsA(isA<OverpassPartialResult>()),
    );
  });
```

- [ ] **Step 2: Esegui e verifica il fallimento**

Run: `flutter test test/tool/import_spots_test.dart`
Expected: FAIL — `SpotImport` non ha `kind`, `OverpassPartialResult` non esiste.

- [ ] **Step 3: Modifica il parser**

In `tool/src/overpass_parser.dart`, sostituisci `SpotImport` e `parseOverpass` con:

```dart
/// Overpass ha risposto 200 ma con `remark`: la risposta è parziale (timeout
/// o memoria esaurita lato server). Senza questo controllo un import troncato
/// passerebbe per completo e cancellerebbe, al giro dopo, righe che esistono
/// ancora — la chiave `remark` non era gestita affatto.
class OverpassPartialResult implements Exception {
  const OverpassPartialResult(this.remark);

  final String remark;

  @override
  String toString() => 'OverpassPartialResult: $remark';
}

/// Parole che qualificano un POI commerciale o associativo, non uno spot.
/// Sono 48 righe su 290 nel dataset attuale, e 14 su 15 in Italia: lasciarle
/// in ricerca significa che chi cerca "Sardegna" trova un negozio.
const List<String> kSchoolMarkers = <String>[
  'school', 'schule', 'scuola', 'szko', 'escuela', 'école', 'ecole',
  'shop', 'store', 'negozio', 'center', 'centre', 'centro',
  'club', 'camp', 'rental', 'noleggio', 'academy', 'accademia',
  'federaz', 'association', 'associazione', 'resort', 'hotel',
];

bool _isSchool(String name) {
  final String n = name.toLowerCase();
  return kSchoolMarkers.any(n.contains);
}

/// `true` se il valore del tag `sport` nomina il kitesurf in una qualsiasi
/// delle forme usate in OSM. Il tag può essere una lista separata da `;`
/// (`sailing;kitesurfing;windsurfing`), ed è il caso che il match esatto
/// dell'import precedente perdeva: in Italia costava il 113% degli elementi
/// con nome.
bool _mentionsKite(String? sport) {
  if (sport == null) return false;
  return sport.toLowerCase().contains('kite');
}

class SpotImport {
  final String name;
  final double lat;
  final double lon;
  final String osmId;
  final String? country;
  final String attribution;
  final String kind;

  const SpotImport({
    required this.name,
    required this.lat,
    required this.lon,
    required this.osmId,
    this.country,
    this.attribution = kOsmAttribution,
    this.kind = 'spot',
  });

  Map<String, dynamic> toRow() => {
        'name': name,
        'lat': lat,
        'lon': lon,
        'country': country,
        'source': 'osm',
        'osm_id': osmId,
        'attribution': attribution,
        'kind': kind,
      };

  @override
  String toString() => 'SpotImport($osmId, $name, $kind)';
}

List<SpotImport> parseOverpass(Map<String, dynamic> json) {
  final Object? remark = json['remark'];
  if (remark is String && remark.isNotEmpty) {
    throw OverpassPartialResult(remark);
  }

  final elements = (json['elements'] as List<dynamic>?) ?? const [];
  final spots = <SpotImport>[];

  for (final raw in elements) {
    final element = raw as Map<String, dynamic>;
    final tags = (element['tags'] as Map<String, dynamic>?) ?? const {};
    final name = tags['name'] as String?;
    if (name == null || name.isEmpty) continue;
    if (!_mentionsKite(tags['sport'] as String?)) continue;

    final type = element['type'] as String;
    final id = element['id'];

    double? lat;
    double? lon;
    if (type == 'node') {
      lat = (element['lat'] as num?)?.toDouble();
      lon = (element['lon'] as num?)?.toDouble();
    } else {
      final center = element['center'] as Map<String, dynamic>?;
      lat = (center?['lat'] as num?)?.toDouble();
      lon = (center?['lon'] as num?)?.toDouble();
    }
    if (lat == null || lon == null) continue;

    spots.add(SpotImport(
      name: name,
      lat: lat,
      lon: lon,
      osmId: '$type/$id',
      country: tags['addr:country'] as String?,
      kind: _isSchool(name) ? 'school' : 'spot',
    ));
  }

  return spots;
}
```

- [ ] **Step 4: Allarga la query nell'import**

In `tool/import_spots.dart`, sostituisci `_overpassQuery` (riga 20-22) con:

```dart
// `sport~"kite",i` invece del match esatto su "kitesurfing": il tag `sport`
// in OSM è spesso una lista (`sailing;kitesurfing;windsurfing`) o una
// variante (`kitesurf`, `kite_surf`). Il match esatto, misurato il
// 2026-09-15, perdeva il 71% degli elementi italiani e il 113% di quelli con
// nome. Le `relation` restano fuori: in Italia sono 0, misurate.
const _overpassQuery = '[out:json][timeout:180];'
    '( node["sport"~"kite",i]; way["sport"~"kite",i]; );'
    ' out center tags;';
```

E in `main()`, dopo `final json = await _fetchOverpass();` (riga ~48), sostituisci il blocco di parsing con:

```dart
  final elements = (json['elements'] as List<dynamic>?) ?? const [];
  final totalElements = elements.length;

  final List<SpotImport> spots;
  try {
    spots = parseOverpass(json);
  } on OverpassPartialResult catch (e) {
    // 200 con `remark` è un fallimento travestito da successo: interrompere
    // è l'unica risposta onesta, perché un upsert parziale non è
    // distinguibile a valle da un import completo.
    stderr.writeln('import_spots: risposta PARZIALE da Overpass — ${e.remark}');
    stderr.writeln('import_spots: nessun upsert eseguito, riprovare più tardi.');
    exit(1);
  }

  final discardedNoName = totalElements - spots.length;
  final schools = spots.where((s) => s.kind == 'school').length;

  stdout.writeln(
    'import_spots: elementi totali=$totalElements '
    'scartati=$discardedNoName parsati=${spots.length} '
    '(spot=${spots.length - schools} scuole/negozi=$schools)',
  );
```

- [ ] **Step 5: Esegui i test**

Run: `flutter test test/tool/import_spots_test.dart`
Expected: PASS — inclusi i test preesistenti sulla fixture `overpass_sample.json`.

- [ ] **Step 6: Esegui l'import reale e verifica**

Run:
```bash
dart run tool/import_spots.dart
tool/db.sh psql -X -q -c "select kind, count(*) from public.spots where source='osm' group by 1;"
tool/db.sh psql -X -q -c "select count(*) from public.spots where source='osm' and lat between 35.4 and 47.2 and lon between 6.5 and 18.6;"
```
Expected: le righe `osm` crescono da 290; `kind='school'` è popolato; le righe OSM nel bbox Italia salgono da 21 verso ~32.

- [ ] **Step 7: Ri-esegui il backfill del paese**

L'import ha appena portato righe italiane nuove, e il backfill `country='IT'` e' gia'
passato nel Task 4: senza questo giro quelle righe resterebbero con `country` NULL e la
UI mostrerebbe `—`. Il blocco e' idempotente (guardia `country is null`), quindi
rieseguirlo non ha effetti collaterali.

```bash
tool/db.sh psql -X -q -c "
update public.spots set country = 'IT'
 where country is null and source = 'osm'
   and lat between 35.4 and 47.2 and lon between 6.5 and 18.6
   and osm_id not in ('node/2470911317','node/2470903272','node/2470907668',
                      'way/620080833','way/156002725','way/251795198');"
tool/db.sh psql -X -q -c "select count(*) from public.spots where country='IT';"
```

Expected: il conteggio cresce rispetto al Task 4 di tante righe quante ne ha portate
l'import in Italia.

- [ ] **Step 8: Commit**

```bash
git add tool/import_spots.dart tool/src/overpass_parser.dart test/tool/import_spots_test.dart tool/fixtures/overpass_multivalue.json
git commit -m "feat(tool): import OSM allargato a sport~kite, classificazione school, remark come errore"
```

---

## Task 6: Ricerca lato client via RPC

**Files:**
- Modify: `lib/domain/community_models.dart:220-260`
- Modify: `lib/data/community/spot_repository.dart:44-105` (contratto e implementazione), `:236-252` (`_parse`)
- Modify: `test/data/spot_repository_test.dart`

**Interfaces:**
- Consumes: RPC `spots_search` (Task 2)
- Produces: `SpotInfo.status` (`String`, default `'public'`), `SpotInfo.adminArea` (`String?`), `SpotInfo.rejectedReason` (`String?`); `SpotApi.searchByName` che passa dalla RPC; i getter `SpotInfo.isPending` (`status == 'pending'`) e `SpotInfo.isRejected` (`status == 'rejected'`)

- [ ] **Step 1: Scrivi i test che falliscono**

Aggiungi in `test/data/spot_repository_test.dart`:

```dart
  group('ricerca via RPC spots_search', () {
    test('passa la query alla RPC e mappa le colonne nuove', () async {
      final _FakeSpotApi api = _FakeSpotApi(searchRows: <Map<String, dynamic>>[
        {
          'id': 'a1b2c3d4-0000-4000-8000-000000000001',
          'name': 'Lo Stagnone (Marsala)',
          'lat': 37.8604,
          'lon': 12.4809,
          'country': 'IT',
          'admin_area': 'Sicilia',
          'status': 'public',
          'match_rank': 1,
        },
      ]);
      final SpotRepository repo = SpotRepository(api);

      final List<SpotInfo> out = await repo.searchByName('stagnone');

      expect(api.lastQuery, 'stagnone');
      expect(out.single.name, 'Lo Stagnone (Marsala)');
      expect(out.single.adminArea, 'Sicilia');
      expect(out.single.status, 'public');
      expect(out.single.isPending, isFalse);
    });

    test('admin_area vince su country in cityRegion', () async {
      final _FakeSpotApi api = _FakeSpotApi(searchRows: <Map<String, dynamic>>[
        {
          'id': 'a1b2c3d4-0000-4000-8000-000000000002',
          'name': 'Talamone',
          'lat': 42.5550,
          'lon': 11.1335,
          'country': 'IT',
          'admin_area': 'Toscana',
          'status': 'public',
          'match_rank': 0,
        },
      ]);
      expect((await SpotRepository(api).searchByName('tala')).single.cityRegion, 'Toscana');
    });

    test('senza admin_area cade su country, e senza nemmeno quello su trattino', () async {
      final _FakeSpotApi api = _FakeSpotApi(searchRows: <Map<String, dynamic>>[
        {'id': 'a1b2c3d4-0000-4000-8000-000000000003', 'name': 'Solo Paese',
         'lat': 1.0, 'lon': 1.0, 'country': 'DE', 'admin_area': null,
         'status': 'public', 'match_rank': 2},
        {'id': 'a1b2c3d4-0000-4000-8000-000000000004', 'name': 'Nudo',
         'lat': 1.0, 'lon': 1.0, 'country': null, 'admin_area': null,
         'status': 'public', 'match_rank': 2},
      ]);
      final List<SpotInfo> out = await SpotRepository(api).searchByName('x');
      expect(out[0].cityRegion, 'DE');
      expect(out[1].cityRegion, '—');
    });

    test('uno spot proprio in attesa e marcato pending', () async {
      final _FakeSpotApi api = _FakeSpotApi(searchRows: <Map<String, dynamic>>[
        {'id': 'a1b2c3d4-0000-4000-8000-000000000005', 'name': 'Mio Spot',
         'lat': 1.0, 'lon': 1.0, 'country': 'IT', 'admin_area': null,
         'status': 'pending', 'rejected_reason': null, 'match_rank': 0},
      ]);
      final SpotInfo out = (await SpotRepository(api).searchByName('mio')).single;
      expect(out.isPending, isTrue);
      expect(out.isRejected, isFalse);
    });

    test('uno spot rifiutato porta con se il motivo', () async {
      final _FakeSpotApi api = _FakeSpotApi(searchRows: <Map<String, dynamic>>[
        {'id': 'a1b2c3d4-0000-4000-8000-000000000006', 'name': 'Mio Spot',
         'lat': 1.0, 'lon': 1.0, 'country': 'IT', 'admin_area': null,
         'status': 'rejected', 'rejected_reason': 'esiste gia come Talamone',
         'match_rank': 0},
      ]);
      final SpotInfo out = (await SpotRepository(api).searchByName('mio')).single;
      expect(out.isRejected, isTrue);
      expect(out.rejectedReason, 'esiste gia come Talamone');
    });
  });
```

Estendi `_FakeSpotApi` con `List<Map<String, dynamic>> searchRows`, `String? lastQuery`, e l'override di `searchByName` che registra la query e restituisce `searchRows`.

- [ ] **Step 2: Esegui e verifica il fallimento**

Run: `flutter test test/data/spot_repository_test.dart`
Expected: FAIL — `SpotInfo` non ha `adminArea`, `status`, `isPending`.

- [ ] **Step 3: Estendi `SpotInfo`**

In `lib/domain/community_models.dart`, dentro `class SpotInfo`, aggiungi al costruttore `this.status = 'public'` e `this.adminArea`, e ai campi:

```dart
  /// `'public'` | `'pending'` | `'rejected'` — la visibilità server-side.
  /// Un `pending` che arriva fin qui è, per costruzione della RLS, **uno spot
  /// proposto da chi sta guardando**: nessun altro lo vede.
  final String status;

  /// Regione amministrativa (`spots.admin_area`), quando c'è. È ciò che
  /// distingue in lista due spot omonimi: `country` da solo mostrava `—` su
  /// 278 righe su 290.
  final String? adminArea;

  /// Motivo del rifiuto (`spots.rejected_reason`), quando lo stato e'
  /// `'rejected'`. La spec §7.4 lo pretende in lista: senza motivo l'utente
  /// ripropone lo stesso spot identico la settimana dopo.
  final String? rejectedReason;

  bool get isPending => status == 'pending';
  bool get isRejected => status == 'rejected';
```

- [ ] **Step 4: Porta `SpotApi.searchByName` sulla RPC**

In `lib/data/community/spot_repository.dart`, sostituisci la dichiarazione nel contratto e l'implementazione:

```dart
  /// RPC `spots_search` — non più un `name=ilike.*q*` via PostgREST.
  /// La RPC centralizza tre cose che il client non poteva fare:
  /// normalizzazione degli accenti (`frejus` non trovava `Fréjus`), ranking
  /// prefix-first (con `order by name limit 20`, "kite" faceva 131 match e
  /// tagliava fuori 13 righe italiane su 16) e i filtri di visibilità e
  /// `kind`. [query] è già trimmata/non vuota: lo garantisce il chiamante.
  Future<List<Map<String, dynamic>>> searchByName(String query, {int limit = 20});
```

```dart
  @override
  Future<List<Map<String, dynamic>>> searchByName(String query, {int limit = 20}) async {
    final List<dynamic> rows = await _client.rpc<List<dynamic>>(
      'spots_search',
      params: {'p_q': query, 'p_limit': limit},
    );
    return [for (final row in rows) row as Map<String, dynamic>];
  }
```

E in `_parse`, sostituisci il calcolo di `cityRegion`:

```dart
  SpotInfo _parse(Map<String, dynamic> row, {String? homeSpotId}) {
    final String id = row['id'] as String;
    final String? country = row['country'] as String?;
    final String? adminArea = row['admin_area'] as String?;
    // `admin_area` vince: "Sicilia" disambigua in lista molto più di "IT",
    // e `country` da solo lasciava un trattino su 278 righe su 290.
    final String region = (adminArea != null && adminArea.trim().isNotEmpty)
        ? adminArea
        : (country != null && country.trim().isNotEmpty ? country : '—');
    return SpotInfo(
      id: id,
      name: row['name'] as String,
      cityRegion: region,
      adminArea: adminArea,
      status: (row['status'] as String?) ?? 'public',
      rejectedReason: row['rejected_reason'] as String?,
      isHomeSpot: homeSpotId != null && homeSpotId == id,
    );
  }
```

Aggiungi `admin_area,status` a `_kSpotSelect` (serve a `fetchById` e `nearby`, che restano select dirette):

```dart
const String _kSpotSelect = 'id,name,lat,lon,country,admin_area,status,rejected_reason';
```

- [ ] **Step 5: Esegui i test**

Run: `flutter test test/data/spot_repository_test.dart && flutter analyze`
Expected: PASS, nessun warning.

- [ ] **Step 6: Commit**

```bash
git add lib/domain/community_models.dart lib/data/community/spot_repository.dart test/data/spot_repository_test.dart
git commit -m "feat(spot): ricerca via RPC spots_search, admin_area e stato di visibilita'"
```

---

## Task 7: Repository delle proposte

**Files:**
- Create: `lib/data/community/spot_proposal_repository.dart`
- Create: `test/data/spot_proposal_repository_test.dart`

**Interfaces:**
- Consumes: policy `spots_propose` (Task 2), `nearby_spots` (Task 2), `SpotInfo` (Task 6)
- Produces:
  - `class GeocodeResult { final String label; final String? adminArea; final double lat; final double lon; }`
  - `abstract interface class GeocodeApi { Future<List<GeocodeResult>> search(String query, {int limit}); }`
  - `class NominatimGeocodeApi implements GeocodeApi`
  - `abstract interface class SpotProposalApi { Future<List<Map<String,dynamic>>> nearby({required double lat, required double lon, required double radiusM}); Future<String> insert(Map<String,dynamic> row); }`
  - `class SpotProposalRepository { Future<List<SpotMatch>> candidatesNear({required double lat, required double lon, double radiusM}); Future<String> propose({required String name, required double lat, required double lon, String? adminArea}); }`
  - provider `spotProposalRepositoryProvider` (`Provider<SpotProposalRepository?>`), `geocodeApiProvider` (`Provider<GeocodeApi?>`)

- [ ] **Step 1: Scrivi i test che falliscono**

Crea `test/data/spot_proposal_repository_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/community/spot_proposal_repository.dart';

class _FakeProposalApi implements SpotProposalApi {
  _FakeProposalApi({this.nearbyRows = const [], this.throwOnInsert});

  final List<Map<String, dynamic>> nearbyRows;
  final Object? throwOnInsert;
  Map<String, dynamic>? lastRow;

  @override
  Future<List<Map<String, dynamic>>> nearby({
    required double lat,
    required double lon,
    required double radiusM,
  }) async => nearbyRows;

  @override
  Future<String> insert(Map<String, dynamic> row) async {
    if (throwOnInsert != null) throw throwOnInsert!;
    lastRow = row;
    return 'nuovo-id';
  }
}

void main() {
  test('candidatesNear ordina per distanza crescente', () async {
    final repo = SpotProposalRepository(
      _FakeProposalApi(nearbyRows: <Map<String, dynamic>>[
        {'id': 'b', 'name': 'Lontano', 'lat': 37.90, 'lon': 12.50,
         'country': 'IT', 'distance_m': 2400.0},
        {'id': 'a', 'name': 'Vicino', 'lat': 37.86, 'lon': 12.48,
         'country': 'IT', 'distance_m': 180.0},
      ]),
      userId: 'u1',
    );

    final List<SpotMatch> out =
        await repo.candidatesNear(lat: 37.8604, lon: 12.4809);

    expect(out.map((m) => m.info.name), <String>['Vicino', 'Lontano']);
    expect(out.first.distanceKm, closeTo(0.18, 0.001));
  });

  test('propose scrive la riga con gli invarianti che la policy pretende', () async {
    final _FakeProposalApi api = _FakeProposalApi();
    final repo = SpotProposalRepository(api, userId: 'u1');

    final String id = await repo.propose(
      name: '  Lo Stagnone  ',
      lat: 37.8604,
      lon: 12.4809,
      adminArea: 'Sicilia',
    );

    expect(id, 'nuovo-id');
    expect(api.lastRow!['name'], 'Lo Stagnone');       // trimmato
    expect(api.lastRow!['status'], 'pending');
    expect(api.lastRow!['kind'], 'spot');
    expect(api.lastRow!['source'], 'community');
    expect(api.lastRow!['created_by'], 'u1');
    expect(api.lastRow!.containsKey('osm_id'), isFalse);
    expect(api.lastRow!['admin_area'], 'Sicilia');
  });

  test('propose rifiuta un nome piu corto di 2 caratteri senza toccare la rete', () async {
    final _FakeProposalApi api = _FakeProposalApi();
    await expectLater(
      SpotProposalRepository(api, userId: 'u1').propose(name: ' a ', lat: 1, lon: 1),
      throwsA(isA<ArgumentError>()),
    );
    expect(api.lastRow, isNull);
  });

  test('propose senza utente e un errore, non un no-op silenzioso', () async {
    await expectLater(
      SpotProposalRepository(_FakeProposalApi(), userId: null)
          .propose(name: 'Valido', lat: 1, lon: 1),
      throwsA(isA<StateError>()),
    );
  });

  test('un errore di rete sull insert si propaga', () async {
    await expectLater(
      SpotProposalRepository(
        _FakeProposalApi(throwOnInsert: Exception('rete')),
        userId: 'u1',
      ).propose(name: 'Valido', lat: 1, lon: 1),
      throwsA(isA<Exception>()),
    );
  });
}
```

- [ ] **Step 2: Esegui e verifica il fallimento**

Run: `flutter test test/data/spot_proposal_repository_test.dart`
Expected: FAIL — `spot_proposal_repository.dart` non esiste.

- [ ] **Step 3: Scrivi il repository**

Crea `lib/data/community/spot_proposal_repository.dart`:

```dart
/// Proposta di uno spot mancante da parte dell'utente.
///
/// Lo spot proposto nasce `status='pending'` ed è visibile **solo a chi l'ha
/// proposto** (policy `spots_select`: `status='public' or created_by =
/// auth.uid()`). Diventa pubblico quando il founder esegue `spot_approve`
/// dal dashboard Supabase: non esiste nessuna superficie di approvazione
/// dentro l'app, per scelta.
///
/// Stesso taglio del resto di `data/community`: [SpotProposalApi] è un
/// contratto senza tipi `supabase_flutter` nella superficie pubblica, così un
/// fake nei test non ha bisogno di rete; [SupabaseSpotProposalApi] è l'unica
/// implementazione reale.
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/community_models.dart';
import '../remote/supabase_providers.dart';
import 'spot_repository.dart';

/// Raggio entro cui si cerca un possibile duplicato prima di proporre.
/// 3 km: la gran parte delle proposte doppie nasce da chi non trova un nome
/// che *esiste già*, non da chi inventa un posto nuovo a 200 metri.
const double kProposalDuplicateRadiusM = 3000;

abstract interface class SpotProposalApi {
  /// `nearby_spots(lat, lon, radiusM, 10)` — righe con `distance_m`.
  Future<List<Map<String, dynamic>>> nearby({
    required double lat,
    required double lon,
    required double radiusM,
  });

  /// Insert su `spots`; ritorna l'id della riga creata.
  Future<String> insert(Map<String, dynamic> row);
}

class SupabaseSpotProposalApi implements SpotProposalApi {
  SupabaseSpotProposalApi(this._client);

  final SupabaseClient _client;

  @override
  Future<List<Map<String, dynamic>>> nearby({
    required double lat,
    required double lon,
    required double radiusM,
  }) async {
    final List<dynamic> rows = await _client.rpc<List<dynamic>>(
      'nearby_spots',
      params: {'p_lat': lat, 'p_lon': lon, 'p_radius_m': radiusM, 'p_limit': 10},
    );
    return [for (final row in rows) row as Map<String, dynamic>];
  }

  @override
  Future<String> insert(Map<String, dynamic> row) async {
    final Map<String, dynamic> created =
        await _client.from('spots').insert(row).select('id').single();
    return created['id'] as String;
  }
}

class SpotProposalRepository {
  SpotProposalRepository(this._api, {required String? userId}) : _userId = userId;

  final SpotProposalApi _api;
  final String? _userId;

  /// Spot già noti entro [radiusM] dal punto, dal più vicino. La UI li mostra
  /// prima di lasciar proporre: "intendevi questo?".
  Future<List<SpotMatch>> candidatesNear({
    required double lat,
    required double lon,
    double radiusM = kProposalDuplicateRadiusM,
  }) async {
    final List<Map<String, dynamic>> rows =
        await _api.nearby(lat: lat, lon: lon, radiusM: radiusM);
    final List<SpotMatch> out = <SpotMatch>[];
    for (final Map<String, dynamic> row in rows) {
      final Object? rowLat = row['lat'];
      final Object? rowLon = row['lon'];
      final Object? distance = row['distance_m'];
      if (rowLat is! num || rowLon is! num || distance is! num) continue;
      final String? country = row['country'] as String?;
      out.add(SpotMatch(
        info: SpotInfo(
          id: row['id'] as String,
          name: row['name'] as String,
          cityRegion: (country != null && country.trim().isNotEmpty) ? country : '—',
        ),
        distanceKm: distance.toDouble() / 1000,
        lat: rowLat.toDouble(),
        lon: rowLon.toDouble(),
      ));
    }
    out.sort((SpotMatch a, SpotMatch b) => a.distanceKm.compareTo(b.distanceKm));
    return out;
  }

  /// Crea la proposta e ne ritorna l'id.
  ///
  /// I quattro valori fissi (`status`, `kind`, `source`, `created_by`) non
  /// sono una comodità: sono esattamente ciò che il `with check` della policy
  /// `spots_propose` pretende. Scriverli qui rende l'errore leggibile in Dart
  /// invece che come un 42501 opaco.
  Future<String> propose({
    required String name,
    required double lat,
    required double lon,
    String? adminArea,
    String? country,
  }) async {
    final String userId = _userId ??
        (throw StateError('propose richiede un utente autenticato'));
    final String trimmed = name.trim();
    if (trimmed.length < 2 || trimmed.length > 60) {
      throw ArgumentError.value(name, 'name', 'il nome deve stare fra 2 e 60 caratteri');
    }
    return _api.insert(<String, dynamic>{
      'name': trimmed,
      'lat': lat,
      'lon': lon,
      // Non si hardcoda 'IT': lo spot di un utente straniero verrebbe
      // etichettato italiano, e la policy non impone nulla su questa colonna.
      // Arriva da Nominatim quando c'e', altrimenti resta null e lo valorizzo
      // io in approvazione.
      'country': country,
      'admin_area': adminArea,
      'source': 'community',
      'kind': 'spot',
      'status': 'pending',
      'created_by': userId,
      'proposed_at': DateTime.now().toUtc().toIso8601String(),
      'attribution': kProposalAttribution,
    });
  }
}

/// Le coordinate arrivano da una traccia GPS dell'utente o da Nominatim
/// (OSM): in entrambi i casi l'attribuzione ODbL è dovuta.
const String kProposalAttribution =
    '© OpenStreetMap contributors (ODbL) — proposto dalla community';

// ── Geocoding ───────────────────────────────────────────────────────────

class GeocodeResult {
  const GeocodeResult({
    required this.label,
    required this.lat,
    required this.lon,
    this.adminArea,
  });

  /// Etichetta leggibile, es. "Marsala, Trapani, Sicilia".
  final String label;
  final double lat;
  final double lon;
  final String? adminArea;
}

abstract interface class GeocodeApi {
  Future<List<GeocodeResult>> search(String query, {int limit = 5});
}

/// Nominatim (OSM). Vincoli d'uso rispettati: User-Agent dedicato e
/// identificabile, una richiesta per interazione utente (il campo è già
/// debounced a 300 ms), nessun uso in batch. `countrycodes=it` perché questa
/// superficie serve a coprire l'Italia, dove la lacuna è misurata.
class NominatimGeocodeApi implements GeocodeApi {
  NominatimGeocodeApi(this._client);

  final http.Client _client;

  static const String _userAgent = 'kite-app/1.0 (spot proposal)';

  @override
  Future<List<GeocodeResult>> search(String query, {int limit = 5}) async {
    final Uri uri = Uri.https('nominatim.openstreetmap.org', '/search', {
      'q': query,
      'format': 'jsonv2',
      'addressdetails': '1',
      'countrycodes': 'it',
      'limit': '$limit',
    });
    final http.Response response =
        await _client.get(uri, headers: {'User-Agent': _userAgent});
    if (response.statusCode != 200) {
      // Si propaga: la UI deve poter dire "non ha funzionato", non "nessun
      // risultato" (audit 9).
      throw http.ClientException(
        'Nominatim ha risposto ${response.statusCode}',
        uri,
      );
    }
    final List<dynamic> rows = jsonDecode(response.body) as List<dynamic>;
    return [
      for (final dynamic raw in rows)
        if (raw is Map<String, dynamic>) _parseResult(raw),
    ];
  }

  GeocodeResult _parseResult(Map<String, dynamic> row) {
    final Map<String, dynamic> address =
        (row['address'] as Map<String, dynamic>?) ?? const {};
    return GeocodeResult(
      label: row['display_name'] as String? ?? '',
      lat: double.parse(row['lat'] as String),
      lon: double.parse(row['lon'] as String),
      adminArea: address['state'] as String? ?? address['region'] as String?,
    );
  }
}

// ── Riverpod ────────────────────────────────────────────────────────────

final spotProposalApiProvider = Provider<SpotProposalApi?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  return client == null ? null : SupabaseSpotProposalApi(client);
});

final spotProposalRepositoryProvider = Provider<SpotProposalRepository?>((ref) {
  final SpotProposalApi? api = ref.watch(spotProposalApiProvider);
  if (api == null) return null;
  return SpotProposalRepository(
    api,
    userId: ref.watch(authUserProvider).valueOrNull?.id,
  );
});

final geocodeApiProvider = Provider<GeocodeApi>((ref) {
  return NominatimGeocodeApi(http.Client());
});

/// Risultati del geocoding per una query. `autoDispose` e keyed sulla query,
/// come `spotSearchProvider`: ogni prefisso digitato creerebbe altrimenti
/// un'istanza trattenuta per sempre (audit 89). L'errore **si propaga**.
final geocodeSearchProvider =
    FutureProvider.autoDispose.family<List<GeocodeResult>, String>((ref, query) async {
  final String trimmed = query.trim();
  if (trimmed.isEmpty) return const [];
  return ref.watch(geocodeApiProvider).search(trimmed);
});
```

- [ ] **Step 4: Esegui i test**

Run: `flutter test test/data/spot_proposal_repository_test.dart && flutter analyze`
Expected: PASS, nessun warning.

- [ ] **Step 5: Commit**

```bash
git add lib/data/community/spot_proposal_repository.dart test/data/spot_proposal_repository_test.dart
git commit -m "feat(spot): repository delle proposte, candidati vicini e geocoding Nominatim"
```

---

## Task 8: Stringhe e scala di stato

**Files:**
- Modify: `lib/l10n/app_it.arb`, `lib/l10n/app_en.arb`
- Modify: `lib/ui/foundation/widgets/spot_search_status.dart`
- Modify: `lib/ui/foundation/l10n_ext.dart:65-72`
- Modify: `test/l10n/arb_parity_test.dart` (nessuna modifica attesa: deve passare com'è)

**Interfaces:**
- Consumes: niente
- Produces: chiavi ARB `spotProposeCta`, `spotProposeTitle`, `spotProposeNameLabel`, `spotProposeWhereLabel`, `spotProposeConfirm`, `spotProposeDuplicateQuestion`, `spotProposeDuplicateUse`, `spotProposePendingBadge`, `spotProposeRejectedBadge`, `spotProposeSent`, `spotProposeError`, `spotProposeGeocodeError`, `spotProposeGeocodeEmpty`, `spotProposeSignInRequired`, `spotProposeLimitReached`, `spotSessionUnknownTitle`, `spotSessionUnknownCta`

- [ ] **Step 1: Aggiungi le chiavi in `lib/l10n/app_it.arb`**

Dopo `"spotSearchError"` (riga 130):

```json
  "spotProposeCta": "Proponi «{query}»",
  "@spotProposeCta": { "placeholders": { "query": { "type": "String" } } },
  "spotProposeTitle": "Proponi uno spot",
  "spotProposeNameLabel": "Nome dello spot",
  "spotProposeWhereLabel": "Dove si trova",
  "spotProposeConfirm": "Proponi",
  "spotProposeDuplicateQuestion": "Intendevi {name}, a {km} km?",
  "@spotProposeDuplicateQuestion": { "placeholders": { "name": { "type": "String" }, "km": { "type": "String" } } },
  "spotProposeDuplicateUse": "Sì, è questo",
  "spotProposePendingBadge": "IN ATTESA DI APPROVAZIONE",
  "spotProposeRejectedBadge": "NON APPROVATO — {reason}",
  "@spotProposeRejectedBadge": { "placeholders": { "reason": { "type": "String" } } },
  "spotProposeSent": "Proposta inviata. Lo spot è già tuo da usare; sarà visibile a tutti dopo l'approvazione.",
  "spotProposeError": "Non è stato possibile inviare la proposta. Riprova.",
  "spotProposeGeocodeError": "Ricerca del luogo non riuscita. Riprova.",
  "spotProposeGeocodeEmpty": "Nessun luogo trovato con questo nome.",
  "spotProposeSignInRequired": "Accedi per proporre uno spot.",
  "spotProposeLimitReached": "Hai già 5 proposte in attesa. Aspetta che vengano valutate.",
  "spotSessionUnknownTitle": "Spot non riconosciuto",
  "spotSessionUnknownCta": "Dai un nome a questo posto",
```

- [ ] **Step 2: Aggiungi le stesse chiavi in `lib/l10n/app_en.arb`**

```json
  "spotProposeCta": "Suggest “{query}”",
  "@spotProposeCta": { "placeholders": { "query": { "type": "String" } } },
  "spotProposeTitle": "Suggest a spot",
  "spotProposeNameLabel": "Spot name",
  "spotProposeWhereLabel": "Where it is",
  "spotProposeConfirm": "Suggest",
  "spotProposeDuplicateQuestion": "Did you mean {name}, {km} km away?",
  "@spotProposeDuplicateQuestion": { "placeholders": { "name": { "type": "String" }, "km": { "type": "String" } } },
  "spotProposeDuplicateUse": "Yes, that's it",
  "spotProposePendingBadge": "AWAITING APPROVAL",
  "spotProposeRejectedBadge": "NOT APPROVED — {reason}",
  "@spotProposeRejectedBadge": { "placeholders": { "reason": { "type": "String" } } },
  "spotProposeSent": "Suggestion sent. The spot is already yours to use; everyone will see it once approved.",
  "spotProposeError": "Couldn't send the suggestion. Try again.",
  "spotProposeGeocodeError": "Place lookup failed. Try again.",
  "spotProposeGeocodeEmpty": "No place found with that name.",
  "spotProposeSignInRequired": "Sign in to suggest a spot.",
  "spotProposeLimitReached": "You already have 5 suggestions pending. Wait for them to be reviewed.",
  "spotSessionUnknownTitle": "Spot not recognised",
  "spotSessionUnknownCta": "Name this place",
```

- [ ] **Step 3: Aggiungi il ramo alla scala di stato**

In `lib/ui/foundation/widgets/spot_search_status.dart`, nell'enum `SpotSearchStatus`, dopo `noResults`, nessuna aggiunta è necessaria: `noResults` è già il ramo su cui la UI monta il pulsante di proposta. Aggiungi però il commento che lo lega, sotto `noResults`:

```dart
  /// Query completata, zero spot. È anche il ramo su cui il picker offre
  /// "Proponi «query»": è esattamente il momento in cui l'utente italiano
  /// scopriva che il proprio spot non esiste, e fino a qui non aveva nessuna
  /// via d'uscita.
  noResults,
```

- [ ] **Step 4: Rigenera e verifica le stringhe**

Run: `flutter gen-l10n && flutter test test/l10n/ && flutter analyze`
Expected: PASS — `arb_parity_test.dart` verde (IT ed EN hanno le stesse chiavi), nessuna stringa hardcoded.

- [ ] **Step 5: Commit**

```bash
git add lib/l10n/app_it.arb lib/l10n/app_en.arb lib/ui/foundation/widgets/spot_search_status.dart
git commit -m "feat(l10n): stringhe per la proposta di uno spot"
```

---

## Task 9: Sheet di proposta

**Files:**
- Create: `lib/ui/screens/spot/propose_spot_sheet.dart`
- Create: `test/ui/propose_spot_sheet_test.dart`

**Interfaces:**
- Consumes: `SpotProposalRepository`, `geocodeSearchProvider`, `GeocodeResult` (Task 7); chiavi ARB (Task 8)
- Produces: `Future<SpotInfo?> showProposeSpotSheet(BuildContext context, WidgetRef ref, {required String initialName, double? lat, double? lon})` — ritorna lo spot creato, oppure quello esistente se l'utente riconosce il duplicato, oppure `null`

- [ ] **Step 1: Scrivi i test widget che falliscono**

Crea `test/ui/propose_spot_sheet_test.dart` con quattro casi, usando le utility già in `test/support/`:

```dart
void main() {
  testWidgets('con coordinate note salta il geocoding e mostra i candidati vicini',
      (WidgetTester tester) async {
    // Monta la sheet con lat/lon passate (percorso "dalla sessione") e un
    // repository fake che restituisce un candidato a 0.2 km.
    // Attesa: compare la domanda "Intendevi ...?" e NON il campo "Dove si trova".
  });

  testWidgets('scegliendo il candidato la sheet ritorna quello, senza inserire nulla',
      (WidgetTester tester) async {
    // Attesa: pop con lo SpotInfo del candidato; il fake non registra insert.
  });

  testWidgets('senza coordinate usa il geocoding e propone il risultato scelto',
      (WidgetTester tester) async {
    // Attesa: la lista Nominatim compare; scegliendo una riga e confermando,
    // il fake registra un insert con quelle lat/lon e admin_area.
  });

  testWidgets('un errore di geocoding mostra il messaggio d errore, non "nessun luogo"',
      (WidgetTester tester) async {
    // Attesa: spotProposeGeocodeError, mai spotProposeGeocodeEmpty (audit 9).
  });
}
```

Riempi i corpi seguendo il pattern di `test/ui/spot_picker_sheet_test.dart` (override dei provider con `ProviderScope(overrides: [...])`).

- [ ] **Step 2: Esegui e verifica il fallimento**

Run: `flutter test test/ui/propose_spot_sheet_test.dart`
Expected: FAIL — `propose_spot_sheet.dart` non esiste.

- [ ] **Step 3: Scrivi la sheet**

Crea `lib/ui/screens/spot/propose_spot_sheet.dart`. Struttura obbligata:

1. `showProposeSpotSheet(...)` — stesso `showModalBottomSheet` di `showSpotPickerSheet` (`bgRaised`, `isScrollControlled`, raggio `KiteRadii.r3`). Titolo: `spotSessionUnknownTitle` quando arrivano `lat`/`lon` (percorso dalla sessione: il posto e' gia' noto, manca solo il nome), altrimenti `spotProposeTitle`.
2. Stato interno a tre fasi:
   - `_Phase.where` — solo se `lat`/`lon` sono `null`: `SpotSearchField` che alimenta `geocodeSearchProvider`, lista dei `GeocodeResult`. Errore → `l10n.spotProposeGeocodeError`; lista vuota a caricamento finito → `l10n.spotProposeGeocodeEmpty`. **Mai confondere i due rami.**
   - `_Phase.duplicate` — chiama `candidatesNear`; se la lista non è vuota mostra `spotProposeDuplicateQuestion` per ciascun candidato con `KiteOutlineButton` `spotProposeDuplicateUse` che fa `Navigator.pop(candidato.info)`. Se è vuota passa dritta alla fase successiva.
   - `_Phase.confirm` — campo nome (precompilato con `initialName`), pulsante `spotProposeConfirm`.
3. Il pulsante di conferma è disabilitato finché il nome trimmato non sta fra 2 e 60 caratteri — stesso intervallo della policy, così l'utente non scopre il limite da un 42501.
4. `propose()` va dentro un `try`: `StateError` → `spotProposeSignInRequired`; errore con codice Postgres `42501` → `spotProposeLimitReached` (il solo modo in cui la policy può rifiutare un input già validato in locale è il limite di 5); qualunque altro errore → `spotProposeError`.
5. A esito positivo: `Navigator.pop(nuovoSpotInfo)` e `SnackBar` con `spotProposeSent`.

Chiavi widget per i test: `ValueKey('propose-name-field')`, `ValueKey('propose-confirm')`, `ValueKey('propose-duplicate-use')`, `ValueKey('propose-geocode-result')`.

- [ ] **Step 4: Esegui i test**

Run: `flutter test test/ui/propose_spot_sheet_test.dart && flutter analyze`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/ui/screens/spot/propose_spot_sheet.dart test/ui/propose_spot_sheet_test.dart
git commit -m "feat(spot): sheet di proposta con anti-duplicato e geocoding"
```

---

## Task 10: Agganci nella UI esistente

**Files:**
- Modify: `lib/ui/foundation/widgets/spot_picker_sheet.dart:100-125` (ramo di stato), `:130-175` (riga risultato)
- Modify: `lib/ui/screens/onboarding/step3_home_spot.dart`
- Modify: `lib/ui/screens/session/session_detail_screen.dart:230-240`
- Modify: `test/ui/spot_picker_sheet_test.dart`

**Interfaces:**
- Consumes: `showProposeSpotSheet` (Task 9), `SpotInfo.isPending`/`isRejected` (Task 6), chiavi ARB (Task 8)
- Produces: nessuna nuova interfaccia

- [ ] **Step 1: Scrivi i test che falliscono**

Aggiungi in `test/ui/spot_picker_sheet_test.dart`:

```dart
  testWidgets('lo stato "nessun risultato" offre di proporre la query',
      (WidgetTester tester) async {
    // Monta la sheet con un fake che restituisce lista vuota per 'stagnone'.
    // Attesa: trova un widget con key ValueKey('spot-picker-propose') e il
    // testo "Proponi «stagnone»".
  });

  testWidgets('lo stato di errore NON offre di proporre',
      (WidgetTester tester) async {
    // Attesa: con un fake che lancia, compare RIPROVA (spot-picker-retry) e
    // NON compare spot-picker-propose: proporre uno spot perché la rete è
    // caduta creerebbe duplicati a raffica.
  });

  testWidgets('uno spot proprio in attesa mostra l etichetta',
      (WidgetTester tester) async {
    // Fake che restituisce un SpotInfo con status 'pending'.
    // Attesa: compare spotProposePendingBadge.
  });

  testWidgets('onboarding step 3 ha il pulsante RIPROVA sul ramo d errore',
      (WidgetTester tester) async {
    // Attesa: ValueKey('spot-picker-retry') presente anche nell'onboarding.
  });
```

- [ ] **Step 2: Esegui e verifica il fallimento**

Run: `flutter test test/ui/spot_picker_sheet_test.dart`
Expected: FAIL su tutti e quattro.

- [ ] **Step 3: Aggiungi il pulsante di proposta nel picker**

In `lib/ui/foundation/widgets/spot_picker_sheet.dart`, dentro il blocco `if (statusMessage.isNotEmpty)`, dopo il blocco `if (failed)`, aggiungi:

```dart
              // Proporre si offre SOLO su "nessun risultato": su un errore di
              // rete la lista è vuota per un motivo che non ha nulla a che
              // vedere con l'esistenza dello spot, e invitare a proporre
              // produrrebbe duplicati a raffica (audit 9).
              if (status == SpotSearchStatus.noResults) ...[
                const SizedBox(height: KiteSpacing.s3),
                KiteOutlineButton(
                  key: const ValueKey('spot-picker-propose'),
                  colors: colors,
                  label: l10n.spotProposeCta(_query),
                  onPressed: () async {
                    final SpotInfo? created =
                        await showProposeSpotSheet(context, ref, initialName: _query);
                    if (created != null && context.mounted) {
                      Navigator.of(context).pop(created);
                    }
                  },
                ),
              ],
```

- [ ] **Step 4: Mostra l'etichetta sui propri pending**

Nella riga risultato, sotto `Text(spot.cityRegion.toUpperCase(), ...)`, aggiungi:

```dart
                                      if (spot.isPending)
                                        Text(
                                          l10n.spotProposePendingBadge,
                                          style: KiteText.note(color: colors.textTertiary),
                                        ),
                                      // Spec §7.4: il motivo del rifiuto va
                                      // mostrato, altrimenti l'utente
                                      // ripropone lo stesso spot.
                                      if (spot.isRejected)
                                        Text(
                                          l10n.spotProposeRejectedBadge(
                                            spot.rejectedReason ?? '—',
                                          ),
                                          style: KiteText.note(color: colors.textTertiary),
                                        ),
```

- [ ] **Step 5: Allinea l'onboarding**

In `lib/ui/screens/onboarding/step3_home_spot.dart`, nel ramo che oggi rende solo il testo di stato, aggiungi lo stesso blocco `if (failed)` della sheet, con `key: const ValueKey('spot-picker-retry')` e `onPressed: () => ref.invalidate(spotSearchProvider(_query))`, più il blocco `noResults` con il pulsante di proposta. È lo stesso `SpotSearchField`: l'incoerenza si notava proprio quando l'utente non trovava il proprio spot.

- [ ] **Step 6: Aggancia la sessione senza spot**

In `lib/ui/screens/session/session_detail_screen.dart`, nel widget che rende `spotName` (riga ~605-640), quando `spotName == null` **e** la sessione ha una traccia con almeno un punto, rendi al posto del trattino:

```dart
    // `session_enricher` ha già provato `nearest()` e non ha trovato nulla
    // entro 5 km: la sessione è su un posto reale che il database non conosce.
    // È il momento con il dato migliore — coordinate GPS vere, nessun
    // geocoding di mezzo.
    return KiteOutlineButton(
      key: const ValueKey('session-name-spot'),
      colors: colors,
      label: l10n.spotSessionUnknownCta,
      onPressed: () async {
        final SpotInfo? created = await showProposeSpotSheet(
          context,
          ref,
          initialName: '',
          lat: firstPoint.lat,
          lon: firstPoint.lon,
        );
        if (created != null) {
          await saveSessionMeta(ref, sessionId, spotId: created.id);
        }
      },
    );
```

**Non estendere `saveSessionMeta`.** Quel percorso esiste gia' ed e' collaudato:
`SyncService.saveEnrichment(id, {spotId, spotName, conditionsJson})`
(`lib/data/sync/sync_service.dart:1085`) scrive in locale via `updateAnnotations` e
accoda l'outbox `update_session_meta`, e la RPC server ha gia' una firma a 7 argomenti
che accetta `p_spot_id` (`20260906090000_session_meta_annotations.sql:20-27`), nata
proprio per riparare le sessioni pubblicate prima che l'arricchimento risolvesse lo
spot. E' la stessa strada che `SessionEnricher` percorre a ogni sessione. Quindi:

```dart
        if (created != null) {
          await ref.read(syncServiceProvider)?.saveEnrichment(
            sessionId,
            spotId: created.id,
            spotName: created.name,
          );
        }
```

- [ ] **Step 7: Esegui i test**

Run: `flutter test && flutter analyze`
Expected: PASS su tutta la suite.

- [ ] **Step 8: Commit**

```bash
git add lib/ui/foundation/widgets/spot_picker_sheet.dart lib/ui/screens/onboarding/step3_home_spot.dart lib/ui/screens/session/session_detail_screen.dart test/ui/spot_picker_sheet_test.dart
git commit -m "feat(spot): proposta dal picker e dalla sessione, RIPROVA anche in onboarding"
```

---

## Task 11: Documentazione operativa

**Files:**
- Modify: `DEPLOY.md`

**Interfaces:**
- Consumes: le tre RPC (Task 3), l'import (Task 5)
- Produces: nessuna

- [ ] **Step 1: Aggiungi la sezione a `DEPLOY.md`**

L'import non è mai stato documentato: `grep -c import_spots DEPLOY.md README.md` dà 0 su entrambi, ed è il motivo per cui è girato una volta sola, il 2026-08-04, e non più. Aggiungi in fondo:

````markdown
## Spot: import e moderazione

### Ri-eseguire l'import OSM

```bash
dart run tool/import_spots.dart     # dalla repo root, legge .env
```

Idempotente (`on conflict (osm_id)`). Cadenza consigliata: ogni 3-6 mesi —
il mapping kite in OSM cresce di poche decine di elementi all'anno. Se lo
script esce con "risposta PARZIALE da Overpass" non ha scritto nulla:
riprovare più tardi, non forzare.

Il seed curato italiano (`source='curated'`) non viene toccato dall'import:
gli `osm_id` sintetici `seed/it/<slug>` non possono collidere con quelli
reali (`node/<id>`, `way/<id>`).

### Moderare le proposte

Coda:

```sql
select id, name, lat, lon, admin_area, created_by, proposed_at
  from public.spots where status = 'pending' order by proposed_at;
```

Azioni (solo da SQL editor del dashboard, sono `service_role`):

```sql
select public.spot_approve('<id>');
select public.spot_reject('<id>', 'motivo visibile a chi l''ha proposto');
select public.spot_merge('<id-pending>', '<id-canonico>');
```

`spot_merge` ripunta sessioni, home spot, gruppi e allerte sul canonico e poi
cancella il pending. Fonde i membri se entrambi gli spot hanno un gruppo, e
scarta l'allerta duplicata se l'utente ne aveva una su entrambi.
````

- [ ] **Step 2: Verifica il checker dei documenti**

Run: `flutter test test/docs/`
Expected: PASS.

- [ ] **Step 3: Commit**

```bash
git add DEPLOY.md
git commit -m "docs(deploy): import spot e moderazione delle proposte"
```

---

## Self-review del piano

**Copertura della spec:**

| Sezione spec | Task |
|---|---|
| §4.1 colonne | 1 |
| §4.2 `name_norm` e `immutable_unaccent` | 1 |
| §4.3 indici | 1 |
| §5.1 RLS lettura | 2 |
| §5.2 RLS insert | 2 |
| §5.3 update/delete chiusi | 2 (test), 3 (grant) |
| §5.4 `nearby_spots` security definer | 2 |
| §6 RPC admin e `spot_merge` | 3 |
| §6.2 coda di moderazione | 11 |
| §7.1 percorso dalla sessione | 10 |
| §7.2 percorso dal geocoding | 7, 9 |
| §7.3 anti-duplicato | 7, 9 |
| §7.4 stato dei propri pending | 6, 10 |
| §8.1 seed curato | 4 |
| §8.2 import allargato | 5 |
| §8.3 backfill | 4 |
| §8.4 documentazione | 11 |
| §9.1 `spots_search` | 2 |
| §9.2 modifiche client | 6, 9, 10 |
| §9.3 onboarding | 10 |
| §10.1 pgTAP | 1, 2, 3 |
| §10.2 smoke | 3 |
| §10.3 test Dart | 4, 5, 6, 7 |
| §10.4 l10n | 8 |

Nessuna sezione della spec resta senza task.

**Coerenza dei tipi:** `spots_search` ritorna `match_rank integer` e il client non lo usa (l'ordine arriva già dal server) — coerente fra Task 2 e Task 6. `SpotMatch` è riusato dal Task 7 con la forma già definita in `spot_repository.dart` (`info`, `distanceKm`, `lat`, `lon`). `SpotProposalApi.nearby` prende `radiusM` in **metri** (come `nearby_spots`), mentre `SpotMatch.distanceKm` è in **chilometri**: la conversione avviene una sola volta, in `candidatesNear`.

**Nota sul Task 10, step 6:** la prima stesura del piano faceva estendere
`saveSessionMeta` → `SyncService.updateMeta` → `sessionDao.updateMeta` con un parametro
`spotId`, e segnalava il punto come il piu' rischioso del lavoro. Verificando il codice
prima dell'esecuzione e' emerso che non serve: `SyncService.saveEnrichment` fa gia'
esattamente quel lavoro e la RPC server accetta gia' `p_spot_id`. Il task ora usa quella
via, e il cambiamento rischioso sparisce.
