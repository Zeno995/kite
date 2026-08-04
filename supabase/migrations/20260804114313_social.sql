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
