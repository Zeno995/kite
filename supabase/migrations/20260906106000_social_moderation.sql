-- E8.7 — Moderazione a parola intera IT+EN, report deduplicati, leaderboard
-- onesta (A84, N30, A113, N329).
--
-- 1. A84: `contains_banned_word` faceva match su sottostringa, quindi
--    'badminton_pro' era impersonificazione e 'great support from the crew'
--    era linguaggio non consentito. Due problemi diversi con due regole
--    diverse: nei commenti serve la parola intera, negli username serve il
--    token (prefisso o segmento fra underscore), perché 'admin123' non ha
--    alcun confine di parola fra 'admin' e '123'.
-- 2. N30: la lista era solo inglese. 'amministratore', 'moderatore',
--    'supporto', 'ufficiale' entravano indisturbati in un'app bilingue.
-- 3. A113: `reports` senza unicità: due tocchi su "Segnala" = due righe
--    indistinguibili in coda di moderazione, e un loop REST poteva
--    riempirla di duplicati contro la stessa vittima.
-- 4. N329: `leaderboard_mv` filtra `visibility = 'public'` solo al refresh
--    (cron '17 * * * *'): una sessione tornata privata restava in classifica
--    fino a un'ora, con nome e avatar, visibile anche ad anon.
--
-- A83 (il guest vedeva 0/0 follower) NON è qui: è già chiuso da
-- 20260906104000_follows_privacy_comments_realtime.sql (`follow_counts`,
-- security definer, grant ad anon) e da
-- 20260908160000_follow_lists_keyset_and_visible_counts.sql
-- (`follow_counts_visible`, la RPC da cui passa il client perché il
-- contatore conti le stesse righe che la lista mostra). Ricrearle qui non
-- era possibile né utile: `create or replace function` non può cambiare il
-- tipo di ritorno da `integer` a `bigint`, e un overload avrebbe reso la
-- chiamata ambigua per PostgREST.

-- ============================================================
-- 1. banned_words: scope + parole non-regex (A84, N30)
-- ============================================================
-- Le due regole hanno bisogno di liste diverse: 'support' è
-- impersonificazione in uno username e una parola normale in un commento.
alter table public.banned_words
  add column if not exists scope text not null default 'username';
alter table public.banned_words
  add constraint banned_words_scope_valid check (scope in ('username','comment'));

-- Nessun metacarattere può entrare nella lista: così le due funzioni qui
-- sotto possono interpolare `word` nel pattern senza escape (e senza il
-- rischio che una parola come 'a%' banni mezzo dizionario).
alter table public.banned_words
  add constraint banned_words_word_plain check (word ~ '^[a-z][a-z0-9_ ]{1,30}$');

-- Le 4 parole storiche ('admin', 'moderator', 'support', 'kiteapp') sono
-- termini di impersonificazione: restano, con scope 'username' (il default
-- appena aggiunto).
insert into public.banned_words (word, scope) values
  ('administrator', 'username'),
  ('amministratore', 'username'),
  ('moderatore', 'username'),
  ('supporto', 'username'),
  ('assistenza', 'username'),
  ('staff', 'username'),
  ('official', 'username'),
  ('ufficiale', 'username'),
  ('kite_app', 'username'),
  ('kiteteam', 'username'),
  ('root', 'username'),
  ('system', 'username')
on conflict (word) do nothing;

-- Lista commenti: insulti inequivocabili IT+EN. Non è un filtro di
-- profanità completo e non deve diventarlo (falsi positivi = commenti
-- legittimi rifiutati senza spiegazione): il resto lo coprono `reports`
-- e `blocked_users`.
insert into public.banned_words (word, scope) values
  ('coglione', 'comment'),
  ('coglioni', 'comment'),
  ('stronzo', 'comment'),
  ('stronza', 'comment'),
  ('bastardo', 'comment'),
  ('puttana', 'comment'),
  ('vaffanculo', 'comment'),
  ('negro', 'comment'),
  ('frocio', 'comment'),
  ('asshole', 'comment'),
  ('faggot', 'comment'),
  ('retard', 'comment'),
  ('cunt', 'comment'),
  ('nigger', 'comment')
