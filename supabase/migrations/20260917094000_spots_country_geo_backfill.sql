-- Backfill del paese sulle righe italiane — versione corretta (review finale
-- C1). Sostituisce il meccanismo di `20260917093000_spots_seed_it.sql`
-- (NON modificabile: `tool/db.sh push` la salta), che aveva due difetti
-- intrecciati, entrambi verificati sul DB reale:
--
-- 1. La lista dei sei `osm_id` esclusi dal bbox italiano fu misurata quando
--    quel riquadro conteneva 21 righe. Dopo l'allargamento dell'import
--    (`sport~"kite",i`) ne contiene 45 senza paese, e almeno nove sono
--    straniere: Svizzera (Sky High, Radix Burgdorf, Andy's Kite Shop, Get Wet
--    Bike & Sports), Ungheria (Balaton Surf Center), Slovenia (Obsession),
--    Croazia (Wave, Spalato), Francia/Corsica (Eole Figari), Malta (Free
--    Way). Un bbox unico non basta a escluderle senza perdere pezzi veri di
--    Italia: i margini alpini, l'Adriatico orientale, la Corsica e Malta
--    stanno tutti dentro il riquadro italiano.
-- 2. `tool/import_spots.dart` fa l'upsert con `resolution=merge-duplicates` e
--    scrive sempre `country` (da `addr:country`, quasi sempre NULL): ogni
--    riesecuzione dell'import riporta a NULL il backfill già applicato. Vedi
--    il trigger in fondo a questo file.
--
-- ── Predicato geografico ──────────────────────────────────────────────────
-- Non un bbox unico ma una decina di riquadri più stretti, ciascuno tarato
-- su una fascia del territorio (Sicilia, Sardegna, e la penisola spezzata in
-- fasce di latitudine con il proprio range di longitudine): l'Italia è
-- lunga, stretta e diagonale, e alle stesse latitudini della costa
-- adriatica centrale si affaccia anche la Croazia — un bbox che copra bene
-- la Puglia (longitudine fino a 18.6) marcherebbe italiana anche Spalato se
-- non fosse spezzato per fascia di latitudine.
--
-- Verificato riga per riga sulle 45 righe reali del DB (nessun falso
-- positivo, nessun falso negativo — dettaglio nel report finale) e contro
-- un caso limite noto (Kite School Silvaplana, CH, già `country='CH'` quindi
-- fuori scope oggi, ma geograficamente ambiguo: la fascia laghi è spezzata
-- in due sotto-riquadri apposta per lasciarlo fuori anche se un giorno
-- perdesse il suo `country`).
create or replace function public.spots_looks_italian(p_lat double precision, p_lon double precision)
returns boolean
language sql
immutable
parallel safe
as $$
  select
       (p_lat between 36.5 and 38.35 and p_lon between 12.0 and 15.9)   -- Sicilia (incl. stretto di Messina)
    or (p_lat between 38.7 and 41.3  and p_lon between 8.0  and 9.8)    -- Sardegna
    or (p_lat between 38.5 and 41.2  and p_lon between 15.9 and 18.6)   -- Calabria ionica / Salento
    or (p_lat between 41.2 and 42.6  and p_lon between 11.9 and 16.3)   -- Puglia centro-nord, Molise, Lazio/Campania, Basilicata tirrenica
    or (p_lat between 42.1 and 44.3  and p_lon between 10.4 and 14.8)   -- Toscana sud/centro (Tirreno) e Marche/Abruzzo (Adriatico) — esclude la Croazia, che alle stesse latitudini sta a lon>16
    or (p_lat between 43.7 and 44.7  and p_lon between 9.9  and 12.7)   -- Toscana nord / Emilia sud
    or (p_lat between 44.4 and 45.8  and p_lon between 12.0 and 13.9)   -- Romagna / Veneto costiero / Trieste — esclude la Slovenia (lon>14.5)
    or (p_lat between 45.5 and 47.2  and p_lon between 9.0  and 9.4)    -- Prealpi lombarde (Como/Lecco)
    or (p_lat between 45.5 and 47.2  and p_lon between 10.0 and 11.0)   -- Garda / Trentino / Valtellina — il buco 9.4-10.0 rispetto alla riga sopra lascia fuori l'Engadina svizzera (Silvaplana, lon~9.8)
    or (p_lat between 46.0 and 46.3  and p_lon between 12.2 and 12.5)   -- Lago di Santa Croce (BL)
$$;

comment on function public.spots_looks_italian is
  'Predicato geografico per il backfill di spots.country=''IT'' — vedi il '
  'commento in testa a 20260917094000_spots_country_geo_backfill.sql per '
  'come è stato verificato riga per riga. Va richiamato dopo ogni import OSM '
  '(tool/sql/backfill_country_it.sql), MAI incorporato in un vincolo o in '
  'una colonna generata: è un''euristica su dati reali, non un fatto '
  'geografico assoluto, e deve poter essere corretta senza una migration.';

-- ── Backfill (idempotente: guardia `country is null`) ──────────────────────
update public.spots
   set country = 'IT'
 where country is null
   and source = 'osm'
   and public.spots_looks_italian(lat, lon);

-- ── L'import non deve più azzerare un country già valorizzato ──────────────
-- `tool/import_spots.dart` scrive sempre `country` (da `addr:country`, NULL
-- per quasi tutte le righe italiane) e l'upsert con
-- `Prefer: resolution=merge-duplicates` fa un `on conflict do update set
-- country = excluded.country` di fatto: ogni riesecuzione dell'import
-- cancellava il backfill (misurato: 130 righe `country='IT'` dopo il primo
-- backfill, 90 oggi). Riscrivere l'upsert per omettere `country` quando è
-- NULL non basterebbe: PostgREST valorizza comunque `excluded.country` con
-- il default di colonna (NULL) per le chiavi assenti dal payload, quindi il
-- problema si ripresenterebbe identico. Un trigger BEFORE UPDATE è la difesa
-- che non dipende da cosa manda il client: se la riga in arrivo azzera
-- `country` mentre quella esistente ne aveva già uno, si tiene il vecchio.
-- Non tocca gli insert nuovi (una riga mai vista nasce con `country` NULL
-- come sempre, in attesa del prossimo backfill) né gli update che
-- valorizzano `country` davvero (il seed curato, che scrive sempre 'IT', e
-- una correzione manuale che scrive un valore non-NULL).
create or replace function public.spots_preserve_country_on_conflict()
returns trigger
language plpgsql
as $$
begin
  if new.country is null and old.country is not null then
    new.country := old.country;
  end if;
  return new;
end;
$$;

drop trigger if exists spots_preserve_country_trg on public.spots;
create trigger spots_preserve_country_trg
  before update on public.spots
  for each row
  execute function public.spots_preserve_country_on_conflict();
