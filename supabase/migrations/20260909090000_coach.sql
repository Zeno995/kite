-- Fase 3 Coach (spec §5 r.113, §7 r.122-126). Tre tabelle e due funzioni:
--   coach_consent   consenso esplicito all'invio delle metriche a DeepSeek
--   coach_insights  cache degli insight generati (chiave: utente+scope+hash prompt)
--   coach_quota     contatore giornaliero per utente (anti-abuso del budget)
--
-- Chi scrive cosa: il client scrive SOLO il proprio consenso; coach_insights
-- e coach_quota sono scritte esclusivamente dalla Edge Function `coach`
-- (service_role). RLS deny-by-default ovunque: coach_quota non ha policy,
-- coach_insights ha solo select own, coach_consent ha select/insert/update own.
--
-- Perché una tabella `coach_consent` e non `profiles.coach_opt_in_at`:
-- `profiles_select` è `for select to authenticated, anon using (true)`
-- (20260804113544_core.sql), quindi una colonna su profiles pubblicherebbe a
-- chiunque — anon incluso — la data in cui l'utente ha acconsentito a un
-- trattamento dati. La tabella dedicata tiene il consenso privato.

create table public.coach_consent (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  opted_in_at timestamptz,
  revoked_at timestamptz,
  updated_at timestamptz not null default now()
);

create table public.coach_insights (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  -- null per gli scope 'period'/'chat'; per 'session' punta alla sessione
  -- pubblicata (le sessioni solo-locali non hanno riga server: in quel caso
  -- resta null e scope_key porta l'id locale).
  session_id text references public.sessions(id) on delete cascade,
  scope text not null check (scope in ('session','period','chat')),
  scope_key text not null check (char_length(scope_key) between 1 and 120),
  prompt_hash text not null check (prompt_hash ~ '^[0-9a-f]{64}$'),
  body jsonb not null,
  model text not null check (char_length(model) between 1 and 60),
  created_at timestamptz not null default now()
);

-- Chiave di cache della Edge Function: stesso utente + stesso scope + stesso
-- prompt => stessa risposta, nessuna seconda chiamata a DeepSeek.
create unique index coach_insights_cache_uidx
  on public.coach_insights (user_id, scope_key, prompt_hash);
create index coach_insights_user_created_idx
  on public.coach_insights (user_id, created_at desc);

create table public.coach_quota (
  user_id uuid not null references public.profiles(id) on delete cascade,
  day date not null,
  calls integer not null default 0 check (calls >= 0),
  primary key (user_id, day)
);

alter table public.coach_consent enable row level security;
alter table public.coach_insights enable row level security;
alter table public.coach_quota enable row level security; -- nessuna policy: solo service_role

create policy coach_consent_select_own on public.coach_consent for select to authenticated
  using (user_id = auth.uid());
create policy coach_consent_insert_own on public.coach_consent for insert to authenticated
  with check (user_id = auth.uid());
create policy coach_consent_update_own on public.coach_consent for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

create policy coach_insights_select_own on public.coach_insights for select to authenticated
  using (user_id = auth.uid());
-- Nessuna policy insert/update/delete: scrive solo la Edge Function `coach`.

-- Consenso attivo = opt-in presente e non successivamente revocato. Il
-- confronto `revoked_at < opted_in_at` copre il caso "revoco e poi riattivo"
-- senza cancellare lo storico del consenso.
create or replace function public.coach_consent_active(p_user uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.coach_consent c
     where c.user_id = p_user
       and c.opted_in_at is not null
       and (c.revoked_at is null or c.revoked_at < c.opted_in_at)
  );
$$;
revoke execute on function public.coach_consent_active(uuid) from public, anon, authenticated;
grant execute on function public.coach_consent_active(uuid) to service_role;

-- Incremento atomico del contatore giornaliero: una sola istruzione, nessuna
-- finestra read-modify-write fra due richieste concorrenti dello stesso
-- utente. Ritorna false quando la quota è esaurita (la ON CONFLICT ... WHERE
-- non aggiorna nulla, quindi RETURNING non produce righe e v_calls resta null).
create or replace function public.coach_quota_consume(p_user uuid, p_limit integer)
returns boolean language plpgsql security definer set search_path = public as $$
declare
  v_calls integer;
begin
  if p_limit <= 0 then
    return false;
  end if;
  insert into public.coach_quota as q (user_id, day, calls)
       values (p_user, current_date, 1)
  on conflict (user_id, day) do update
     set calls = q.calls + 1
   where q.calls < p_limit
  returning q.calls into v_calls;
  return v_calls is not null;
end $$;
revoke execute on function public.coach_quota_consume(uuid, integer) from public, anon, authenticated;
grant execute on function public.coach_quota_consume(uuid, integer) to service_role;
