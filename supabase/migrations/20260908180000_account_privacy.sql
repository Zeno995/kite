-- Ciclo di vita account e privacy (audit 2026-09-05).
--
-- 1. `reports` non aveva né policy di lettura né di cancellazione: chi
--    segnalava non poteva più vedere né ritirare la propria segnalazione
--    (art. 15/17 GDPR) e le righe risolte restavano per sempre con l'id del
--    segnalante e del segnalato (N248).
-- 2. `profiles` non aveva dove registrare consenso e conferma dell'età
--    raccolti al primo accesso (A76/N243).
--
-- La terza voce del piano — `spot_groups.created_by` `not null` senza ON
-- DELETE, che faceva fallire con 23503 qualsiasi cancellazione di un utente
-- che avesse creato un gruppo — è già stata chiusa da
-- `20260908110000_spot_groups_unique.sql` § 4: la colonna è nullable con
-- `on delete set null`. Qui non si ripete la DDL; il vincolo resta però
-- verificato dallo smoke (`tool/sql/smoke_account_privacy.sql`, blocco 4),
-- perché è un prerequisito della Edge Function `delete-account`.

-- ============================================================
-- 1. Consenso e conferma dell'età
-- ============================================================
-- Nullable per definizione: `null` = mai raccolto (account creati prima di
-- questa versione). Nessun default: la data deve essere quella del gesto
-- dell'utente, non quella della migration.
alter table public.profiles
  add column if not exists consent_at timestamptz,
  add column if not exists age_confirmed_at timestamptz;

comment on column public.profiles.consent_at is
  'Momento in cui l''utente ha accettato informativa e termini nella login sheet.';
comment on column public.profiles.age_confirmed_at is
  'Momento in cui l''utente ha confermato di avere l''età minima (16 anni).';

-- ============================================================
-- 2. Accesso e ritiro delle proprie segnalazioni
-- ============================================================
create index if not exists reports_reporter_idx on public.reports (reporter_id, created_at desc);

create policy reports_select_own on public.reports for select to authenticated
  using (reporter_id = auth.uid());

-- Solo finché è aperta: una segnalazione già lavorata dalla moderazione non
-- si cancella con un tap (resta comunque soggetta alla retention sotto).
create policy reports_delete_own on public.reports for delete to authenticated
  using (reporter_id = auth.uid() and status = 'open');

-- ============================================================
-- 3. Retention: 90 giorni dalla risoluzione
-- ============================================================
-- Ritorna il numero di righe rimosse così lo smoke test può verificarlo
-- senza leggere i log del job.
create or replace function public.purge_expired_reports()
returns integer
language plpgsql security definer set search_path = public as $$
declare removed integer;
begin
  with gone as (
    delete from public.reports r
     where (r.status = 'resolved' and r.created_at < now() - interval '90 days')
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

-- Job idempotente: se esiste già (rilancio della migration su un DB nuovo)
-- viene prima rimosso, senza swallow di eccezioni.
select cron.unschedule(jobid) from cron.job where jobname = 'purge-expired-reports';
select cron.schedule('purge-expired-reports', '23 3 * * *',
  $$select public.purge_expired_reports()$$);
