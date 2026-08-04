# Fase 2 — Supabase BE + Community Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. Contract-style plan: la fonte di verità prodotto è `docs/superpowers/specs/2026-08-03-kite-app-design.md` (§4.3, §5, §8), quella visiva `docs/design/ui-spec.md`.

**Goal:** Backend Supabase reale (schema+RLS, auth Apple, sync sessioni, feed/leaderboard/spot/profili reali, moderazione, meteo Open-Meteo via Edge Function, spot importati da OpenStreetMap) al posto dei mock ANTEPRIMA di fase 1c.

**Architecture:** Postgres con RLS deny-by-default come UNICO filtro di visibilità (il feed è "SELECT sessions" — la RLS decide cosa vedi). Client Flutter offline-first invariato: Drift resta la fonte primaria, la sync è un outbox unidirezionale push (+ pull own sessions). Edge Function `weather` proxy/cache Open-Meteo. Nessuna chiave server-side nel client.

**Tech Stack:** supabase_flutter ^2.x, sign_in_with_apple, http (CLI import), Supabase CLI 2.106 (migrations via `db push --db-url`), Deno (Edge Function), pg_cron, GitHub Actions (keep-alive).

## Stato ambiente (verificato 2026-08-04)

- Progetto Supabase attivo: ref `xwjmljzunlhhexthtsuf`, Postgres 17.6, GoTrue v2.195.
- Credenziali in `.env` (gitignored; template `.env.example`). REST+anon OK, connessione diretta `db.<ref>.supabase.co:5432` OK.
- `supabase` CLI e `psql` installati. Disco: 38GB liberi.

**Prerequisiti lato utente (non bloccano il codice, bloccano la verifica end-to-end):**

1. Deploy Edge Function (T7): serve `supabase login` (una tantum, browser) oppure `SUPABASE_ACCESS_TOKEN` in `.env`. Chiedere all'utente al momento con `! supabase login`.
2. Apple Sign-In (T8): dashboard Supabase → Auth → Providers → Apple → ON, con il bundle id dell'app tra i client ID autorizzati. Test su device reale richiede firma col team Apple Developer.
3. Google Sign-In: RINVIATO a fase 3 (serve progetto GCP + OAuth client). Il codice di T8 lascia il punto di estensione.

## Global Constraints (vincolanti per ogni task)

- **RLS su OGNI tabella**, deny-by-default: `enable row level security` sempre, policy esplicite per ruolo. `service_role` MAI nel client Flutter — solo tooling locale (`tool/`) ed Edge Functions.
- Credenziali solo da `.env`/`--dart-define-from-file` — mai stringhe hardcoded, mai committate. Unica eccezione: la anon key nel workflow keep-alive (è pubblica by design, va nel binario app comunque).
- **Tracking senza login** (spec §8): l'app resta pienamente usabile offline e sloggata. `Supabase.initialize` condizionale: senza define l'app parte senza backend, zero crash. Auth richiesta SOLO per publish/follow/react/comment/leaderboard "You".
- **Sessioni immutabili dopo publish** (spec §4.2): dopo la prima pubblicazione si aggiornano solo metadati (notes, feeling, visibility, gear) via RPC con LWW su `client_updated_at`. Metriche e traccia mai riscritte.
- **Upsert idempotenti**: id sessione generato client-side, retry sicuri, `on_conflict` espliciti.
- Free tier: 500MB DB / 1GB storage → traccia gzip su Storage (mai jsonb in tabella), avatar compressi ≤200KB, niente video.
- Spot OSM: ODbL — colonna `attribution` valorizzata e attribution visibile nella UI spot ("© OpenStreetMap contributors").
- Data honesty (regola di fase 1c): mai dati inventati — senza rete/dato si mostra "—" o empty state, mai un numero plausibile. Le schermate che passano a dati reali PERDONO il banner ANTEPRIMA; Coach e Paywall restano mock CON banner.
- Timestamp: `timestamptz` lato server, ISO-8601 UTC sul filo.
- Regole UI vigenti (ui-spec §1.3/§4): un solo amber per schermata, tap ≥48, tolleranza inline, token-only colors, tabular numerals.
- Fine task: `flutter test` verde + `flutter analyze` 0. Task SQL: `tool/db.sh push` senza errori + smoke psql documentato nel task. Commit con trailer `Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>`.
- Migrations: file `supabase/migrations/<YYYYMMDDHHMMSS>_<nome>.sql`, mai modificare una migration già pushata — sempre una nuova.

## File map (nuovi/modificati principali)

- `supabase/config.toml`, `supabase/migrations/*.sql`, `supabase/functions/weather/index.ts`
- `tool/db.sh` (push/psql con .env), `tool/import_spots.dart`, `tool/fixtures/overpass_sample.json`
- `lib/data/remote/` — `supabase_env.dart`, `supabase_providers.dart`, `auth_repository.dart`
- `lib/data/sync/` — `sync_api.dart`, `supabase_sync_api.dart`, `sync_service.dart`, `outbox_dao.dart`
- `lib/data/community/` — `feed_repository.dart`, `feed_providers.dart`, `leaderboard_providers.dart`, `spot_repository.dart`, `weather_providers.dart`, `profile_repository.dart`
- `lib/domain/community_models.dart` (tipi promossi da `mock_data.dart`)
- `lib/data/db.dart` (schema v2), `lib/data/providers.dart` (prefs nuove)
- `.github/workflows/supabase-keepalive.yml`

