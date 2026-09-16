-- Moderazione degli spot proposti. Approvazione da dashboard Supabase:
-- nessun ruolo admin nel DB, nessun grant ad authenticated, nessuna
-- schermata nell'app. Queste tre funzioni sono la sola superficie.

create or replace function public.spot_approve(p_spot uuid)
returns void
language sql security definer set search_path = public as $$
  update public.spots
     set status = 'public', rejected_reason = null
   where id = p_spot;
$$;

create or replace function public.spot_reject(p_spot uuid, p_reason text)
returns void
language sql security definer set search_path = public as $$
  update public.spots
     set status = 'rejected', rejected_reason = left(btrim(p_reason), 200)
   where id = p_spot;
$$;

-- `p_pending` viene fuso in `p_canonical` e poi CANCELLATO.
--
-- L'ordine non è negoziabile: spot_groups e wind_alerts hanno
-- `on delete cascade` verso spots, mentre sessions e profiles.home_spot_id
-- hanno `on delete set null`. Cancellare per primo distruggerebbe gruppi e
-- allerte invece di migrarli.
--
-- Due collisioni, entrambe reali:
--  - spot_groups ha un UNIQUE su spot_id (20260908110000): se entrambi gli
--    spot hanno un gruppo, i membri vanno fusi nel gruppo canonico e quello
--    pending cancellato, non ripuntato;
--  - wind_alerts ha un limite per utente con upsert (20260914100000): se
--    l'utente ha un'allerta su entrambi, quella sul pending si cancella.
create or replace function public.spot_merge(p_pending uuid, p_canonical uuid)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_pending_group uuid;
  v_canonical_group uuid;
begin
  if p_pending = p_canonical then
    raise exception 'spot_merge: pending e canonico coincidono (%)', p_pending;
  end if;
  if not exists (select 1 from public.spots where id = p_canonical and status = 'public') then
    raise exception 'spot_merge: il canonico % non esiste o non e'' pubblico', p_canonical;
  end if;

  -- 1. FK "set null": semplice ripuntamento.
  update public.sessions set spot_id = p_canonical where spot_id = p_pending;
  update public.profiles set home_spot_id = p_canonical where home_spot_id = p_pending;

  -- 2. Gruppi: unique su spot_id.
  select id into v_pending_group   from public.spot_groups where spot_id = p_pending;
  select id into v_canonical_group from public.spot_groups where spot_id = p_canonical;

  if v_pending_group is not null then
    if v_canonical_group is null then
      update public.spot_groups set spot_id = p_canonical where id = v_pending_group;
    else
      -- Fonde i membri senza promuovere nessuno: chi arriva entra come
      -- 'member', e chi è già dentro resta com'è.
      insert into public.group_members (group_id, user_id, role)
      select v_canonical_group, gm.user_id, 'member'
        from public.group_members gm
       where gm.group_id = v_pending_group
      on conflict (group_id, user_id) do nothing;
      delete from public.spot_groups where id = v_pending_group;
    end if;
  end if;

  -- 3. Allerte: una per utente per spot.
  delete from public.wind_alerts wa
   where wa.spot_id = p_pending
     and exists (select 1 from public.wind_alerts other
                  where other.spot_id = p_canonical and other.user_id = wa.user_id);
  update public.wind_alerts set spot_id = p_canonical where spot_id = p_pending;

  -- 4. Solo ora la riga può sparire senza portarsi via nulla.
  delete from public.spots where id = p_pending;
end;
$$;

-- Nessun grant ad authenticated o anon: solo service_role (che ha il bypass)
-- può eseguirle. Il revoke da public è esplicito perché il default di
-- Postgres su una funzione nuova è EXECUTE a public.
revoke execute on function public.spot_approve(uuid) from public, anon, authenticated;
revoke execute on function public.spot_reject(uuid, text) from public, anon, authenticated;
revoke execute on function public.spot_merge(uuid, uuid) from public, anon, authenticated;
grant execute on function public.spot_approve(uuid) to service_role;
grant execute on function public.spot_reject(uuid, text) to service_role;
grant execute on function public.spot_merge(uuid, uuid) to service_role;
