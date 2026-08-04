-- Hardening round 1 su supabase/migrations/20260804114313_social.sql (già
-- pushata, non toccata): 3 finding di una review di sicurezza esterna.
-- La migration precedente NON viene modificata: nuova migration separata.

-- ============================================================
-- FINDING 1 (Critical) — privilege escalation: members_join non vincola
-- role, chiunque puo' inserirsi come 'admin' di qualunque gruppo.
-- ============================================================
drop policy members_join on public.group_members;
create policy members_join on public.group_members for insert to authenticated
  with check (user_id = auth.uid() and role = 'member');
-- La promozione ad admin del creatore arriva con una RPC dedicata in T12.

-- ============================================================
-- FINDING 2 (Important) — block-bypass: un utente bloccato puo' ancora
-- commentare/reagire sulle sessioni di chi l'ha bloccato. La RLS di
-- blocked_users nasconde al bloccato le righe in cui e' vittima
-- (blocked_own e' `using (blocker_id = auth.uid())`), quindi un check
-- diretto su blocked_users dentro la policy non vedrebbe mai quelle righe.
-- Serve un helper security definer che bypassa la RLS di blocked_users.
-- ============================================================
create or replace function public.is_blocked_by(p_owner uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.blocked_users b
                 where b.blocker_id = p_owner and b.blocked_id = auth.uid());
$$;
revoke execute on function public.is_blocked_by(uuid) from public, anon;
grant execute on function public.is_blocked_by(uuid) to authenticated;

drop policy comments_own on public.comments;
create policy comments_own on public.comments for insert to authenticated
  with check (user_id = auth.uid() and exists (select 1 from public.sessions s
              where s.id = session_id and not public.is_blocked_by(s.user_id)));

drop policy reactions_own on public.reactions;
create policy reactions_own on public.reactions for insert to authenticated
  with check (user_id = auth.uid() and exists (select 1 from public.sessions s
              where s.id = session_id and not public.is_blocked_by(s.user_id)));

-- ============================================================
-- FINDING 3 (Minor) — oracle su banned_words: contains_banned_word e'
-- security definer con EXECUTE di default a PUBLIC, anche anon puo'
-- sondare la lista bannata riga per riga.
-- ============================================================
revoke execute on function public.contains_banned_word(text) from public, anon;
grant execute on function public.contains_banned_word(text) to authenticated, service_role;