---

### T1 — Bootstrap Supabase nel repo e nel client

**Files:** Create `supabase/` (via `supabase init`), `tool/db.sh`, `lib/data/remote/supabase_env.dart`, `lib/data/remote/supabase_providers.dart`, `tool/gen_env_app.sh`. Modify `pubspec.yaml` (`supabase_flutter: ^2.10.0` o ultima 2.x), `lib/main.dart`. Test `test/data/supabase_env_test.dart`.

**Contratto:**

- `supabase init` in repo root (committare `config.toml`; `supabase/.temp` è già gitignored).
- `tool/db.sh`: sorgente `.env`, costruisce `DB_URL=postgresql://postgres:${SUPABASE_DB_PASSWORD}@db.${SUPABASE_PROJECT_REF}.supabase.co:5432/postgres`; comandi: `push` → `supabase db push --db-url "$DB_URL"`; `psql` → `psql "$DB_URL"` (passthrough di argomenti extra, es. `-f file.sql`). `chmod +x`.
- `tool/gen_env_app.sh`: genera `.env.app` (gitignored, coperto da `.env.*`) con SOLO `SUPABASE_URL` e `SUPABASE_ANON_KEY` estratti da `.env` — è il file per `flutter run --dart-define-from-file=.env.app`. Mai service_role nei define dell'app.
- `supabase_env.dart`:
  ```dart
  abstract final class SupabaseEnv {
    static const String url = String.fromEnvironment('SUPABASE_URL');
    static const String anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
    static bool get configured => url.isNotEmpty && anonKey.isNotEmpty;
  }
  ```
- `main.dart`: prima di `runApp`, `if (SupabaseEnv.configured) { await Supabase.initialize(url: ..., anonKey: ...); }`.
- `supabase_providers.dart`: `final supabaseClientProvider = Provider<SupabaseClient?>((ref) => SupabaseEnv.configured ? Supabase.instance.client : null);` — TUTTO il codice remoto passa da qui; `null` = modalità offline-only.
- Documentare in `README` (o `docs/notes/`) il flusso run: `tool/gen_env_app.sh && flutter run --dart-define-from-file=.env.app`.

**Verify:** `flutter test` (nuovo test: `SupabaseEnv.configured == false` senza define; smoke widget test esistente resta verde senza inizializzazione), `flutter analyze` 0, `tool/db.sh psql -c 'select 1'` funziona.

### T2 — Drift schema v2 (fondamenta sync + backlog 1a/1c)

**Files:** Modify `lib/data/db.dart`, `lib/data/providers.dart`, `lib/main.dart` (wiring invariato), rigenerare `db.g.dart`. Test `test/data/migration_v2_test.dart`.

**Contratto (tutti i punti sono il backlog vincolante di `docs/notes/fase1b-vincoli-da-review.md` §fase-2 + campi sync):**

- `PRAGMA foreign_keys = ON` in `MigrationStrategy.beforeOpen`.
- `Sessions.sport`: da `intEnum<Sport>` a `textEnum<Sport>` — migration v1→v2 con `TableMigration`/`columnTransformer`, mappatura per index dell'enum `Sport` esistente (leggere `lib/domain/sport.dart` per l'ordine reale prima di scrivere la CASE).
- Nuove colonne `Sessions`: `spotId` (text nullable — id spot remoto), `visibility` (text, default `'private'`, valori `private|followers|public`), `publishedAt` (dateTime nullable), `clientUpdatedAt` (dateTime nullable), `syncStatus` (text, default `'local'`, valori `local|queued|synced`), `feeling` (int nullable), `metricsVersion` (int, default 1), `trackVersion` (int, default 1).
- Nuova tabella `SyncOutbox`: `id` (int autoincrement PK), `kind` (text: `publish_session|update_session_meta`), `refId` (text), `attempts` (int default 0), `lastError` (text nullable), `nextRetryAt` (dateTime nullable), `createdAt` (dateTime).
- `schemaVersion => 2`.
- `KitePreferences` nuove chiavi (backlog 1c): `displayName` (String?), `permHealth`/`permLocation` (bool, default false) con getter/setter come le esistenti.

**Verify:** test migrazione: apri DB v1 in-memory con una sessione+gear inseriti a mano, migra, verifica dati intatti + sport testuale corretto + default nuove colonne; FK enforcement test (insert session_gear orfano → fallisce). Suite intera verde.

### T3 — SQL core: profiles, spots, gear, sessions, metrics + Storage

**Files:** Create `supabase/migrations/<ts>_core.sql`, `tool/sql/smoke_core.sql`.

**DDL (esatto, con RLS — questo blocco È la spec):**

