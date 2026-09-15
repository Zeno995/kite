-- E8.8 (fix di auto-review) — `tracks_read_visible` deve seguire la sessione
-- a cui la traccia appartiene DAVVERO, non una riga qualsiasi che ne nomini
-- il path (N44).
--
-- La forma introdotta da `20260906107000_storage_limits.sql` chiedeva solo
-- «esiste una session_metrics visibile con questo track_ref». Ma
-- `session_metrics.track_ref` è un testo che sceglie il client
-- (`publish_session` lo copia da `p_metrics->>'track_ref'`, e
-- `metrics_own_write` verifica solo che la *sessione* sia sua): bastava
-- pubblicare una sessione propria, public, dichiarando come traccia
-- `<uid-di-un-altro>/<sessionId>.json.gz` per rendere quell'oggetto
-- leggibile a sé — e, essendo la propria sessione pubblica, a chiunque,
-- guest compreso. Il path non è un segreto: lo uid sta nel feed e l'id di
-- sessione lo ha visto chiunque abbia aperto quella sessione quando era
-- ancora pubblica (stessa classe di N329: sessione tornata privata che
-- resta leggibile).
--
-- Verificato sul DB live prima del fix: la sezione «track_ref falsificato»
-- di `tool/sql/smoke_storage_limits.sql` contava 1 riga sia come terzo
-- autenticato sia come anon.
--
-- Qui il predicato aggiunge il legame proprietario↔oggetto: il nome
-- dell'oggetto deve essere esattamente quello che `SupabaseSyncApi.uploadTrack`
-- costruisce per quella sessione, `<user_id>/<session_id>.json.gz`. La
-- visibilità continua a deciderla la RLS di `sessions`/`session_metrics`
-- (l'exists non è security definer); questa condizione toglie solo la
-- possibilità di puntare la propria riga alla traccia di un altro.
-- `tracks_own` (for all, sulla cartella) resta e copre il proprietario,
-- quindi nessuno perde l'accesso alle proprie tracce.

drop policy if exists tracks_read_visible on storage.objects;
create policy tracks_read_visible on storage.objects for select to authenticated, anon
  using (
    bucket_id = 'tracks'
    and exists (
      select 1
        from public.session_metrics m
        join public.sessions s on s.id = m.session_id
       where m.track_ref = storage.objects.name
         and storage.objects.name = s.user_id::text || '/' || s.id || '.json.gz'
    )
  );
