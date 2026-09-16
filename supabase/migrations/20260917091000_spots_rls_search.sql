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

-- ── Limite di 5 pending: rete sotto il WITH CHECK (fix round 1, Critical) ──
-- Il `count(*) < 5` dentro il WITH CHECK usa lo snapshot dell'istruzione e
-- non vede le righe sorelle inserite dallo stesso comando: un insert
-- multi-riga con 8 pending in una sola chiamata passa (è esattamente ciò
-- che genera `supabase-js .insert([...])`), bypass deterministico e senza
-- concorrenza. La stessa subquery è anche una TOCTOU classica sotto READ
-- COMMITTED: due insert concorrenti dello stesso utente leggono lo stesso
-- conteggio pre-insert e superano entrambi il limite.
--
-- Un trigger di CONSTRAINT (non un trigger AFTER semplice) scatta a fine
-- istruzione: quando la funzione gira, tutte le righe del batch sono già
-- state inserite, quindi il conteggio le vede tutte e chiude il bypass
-- multi-riga. Il pg_advisory_xact_lock preso PRIMA del conteggio serializza
-- i proponenti con lo stesso created_by: chi si sblocca dopo il commit
-- dell'altro (o dopo il rollback, se l'altro viene rifiutato) riconta con
-- uno snapshot nuovo sotto READ COMMITTED, chiudendo anche la TOCTOU.
-- Il WITH CHECK sopra resta: è il filtro a buon mercato che intercetta il
-- caso comune (un singolo pending di troppo) senza pagare il lock; questo
-- trigger è la rete sotto per i casi che il WITH CHECK non vede.
create or replace function public.spots_enforce_pending_limit()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_count integer;
begin
  perform pg_advisory_xact_lock(hashtextextended(new.created_by::text, 0));

  select count(*) into v_count
    from public.spots
   where created_by = new.created_by
     and status = 'pending';

  if v_count > 5 then
    raise exception 'troppe proposte in attesa: massimo 5 spot pending per utente'
      using errcode = 'P0001';
  end if;

  return new;
end;
$$;

drop trigger if exists spots_pending_limit_trg on public.spots;
create constraint trigger spots_pending_limit_trg
  after insert on public.spots
  for each row
  when (new.status = 'pending' and new.created_by is not null)
  execute function public.spots_enforce_pending_limit();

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