```sql
create extension if not exists citext;

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username citext unique check (username ~ '^[a-z0-9_]{3,20}$'),
  display_name text check (char_length(display_name) between 1 and 40),
  avatar_url text,
  home_spot_id uuid,
  level text check (level in ('learning','intermediate','advanced')),
  sports text[] not null default '{}',
  created_at timestamptz not null default now()
);

create table public.spots (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  lat double precision not null check (lat between -90 and 90),
  lon double precision not null check (lon between -180 and 180),
  country text,
  source text not null default 'community' check (source in ('osm','community')),
  osm_id text unique,
  attribution text,
  created_at timestamptz not null default now()
);
create index spots_lat_lon_idx on public.spots (lat, lon);
alter table public.profiles
  add constraint profiles_home_spot_fk foreign key (home_spot_id) references public.spots(id);

create table public.gear (
  id text primary key check (char_length(id) between 8 and 64),
  user_id uuid not null references public.profiles(id) on delete cascade,
  kind text not null check (kind in ('kite','wing','board','foil')),
  name text not null,
  size_label text not null default '',
  created_at timestamptz not null default now()
);

-- id text, non uuid: gli id locali (watch/seed) sono stringhe client-generated.
create table public.sessions (
  id text primary key check (char_length(id) between 8 and 64),
  user_id uuid not null references public.profiles(id) on delete cascade,
  sport text not null check (sport in ('kite','wing')),
  spot_id uuid references public.spots(id),
  started_at timestamptz not null,
  duration_s integer not null check (duration_s >= 0),
  visibility text not null default 'private' check (visibility in ('private','followers','public')),
  notes text check (char_length(notes) <= 2000),
  feeling smallint check (feeling between 1 and 5),
  conditions jsonb,
  published_at timestamptz not null default now(),
  client_updated_at timestamptz not null
);
create index sessions_user_started_idx on public.sessions (user_id, started_at desc);
create index sessions_feed_idx on public.sessions (visibility, started_at desc);

create table public.session_metrics (
  session_id text primary key references public.sessions(id) on delete cascade,
  metrics_version integer not null default 1,
  distance_m double precision,
  max_speed_kn double precision,
  avg_speed_kn double precision,
  jump_count integer,
  max_jump_m double precision,
  total_airtime_s double precision,
  foil_time_s double precision,
  metrics jsonb not null,
  track_ref text,
  track_version integer not null default 1
);

create table public.session_gear (
  session_id text not null references public.sessions(id) on delete cascade,
  gear_id text not null references public.gear(id) on delete cascade,
  primary key (session_id, gear_id)
);

-- Trigger: profilo auto alla signup
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id) values (new.id) on conflict do nothing;
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- RPC: update metadati post-publish, LWW su client_updated_at
create or replace function public.update_session_meta(
  p_session_id text, p_notes text, p_feeling smallint,
  p_visibility text, p_client_updated_at timestamptz
) returns void language plpgsql security definer set search_path = public as $$
begin
  update public.sessions
     set notes = p_notes, feeling = p_feeling, visibility = p_visibility,
         client_updated_at = p_client_updated_at
   where id = p_session_id and user_id = auth.uid()
     and client_updated_at <= p_client_updated_at;
end $$;
grant execute on function public.update_session_meta to authenticated;

-- RLS
alter table public.profiles enable row level security;
alter table public.spots enable row level security;
alter table public.gear enable row level security;
alter table public.sessions enable row level security;
alter table public.session_metrics enable row level security;
alter table public.session_gear enable row level security;

create policy profiles_select on public.profiles for select to authenticated, anon using (true);
create policy profiles_update_own on public.profiles for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

create policy spots_select on public.spots for select to authenticated, anon using (true);
-- insert/update spot: solo service_role (import OSM); community-submitted arriva in fase 3.

create policy gear_own on public.gear for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

create policy sessions_own on public.sessions for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy sessions_public_select on public.sessions for select to authenticated, anon
  using (visibility = 'public');
-- La policy followers arriva in T4 (richiede follows).

create policy metrics_visible on public.session_metrics for select to authenticated, anon
  using (exists (select 1 from public.sessions s where s.id = session_id));
create policy metrics_own_write on public.session_metrics for insert to authenticated
  with check (exists (select 1 from public.sessions s
              where s.id = session_id and s.user_id = auth.uid()));

create policy session_gear_visible on public.session_gear for select to authenticated, anon
  using (exists (select 1 from public.sessions s where s.id = session_id));
create policy session_gear_own_write on public.session_gear for insert to authenticated
  with check (exists (select 1 from public.sessions s
              where s.id = session_id and s.user_id = auth.uid()));

-- Storage: bucket avatars (pubblico) e tracks (privato, path <uid>/<sessionId>.json.gz)
insert into storage.buckets (id, name, public) values ('avatars','avatars',true), ('tracks','tracks',false);
create policy avatars_read on storage.objects for select using (bucket_id = 'avatars');
create policy avatars_write_own on storage.objects for insert to authenticated
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
create policy avatars_update_own on storage.objects for update to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
create policy tracks_own on storage.objects for all to authenticated
  using (bucket_id = 'tracks' and (storage.foldername(name))[1] = auth.uid()::text)
  with check (bucket_id = 'tracks' and (storage.foldername(name))[1] = auth.uid()::text);

-- Nearby: haversine senza PostGIS (free tier friendly)
create or replace function public.nearby_spots(p_lat double precision, p_lon double precision,
  p_radius_m double precision default 100000, p_limit integer default 25)
returns table (id uuid, name text, lat double precision, lon double precision,
               country text, distance_m double precision)
language sql stable security definer set search_path = public as $$
  select s.id, s.name, s.lat, s.lon, s.country,
         2 * 6371000 * asin(sqrt(
           pow(sin(radians((s.lat - p_lat)/2)),2) +
           cos(radians(p_lat))*cos(radians(s.lat))*pow(sin(radians((s.lon - p_lon)/2)),2)
         )) as distance_m
  from public.spots s
  where s.lat between p_lat - 1.5 and p_lat + 1.5
    and s.lon between p_lon - 1.5/greatest(cos(radians(p_lat)),0.1) and p_lon + 1.5/greatest(cos(radians(p_lat)),0.1)
  order by distance_m limit p_limit;
$$;
grant execute on function public.nearby_spots to authenticated, anon;
```

