-- Smoke test per 20260906107000_storage_limits.sql e
-- 20260906107001_tracks_read_visible_owner.sql (N98, N44).
-- tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_storage_limits.sql
--
-- Cosa può e cosa non può fare questo file: `file_size_limit` e
-- `allowed_mime_types` li applica storage-api, non Postgres, quindi qui si
-- verifica che le colonne del bucket abbiano il valore giusto (il controllo
-- end-to-end via HTTP è nello Step 4). Le policy su storage.objects invece
-- sono RLS vera e si provano inserendo righe dentro la transazione.
--
-- Nota: il DELETE diretto su storage.objects è bloccato dal trigger
-- `storage.protect_delete()`; la sezione che prova `avatars_delete_own`
-- imposta `storage.allow_delete_query` come fa la Storage API.

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8', 'user-a-store@smoke.test'),
  ('b8b8b8b8-b8b8-4b8b-8b8b-b8b8b8b8b8b8', 'user-b-store@smoke.test');

insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('c8c8c8c8-c8c8-4c8c-8c8c-c8c8c8c8c8c8', 'Smoke Spot Store', 45.4, 9.2, 'IT', 'community', 'smoke');

-- Sessione di A, privata per ora, con la sua traccia su Storage.
insert into public.sessions
  (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values
  ('smoke-store-sess-001', 'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8', 'kite',
   'c8c8c8c8-c8c8-4c8c-8c8c-c8c8c8c8c8c8', now(), 1800, 'private', now());

insert into public.session_metrics (session_id, metrics, track_ref)
values ('smoke-store-sess-001', '{}'::jsonb,
        'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8/smoke-store-sess-001.json.gz');

insert into storage.objects (bucket_id, name, owner_id)
values ('tracks', 'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8/smoke-store-sess-001.json.gz',
        'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8');

-- ============================================================
-- N98: i due bucket hanno limiti dichiarati.
-- ============================================================
do $$
declare v_limit bigint; v_mimes text[];
begin
  select file_size_limit, allowed_mime_types into v_limit, v_mimes
    from storage.buckets where id = 'avatars';
  if v_limit is distinct from 262144 then
    raise exception 'bucket avatars: file_size_limit = % (atteso 262144)', v_limit;
  end if;
  if v_mimes is distinct from array['image/jpeg'] then
    raise exception 'bucket avatars: allowed_mime_types = % (atteso {image/jpeg})', v_mimes;
  end if;

  select file_size_limit, allowed_mime_types into v_limit, v_mimes
    from storage.buckets where id = 'tracks';
  if v_limit is distinct from 5242880 then
    raise exception 'bucket tracks: file_size_limit = % (atteso 5242880)', v_limit;
  end if;
  if not ('application/gzip' = any(v_mimes)) then
    raise exception 'bucket tracks: allowed_mime_types = % (atteso application/gzip)', v_mimes;
  end if;
end $$;

-- ============================================================
-- N98: nel bucket avatars l'unico nome scrivibile è <uid>/avatar.jpg.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8","role":"authenticated"}', true);

insert into storage.objects (bucket_id, name, owner_id)
values ('avatars', 'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8/avatar.jpg',
        'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8');

do $$
begin
  insert into storage.objects (bucket_id, name, owner_id)
  values ('avatars', 'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8/page.html',
          'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8');
  raise exception 'avatars_write_own: nome arbitrario accettato (hosting abusivo)';
exception when insufficient_privilege then null;
end $$;

-- N252/N98: l'avatar è cancellabile dal suo proprietario.
-- `storage.protect_delete()` è un trigger BEFORE DELETE *statement-level*
-- che Supabase installa su storage.objects: senza questa GUC ogni DELETE in
-- SQL fallisce con 42501 prima ancora che RLS entri in gioco, e il caso
-- resterebbe non provato (in produzione il DELETE passa dalla Storage API,
-- che imposta la stessa GUC). RLS resta quella del ruolo corrente: il
-- trigger apre la porta, non salta le policy.
set local storage.allow_delete_query = 'true';

delete from storage.objects
 where bucket_id = 'avatars'
   and name = 'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8/avatar.jpg';

do $$
declare n int;
begin
  select count(*) into n from storage.objects
   where bucket_id = 'avatars'
     and name = 'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8/avatar.jpg';
  if n <> 0 then
    raise exception 'avatars_delete_own: avatar non cancellato (% righe)', n;
  end if;
end $$;

reset role;

-- ============================================================
-- N44: la traccia segue la visibilità della sessione.
-- ============================================================
-- Sessione privata: B non vede l'oggetto.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"b8b8b8b8-b8b8-4b8b-8b8b-b8b8b8b8b8b8","role":"authenticated"}', true);

