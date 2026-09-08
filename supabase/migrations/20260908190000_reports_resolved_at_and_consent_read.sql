-- Round di fix 1 su E9.2 (20260908180000_account_privacy.sql, già pushata:
-- non si modifica, si corregge qui).
--
-- 1. Le colonne `profiles.consent_at` / `profiles.age_confirmed_at` erano
--    scrivibili ma illeggibili: `20260906105000_profiles_privacy_avatars.sql`
--    ha revocato il SELECT di tabella su `profiles` e riconcesso solo
--    (id, username, display_name, avatar_url, created_at), e la RPC
--    `get_my_profile()` non le ritornava. E9.6 non poteva sapere se il
--    consenso era già stato raccolto: poteva solo riscriverlo alla cieca.
--    La strada NON è un `grant select` per colonna: `profiles_select` è
--    `using (true)` per anon+authenticated, quindi esporrebbe a chiunque le
--    date di consenso di chiunque. Si estende invece la RPC security definer,
--    che filtra già su `auth.uid()`.
-- 2. La retention delle segnalazioni si diceva «90 giorni dalla risoluzione»
--    ma contava dalla CREAZIONE: una segnalazione aperta per 89 giorni e
--    risolta il 90° spariva quasi subito. La stessa frase è già pubblicata in
--    `docs/legal/privacy.html` («fino a 90 giorni dalla chiusura»), quindi il
--    comportamento va allineato alla dichiarazione, non viceversa: si aggiunge
--    `reports.resolved_at`, stampigliata da un trigger, e il purge la usa.

-- ============================================================
-- 1. Il proprietario può rileggere il proprio consenso
-- ============================================================
-- Il tipo di ritorno cambia (due colonne in più), quindi CREATE OR REPLACE
-- non basta: Postgres esige il drop. Nessun oggetto SQL dipende dalla
-- funzione (solo il client, che legge per chiave).
drop function if exists public.get_my_profile();

create function public.get_my_profile()
returns table (
  id uuid, username citext, display_name text, avatar_url text,
  home_spot_id uuid, level text, sports text[],
  consent_at timestamptz, age_confirmed_at timestamptz
) language sql stable security definer set search_path = public as $$
  select p.id, p.username, p.display_name, p.avatar_url,
         p.home_spot_id, p.level, p.sports,
         p.consent_at, p.age_confirmed_at
    from public.profiles p
   where p.id = auth.uid();
$$;
revoke execute on function public.get_my_profile() from public, anon;
grant execute on function public.get_my_profile() to authenticated;

comment on function public.get_my_profile() is
  'Il proprio profilo completo, incluse consent_at/age_confirmed_at: le colonne '
  'non pubbliche non sono leggibili via REST (grant per colonna su profiles).';

-- ============================================================
-- 2. Retention delle segnalazioni: 90 giorni dalla risoluzione, davvero
-- ============================================================
alter table public.reports add column if not exists resolved_at timestamptz;

comment on column public.reports.resolved_at is
  'Momento in cui la segnalazione è passata a status = ''resolved''. '
  'Stampigliata dal trigger reports_stamp_resolved_at, azzerata se riaperta. '
  'null su una riga resolved = risolta prima di questa migration (data ignota).';

-- Stampiglia la data vera del passaggio a `resolved`, e la toglie se la
-- segnalazione viene riaperta. In INSERT la data è sempre `now()`: un client
-- non può inserire una segnalazione già risolta e retrodatata per farsela
-- cancellare prima (o dopo) del dovuto. In UPDATE, quando lo stato era già
-- `resolved`, il valore passa invariato: è così che la moderazione (o uno
-- smoke test) può correggere una data a mano.
create or replace function public.reports_stamp_resolved_at()
returns trigger language plpgsql set search_path = public as $$
begin
  if new.status is distinct from 'resolved' then
    new.resolved_at := null;
  elsif tg_op = 'INSERT' or old.status is distinct from 'resolved' then
    new.resolved_at := now();
  end if;
  return new;
end $$;

drop trigger if exists reports_stamp_resolved_at on public.reports;
create trigger reports_stamp_resolved_at
  before insert or update on public.reports
  for each row execute function public.reports_stamp_resolved_at();

-- Coerenza garantita dal trigger, dichiarata anche allo schema. `not valid`
-- + validate condizionale come nelle altre migration: mai un VALIDATE alla
-- cieca che fa fallire la migration a metà su dati preesistenti.
do $$
begin
  if not exists (
    select 1 from pg_constraint
     where conname = 'reports_resolved_at_consistent'
       and conrelid = 'public.reports'::regclass
  ) then
    alter table public.reports
      add constraint reports_resolved_at_consistent
      check (resolved_at is null or status = 'resolved') not valid;
  end if;
end $$;

do $$
declare bad integer;
begin
  select count(*) into bad from public.reports
   where resolved_at is not null and status <> 'resolved';
  if bad = 0 then
    alter table public.reports validate constraint reports_resolved_at_consistent;
  else
    raise notice 'reports_resolved_at_consistent resta NOT VALID: % righe incoerenti', bad;
  end if;
end $$;

-- `coalesce(resolved_at, created_at)`, non `resolved_at` secco: una riga
-- `resolved` senza data di risoluzione è una riga risolta prima di questa
-- migration. Ignorarla la conserverebbe per sempre — l'opposto di una
-- retention. Il fallback è la data di creazione, cioè il comportamento
-- (più aggressivo) di 20260908180000. Sul progetto reale non ce n'è nessuna:
-- `select count(*) from public.reports` = 0 al momento di questa migration.
create or replace function public.purge_expired_reports()
returns integer
language plpgsql security definer set search_path = public as $$
declare removed integer;
begin
  with gone as (
    delete from public.reports r
     where (r.status = 'resolved'
            and coalesce(r.resolved_at, r.created_at) < now() - interval '90 days')
        -- Segnalazioni su un profilo che nel frattempo è stato cancellato:
        -- non hanno più un soggetto, non devono sopravvivergli.
        or (r.target_kind = 'profile'
            and not exists (select 1 from public.profiles p where p.id::text = r.target_id))
    returning 1
  )
  select count(*) into removed from gone;
  return removed;
end $$;

revoke all on function public.purge_expired_reports() from public, anon, authenticated;

comment on function public.purge_expired_reports() is
  'Cancella le segnalazioni risolte da oltre 90 giorni (contati da '
  'resolved_at; created_at solo per le righe risolte prima di '
  '20260908190000, che non hanno una data di risoluzione nota) e quelle su '
  'un profilo cancellato. Ritorna il numero di righe rimosse. '
  'Job pg_cron: purge-expired-reports.';
