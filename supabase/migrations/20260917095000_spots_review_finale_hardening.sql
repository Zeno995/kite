-- Tre rilievi della review finale sul branch spot-proposte-utente, tutti
-- sulle stesse funzioni/policy di `20260917091000_spots_rls_search.sql`
-- (NON modificabile: `tool/db.sh push` la salta). Una sola migration nuova
-- perché toccano `nearby_spots`, `spots_propose` e `spots_search` — tre
-- oggetti già ridefiniti insieme in quel file.

-- ── I2: nearby_spots espone anche i propri spot RIFIUTATI ───────────────
-- Il predicato di `nearby_spots` era `status='public' or created_by =
-- auth.uid()`: corretto per `spots_search` (la UI mostra il badge e il
-- motivo), sbagliato per la prossimità. Uno spot che il founder ha
-- esplicitamente rifiutato continuava ad agganciarsi alle sessioni del suo
-- autore e a comparire fra i candidati anti-duplicato — nearby_spots non
-- ritorna nemmeno `status`, quindi il client non aveva modo di accorgersene.
-- Firma invariata.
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
     and (s.status = 'public' or (s.created_by = auth.uid() and s.status = 'pending'))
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

-- ── I4: la policy limita il nome trimmato ma salva quello grezzo ────────
-- `spots_propose` è, per scelta dichiarata, l'unica difesa sull'insert: un
-- client REST grezzo (non l'app Dart, che già trimma e valorizza tutto per
-- bene) può scrivere colonne che la policy non guardava affatto.
--
-- - `name = repeat(' ', 2600) || 'ab'` passava: il CHECK guardava solo
--   `char_length(trim(name))`, quindi il limite reale non era 60.
-- - `country` e `attribution` non avevano né CHECK di colonna né predicato
--   qui: fino a 1 GB ciascuna. (`admin_area`/`rejected_reason` il CHECK ce
--   l'hanno già, da `20260917090000_spots_proposals.sql`.)
-- - `proposed_at` arriva dal client e la coda di moderazione ordina proprio
--   su quello: NULL o un valore a piacere spostava la proposta in testa o in
--   coda alla coda di moderazione.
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
    -- Il nome NON trimmato: senza questo, imbottire di spazi un nome valido
    -- aggirava il limite di 60 (il CHECK sopra guarda solo `trim(name)`).
    and char_length(name) <= 60
    and not public.contains_banned_word(name)
    -- ISO-3166-1 alpha-2 ('IT', 'CH', ...) — coerente con l'unico writer
    -- reale (`tool/import_spots.dart`, da `addr:country`) e con
    -- `SpotProposalRepository.propose`, che non lo valorizza mai da input
    -- utente libero.
    and (country is null or char_length(country) <= 2)
    and (attribution is null or char_length(attribution) <= 200)
    -- La coda di moderazione ordina su questo campo (`order by
    -- proposed_at`): NULL lo manda in testa o in coda a seconda dei NULLS
    -- di default di Postgres, comunque fuori posto.
    and proposed_at is not null
    -- La subquery è soggetta a sua volta alla policy di SELECT, che mostra
    -- all'utente i propri pending: il conteggio è quindi esatto.
    and (
      select count(*) from public.spots s
       where s.created_by = auth.uid() and s.status = 'pending'
    ) < 5
  );

-- ── M3: spots_search non fa l'escape dei metacaratteri LIKE ─────────────
-- `spots_search('%', 50)` restituiva 50 righe qualsiasi: `%` è un
-- metacarattere di LIKE, non trattato come testo letterale da cercare.
-- `spot_repository.dart:186` dichiara esplicitamente l'invariante "mai
-- sfogliare tutto" — un `%` la rompeva. Si fa l'escape di `\`, `%` e `_`
-- (in quest'ordine: il backslash va raddoppiato per primo, altrimenti si
-- raddoppiano anche i backslash appena inseriti per gli altri due) prima di
-- comporre i pattern LIKE; il confronto di uguaglianza esatta (`=`) non è un
-- pattern LIKE e non ne ha bisogno.
create or replace function public.spots_search(p_q text, p_limit integer default 20)
returns table (id uuid, name text, lat double precision, lon double precision,
               country text, admin_area text, status text,
               rejected_reason text, match_rank integer)
language sql stable security definer set search_path = public as $$
  with q as (
    select lower(public.immutable_unaccent(btrim(p_q))) as needle
  ), qe as (
    select needle,
           replace(replace(replace(needle, '\', '\\'), '%', '\%'), '_', '\_') as needle_esc
      from q
  )
  select s.id, s.name, s.lat, s.lon, s.country, s.admin_area, s.status,
         s.rejected_reason,
         case
           when s.name_norm = qe.needle then 0                    -- esatto
           when s.name_norm like qe.needle_esc || '%' then 1       -- prefisso
           else 2                                                  -- sottostringa
         end as match_rank
    from public.spots s, qe
   where qe.needle <> ''
     and s.kind = 'spot'
     and (s.status = 'public' or s.created_by = auth.uid())
     and s.name_norm like '%' || qe.needle_esc || '%'
   order by match_rank, s.name
   limit greatest(1, least(coalesce(p_limit, 20), 50));
$$;
grant execute on function public.spots_search(text, integer) to authenticated, anon;
