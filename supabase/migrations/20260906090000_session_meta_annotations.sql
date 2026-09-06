-- update_session_meta porta anche spot e condizioni (E1.10, fix round 1).
--
-- Perché: `SessionEnricher` risolve lo spot dal primo fix GPS e cattura lo
-- snapshot meteo *dopo* l'ingest, con due-tre chiamate di rete. Se l'utente
-- tocca PUBBLICA mentre quelle sono in volo, l'outbox drena prima e la RPC
-- `publish_session` (insert-or-ignore) scrive la riga remota con `spot_id` e
-- `conditions` a null. Nessun percorso di riparazione esisteva: la RPC dei
-- metadati toccava solo note/feeling/visibility, quindi quella sessione
-- restava fuori dalla classifica per spot (audit 13) e senza condizioni
-- (N45) per sempre. Ora l'arricchimento accoda un `update_session_meta` e
-- la riparazione passa da qui, con lo stesso LWW su `client_updated_at`.
--
-- Additiva, non distruttiva: la firma a 5 argomenti resta in piedi perché le
-- build già in mano ai tester (TestFlight) chiamano quella, e toglierla
-- manderebbe i loro update di note/feeling in dead-letter (42883 →
-- SyncPermanentException). PostgREST risolve gli overload sui *nomi* dei
-- parametri del payload: un corpo a 5 chiavi può combaciare solo con la
-- vecchia, uno a 7 solo con la nuova — nessuna ambiguità. La vecchia firma
-- va rimossa quando l'ultima build che la usa è fuori circolazione.
create or replace function public.update_session_meta(
  p_session_id text,
  p_notes text,
  p_feeling smallint,
  p_visibility text,
  p_spot_id text,
  p_conditions jsonb,
  p_client_updated_at timestamptz
) returns void language plpgsql security definer set search_path = public as $$
begin
  -- Stato completo dell'ultimo scrittore, non un patch parziale: il client
  -- manda sempre la riga locale corrente, e il LWW decide chi vince. Una
  -- chiamata con `client_updated_at` più vecchio di quello memorizzato resta
  -- un no-op silenzioso, come prima.
  update public.sessions
     set notes = p_notes,
         feeling = p_feeling,
         visibility = p_visibility,
         spot_id = nullif(p_spot_id, '')::uuid,
         conditions = nullif(p_conditions, 'null'::jsonb),
         client_updated_at = p_client_updated_at
   where id = p_session_id
     and user_id = auth.uid()
     and client_updated_at <= p_client_updated_at;
end $$;

revoke execute on function public.update_session_meta(text, text, smallint, text, text, jsonb, timestamptz) from public, anon;
grant execute on function public.update_session_meta(text, text, smallint, text, text, jsonb, timestamptz) to authenticated;
