-- Riassegnazione di un device token tra account (E10.7, round di fix 1).
--
-- Il problema: `device_tokens` ha la primary key sul token (un dispositivo,
-- una riga) e policy RLS own-only. Quando A esce e B entra sullo *stesso*
-- telefono, APNs restituisce a B lo stesso token, e l'upsert del client
-- diventa `on conflict (token) do update` su una riga con `user_id = A`
-- mentre `auth.uid()` e' B: `device_tokens_update_own` valuta la USING sulla
-- riga esistente, fallisce, e Postgres solleva 42501. Effetti: B non riceve
-- mai un alert, e la riga di A sopravvive, quindi le notifiche di A
-- continuano ad arrivare su un telefono che ora e' di B — contenuto
-- consegnato all'account sbagliato.
--
-- La correzione: un percorso server. `device_tokens_register` e' security
-- definer, quindi puo' togliere di mezzo la riga del vecchio proprietario,
-- ma non e' un buco: rifiuta ogni chiamata in cui `p_user` non e'
-- esattamente `auth.uid()`, quindi nessuno puo' registrare un token per
-- conto di altri (lo stesso invariante che le policy own-only garantiscono
-- sulla scrittura diretta). Sottrarre un token a un altro account richiede
-- di conoscerne il valore, che non lascia mai il dispositivo che l'ha
-- generato; e l'unico effetto sarebbe smettere di ricevere notifiche su un
-- dispositivo che comunque non e' piu' quello — esattamente cio' che deve
-- succedere quando il telefono cambia proprietario.
--
-- Nessuna tabella e nessuna policy toccata: 20260912100000_notifications.sql
-- e' gia' applicata e resta com'e'.

create or replace function public.device_tokens_register(
  p_user uuid,
  p_token text,
  p_platform text,
  p_environment text
) returns void
language plpgsql
security definer
set search_path = public
as $$
declare v_caller uuid := auth.uid();
begin
  if v_caller is null or p_user is distinct from v_caller then
    raise exception 'device_tokens_register: si registra solo il proprio dispositivo'
      using errcode = '42501';
  end if;

  -- Il dispositivo ha cambiato account: la riga precedente non deve
  -- sopravvivere, altrimenti le notifiche del vecchio utente continuerebbero
  -- ad arrivare qui.
  delete from public.device_tokens
   where token = p_token and user_id <> v_caller;

  insert into public.device_tokens (token, user_id, platform, environment, updated_at)
  values (p_token, v_caller, p_platform, p_environment, now())
  on conflict (token) do update
     set user_id = v_caller,
         platform = excluded.platform,
         environment = excluded.environment,
         updated_at = now();
end $$;

revoke execute on function public.device_tokens_register(uuid, text, text, text) from public, anon;
grant execute on function public.device_tokens_register(uuid, text, text, text) to authenticated;
