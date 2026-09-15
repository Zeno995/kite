-- E8.9 — Spot cancellabili, paginazione indicizzata, nearby_spots che
-- rispetta il raggio (N103, A111, A110).
--
-- 1. N103: `sessions.spot_id` e `profiles.home_spot_id` puntano a `spots`
--    senza ON DELETE. Ripulire uno spot OSM duplicato ('Lo Stagnone'
--    doppio) falliva con 23503 se anche un solo profilo ce l'aveva come
--    home spot. SET NULL: lo spot sparisce, la sessione resta (i suoi dati
--    sono suoi, non dello spot).
-- 2. A111: la paginazione keyset del feed ordina per (started_at desc,
--    id desc) e nessun indice segue quell'ordine — i due esistenti sono
--    (user_id, started_at) e (visibility, started_at). Con decine di
--    migliaia di sessioni ogni pagina costringe a un sort completo.
-- 3. A110: `nearby_spots` accetta p_radius_m e non lo usa: filtra un box
--    fisso di ±1.5° (~330 km di lato) e ordina per distanza. "Spot entro
--    5 km" restituiva spot a 90 km, e cambiare il raggio non cambiava
--    nulla. Nessuno la chiama ancora (spot_repository.dart:3 la esclude
--    esplicitamente): si sistema ora, prima che la geolocalizzazione della
--    fase 3 la renda visibile all'utente.

-- ============================================================
-- 1. FK verso spots: SET NULL (N103)
-- ============================================================
alter table public.sessions drop constraint sessions_spot_id_fkey;
alter table public.sessions
  add constraint sessions_spot_id_fkey foreign key (spot_id)
  references public.spots(id) on delete set null;

alter table public.profiles drop constraint profiles_home_spot_fk;
alter table public.profiles
  add constraint profiles_home_spot_fk foreign key (home_spot_id)
  references public.spots(id) on delete set null;

-- Senza indice, la SET NULL (e ogni "sessioni di questo spot") scandisce
-- l'intera tabella.
create index sessions_spot_idx on public.sessions (spot_id) where spot_id is not null;

-- ============================================================
-- 2. Indice keyset del feed (A111)
-- ============================================================
create index sessions_feed_keyset_idx on public.sessions (started_at desc, id desc);

-- ============================================================
-- 3. nearby_spots: il raggio decide davvero (A110)
-- ============================================================
-- Il box di pre-filtro si deriva dal raggio (1° di latitudine ≈ 111320 m;
-- in longitudine si divide per il coseno della latitudine, con un pavimento
-- a 0.01 per non esplodere ai poli), poi la distanza haversine vera taglia
-- gli angoli del rettangolo. La differenza di longitudine è riportata in
-- [-180, 180] prima del confronto, così una ricerca a 179.5°E trova anche
-- gli spot a 179.5°W; l'haversine è già periodico e non ha bisogno di
-- correzioni. Raggio e limite sono clampati: la funzione è `grant`ata ad
-- anon e nessuno deve poter chiedere "tutti gli spot del mondo" con un
-- raggio di 10^12.
create or replace function public.nearby_spots(p_lat double precision, p_lon double precision,
  p_radius_m double precision default 100000, p_limit integer default 25)
returns table (id uuid, name text, lat double precision, lon double precision,
               country text, distance_m double precision)
language sql stable security definer set search_path = public as $$
  with box as (
    select
      least(greatest(coalesce(p_radius_m, 100000), 0), 500000) as radius_m,
      least(greatest(coalesce(p_radius_m, 100000), 0), 500000) / 111320.0 as dlat,
      least(greatest(coalesce(p_radius_m, 100000), 0), 500000)
        / (111320.0 * greatest(cos(radians(p_lat)), 0.01)) as dlon
  ),
  candidates as (
    select s.id, s.name, s.lat, s.lon, s.country,
           2 * 6371000 * asin(least(1.0, sqrt(
             pow(sin(radians((s.lat - p_lat)/2)), 2) +
             cos(radians(p_lat)) * cos(radians(s.lat)) * pow(sin(radians((s.lon - p_lon)/2)), 2)
           ))) as distance_m
      from public.spots s, box b
     where s.lat between p_lat - b.dlat and p_lat + b.dlat
       and (
         b.dlon >= 180
         or abs((((s.lon - p_lon)::numeric + 540) % 360) - 180) <= b.dlon::numeric
       )
  )
  select c.id, c.name, c.lat, c.lon, c.country, c.distance_m
    from candidates c, box b
   where c.distance_m <= b.radius_m
   order by c.distance_m
   limit greatest(least(coalesce(p_limit, 25), 200), 1);
$$;
grant execute on function public.nearby_spots to authenticated, anon;
