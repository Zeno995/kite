-- E8.6 round di fix 1 — N97: il CHECK `profiles_avatar_url_own_bucket`
-- introdotto da 20260906105000 accettava QUALUNQUE ref di progetto
-- (`^https://[a-z0-9]+\.supabase\.co/...`), non quello di Kite.
--
-- Con quella forma bastava un progetto Supabase gratuito, un bucket pubblico
-- chiamato `avatars` e una cartella col proprio uuid di profilo per far
-- passare il CHECK, e le tre conseguenze che il commento di quella migration
-- dichiarava chiuse tornavano tutte in piedi: contenuto esterno non moderato,
-- sostituibile a piacere dopo la moderazione, e IP di chi guarda rivelato a
-- un terzo. Qui il ref del progetto è inchiodato al letterale — lo stesso
-- che il client usa (`getPublicUrl` costruisce sull'host di SUPABASE_URL) e
-- lo stesso già hardcodato in tool/sql/smoke_profiles_privacy.sql.
--
-- Se un domani lo Storage passasse da un dominio custom o da una CDN, questo
-- CHECK va esteso con una migration nuova (non modificato qui).

alter table public.profiles
  drop constraint if exists profiles_avatar_url_own_bucket;

alter table public.profiles
  add constraint profiles_avatar_url_own_bucket
  check (
    avatar_url is null
    or avatar_url ~ ('^https://xwjmljzunlhhexthtsuf\.supabase\.co/storage/v1/object/public/avatars/'
                     || id::text || '/')
  ) not valid;

-- Promozione a VALID solo se i dati esistenti lo permettono: mai un VALIDATE
-- alla cieca che fa fallire la migration a metà (stessa forma di 105000).
do $$
declare
  bad integer;
begin
  select count(*) into bad from public.profiles
   where avatar_url is not null
     and avatar_url !~ ('^https://xwjmljzunlhhexthtsuf\.supabase\.co/storage/v1/object/public/avatars/'
                        || id::text || '/');
  if bad = 0 then
    alter table public.profiles validate constraint profiles_avatar_url_own_bucket;
  else
    raise notice 'profiles_avatar_url_own_bucket resta NOT VALID: % righe con avatar fuori dal progetto Kite', bad;
  end if;
end $$;
