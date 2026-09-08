-- profiles: colonne non pubbliche fuori dalla portata di anon, domini di
-- avatar_url e sports, avatar cancellabile (N239, N97, N252).

-- ============================================================
-- 1. N239 — `profiles_select … using (true)` senza restrizione di colonne
--    rendeva home_spot_id (uno spot con le sue coordinate: la posizione
--    abituale del rider), level e sports di OGNI iscritto scaricabili con
--    la sola anon key, anche per chi non ha mai pubblicato nulla — la riga
--    profilo nasce a ogni signup (handle_new_user) e home_spot_id viene
--    riempito da solo al primo login. La RLS resta com'è: qui si toglie il
--    privilegio a livello di colonna, che in Postgres non si può revocare
--    per colonna partendo da un grant di tabella — va revocato il SELECT
--    di tabella e riconcesso sulle colonne pubbliche.
--    Le quattro colonne concesse sono esattamente quelle che feed,
--    mini-profilo e get_leaderboard leggono davvero.
-- ============================================================
revoke select on public.profiles from anon, authenticated;
grant select (id, username, display_name, avatar_url, created_at)
  on public.profiles to anon, authenticated;

-- Il proprio profilo completo (la revoke qui sopra vale per colonna, non
-- per riga: senza questa RPC nemmeno il proprietario leggerebbe il proprio
-- home_spot_id).
create or replace function public.get_my_profile()
returns table (
  id uuid, username citext, display_name text, avatar_url text,
  home_spot_id uuid, level text, sports text[]
) language sql stable security definer set search_path = public as $$
  select p.id, p.username, p.display_name, p.avatar_url,
         p.home_spot_id, p.level, p.sports
    from public.profiles p
   where p.id = auth.uid();
$$;
revoke execute on function public.get_my_profile() from public, anon;
grant execute on function public.get_my_profile() to authenticated;

-- ============================================================
-- 2. N97 — avatar_url e sports non avevano alcun CHECK e
--    `profiles_update_own` permette di scrivere qualunque colonna: un
--    utente poteva puntare il proprio avatar a un host esterno, che ogni
--    client scaricava con Image.network (contenuto non moderato,
--    sostituibile a piacere dopo la moderazione, e IP di chi guarda
--    rivelato a un terzo). Forma guardata come da E8.3.
-- ============================================================
do $$
begin
  if not exists (
    select 1 from pg_constraint
     where conname = 'profiles_avatar_url_own_bucket'
       and conrelid = 'public.profiles'::regclass
  ) then
    alter table public.profiles
      add constraint profiles_avatar_url_own_bucket
      check (
        avatar_url is null
        or avatar_url ~ ('^https://[a-z0-9]+\.supabase\.co/storage/v1/object/public/avatars/'
                         || id::text || '/')
      ) not valid;
  end if;
end $$;

do $$
begin
  if not exists (
    select 1 from pg_constraint
     where conname = 'profiles_sports_domain'
       and conrelid = 'public.profiles'::regclass
  ) then
    alter table public.profiles
      add constraint profiles_sports_domain
      check (sports <@ array['kite', 'wing']::text[] and cardinality(sports) <= 2)
      not valid;
  end if;
end $$;

-- Promozione a VALID solo se i dati esistenti lo permettono: mai un
-- VALIDATE alla cieca che fa fallire la migration a metà.
do $$
declare
  bad integer;
begin
  select count(*) into bad from public.profiles
   where avatar_url is not null
     and avatar_url !~ ('^https://[a-z0-9]+\.supabase\.co/storage/v1/object/public/avatars/'
                        || id::text || '/');
  if bad = 0 then
    alter table public.profiles validate constraint profiles_avatar_url_own_bucket;
  else
    raise notice 'profiles_avatar_url_own_bucket resta NOT VALID: % righe con avatar fuori dal proprio bucket', bad;
  end if;

  select count(*) into bad from public.profiles
   where not (sports <@ array['kite', 'wing']::text[] and cardinality(sports) <= 2);
  if bad = 0 then
    alter table public.profiles validate constraint profiles_sports_domain;
  else
    raise notice 'profiles_sports_domain resta NOT VALID: % righe con sports fuori dominio', bad;
  end if;
end $$;

-- ============================================================
-- 3. N252 — il bucket avatars aveva select/insert/update ma nessuna
--    policy DELETE: chi caricava per sbaglio una foto del proprio volto
--    poteva solo sovrascriverla, e l'URL pubblico restava valido per
--    sempre. Stessa forma delle altre tre policy del bucket.
-- ============================================================
drop policy if exists avatars_delete_own on storage.objects;
create policy avatars_delete_own on storage.objects for delete to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
