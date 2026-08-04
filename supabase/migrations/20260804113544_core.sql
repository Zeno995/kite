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
