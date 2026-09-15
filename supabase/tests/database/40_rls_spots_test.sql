-- pgTAP — visibilità degli spot: colonne, vincoli, RLS, nearby_spots.
begin;
create extension if not exists pgtap;
select plan(6);

-- ── Colonne e default ────────────────────────────────────────────────
select has_column('public', 'spots', 'status', 'spots.status esiste');
select has_column('public', 'spots', 'created_by', 'spots.created_by esiste');
select has_column('public', 'spots', 'kind', 'spots.kind esiste');
select has_column('public', 'spots', 'admin_area', 'spots.admin_area esiste');
select has_column('public', 'spots', 'name_norm', 'spots.name_norm esiste');

-- Una riga inserita da service_role senza status nasce pubblica: è ciò che
-- tiene in piedi le 290 righe esistenti e il seed senza backfill.
insert into public.spots (id, name, lat, lon, source, attribution)
values ('11111111-1111-4111-8111-111111111111', 'pgTAP Default', 45.0, 9.0, 'community', 'pgtap');

select is(
  (select status from public.spots where id = '11111111-1111-4111-8111-111111111111'),
  'public',
  'una riga senza status esplicito nasce public'
);

select finish();
rollback;