on conflict (word) do nothing;

-- ============================================================
-- 2. Commenti: match a parola intera, solo sulla lista 'comment' (A84)
-- ============================================================
-- `\y` è il confine di parola dell'ARE di Postgres: 'scoglionera' non
-- contiene la parola 'coglione', 'sei un coglione' sì.
create or replace function public.contains_banned_word(p_text text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.banned_words b
     where b.scope = 'comment'
       and lower(p_text) ~ ('\y' || b.word || '\y')
  );
$$;
revoke execute on function public.contains_banned_word(text) from public, anon;
grant execute on function public.contains_banned_word(text) to authenticated, service_role;

-- ============================================================
-- 3. Username: match sul token, non sulla sottostringa (A84, N30)
-- ============================================================
-- Lo username è `^[a-z0-9_]{3,20}$`: gli unici separatori sono l'inizio
-- stringa e l'underscore, e 'admin123' deve cadere pur non avendo confini
-- di parola. Regola: la parola bannata apre lo username o un suo segmento.
--   admin123        -> bloccato  (prefisso a inizio stringa)
--   kite_supporto   -> bloccato  (prefisso di segmento)
--   moderatore_kite -> bloccato
--   badminton_pro   -> ammesso   ('admin' non è a inizio segmento)
create or replace function public.username_impersonates(p_username text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.banned_words b
     where b.scope = 'username'
       and lower(p_username) ~ ('(^|_)' || b.word)
  );
$$;
revoke execute on function public.username_impersonates(text) from public, anon;
grant execute on function public.username_impersonates(text) to authenticated, service_role;

-- Il CHECK dello username smette di passare da contains_banned_word.
-- NOT VALID (convenzione E0.2): la regola vale su ogni scrittura futura
-- senza far fallire la migration su uno username storico ora borderline.
-- Promuovere con VALIDATE CONSTRAINT dopo aver controllato le righe
-- esistenti (sul DB live, 2026-09-08: 0 profili con username).
alter table public.profiles drop constraint username_clean;
alter table public.profiles
  add constraint username_clean
  check (username is null or not public.username_impersonates(username::text))
  not valid;

-- ============================================================
-- 4. reports: una segnalazione per (reporter, target) (A113)
-- ============================================================
-- Dedup preventiva: tiene la più vecchia (0 righe sul DB live, ma la
-- migration deve poter girare su un DB già sporco).
delete from public.reports r
 using public.reports keep
 where keep.reporter_id = r.reporter_id
   and keep.target_kind = r.target_kind
   and keep.target_id = r.target_id
   and (keep.created_at, keep.id) < (r.created_at, r.id);

alter table public.reports
  add constraint reports_uniq unique (reporter_id, target_kind, target_id);

-- Coda di moderazione interrogabile senza seq scan.
create index reports_open_idx on public.reports (status, created_at desc)
  where status = 'open';