**Nota vincolante:** `metrics.jsonb` porta il payload versionato `{"v":1, ...}` (marker dentro il blob, requisito backlog 1a); le colonne denormalizzate servono a feed/leaderboard senza aprire il jsonb.

**Verify:** `tool/db.sh push` pulito; `tool/db.sh psql -f tool/sql/smoke_core.sql` — lo smoke: come `anon` (`set local role anon;`) SELECT spots ok, INSERT sessions fallisce; come `authenticated` con `request.jwt.claims` finto (`select set_config('request.jwt.claims','{"sub":"<uuid>","role":"authenticated"}',true)`) insert profilo+sessione propria ok, sessione di altro uid fallisce, select sessione `private` altrui vuota. Lo smoke gira in una transazione con rollback.

### T4 — SQL social + moderazione

**Files:** Create `supabase/migrations/<ts>_social.sql`, `tool/sql/smoke_social.sql`.

**DDL (esatto):**

```sql
create table public.follows (
  follower_id uuid not null references public.profiles(id) on delete cascade,
  followee_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (follower_id, followee_id),
  check (follower_id <> followee_id)
);
create index follows_followee_idx on public.follows (followee_id);

create table public.reactions (
  session_id text not null references public.sessions(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  kind text not null default 'hyped',
  created_at timestamptz not null default now(),
  primary key (session_id, user_id)
);

create table public.comments (
  id uuid primary key default gen_random_uuid(),
  session_id text not null references public.sessions(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 500),
  created_at timestamptz not null default now()
);
create index comments_session_idx on public.comments (session_id, created_at);

create table public.spot_groups (
  id uuid primary key default gen_random_uuid(),
  spot_id uuid not null references public.spots(id) on delete cascade,
  name text not null check (char_length(name) between 3 and 60),
  description text check (char_length(description) <= 300),
  created_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  unique (spot_id, name)
);
create table public.group_members (
  group_id uuid not null references public.spot_groups(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  role text not null default 'member' check (role in ('member','admin')),
  joined_at timestamptz not null default now(),
  primary key (group_id, user_id)
);

create table public.reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references public.profiles(id) on delete cascade,
  target_kind text not null check (target_kind in ('session','comment','profile')),
  target_id text not null,
  reason text not null check (reason in ('spam','abuse','fake_data','other')),
  note text check (char_length(note) <= 500),
  status text not null default 'open' check (status in ('open','resolved')),
  created_at timestamptz not null default now()
);

create table public.blocked_users (
  blocker_id uuid not null references public.profiles(id) on delete cascade,
  blocked_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);

create table public.banned_words (word text primary key);
insert into public.banned_words (word) values ('admin'),('moderator'),('support'),('kiteapp');
create or replace function public.contains_banned_word(p_text text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.banned_words b where lower(p_text) like '%'||b.word||'%');
$$;
alter table public.comments add constraint comments_clean check (not public.contains_banned_word(body));
alter table public.profiles add constraint username_clean
  check (username is null or not public.contains_banned_word(username::text));

-- Sessions: visibilità followers (ora che follows esiste)
create policy sessions_followers_select on public.sessions for select to authenticated
  using (visibility = 'followers' and exists
    (select 1 from public.follows f where f.followee_id = user_id and f.follower_id = auth.uid()));

-- RLS
alter table public.follows enable row level security;
alter table public.reactions enable row level security;
alter table public.comments enable row level security;
alter table public.spot_groups enable row level security;
alter table public.group_members enable row level security;
alter table public.reports enable row level security;
alter table public.blocked_users enable row level security;
alter table public.banned_words enable row level security;

create policy follows_select on public.follows for select to authenticated using (true);
create policy follows_own on public.follows for insert to authenticated with check (follower_id = auth.uid());
create policy follows_del on public.follows for delete to authenticated using (follower_id = auth.uid());

-- reactions/comments: visibili dove è visibile la sessione (la RLS di sessions filtra la exists)
create policy reactions_select on public.reactions for select to authenticated, anon
  using (exists (select 1 from public.sessions s where s.id = session_id));
create policy reactions_own on public.reactions for insert to authenticated
  with check (user_id = auth.uid() and exists (select 1 from public.sessions s where s.id = session_id));
create policy reactions_del on public.reactions for delete to authenticated using (user_id = auth.uid());

create policy comments_select on public.comments for select to authenticated, anon
  using (exists (select 1 from public.sessions s where s.id = session_id)
     and not exists (select 1 from public.blocked_users b
                     where b.blocker_id = auth.uid() and b.blocked_id = user_id));
create policy comments_own on public.comments for insert to authenticated
  with check (user_id = auth.uid() and exists (select 1 from public.sessions s where s.id = session_id));
create policy comments_del on public.comments for delete to authenticated using (user_id = auth.uid());

create policy groups_select on public.spot_groups for select to authenticated, anon using (true);
create policy groups_create on public.spot_groups for insert to authenticated with check (created_by = auth.uid());
create policy members_select on public.group_members for select to authenticated, anon using (true);
create policy members_join on public.group_members for insert to authenticated with check (user_id = auth.uid());
create policy members_leave on public.group_members for delete to authenticated using (user_id = auth.uid());

create policy reports_insert on public.reports for insert to authenticated with check (reporter_id = auth.uid());
create policy blocked_own on public.blocked_users for all to authenticated
  using (blocker_id = auth.uid()) with check (blocker_id = auth.uid());
create policy banned_words_none on public.banned_words for select to authenticated, anon using (false);
```

