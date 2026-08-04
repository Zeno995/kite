-- Smoke test per la migration 20260804160613_spot_groups_rpc.sql.
-- Gira come ruolo "postgres" via `tool/db.sh psql -f tool/sql/smoke_spot_groups.sql`.
-- Stessa tecnica di smoke_social.sql/smoke_social_hardening.sql:
-- transazione+rollback, utenti finti in auth.users dentro la transazione,
-- `set local role` + `set_config('request.jwt.claims', ...)` per
-- impersonare authenticated/anon, blocchi do/exception per i casi che
-- DEVONO fallire (permessi funzione -> insufficient_privilege 42501).

\set ON_ERROR_STOP on

begin;

-- ============================================================
-- Setup (ruolo postgres): 2 utenti finti + uno spot.
-- ============================================================
insert into auth.users (id, email) values
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'user-a-groups@smoke.test'),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'user-b-groups@smoke.test');

insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('dddddddd-dddd-dddd-dddd-dddddddddddd', 'Smoke Spot Groups', 45.4, 9.2, 'IT', 'community', 'smoke');

-- ============================================================
-- anon: EXECUTE negato (revoke execute ... from public, anon).
-- ============================================================
set local role anon;

do $$
begin
  perform public.join_spot_group('dddddddd-dddd-dddd-dddd-dddddddddddd');
  raise exception 'join_spot_group: chiamata anon avrebbe dovuto fallire per permessi ma e'' passata';
exception
  when insufficient_privilege then
    raise notice 'OK: join_spot_group nega EXECUTE ad anon (insufficient_privilege)';
end $$;

reset role;

-- ============================================================
-- A: primo join -> crea il gruppo, A diventa 'admin'.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","role":"authenticated"}', true);

do $$
declare
  v_group uuid;
  v_role text;
  v_name text;
  v_count int;
begin
  select public.join_spot_group('dddddddd-dddd-dddd-dddd-dddddddddddd') into v_group;

  select count(*) into v_count from public.spot_groups where spot_id = 'dddddddd-dddd-dddd-dddd-dddddddddddd';
  if v_count <> 1 then
    raise exception 'primo join: atteso esattamente 1 gruppo creato per lo spot, trovati %', v_count;
  end if;

  select name into v_name from public.spot_groups where id = v_group;
  if v_name <> 'Smoke Spot Groups' then
    raise exception 'primo join: nome gruppo atteso "Smoke Spot Groups", trovato "%"', v_name;
  end if;

  select role into v_role from public.group_members where group_id = v_group and user_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
  if v_role is distinct from 'admin' then
    raise exception 'primo join: A atteso admin, trovato %', v_role;
  end if;

  select count(*) into v_count from public.group_members where group_id = v_group;
  if v_count <> 1 then
    raise exception 'primo join: atteso 1 membro (A), trovati %', v_count;
  end if;
end $$;

-- Join doppio (stesso utente, stesso spot): idempotente, resta admin, nessun
-- membro duplicato — l'RPC prende il ramo "gruppo esiste" con `on conflict
-- do nothing` sulla insert 'member' di default.
do $$
declare
  v_group uuid;
  v_group2 uuid;
  v_role text;
  v_count int;
begin
  select id into v_group from public.spot_groups where spot_id = 'dddddddd-dddd-dddd-dddd-dddddddddddd';
  select public.join_spot_group('dddddddd-dddd-dddd-dddd-dddddddddddd') into v_group2;
  if v_group2 <> v_group then
    raise exception 'join doppio: atteso stesso group id %, ottenuto %', v_group, v_group2;
  end if;

  select role into v_role from public.group_members where group_id = v_group and user_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
  if v_role is distinct from 'admin' then
    raise exception 'join doppio: A deve restare admin (mai retrocesso), trovato %', v_role;
  end if;

  select count(*) into v_count from public.group_members where group_id = v_group;
  if v_count <> 1 then
    raise exception 'join doppio: atteso ancora 1 solo membro (nessun duplicato), trovati %', v_count;
  end if;
end $$;

reset role;

-- ============================================================
-- B: secondo utente, join sullo stesso spot -> si aggiunge come 'member'
-- al gruppo già esistente, non ne crea uno nuovo.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb","role":"authenticated"}', true);

do $$
declare
  v_group uuid;
  v_group_before uuid;
  v_role text;
  v_count int;
begin
  select id into v_group_before from public.spot_groups where spot_id = 'dddddddd-dddd-dddd-dddd-dddddddddddd';

  select public.join_spot_group('dddddddd-dddd-dddd-dddd-dddddddddddd') into v_group;
  if v_group <> v_group_before then
    raise exception 'secondo utente: atteso lo stesso gruppo esistente %, ottenuto %', v_group_before, v_group;
  end if;

  select count(*) into v_count from public.spot_groups where spot_id = 'dddddddd-dddd-dddd-dddd-dddddddddddd';
  if v_count <> 1 then
    raise exception 'secondo utente: ancora atteso 1 solo gruppo per lo spot, trovati %', v_count;
  end if;

  select role into v_role from public.group_members where group_id = v_group and user_id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';
  if v_role is distinct from 'member' then
    raise exception 'secondo utente: atteso member, trovato %', v_role;
  end if;

  select count(*) into v_count from public.group_members where group_id = v_group;
  if v_count <> 2 then
    raise exception 'secondo utente: attesi 2 membri totali (A admin + B member), trovati %', v_count;
  end if;
end $$;

reset role;

rollback;

\echo 'SMOKE SPOT GROUPS: tutti i controlli superati.'
