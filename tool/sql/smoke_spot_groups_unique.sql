-- Smoke test per 20260908110000_spot_groups_unique.sql.
-- tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_spot_groups_unique.sql

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('a2a2a2a2-a2a2-4a2a-8a2a-a2a2a2a2a2a2', 'user-a-grp@smoke.test'),
  ('b2b2b2b2-b2b2-4b2b-8b2b-b2b2b2b2b2b2', 'user-b-grp@smoke.test');

insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('c2c2c2c2-c2c2-4c2c-8c2c-c2c2c2c2c2c2', 'Smoke Spot Groups', 45.4, 9.2, 'IT', 'community', 'smoke');

-- 1. A fa il primo join: la RPC crea il gruppo e lo rende admin.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a2a2a2a2-a2a2-4a2a-8a2a-a2a2a2a2a2a2","role":"authenticated"}', true);

do $$
declare v_group uuid; v_role text;
begin
  v_group := public.join_spot_group('c2c2c2c2-c2c2-4c2c-8c2c-c2c2c2c2c2c2');
  select role into v_role from public.group_members
   where group_id = v_group and user_id = 'a2a2a2a2-a2a2-4a2a-8a2a-a2a2a2a2a2a2';
  if v_role is distinct from 'admin' then
    raise exception 'join_spot_group: primo join non admin (%)', v_role;
  end if;
end $$;

-- 2. Ri-chiamata dello stesso utente: idempotente, nessun secondo gruppo.
do $$
declare v_group uuid; v_count integer;
begin
  v_group := public.join_spot_group('c2c2c2c2-c2c2-4c2c-8c2c-c2c2c2c2c2c2');
  select count(*) into v_count from public.spot_groups
   where spot_id = 'c2c2c2c2-c2c2-4c2c-8c2c-c2c2c2c2c2c2';
  if v_count <> 1 then raise exception 'join_spot_group: % gruppi per lo spot', v_count; end if;
end $$;

-- 3. Insert diretto di un secondo gruppo: la policy groups_create non
--    esiste più, quindi RLS -> 42501.
do $$
begin
  insert into public.spot_groups (spot_id, name, created_by)
  values ('c2c2c2c2-c2c2-4c2c-8c2c-c2c2c2c2c2c2', 'Gruppo B',
          'a2a2a2a2-a2a2-4a2a-8a2a-a2a2a2a2a2a2');
  raise exception 'spot_groups: insert diretto accettato (groups_create ancora presente?)';
exception when insufficient_privilege then null;
end $$;

reset role;

-- 4. Nemmeno il servizio può creare un secondo gruppo sullo stesso spot.
do $$
begin
  insert into public.spot_groups (spot_id, name, created_by)
  values ('c2c2c2c2-c2c2-4c2c-8c2c-c2c2c2c2c2c2', 'Gruppo B', null);
  raise exception 'spot_groups_spot_uniq: secondo gruppo accettato';
exception when unique_violation then null;
end $$;

-- 5. B si unisce: entra come member nel gruppo esistente.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"b2b2b2b2-b2b2-4b2b-8b2b-b2b2b2b2b2b2","role":"authenticated"}', true);
do $$
declare v_group uuid; v_role text;
begin
  v_group := public.join_spot_group('c2c2c2c2-c2c2-4c2c-8c2c-c2c2c2c2c2c2');
  select role into v_role from public.group_members
   where group_id = v_group and user_id = 'b2b2b2b2-b2b2-4b2b-8b2b-b2b2b2b2b2b2';
  if v_role is distinct from 'member' then
    raise exception 'join_spot_group: secondo join con role % invece di member', v_role;
  end if;
end $$;
reset role;

-- 6. A82: il creatore del gruppo può essere cancellato (App Store 5.1.1(v)).
delete from auth.users where id = 'a2a2a2a2-a2a2-4a2a-8a2a-a2a2a2a2a2a2';

do $$
declare v_created_by uuid; v_count integer;
begin
  select count(*) into v_count from public.spot_groups
   where spot_id = 'c2c2c2c2-c2c2-4c2c-8c2c-c2c2c2c2c2c2';
  if v_count <> 1 then raise exception 'spot_groups: gruppo sparito con il creatore (% righe)', v_count; end if;
  select created_by into v_created_by from public.spot_groups
   where spot_id = 'c2c2c2c2-c2c2-4c2c-8c2c-c2c2c2c2c2c2';
  if v_created_by is not null then
    raise exception 'spot_groups_created_by_fkey: created_by non azzerato (%)', v_created_by;
  end if;
end $$;

rollback;

\echo 'SMOKE SPOT GROUPS UNIQUE: tutti i controlli superati.'