**Verify:** push pulito + `smoke_social.sql` (stessa tecnica di T3): follow/unfollow, sessione `followers` visibile solo al follower, commento con parola bannata → violazione check, blocked nasconde i commenti del bloccato, reports insert-only (select nega).

### T5 — Leaderboard matview + pg_cron + keep-alive

**Files:** Create `supabase/migrations/<ts>_leaderboard.sql`, `.github/workflows/supabase-keepalive.yml`, `tool/sql/smoke_leaderboard.sql`.

**Contratto:**

- Matview `public.leaderboard_mv`: righe `(period, sport, spot_id, metric, user_id, value, rank)` da sessions `visibility='public'` join session_metrics. `period in ('week','month','all')` (week = `started_at >= date_trunc('week', now())`, month analogo); `metric in ('max_jump_m','max_speed_kn','distance_m','total_airtime_s','foil_time_s')`; righe sia per spot specifico sia globali (`spot_id null` via grouping sets o union). `rank() over (partition by period, sport, coalesce(spot_id,'00000000-0000-0000-0000-000000000000'::uuid), metric order by value desc)`. Unique index su (period, sport, coalesce(spot_id,...), metric, user_id) per `refresh concurrently`.
- `create extension pg_cron;` + `select cron.schedule('refresh-leaderboard','17 * * * *', $$refresh materialized view concurrently public.leaderboard_mv$$);`
- Funzioni (le matview non hanno RLS → accesso SOLO via funzioni; `revoke select on leaderboard_mv from anon, authenticated`):
  ```sql
  get_leaderboard(p_period text, p_sport text, p_metric text, p_spot uuid default null, p_limit int default 50)
    returns table (rank bigint, user_id uuid, username citext, display_name text, avatar_url text, value double precision)
  get_my_rank(p_period text, p_sport text, p_metric text, p_spot uuid default null)
    returns table (rank bigint, value double precision)
  ```
  entrambe `security definer stable`, join profiles, grant a `authenticated, anon` (get_my_rank ritorna vuoto se `auth.uid()` null).
- Keep-alive: workflow GitHub cron `0 8 * * 1,4` che fa `curl -f "$SUPABASE_URL/rest/v1/spots?select=id&limit=1" -H "apikey: <anon>"` — anon key inline con commento "chiave pubblica by design, previene la pausa free-tier a 7gg". URL e chiave hardcoded del progetto.

**Verify:** push; smoke: seed 2 utenti + 3 sessioni public via psql (transazione con rollback NON possibile per matview refresh → usare dati con id `smoke-*` e DELETE finale), refresh, `get_leaderboard('all','kite','max_jump_m')` ordina correttamente; `cron.job` contiene la schedule.

### T6 — Import spot da OpenStreetMap (Overpass)

**Files:** Create `tool/import_spots.dart`, `tool/fixtures/overpass_sample.json`. Modify `pubspec.yaml` (`http: ^1.2.0` in dependencies). Test `test/tool/import_spots_test.dart`.

**Contratto:**

- Query Overpass (endpoint `https://overpass-api.de/api/interpreter`, POST, timeout 180s):
  `[out:json][timeout:180]; ( node["sport"="kitesurfing"]; way["sport"="kitesurfing"]; ); out center tags;`
- Parser puro `List<SpotImport> parseOverpass(Map<String, dynamic> json)` (testabile): scarta elementi senza `tags.name`; lat/lon da nodo o `center` per way; `osm_id = '<type>/<id>'`; `country` da `tags['addr:country']` se presente altrimenti null; `attribution = '© OpenStreetMap contributors (ODbL)'`.
- Upsert batch da 500 via REST `POST /rest/v1/spots?on_conflict=osm_id` con header `Prefer: resolution=merge-duplicates`, `apikey`+`Authorization` = `SUPABASE_SERVICE_ROLE_KEY` letta da `.env` (lo script rifiuta di partire senza; MAI la anon).
- `source='osm'`. Log finale: totale elementi, scartati senza nome, upsertati.
- Uso: `dart run tool/import_spots.dart` (legge `.env` da cwd repo).
- ESEGUIRE l'import reale a fine task e riportare i conteggi nel report.

**Verify:** unit test parser su fixture (nodo con nome, way con center, nodo senza nome scartato, osm_id stabile); import reale completato; `tool/db.sh psql -c "select count(*), count(*) filter (where source='osm') from spots"` > 0.

### T7 — Edge Function `weather` (Open-Meteo proxy + cache)

**Files:** Create `supabase/functions/weather/index.ts`, `supabase/migrations/<ts>_weather_cache.sql`.

**Contratto:**

- Tabella cache:
  ```sql
  create table public.weather_cache (
    cache_key text primary key, payload jsonb not null, fetched_at timestamptz not null default now());
  alter table public.weather_cache enable row level security; -- nessuna policy: solo service_role
  ```
