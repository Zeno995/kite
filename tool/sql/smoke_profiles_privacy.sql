-- Smoke test per 20260906105000_profiles_privacy_avatars.sql (N239, N97, N252).
-- Gira come ruolo "postgres" via
--   tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_profiles_privacy.sql
-- Transazione + rollback, utenti finti dentro la transazione, `set local
-- role` + set_config('request.jwt.claims', …) per impersonare
-- authenticated/anon.

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('44444444-4444-4444-8444-444444444444', 'user-a-pp@smoke.test'),
  ('55555555-5555-4555-8555-555555555555', 'user-b-pp@smoke.test');

insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('66666666-6666-4666-8666-666666666666', 'Smoke Spot Profiles', 45.4, 9.2, 'IT', 'community', 'smoke');

update public.profiles
   set home_spot_id = '66666666-6666-4666-8666-666666666666',
       level = 'intermediate',
       sports = array['kite']::text[]
 where id = '44444444-4444-4444-8444-444444444444';

-- ============================================================
-- 1. N239 — home_spot_id/level/sports non sono più leggibili via REST né
--    da anon né da un altro utente autenticato (la revoke è per colonna
--    sull'intera tabella: vale anche per se stessi, il proprio profilo
--    passa da get_my_profile).
-- ============================================================
set local role anon;
do $$
begin
  perform home_spot_id from public.profiles where id = '44444444-4444-4444-8444-444444444444';
  raise exception 'profiles: anon legge ancora home_spot_id';
exception when insufficient_privilege then
  null;
end $$;
reset role;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"55555555-5555-4555-8555-555555555555","role":"authenticated"}', true);
do $$
begin
  perform sports from public.profiles where id = '44444444-4444-4444-8444-444444444444';
  raise exception 'profiles: un altro autenticato legge ancora sports';
exception when insufficient_privilege then
  null;
end $$;

-- Le colonne pubbliche restano leggibili: feed, mini-profilo e classifica
-- vivono su queste quattro.
do $$
declare n int;
begin
  select count(*) into n from (
    select id, username, display_name, avatar_url from public.profiles
     where id = '44444444-4444-4444-8444-444444444444'
  ) t;
  if n <> 1 then
    raise exception 'profiles: le colonne pubbliche non sono più leggibili (% righe)', n;
  end if;
end $$;
reset role;

-- ============================================================
-- 2. N239 — il proprio profilo completo passa da get_my_profile, che è
--    negata ad anon.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"44444444-4444-4444-8444-444444444444","role":"authenticated"}', true);
do $$
declare v uuid;
begin
  select home_spot_id into v from public.get_my_profile();
  if v is distinct from '66666666-6666-4666-8666-666666666666'::uuid then
    raise exception 'get_my_profile: home_spot_id atteso lo spot smoke, trovato %', v;
  end if;
end $$;

-- E vede SOLO il proprio, mai quello di un altro.
do $$
declare n int;
begin
  select count(*) into n from public.get_my_profile();
  if n <> 1 then
    raise exception 'get_my_profile: attesa 1 riga (la propria), trovate %', n;
  end if;
end $$;
reset role;

set local role anon;
do $$
begin
  perform * from public.get_my_profile();
  raise exception 'get_my_profile: chiamabile da anon';
exception when insufficient_privilege then
  null;
end $$;
reset role;

-- ============================================================
-- 3. N97 — dominio di avatar_url e sports.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"44444444-4444-4444-8444-444444444444","role":"authenticated"}', true);

do $$
begin
  update public.profiles set avatar_url = 'https://attacker.tld/pixel.jpg'
   where id = '44444444-4444-4444-8444-444444444444';
  raise exception 'profiles_avatar_url_own_bucket: URL esterno accettato';
exception when check_violation then
  null;
end $$;

do $$
begin
  update public.profiles
     set avatar_url = 'https://xwjmljzunlhhexthtsuf.supabase.co/storage/v1/object/public/avatars/55555555-5555-4555-8555-555555555555/avatar.jpg'
   where id = '44444444-4444-4444-8444-444444444444';
  raise exception 'profiles_avatar_url_own_bucket: avatar di un ALTRO utente accettato';