do $$
declare n int;
begin
  select count(*) into n from storage.objects
   where bucket_id = 'tracks'
     and name = 'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8/smoke-store-sess-001.json.gz';
  if n <> 0 then
    raise exception 'tracks: traccia di una sessione privata visibile a terzi (% righe)', n;
  end if;
end $$;

reset role;

-- La sessione diventa public.
update public.sessions set visibility = 'public' where id = 'smoke-store-sess-001';

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"b8b8b8b8-b8b8-4b8b-8b8b-b8b8b8b8b8b8","role":"authenticated"}', true);

do $$
declare n int;
begin
  select count(*) into n from storage.objects
   where bucket_id = 'tracks'
     and name = 'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8/smoke-store-sess-001.json.gz';
  if n <> 1 then
    raise exception 'tracks_read_visible: traccia di una sessione public non leggibile (% righe)', n;
  end if;
end $$;

-- Ma B non può sovrascriverla né cancellarla: la lettura è sola lettura.
do $$
begin
  update storage.objects set owner_id = 'b8b8b8b8-b8b8-4b8b-8b8b-b8b8b8b8b8b8'
   where bucket_id = 'tracks'
     and name = 'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8/smoke-store-sess-001.json.gz';
  if found then
    raise exception 'tracks: terzo ha potuto modificare la traccia altrui';
  end if;
end $$;

reset role;

-- Anche il guest può leggerla (feed pubblico senza login, spec §8).
set local role anon;
do $$
declare n int;
begin
  select count(*) into n from storage.objects
   where bucket_id = 'tracks'
     and name = 'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8/smoke-store-sess-001.json.gz';
  if n <> 1 then
    raise exception 'tracks_read_visible: guest non legge la traccia di una sessione public (% righe)', n;
  end if;
end $$;
reset role;

-- Un oggetto senza sessione corrispondente resta invisibile a chiunque
-- non sia il proprietario (nessun accesso "a tentativi" per nome).
insert into storage.objects (bucket_id, name, owner_id)
values ('tracks', 'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8/orfana.json.gz',
        'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8');

set local role anon;
do $$
declare n int;
begin
  select count(*) into n from storage.objects
   where bucket_id = 'tracks'
     and name = 'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8/orfana.json.gz';
  if n <> 0 then
    raise exception 'tracks: oggetto senza sessione visibile ad anon (% righe)', n;
  end if;
end $$;
reset role;

-- ============================================================
-- N44: la visibilità la decide la sessione a cui la traccia appartiene
-- DAVVERO, non una riga qualsiasi che ne nomini il path.
-- ============================================================
-- `session_metrics.track_ref` è un testo scelto dal client (publish_session
-- lo copia da `p_metrics->>'track_ref'`), quindi B può pubblicare una
-- sessione propria dichiarando come traccia l'oggetto di A. Se la policy si
-- fermasse all'esistenza di una riga che nomina quel path, B — e con lui
-- chiunque, perché la sessione di B è public — leggerebbe la traccia di una
-- sessione privata di A conoscendone solo il path (uid pubblico + un id di
-- sessione visto quando la sessione era ancora pubblica).
update public.sessions set visibility = 'private' where id = 'smoke-store-sess-001';

insert into public.sessions
  (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values
  ('smoke-store-sess-002', 'b8b8b8b8-b8b8-4b8b-8b8b-b8b8b8b8b8b8', 'kite',
   'c8c8c8c8-c8c8-4c8c-8c8c-c8c8c8c8c8c8', now(), 1800, 'public', now());

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"b8b8b8b8-b8b8-4b8b-8b8b-b8b8b8b8b8b8","role":"authenticated"}', true);

insert into public.session_metrics (session_id, metrics, track_ref)
values ('smoke-store-sess-002', '{}'::jsonb,
        'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8/smoke-store-sess-001.json.gz');

do $$
declare n int;
begin
  select count(*) into n from storage.objects
   where bucket_id = 'tracks'
     and name = 'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8/smoke-store-sess-001.json.gz';
  if n <> 0 then
    raise exception 'tracks_read_visible: track_ref falsificato regala la traccia altrui (% righe)', n;
  end if;
end $$;
reset role;

set local role anon;
do $$
declare n int;
begin
  select count(*) into n from storage.objects
   where bucket_id = 'tracks'
     and name = 'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8/smoke-store-sess-001.json.gz';
  if n <> 0 then
    raise exception 'tracks_read_visible: track_ref falsificato espone la traccia altrui al guest (% righe)', n;
  end if;
end $$;
reset role;

rollback;

\echo 'SMOKE STORAGE LIMITS: tutti i controlli superati.'
