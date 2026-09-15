-- pgTAP — invarianti di schema che nessuna migration futura può rompere in
-- silenzio (N1). Gira sia in CI (`supabase test db`, database vergine in
-- Docker) sia sul progetto reale (`tool/db.sh test`): per questo il file si
-- apre con `create extension if not exists pgtap` (no-op nello stack
-- locale, dove è già installata) e si chiude con `rollback` — nessun test
-- lascia una riga dietro di sé.

begin;
create extension if not exists pgtap;
select plan(12);

-- ============================================================
-- RLS deny-by-default (vincolo di progetto, non negoziabile)
-- ============================================================
select is_empty(
  $$select c.relname::text from pg_class c
      join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity$$,
  'ogni tabella di public ha RLS abilitata'
);

select is_empty(
  $$select polname::text from pg_policy
     where polrelid = 'public.sessions'::regclass and polcmd = 'w'$$,
  'nessuna policy UPDATE su sessions: i metadati passano solo da update_session_meta'
);

select ok(
  not has_table_privilege('anon', 'public.leaderboard_mv', 'select')
  and not has_table_privilege('authenticated', 'public.leaderboard_mv', 'select'),
  'leaderboard_mv resta chiusa ai ruoli client (solo get_leaderboard/get_my_rank)'
);

-- ============================================================
-- Indici (A111, N103)
-- ============================================================
select ok(
  exists (select 1 from pg_indexes
           where schemaname = 'public' and indexname = 'sessions_feed_keyset_idx'),
  'indice keyset (started_at desc, id desc) per la paginazione del feed (A111)'
);

select ok(
  exists (select 1 from pg_indexes
           where schemaname = 'public' and indexname = 'sessions_spot_idx'),
  'indice su sessions.spot_id (N103)'
);

select ok(
  exists (select 1 from pg_indexes
           where schemaname = 'public' and indexname = 'reports_open_idx'),
  'indice parziale sulla coda di moderazione aperta (A113)'
);

-- ============================================================
-- FK verso spots cancellabili (N103) — confdeltype 'n' = SET NULL
-- ============================================================
select is(
  (select confdeltype::text from pg_constraint
    where conrelid = 'public.sessions'::regclass and conname = 'sessions_spot_id_fkey'),
  'n', 'sessions.spot_id -> spots: ON DELETE SET NULL'
);

select is(
  (select confdeltype::text from pg_constraint
    where conrelid = 'public.profiles'::regclass and conname = 'profiles_home_spot_fk'),
  'n', 'profiles.home_spot_id -> spots: ON DELETE SET NULL'
);

-- ============================================================
-- Bucket Storage con limiti dichiarati (N98)
-- ============================================================
select is(
  (select file_size_limit from storage.buckets where id = 'avatars'),
  262144::bigint, 'bucket avatars: 256 KB massimi'
);

select ok(
  (select allowed_mime_types = array['image/jpeg'] from storage.buckets where id = 'avatars'),
  'bucket avatars: solo image/jpeg'
);

select is(
  (select file_size_limit from storage.buckets where id = 'tracks'),
  5242880::bigint, 'bucket tracks: 5 MB massimi'
);

select ok(
  (select 'application/gzip' = any(allowed_mime_types) from storage.buckets where id = 'tracks'),
  'bucket tracks: solo gzip'
);

select * from finish();
rollback;
