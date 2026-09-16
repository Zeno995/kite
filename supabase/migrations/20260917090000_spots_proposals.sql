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
