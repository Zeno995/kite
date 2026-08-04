-- Hardening round 1 su supabase/migrations/20260804113544_core.sql (già
-- pushata, non toccata): 1 Important + 2 minor da una review di sicurezza
-- esterna verificata live sul DB. La migration precedente NON viene
-- modificata: nuova migration separata.

-- ============================================================
-- FINDING 1 (Important) — sessions_own e' `for all`: un UPDATE diretto via
-- REST su qualunque colonna (sport, duration_s, started_at...) bypassa
-- update_session_meta e il LWW, violando l'immutabilita' post-publish
-- (spec §4.2, gia' recepita nel contratto T9: sessioni pubblicate niente
-- policy update, retry via insert-or-ignore, metadati solo via RPC).
-- ============================================================
drop policy sessions_own on public.sessions;
create policy sessions_select_own on public.sessions for select to authenticated
  using (user_id = auth.uid());
create policy sessions_insert_own on public.sessions for insert to authenticated
  with check (user_id = auth.uid());
create policy sessions_delete_own on public.sessions for delete to authenticated
  using (user_id = auth.uid());
-- niente policy update: modifiche solo via update_session_meta (security definer, LWW)

-- ============================================================
-- FINDING 2 (Minor) — update_session_meta eseguibile da anon (default
-- EXECUTE a PUBLIC su ogni funzione appena creata).
-- ============================================================
revoke execute on function public.update_session_meta(text, text, smallint, text, timestamptz) from public, anon;
grant execute on function public.update_session_meta(text, text, smallint, text, timestamptz) to authenticated;

-- ============================================================
-- FINDING 3 (Minor, buco reale) — session_gear_own_write non verifica la
-- proprieta' del gear: si puo' agganciare gear altrui alla propria
-- sessione. Manca anche la policy delete che serve a replaceSessionGear
-- della sync (T9).
-- ============================================================
drop policy session_gear_own_write on public.session_gear;
create policy session_gear_own_write on public.session_gear for insert to authenticated
  with check (exists (select 1 from public.sessions s where s.id = session_id and s.user_id = auth.uid())
          and exists (select 1 from public.gear g where g.id = gear_id and g.user_id = auth.uid()));
create policy session_gear_own_delete on public.session_gear for delete to authenticated
  using (exists (select 1 from public.sessions s where s.id = session_id and s.user_id = auth.uid()));