exception when check_violation then
  null;
end $$;

-- Un ALTRO progetto Supabase (bucket pubblico `avatars`, cartella col
-- proprio uuid): forma identica, host di un terzo. Regressione del round di
-- fix 1 (migration 20260906105001).
do $$
begin
  update public.profiles
     set avatar_url = 'https://aaaaaaaaaaaaaaaaaaaa.supabase.co/storage/v1/object/public/avatars/44444444-4444-4444-8444-444444444444/avatar.jpg'
   where id = '44444444-4444-4444-8444-444444444444';
  raise exception 'profiles_avatar_url_own_bucket: avatar su un ALTRO progetto Supabase accettato';
exception when check_violation then
  null;
end $$;

-- Il proprio, con il cache-busting che il client aggiunge, passa.
update public.profiles
   set avatar_url = 'https://xwjmljzunlhhexthtsuf.supabase.co/storage/v1/object/public/avatars/44444444-4444-4444-8444-444444444444/avatar.jpg?v=1757000000000'
 where id = '44444444-4444-4444-8444-444444444444';

do $$
begin
  update public.profiles set sports = array['surf']::text[]
   where id = '44444444-4444-4444-8444-444444444444';
  raise exception 'profiles_sports_domain: sport fuori dominio accettato';
exception when check_violation then
  null;
end $$;

update public.profiles set sports = array['kite','wing']::text[]
 where id = '44444444-4444-4444-8444-444444444444';

-- ============================================================
-- 4. N252 — policy DELETE sul bucket avatars: si cancella solo il proprio.
--    Il progetto live ha un trigger di statement
--    (`protect_objects_delete` → `storage.protect_delete`) che vieta ogni
--    DELETE diretta su storage.objects a meno che la GUC
--    `storage.allow_delete_query` valga 'true': è quello che fa la Storage
--    API prima di cancellare, ed è la stessa via che percorre
--    `SupabaseProfileApi.removeAvatarObject`. Senza questo set_config il
--    trigger scatterebbe PRIMA di qualunque valutazione della policy e i
--    due casi sotto non proverebbero nulla. `true` come terzo argomento:
--    vale solo dentro questa transazione.
-- ============================================================
select set_config('storage.allow_delete_query', 'true', true);

insert into storage.objects (bucket_id, name, owner, owner_id)
values ('avatars', '44444444-4444-4444-8444-444444444444/avatar.jpg',
        '44444444-4444-4444-8444-444444444444', '44444444-4444-4444-8444-444444444444');

select set_config('request.jwt.claims', '{"sub":"55555555-5555-4555-8555-555555555555","role":"authenticated"}', true);
insert into storage.objects (bucket_id, name, owner, owner_id)
values ('avatars', '55555555-5555-4555-8555-555555555555/avatar.jpg',
        '55555555-5555-4555-8555-555555555555', '55555555-5555-4555-8555-555555555555');

select set_config('request.jwt.claims', '{"sub":"44444444-4444-4444-8444-444444444444","role":"authenticated"}', true);
do $$
declare n int;
begin
  delete from storage.objects
   where bucket_id = 'avatars' and name = '55555555-5555-4555-8555-555555555555/avatar.jpg';
  get diagnostics n = row_count;
  if n <> 0 then
    raise exception 'avatars_delete_own: A ha cancellato l''avatar di B (% righe)', n;
  end if;
end $$;

do $$
declare n int;
begin
  delete from storage.objects
   where bucket_id = 'avatars' and name = '44444444-4444-4444-8444-444444444444/avatar.jpg';
  get diagnostics n = row_count;
  if n <> 1 then
    raise exception 'avatars_delete_own: A non ha potuto cancellare il proprio avatar (% righe)', n;
  end if;
end $$;

reset role;
rollback;

\echo 'SMOKE PROFILES PRIVACY: tutti i controlli superati.'
