-- E8.8 — Limiti veri sui bucket e traccia leggibile da chi può vedere la
-- sessione (N98, N44).
--
-- 1. N98: `avatars` (pubblico) e `tracks` sono stati creati senza
--    `file_size_limit` né `allowed_mime_types`, e le policy vincolavano
--    solo la *cartella* (`foldername(name)[1] = uid`). Conseguenze reali:
--    un autenticato poteva caricare `<uid>/page.html` e farselo servire da
--    `<project>.supabase.co/storage/v1/object/public/avatars/...` (hosting
--    arbitrario sul nostro dominio), e 20 file da 50 MB esaurivano il GB
--    del free tier, bloccando la pubblicazione di tutti (l'upload della
--    traccia è il primo passo di `_publish`). La compressione a 200 KB
--    esisteva solo lato client, cioè solo per chi usa la nostra app.
-- 2. N44: `tracks_own` era l'unica policy del bucket, quindi la traccia di
--    una sessione pubblica non era scaricabile da nessuno tranne l'autore
--    — il feed non potrà mai mostrare il tracciato vero finché la
--    condizione server non esiste.
--
-- Nota rispetto al piano: `avatars_delete_own` non nasce qui, esiste già da
-- E8.6 (`20260906105000_profiles_privacy_avatars.sql`, N252) nella forma
-- «cartella». Qui viene ridichiarata insieme alle altre due, sul nome
-- esatto, perché le tre policy del bucket devono coprire lo stesso identico
-- oggetto: una DELETE più larga della INSERT lascerebbe cancellabile un
-- oggetto che nessuno può più creare. Tutte le drop sono `if exists` (N122:
-- migration ri-applicabile da zero e su un DB che le ha già).

-- ============================================================
-- 1. Limiti di dimensione e tipo (N98)
-- ============================================================
-- avatars: 256 KB (il client comprime a ≤200 KB, il margine copre il
-- riquadro EXIF) e solo JPEG, che è ciò che `uploadAvatarBytes` produce.
update storage.buckets
   set file_size_limit = 262144,
       allowed_mime_types = array['image/jpeg']
 where id = 'avatars';

-- tracks: 5 MB di gzip sono ~10 h di traccia a 1 Hz, molto oltre la
-- sessione più lunga plausibile; il mime è quello che manda
-- `SupabaseSyncApi.uploadTrack` (`application/gzip`), con la variante
-- storica `application/x-gzip` accettata per non rompere client vecchi.
update storage.buckets
   set file_size_limit = 5242880,
       allowed_mime_types = array['application/gzip', 'application/x-gzip']
 where id = 'tracks';

-- ============================================================
-- 2. avatars: un solo nome scrivibile per utente (N98)
-- ============================================================
-- `<uid>/avatar.jpg` è già ciò che scrive il client: qui smette di essere
-- una convenzione e diventa il solo oggetto che quell'utente può creare.
drop policy if exists avatars_write_own on storage.objects;
create policy avatars_write_own on storage.objects for insert to authenticated
  with check (bucket_id = 'avatars' and name = auth.uid()::text || '/avatar.jpg');

-- L'update aveva solo USING: senza WITH CHECK si poteva rinominare il
-- proprio avatar in un nome qualsiasi del bucket e rientrare dalla finestra.
drop policy if exists avatars_update_own on storage.objects;
create policy avatars_update_own on storage.objects for update to authenticated
  using (bucket_id = 'avatars' and name = auth.uid()::text || '/avatar.jpg')
  with check (bucket_id = 'avatars' and name = auth.uid()::text || '/avatar.jpg');

drop policy if exists avatars_delete_own on storage.objects;
create policy avatars_delete_own on storage.objects for delete to authenticated
  using (bucket_id = 'avatars' and name = auth.uid()::text || '/avatar.jpg');

-- ============================================================
-- 3. tracks: lettura per chi può vedere la sessione (N44)
-- ============================================================
-- `tracks_own` (for all) resta e copre il proprietario. Questa policy
-- aggiunge la sola SELECT, e la visibilità la decide la RLS di
-- `sessions`/`session_metrics`: l'exists qui sotto non è security definer,
-- quindi vede solo le righe che il chiamante potrebbe leggere comunque —
-- privata → nessuna riga, followers → solo i follower, public → tutti,
-- guest compreso.
drop policy if exists tracks_read_visible on storage.objects;
create policy tracks_read_visible on storage.objects for select to authenticated, anon
  using (
    bucket_id = 'tracks'
    and exists (
      select 1 from public.session_metrics m
       where m.track_ref = storage.objects.name
    )
  );