- Function (Deno, verify_jwt default ON — il client la chiama con la sessione/anon):
  - Input: GET `?lat=<f>&lon=<f>`. Validare range; 400 su input invalido.
  - `cache_key = '<lat>:<lon>'` con lat/lon arrotondati a 0.05° (~5km). TTL 30 minuti su `fetched_at`. Cache hit → ritorna payload salvato. Client Supabase interno con `SUPABASE_SERVICE_ROLE_KEY` (env iniettata di default nelle functions).
  - Miss → `https://api.open-meteo.com/v1/forecast?latitude=..&longitude=..&hourly=wind_speed_10m,wind_gusts_10m,wind_direction_10m&wind_speed_unit=kn&forecast_days=3&timezone=auto` → risposta normalizzata:
    ```json
    { "fetchedAt": "<iso>", "source": "open-meteo",
      "hourly": [ { "time": "<iso>", "windKn": 14.2, "gustKn": 19.8, "dirDeg": 305 } ] }
    ```
  - Errori Open-Meteo → 502 con `{"error":"upstream"}`; mai payload inventati.
- Deploy: `supabase functions deploy weather --project-ref $SUPABASE_PROJECT_REF`. Richiede login CLI: se assente, il controller chiede all'utente `! supabase login` e riprova. Se l'utente non è disponibile → task DONE_WITH_CONCERNS con deploy rimandato (il codice resta verificabile via unit test).

**Verify:** push migration; unit test Deno (`deno test`) su cache-key rounding e mapping payload (fetch mockato); post-deploy: `curl "$SUPABASE_URL/functions/v1/weather?lat=37.66&lon=12.47" -H "Authorization: Bearer <anon>"` → 200 con `hourly` non vuoto; seconda chiamata < 300ms (cache).

### T8 — Auth: Sign in with Apple

**Files:** Create `lib/data/remote/auth_repository.dart`, `lib/ui/foundation/widgets/login_sheet.dart`. Modify `pubspec.yaml` (`sign_in_with_apple: ^6.1.0` o ultima), `lib/data/remote/supabase_providers.dart`, `lib/ui/screens/profile/profile_screen.dart` (header stato account), `ios/Runner/Runner.entitlements` via `tool/add_entitlements.rb` (capability `com.apple.developer.applesignin` = `["Default"]`). Test `test/data/auth_repository_test.dart`, `test/ui/login_sheet_test.dart`.

**Contratto:**

- `auth_repository.dart`:
  ```dart
  class AuthRepository {
    AuthRepository(this._client); // SupabaseClient
    Stream<User?> get userChanges; // da onAuthStateChange, distinct
    User? get currentUser;
    Future<void> signInWithApple(); // flusso nativo: generateRawNonce → sha256 → SignInWithApple.getAppleIDCredential → _client.auth.signInWithIdToken(provider: apple)
    Future<void> signOut();
  }
  ```
- Provider in `supabase_providers.dart`: `authRepositoryProvider` (null se client null), `authUserProvider` (StreamProvider<User?>, `null` costante se backend non configurato), `isSignedInProvider` (bool derive).
- `login_sheet.dart`: bottom sheet con titolo, spiegazione breve ("Serve un account per pubblicare e seguire altri rider — il tracking resta libero"), bottone Apple conforme HIG (dark/light via token); nessun link privacy per ora (arriva con la prep App Store in fase 3). Helper `Future<bool> ensureSignedIn(BuildContext, WidgetRef)`: `true` se già loggato, altrimenti mostra sheet e ritorna esito. Se backend non configurato → sheet con messaggio offline (data honesty), ritorna false.
- Profile screen: header mostra "OSPITE — accedi per la community" con bottone quando sloggato; quando loggato mostra email/username reale (completamento pieno in T12). NIENTE login forzato altrove.
- Errori: cancel utente = no-op silenzioso; failure → SnackBar con retry.

**Verify:** unit su nonce (raw≠hash, sha256 corretto) e su mapping stati con `AuthRepository` costruito su client fake/interfaccia; widget test sheet (tap fuori = dismiss false); `flutter analyze` 0. Config dashboard Apple = prerequisito utente (documentato nel report se non ancora fatto).

### T9 — Sync engine (outbox → Supabase)

**Files:** Create `lib/data/sync/sync_api.dart`, `lib/data/sync/supabase_sync_api.dart`, `lib/data/sync/sync_service.dart`, `lib/data/sync/outbox_dao.dart` (DAO Drift su SyncOutbox). Modify `lib/data/session_providers.dart` (badge stato), `lib/ui/screens/session_detail/` (azione Pubblica), `lib/main.dart` (wiring + trigger su resume). Test `test/data/sync_service_test.dart`.

**Contratto:**

- `sync_api.dart` (interfaccia pura, testabile):
  ```dart
  abstract interface class SyncApi {
    Future<void> upsertSession(RemoteSession s);            // POST sessions on_conflict=id, Prefer: resolution=ignore-duplicates (insert-or-ignore: le sessioni sono immutabili, il server NON ha policy update — modifiche solo via rpc update_session_meta)
    Future<void> upsertMetrics(RemoteMetrics m);            // POST session_metrics on_conflict=session_id, Prefer: resolution=ignore-duplicates
    Future<void> upsertGear(List<RemoteGear> items);        // POST gear on_conflict=id ignore-duplicates (id/kind/name/size_label/user_id locali)
    Future<void> replaceSessionGear(String sessionId, List<String> gearIds); // DELETE where session_id + insert (policy delete dedicata lato server); nel worker upsertGear viene SEMPRE prima
    Future<String> uploadTrack(String sessionId, String userId, List<int> gzipBytes); // → track_ref
    Future<void> updateSessionMeta({required String sessionId, String? notes, int? feeling,
      required String visibility, required DateTime clientUpdatedAt});  // rpc update_session_meta
  }
  ```
  `RemoteSession`/`RemoteMetrics`: record/classi con i campi delle tabelle T3; le colonne denormalizzate calcolate dal `SessionMetrics` locale (riusare il parser dominio esistente, MAI ricalcolare dalle tracce).