-- ============================================================
-- 5. Leaderboard: visibilità corrente, non quella dell'ultimo refresh (N329)
-- ============================================================
-- La matview resta materializzata all'ora (il costo del refresh non
-- cambia): sono le due funzioni di accesso a ricontrollare, riga per riga,
-- che l'utente abbia ancora almeno una sessione public in quello scope.
-- Chi mette la sessione in privato o la cancella sparisce dalla classifica
-- al primo caricamento successivo, non entro l'ora.
-- Residuo dichiarato: il *valore* mostrato resta quello dell'ultimo
-- refresh finché l'utente ha ancora una public in quello scope (footnote
-- UI già prevista, docs/notes/fase1b-vincoli-da-review.md:50).
--
-- I due corpi sono riscritti per intero (è l'unico modo con `create or
-- replace function`) e riportano tutto ciò che 20260906103000 +
-- 20260906103001 avevano aggiunto — validazione degli enum, clamp di
-- p_limit, scarto dei valori non finiti con `<> 'NaN'`, filtro
-- blocked_users di N330 — perché la migration più recente vince: perderne
-- uno qui lo cancellerebbe dal database.
create index sessions_user_sport_public_idx on public.sessions (user_id, sport)
  where visibility = 'public';

create or replace function public.get_leaderboard(
  p_period text, p_sport text, p_metric text, p_spot uuid default null, p_limit int default 50
) returns table (
  rank bigint, user_id uuid, username citext, display_name text, avatar_url text, value double precision
) language plpgsql stable security definer set search_path = public as $$
begin
  if p_period is null or p_period not in ('week', 'month', 'all') then
    raise exception 'get_leaderboard: periodo non valido (%)', p_period using errcode = '22023';
  end if;
  if p_sport is null or p_sport not in ('kite', 'wing') then
    raise exception 'get_leaderboard: sport non valido (%)', p_sport using errcode = '22023';
  end if;
  if p_metric is null or p_metric not in
     ('max_jump_m', 'max_speed_kn', 'distance_m', 'total_airtime_s', 'foil_time_s') then
    raise exception 'get_leaderboard: metrica non valida (%)', p_metric using errcode = '22023';
  end if;

  return query
    select lb.rank, lb.user_id, p.username, p.display_name, p.avatar_url, lb.value
      from public.leaderboard_mv lb
      join public.profiles p on p.id = lb.user_id
     where lb.period = p_period
       and lb.sport = p_sport
       and lb.metric = p_metric
       and lb.spot_key = coalesce(p_spot, '00000000-0000-0000-0000-000000000000'::uuid)
       and lb.value <> 'NaN'::double precision
       and lb.value <> 'Infinity'::double precision
       and lb.value <> '-Infinity'::double precision
       and not exists (
         select 1 from public.blocked_users b
          where (b.blocker_id = auth.uid() and b.blocked_id = lb.user_id)
             or (b.blocker_id = lb.user_id and b.blocked_id = auth.uid())
       )
       and exists (
         select 1 from public.sessions s
          where s.user_id = lb.user_id
            and s.sport = lb.sport
            and s.visibility = 'public'
            and (lb.spot_id is null or s.spot_id = lb.spot_id)
       )
     order by lb.rank
     limit least(greatest(coalesce(p_limit, 50), 1), 200);
end $$;
grant execute on function public.get_leaderboard(text, text, text, uuid, int) to authenticated, anon;

create or replace function public.get_my_rank(
  p_period text, p_sport text, p_metric text, p_spot uuid default null
) returns table (rank bigint, value double precision)
language plpgsql stable security definer set search_path = public as $$
begin
  if p_period is null or p_period not in ('week', 'month', 'all') then
    raise exception 'get_my_rank: periodo non valido (%)', p_period using errcode = '22023';
  end if;
  if p_sport is null or p_sport not in ('kite', 'wing') then
    raise exception 'get_my_rank: sport non valido (%)', p_sport using errcode = '22023';
  end if;
  if p_metric is null or p_metric not in
     ('max_jump_m', 'max_speed_kn', 'distance_m', 'total_airtime_s', 'foil_time_s') then
    raise exception 'get_my_rank: metrica non valida (%)', p_metric using errcode = '22023';
  end if;

  return query
    select lb.rank, lb.value
      from public.leaderboard_mv lb
     where lb.period = p_period
       and lb.sport = p_sport
       and lb.metric = p_metric
       and lb.spot_key = coalesce(p_spot, '00000000-0000-0000-0000-000000000000'::uuid)
       and lb.user_id = auth.uid()
       and lb.value <> 'NaN'::double precision
       and lb.value <> 'Infinity'::double precision
       and lb.value <> '-Infinity'::double precision
       and exists (
         select 1 from public.sessions s
          where s.user_id = lb.user_id
            and s.sport = lb.sport
            and s.visibility = 'public'
            and (lb.spot_id is null or s.spot_id = lb.spot_id)
       );
end $$;
grant execute on function public.get_my_rank(text, text, text, uuid) to authenticated, anon;
