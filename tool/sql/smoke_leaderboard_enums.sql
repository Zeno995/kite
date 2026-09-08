-- Smoke test READ-ONLY per 20260906103000_leaderboard_blocks_enums.sql +
-- 20260906103001_leaderboard_nan_filter_fix.sql (A25, parte "enum e limit").
--
-- Gira come ruolo "postgres" via
--   tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_leaderboard_enums.sql
--
-- È l'UNICO dei due smoke di E8.4 che può girare sul DB live: non scrive
-- niente, non semina utenti/spot/sessioni finti, non fa DDL e non tocca la
-- matview (le sole letture prendono AccessShareLock, che non blocca
-- nessuno). I casi che richiedono dati fabbricati — blocchi reciproci
-- (N330) e riga con `value` NaN (A25) — stanno in
-- tool/sql/smoke_leaderboard_blocks.sql, che si rifiuta di partire su un DB
-- con dati reali.
--
-- Nota sulla portata: la validazione degli enum e il clamp di p_limit sono
-- verificati QUI in modo comportamentale, perché non richiedono alcun dato.
-- Il filtro anti-NaN, invece, qui è verificato solo come "è la versione
-- corretta della funzione a essere installata sul target" (ispezione di
-- pg_proc.prosrc): la prova comportamentale richiede una riga NaN e vive
-- nell'altro file.

\set ON_ERROR_STOP on

-- ============================================================
-- 0. Le due funzioni sono quelle riscritte da E8.4: plpgsql, security
--    definer, search_path fisso, e con il predicato anti-NaN corretto
--    (`<> 'NaN'`, non il `value = value` che in Postgres è una tautologia).
-- ============================================================
do $$
declare r record;
begin
  for r in
    select p.oid, p.proname, l.lanname, p.prosecdef, p.proconfig, p.prosrc
      from pg_proc p
      join pg_language l on l.oid = p.prolang
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.proname in ('get_leaderboard', 'get_my_rank')
  loop
    if r.lanname <> 'plpgsql' then
      raise exception '%: attesa language plpgsql (E8.4), trovata %', r.proname, r.lanname;
    end if;
    if not r.prosecdef then
      raise exception '%: dovrebbe restare security definer', r.proname;
    end if;
    if r.proconfig is null or not ('search_path=public' = any(r.proconfig)) then
      raise exception '%: search_path non fissato a public (proconfig %)', r.proname, r.proconfig;
    end if;
    if position('''NaN''' in r.prosrc) = 0 then
      raise exception '%: manca il filtro anti-NaN (20260906103001 non applicata?)', r.proname;
    end if;
    if position('lb.value = lb.value' in r.prosrc) > 0 then
      raise exception '%: contiene ancora il predicato tautologico lb.value = lb.value', r.proname;
    end if;
  end loop;
end $$;

-- ============================================================
-- 1. Enum fuori dominio: 22023 (invalid_parameter_value), non una pagina
--    vuota che il client interpreterebbe come "nessuno in classifica".
-- ============================================================
do $$
begin
  perform * from public.get_leaderboard('anno', 'kite', 'max_jump_m', null, 50);
  raise exception 'get_leaderboard: periodo ''anno'' accettato';
exception when invalid_parameter_value then
  null;
end $$;

do $$
begin
  perform * from public.get_leaderboard('all', 'surf', 'max_jump_m', null, 50);
  raise exception 'get_leaderboard: sport ''surf'' accettato';
exception when invalid_parameter_value then
  null;
end $$;

do $$
begin
  perform * from public.get_leaderboard('all', 'kite', 'drop_privileges', null, 50);
  raise exception 'get_leaderboard: metrica arbitraria accettata';
exception when invalid_parameter_value then
  null;
end $$;

do $$
begin
  perform * from public.get_leaderboard(null, 'kite', 'max_jump_m', null, 50);
  raise exception 'get_leaderboard: periodo null accettato';
exception when invalid_parameter_value then
  null;
end $$;

do $$
begin
  perform * from public.get_my_rank('anno', 'kite', 'max_jump_m', null);
  raise exception 'get_my_rank: periodo ''anno'' accettato';
exception when invalid_parameter_value then
  null;
end $$;

do $$
begin
  perform * from public.get_my_rank('all', 'surf', 'max_jump_m', null);
  raise exception 'get_my_rank: sport ''surf'' accettato';
exception when invalid_parameter_value then
  null;
end $$;

do $$
begin
  perform * from public.get_my_rank('all', 'kite', 'nope', null);
  raise exception 'get_my_rank: metrica arbitraria accettata';
exception when invalid_parameter_value then
  null;
end $$;

-- ============================================================
-- 2. p_limit clampato a 1..200, non propagato nudo al LIMIT.
--    Prima di E8.4 `p_limit = -1` sollevava 2201W ("LIMIT must not be
--    negative") e un p_limit enorme lasciava passare l'intera classifica.
--    Le asserzioni sono formulate come "non solleva" + "mai più di 200
--    righe", così restano vere sia sul live (classifica popolata) sia su
--    un'istanza vuota (0 righe).
-- ============================================================
do $$
declare n int;
begin
  select count(*) into n from public.get_leaderboard('all', 'kite', 'max_jump_m', null, 100000);
  if n > 200 then
    raise exception 'get_leaderboard: p_limit 100000 non clampato, % righe', n;
  end if;

  select count(*) into n from public.get_leaderboard('all', 'kite', 'max_jump_m', null, -1);
  if n > 1 then
    raise exception 'get_leaderboard: p_limit -1 dovrebbe clampare a 1, % righe', n;
  end if;

  select count(*) into n from public.get_leaderboard('all', 'kite', 'max_jump_m', null, 0);
  if n > 1 then
    raise exception 'get_leaderboard: p_limit 0 dovrebbe clampare a 1, % righe', n;
  end if;

  select count(*) into n from public.get_leaderboard('all', 'kite', 'max_jump_m', null, null);
  if n > 50 then
    raise exception 'get_leaderboard: p_limit null dovrebbe valere 50, % righe', n;
  end if;
end $$;

-- ============================================================
-- 3. Anon: get_my_rank con auth.uid() null → 0 righe, non un errore.
--    Sola lettura, nessun dato necessario.
-- ============================================================
begin;
set local role anon;

do $$
declare n int;
begin
  select count(*) into n from public.get_my_rank('all', 'kite', 'max_jump_m', null);
  if n <> 0 then
    raise exception 'get_my_rank (anon): attese 0 righe, trovate %', n;
  end if;
end $$;

reset role;
rollback;

\echo 'SMOKE LEADERBOARD ENUMS: tutti i controlli superati.'
