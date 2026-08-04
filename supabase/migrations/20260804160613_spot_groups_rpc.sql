-- T12 — "primo join crea il gruppo + ne diventa admin" non è più
-- realizzabile via insert diretti dal client dopo l'hardening di sicurezza
-- (supabase/migrations/20260804120041_social_hardening.sql, finding 1):
-- `members_join` vincola `with check (user_id = auth.uid() and role =
-- 'member')`, quindi nessun client autenticato può auto-promuoversi admin
-- con un insert su group_members. Serve una RPC security definer dedicata
-- che, SOLO quando il gruppo non esiste ancora per quello spot, lo crea e
-- inserisce il chiamante come 'admin'; altrimenti si limita a un insert
-- 'member' idempotente sul gruppo esistente.
--
-- Nome del gruppo: `spot_groups.name` ha CHECK `char_length(name) between 3
-- and 60` (supabase/migrations/20260804114313_social.sql). Il nome dello
-- spot non è garantito rientrare in quel range (spots.name non ha upper/
-- lower bound propri), quindi il nome del gruppo si deriva così:
--   1. `left(coalesce(nullif(trim(spot.name), ''), 'Spot'), 60)` — tronca a
--      60 char, e sostituisce con 'Spot' un nome nullo/vuoto/tutto-spazi
--      (che altrimenti produrrebbe una stringa vuota o troppo corta).
--   2. se il risultato è ancora < 3 char (spot.name di 1-2 char non-vuoti,
--      es. "Fu"), viene appeso ' Group' — "Fu" -> "Fu Group" (8 char),
--      sempre dentro il range 3..60 dato che l'input di questo passo è già
--      <= 2 char.
-- Questa combinazione copre ogni lunghezza possibile di spot.name (0, 1-2,
-- 3-60, >60 char) senza mai violare il CHECK.

create or replace function public.join_spot_group(p_spot_id uuid)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_group uuid;
  v_uid uuid := auth.uid();
  v_spot_name text;
  v_group_name text;
begin
  if v_uid is null then raise exception 'auth required'; end if;

  select id into v_group from public.spot_groups where spot_id = p_spot_id limit 1;

  if v_group is null then
    select s.name into v_spot_name from public.spots s where s.id = p_spot_id;

    v_group_name := left(coalesce(nullif(trim(v_spot_name), ''), 'Spot'), 60);
    if char_length(v_group_name) < 3 then
      v_group_name := v_group_name || ' Group';
    end if;

    insert into public.spot_groups (spot_id, name, created_by)
      values (p_spot_id, v_group_name, v_uid)
      returning id into v_group;
    insert into public.group_members (group_id, user_id, role) values (v_group, v_uid, 'admin');
  else
    insert into public.group_members (group_id, user_id) values (v_group, v_uid)
      on conflict do nothing;
  end if;

  return v_group;
end $$;

revoke execute on function public.join_spot_group(uuid) from public, anon;
grant execute on function public.join_spot_group(uuid) to authenticated;
