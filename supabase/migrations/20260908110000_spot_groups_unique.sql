-- E8.2 — Un solo gruppo per spot, creato solo dalla RPC (audit A27, A82).
--
-- 1. `unique (spot_id, name)` non impediva un secondo gruppo sullo stesso
--    spot con un nome diverso: bastava un insert diretto (policy
--    groups_create) per rompere per sempre `fetchGroupBySpot` (.maybeSingle
--    su 2 righe -> 406) e con essa la card gruppo di quello spot, per tutti.
-- 2. `created_by ... references profiles(id)` senza ON DELETE rendeva
--    incancellabile l'account di chi aveva creato un gruppo (App Store
--    5.1.1(v) pretende la cancellazione).
--
-- Nome del file: il piano prevedeva `20260906101000_…`, ma sul DB live sono
-- già applicate fino a `20260908100000` (E8.1). Una versione più vecchia
-- dell'ultima applicata è fuori ordine per `supabase db push`, quindi il
-- prefisso è `20260908110000` — stesso precedente di E1.16 e di E8.1.

-- ============================================================
-- 1. Dedup preventiva (0 righe sul DB live il 2026-09-08, ma la migration
--    deve poter girare anche su un DB già sporco: tiene il gruppo più
--    vecchio e ci sposta sopra le iscrizioni degli altri).
-- ============================================================
create temporary table _spot_group_keeper as
select distinct on (spot_id) spot_id, id
  from public.spot_groups
 order by spot_id, created_at, id;

update public.group_members gm
   set group_id = k.id
  from public.spot_groups sg
  join _spot_group_keeper k on k.spot_id = sg.spot_id
 where gm.group_id = sg.id
   and sg.id <> k.id
   and not exists (
     select 1 from public.group_members x
      where x.group_id = k.id and x.user_id = gm.user_id
   );

-- Le iscrizioni rimaste sui gruppi perdenti (utente già membro del
-- superstite) se ne vanno con la cascade della delete qui sotto.
delete from public.spot_groups sg
 using _spot_group_keeper k
 where k.spot_id = sg.spot_id and sg.id <> k.id;

drop table _spot_group_keeper;

-- ============================================================
-- 2. Un gruppo per spot, punto.
-- ============================================================
alter table public.spot_groups
  add constraint spot_groups_spot_uniq unique (spot_id);

-- ============================================================
-- 3. Nessun insert diretto: l'unica via è join_spot_group (security
--    definer), che ora è idempotente e senza race.
-- ============================================================
drop policy if exists groups_create on public.spot_groups;

-- ============================================================
-- 4. Il creatore deve poter cancellare l'account: il gruppo resta, il
--    riferimento si azzera.
-- ============================================================
alter table public.spot_groups alter column created_by drop not null;
alter table public.spot_groups drop constraint spot_groups_created_by_fkey;
alter table public.spot_groups
  add constraint spot_groups_created_by_fkey
  foreign key (created_by) references public.profiles(id) on delete set null;

-- ============================================================
-- 5. join_spot_group: insert-or-nothing sull'unique appena creato, così
--    due primi join simultanei producono un gruppo solo (chiude anche la
--    race annotata in docs/notes/fase1b-vincoli-da-review.md:47).
-- ============================================================
create or replace function public.join_spot_group(p_spot_id uuid)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_group uuid;
  v_uid uuid := auth.uid();
  v_spot_name text;
  v_group_name text;
begin
  if v_uid is null then raise exception 'auth required'; end if;

  -- Nome del gruppo: stessa derivazione documentata in
  -- 20260804160613_spot_groups_rpc.sql (3..60 caratteri garantiti).
  select s.name into v_spot_name from public.spots s where s.id = p_spot_id;
  v_group_name := left(coalesce(nullif(trim(v_spot_name), ''), 'Spot'), 60);
  if char_length(v_group_name) < 3 then
    v_group_name := v_group_name || ' Group';
  end if;

  insert into public.spot_groups (spot_id, name, created_by)
       values (p_spot_id, v_group_name, v_uid)
  on conflict (spot_id) do nothing
    returning id into v_group;

  if v_group is null then
    -- Il gruppo esisteva già (o l'ha appena creato un'altra transazione).
    select id into v_group from public.spot_groups where spot_id = p_spot_id;
    if v_group is null then
      raise exception 'join_spot_group: gruppo non creato né trovato per lo spot %', p_spot_id;
    end if;
    insert into public.group_members (group_id, user_id)
         values (v_group, v_uid)
    on conflict do nothing;
  else
    insert into public.group_members (group_id, user_id, role)
         values (v_group, v_uid, 'admin')
    on conflict do nothing;
  end if;

  return v_group;
end $$;

revoke execute on function public.join_spot_group(uuid) from public, anon;
grant execute on function public.join_spot_group(uuid) to authenticated;