- `sync_service.dart`:
  - `Future<void> publishSession(String id, String visibility)`: aggiorna riga locale (visibility, `clientUpdatedAt=now`, `syncStatus='queued'`), enqueue `publish_session`, kick del worker.
  - `Future<void> updateMeta(String id, {...})`: se mai pubblicata → solo locale; se pubblicata → enqueue `update_session_meta`.
  - Worker: drena FIFO; per `publish_session`: gzip di `trackJson` → `uploadTrack` → `upsertSession` → `upsertMetrics` (con `track_ref`) → `replaceSessionGear` → `syncStatus='synced'`. Ordine fisso, ogni step idempotente (retry riparte dall'inizio della voce, gli upsert sono merge).
  - Backoff: `attempts++`, `nextRetryAt = now + min(2^attempts * 5s, 5min)` + jitter ±20%; errori auth (401) → pausa fino a nuovo login; il worker parte a: app start, resume da background, dopo ogni enqueue.
  - Requisito ack-after-persist speculare a fase 1b: la voce outbox si cancella SOLO dopo il completamento di tutti gli step remoti.
- Session detail: se sloggato il bottone Pubblica passa da `ensureSignedIn`; visibilità scelta con segmented (private/followers/public); riga stato sync ("In coda…", "Pubblicata") coi token, niente colori nuovi.
- Immutabilità: nessun percorso ri-invia metriche/traccia di una sessione `synced` (solo `update_session_meta`).

**Verify:** test con `FakeSyncApi` (registra chiamate, inietta failure): publish felice, retry con backoff dopo failure a metà (traccia caricata ma upsert fallito → nessuna duplicazione), doppio publish idempotente, updateMeta LWW passa `clientUpdatedAt`, 401 mette in pausa. Suite verde.

### T10 — Feed reale + interazioni

**Files:** Create `lib/domain/community_models.dart` (promuovere `FeedPost`, `Comment` e i tipi condivisi da `mock_data.dart` — i mock li ri-esportano/istanziano, le firme NON cambiano), `lib/data/community/feed_repository.dart`, `lib/data/community/feed_providers.dart`. Modify `lib/ui/screens/feed/` (feed + post detail: import dai provider reali, ANTEPRIMA via, empty state, azioni ⋯), `lib/data/mock/mock_data.dart` (solo import dei tipi promossi). Test `test/data/feed_repository_test.dart`, aggiornare `test/ui/feed_test.dart`.

**Contratto:**

- Query feed: `sessions?select=*,profiles!inner(username,display_name,avatar_url),session_metrics(*),spots(name),reactions(count),comments(count)&order=started_at.desc&limit=20` + keyset (`started_at=lt.<cursor>`). La RLS È il filtro visibilità (own + public + followers): il client non filtra.
- Filtro blocked lato client in più (sessions di utenti bloccati nascoste): lista block in cache provider.
- `feed_providers.dart`: `feedPostsProvider` → `AsyncNotifierProvider` con `loadMore()`/`refresh()`; `feedPostProvider(id)`, `postCommentsProvider(id)` (AsyncValue), `toggleReaction(sessionId)`, `addComment(sessionId, body)` (validati: 1..500 char; errori banned-word → messaggio "Linguaggio non consentito"). Mutazioni passano da `ensureSignedIn`.
- Realtime nel post aperto: subscribe `postgres_changes` su `comments`+`reactions` filtrate `session_id=eq.<id>` → invalidate.
- Presence banner ("N rider in acqua"): NESSUN dato reale in fase 2 → il banner sparisce (data honesty; il mock resta solo nel file mock per il design reference).
- Feed empty state: copy "Il feed è vuoto — segui altri rider o pubblica una sessione" + CTA verso publish; sloggato: CTA login.
- Se backend non configurato (client null): il tab Feed mostra lo stato offline dedicato, mai crash.

**Verify:** repository unit con PostgREST fake (interfaccia sottile attorno alle query — stessa tecnica FakeSyncApi); widget test feed con provider override (post reali finti); analyze 0; ANTEPRIMA assente da feed/post.

### T11 — Leaderboard, Spot e meteo Home reali

**Files:** Create `lib/data/community/leaderboard_providers.dart`, `lib/data/community/spot_repository.dart`, `lib/data/community/weather_providers.dart`, promuovere in `community_models.dart` i tipi `LeaderboardEntry`, `SpotInfo`, `WindNow`, `HourlyForecast`. Modify `lib/ui/screens/leaderboard/`, `lib/ui/screens/spot/`, `lib/ui/screens/home/` (hero), `lib/ui/screens/onboarding/` (step 1.3 spot picker reale). Test relativi.

**Contratto:**

- Leaderboard: providers su `rpc('get_leaderboard', ...)` e `rpc('get_my_rank', ...)`; selettori esistenti (periodo/metrica) mappano su `week|month|all` e le 5 metriche T5; riga "You" da `get_my_rank` (assente se sloggato → CTA login al posto della card, non numeri finti). Footnote: "Solo sessioni pubbliche · aggiornata ogni ora".
- Spot: `spotRepository.nearby(lat, lon)` → `rpc('nearby_spots')` con posizione da `geolocator`? NO — nessuna nuova dipendenza di posizione in questo task: usare home spot salvato e ricerca per nome (`spots?name=ilike.*q*&limit=20`). Onboarding 1.3: ricerca reale per nome + i primi spot per distanza dal centro mappa mock rimossi — lista da ricerca, `homeSpot` pref salva l'uuid reale. (La geolocalizzazione arriva col field test, è nel backlog.)
- Weather: `weatherProvider(spotId)` → lookup spot lat/lon → `functions.invoke('weather', queryParameters: {lat, lon})`, cache in-memory 15min per spot; mapping su `WindNow` (ora corrente) e `List<HourlyForecast>`; `bestWindow(List<HourlyForecast>)` helper puro: finestra di 2h consecutive con media `windKn` massima tra le 08:00 e le 20:00 locali → etichetta "BEST WINDOW HH–HH".
- Home hero: se `homeSpot` reale impostato e weather disponibile → dati veri, label `HOME SPOT` (via "DEMO"); niente rete/spot → hero con "—" e caption "Meteo non disponibile". La nota anteprima di Home sparisce.
- Spot screen: forecast bars reali (48h), best window reale, attribution footer "Spot data © OpenStreetMap contributors (ODbL)" in `text.tertiary`; ANTEPRIMA via da spot e leaderboard.
- Wind range gear (decisione fase 1c): RESTA fuori — torna con gli snapshot condizioni, non in questo piano.

**Verify:** unit `bestWindow` (casi: vento piatto, picco serale, <2h dati); widget test leaderboard con rpc fake (ordinamento, You sloggato→CTA); spot search debounce 300ms; analyze 0.

### T12 — Profilo reale, gruppi spot, onboarding persist

**Files:** Create `lib/data/community/profile_repository.dart`. Modify `lib/ui/screens/profile/` (username claim, avatar upload, follower/following), `lib/ui/screens/spot/` (sezione gruppo: join/leave, member count), `lib/ui/screens/onboarding/` (displayName + permessi persist via prefs T2), `lib/ui/screens/feed/` (tap avatar → mini profilo con follow). Modify `pubspec.yaml`: `image_picker` ultima stabile. Test relativi.

**Contratto:**

- `profile_repository.dart`: `myProfile()` stream/fetch, `claimUsername(String)` (update profiles; violazione unique → "Nome già in uso", banned → "Non consentito"), `setDisplayName`, `uploadAvatar(XFile)` (resize/compress client ≤512px ≤200KB, JPEG, path `avatars/<uid>/avatar.jpg`, upsert + `avatar_url` aggiornata con cache-busting `?v=<ts>`), `follow(uuid)`/`unfollow(uuid)`, `counts(uuid)` (follower/following via `select count`), `report(targetKind, targetId, reason)` e `block(uuid)`.
- Profile screen: sezione account reale (username/display/avatar/modifica), counts follower/following reali, stats sessioni restano LOCALI (fonte più completa: include non pubblicate) con caption "Statistiche del dispositivo".
- Mini-profilo (bottom sheet da avatar nel feed): avatar, username, counts, bottone Follow/Following, ⋯ → report/block.
- Gruppi spot: nello spot screen, card gruppo (nome = nome spot): `join`/`leave`, "N membri"; se il gruppo non esiste il primo join lo crea (`spot_groups` insert + membership admin). Feed del gruppo = rinvio a fase 3 (nessun tab nuovo).
- Onboarding: campo nome (prefs `displayName`, sync su profiles al primo login), toggle permessi persistiti (prefs T2). Al primo login post-onboarding: push di displayName/level/sports/home_spot su profiles.
- ⋯ su post/commento nel feed: "Segnala" (sheet motivi T4) e "Blocca utente" con conferma; dopo block → refresh feed.

**Verify:** unit repository con api fake (claim conflict, compress budget, follow toggle); widget test profilo sloggato/loggato; analyze 0; suite intera verde.

---

## Integrazione e chiusura

- Branch `feat/fase2-supabase` da `develop` (16614c6). Esecuzione sequenziale (dipendenze a catena), review a batch: (T1–T2), (T3–T5 SQL), (T6–T7), (T8–T9), (T10–T12). Reviewer sonnet; review finale whole-branch con Fable + fix wave unica; suite completa + analyze; push su `develop` (pattern autorizzato dall'utente).
- Aggiornare `docs/notes/fase1b-vincoli-da-review.md`: spuntare gli item fase-2 implementati (FK pragma, version marker, textEnum sport, toggle/displayName persist).
- Field test end-to-end (watch→iPhone→Supabase→feed) resta bloccato su firma Apple Developer dell'utente — fuori piano.

## Fuori scope (fase 3)

AI coach/DeepSeek (`coach_insights`), paywall RevenueCat, FCM push, Sentry, Google Sign-In, alert vento da stazioni reali, spot intelligence, presence "rider in acqua", import terze parti, Android, geolocator/nearby GPS, export GPX.
