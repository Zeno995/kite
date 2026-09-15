## E0 — Baseline, CI e osservabilità

Mettere in sicurezza il punto di partenza: lavoro pendente committato, migration di integrità applicata al DB live, tooling DB senza password in argv e con backup, analyzer stretto, CI che esegue le tre suite (Dart, Swift, Deno), guard sulle build release senza backend, logging strutturato al posto dei `catch (_)` muti, crash reporting Sentry, keep-alive Supabase resiliente e runbook di rotazione dei segreti.

**Ordine e dipendenze:** E0.1 → E0.2 → E0.3 → E0.4 → E0.5 → E0.6 → E0.7 → E0.8 → E0.9. Nessuna dipendenza da altri epic (E0 è il primo); tutti gli epic successivi dipendono da E0.4 (analyzer stretto: ogni task nuovo nasce con `unawaited`/tipi espliciti) e da E0.7 (`KiteLog` è il logger che ogni `catch (e, st)` successivo deve usare). Stato verificato il 2026-09-05: branch `feat/release-readiness` già creato, working tree con i fix di agosto non committati; DB live con 8 migration applicate (ultima `20260804172633`) e `session_metrics` vuota (0 righe); `swift test` 37 verdi, `deno test` 16 verdi, `flutter test` 360 verdi; con la config analyzer stretta il repo produce 16 issue reali (misurato su copia in scratchpad).

**Difetti coperti:**

- E0.1 — nessun uid nuovo (rende effettivi in git i fix A1, A2, A3, A4, A7, A31, A101 già presenti nel working tree).
- E0.2 — N111 migration integrity_hardening mai pushata, CHECK `not valid` senza VALIDATE.
- E0.3 — N110 password DB in argv e `source .env`; N195 nessun backup DB/storage.
- E0.4 — N17 analyzer con soli lint di default (niente strict-casts, unawaited/discarded futures).
- E0.5 — A85 nessuna CI; N202 Flutter SDK non pinnato; N203 dipendenze indietro, build_daemon ritirato, niente dependabot.
- E0.6 — A46 build release senza `--dart-define`: backend spento in silenzio e copy "offline" falsa nel login sheet.
- E0.7 — N191 (parte 1) nessun logging, 17 `catch (_)` muti.
- E0.8 — completa N191 (parte 2): Sentry, handler globale errori, simboli.
- E0.9 — N196 keep-alive Supabase disabilitabile dopo 60 giorni e senza alert; N192 rotazione segreti non documentata.

---

### Task E0.1: Commit del lavoro pendente (fix audit agosto + tooling deploy Ad Hoc)

**Chiude:** — (nessun uid nuovo; porta in git i fix A1, A2, A3, A4, A7, A31, A101 e il tooling `DEPLOY.md`/`scripts/deploy_adhoc.sh`)
**Files:**
- Modify (già modificati nel working tree, da committare): `android/app/src/main/AndroidManifest.xml`, `ios/KiteWatch/Info.plist`, `ios/Runner/Info.plist`, `ios/Runner.xcodeproj/project.pbxproj`, `lib/data/db.dart`, `lib/ui/screens/home/home_screen.dart`, `lib/ui/screens/onboarding/step3_home_spot.dart`, `test/ui/home_test.dart`, `test/ui/onboarding_test.dart`, `tool/add_watch_target.rb`
- Create (già presenti, untracked): `DEPLOY.md`, `scripts/deploy_adhoc.sh`, `ios/ExportOptions-AdHoc.plist`, `ios/Flutter/Watch.xcconfig`, `ios/KiteWatch/Assets.xcassets/`, `test/data/migration_v2_interrupted_test.dart`
- Test: `test/data/migration_v2_interrupted_test.dart`, `test/ui/home_test.dart`, `test/ui/onboarding_test.dart` (esistenti)
**Interfaces:**
- Consumes: —
- Produces: HEAD pulito su `feat/release-readiness` da cui partono tutti i task seguenti. NON committare qui `supabase/migrations/20260828090000_integrity_hardening.sql` (va in E0.2 insieme al push) né `docs/notes/2026-09-05-release-audit.md` (va nel commit del piano).

- [ ] **Step 1: Scrivi il test che fallisce** — i test esistono già nel working tree; questo task non introduce codice nuovo. Verifica che i tre file di test coprano i fix che si stanno committando:

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
git diff --stat
git status --short
grep -n "interrupted\|idempot" test/data/migration_v2_interrupted_test.dart | head -5
grep -n "Continue without one\|senza home spot\|FULL FORECAST" test/ui/onboarding_test.dart test/ui/home_test.dart | head -5
```

- [ ] **Step 2: Esegui e verifica che fallisca** — non applicabile (nessun codice nuovo). In sostituzione, prova che la suite passa SOLO col working tree e fallirebbe senza: `git stash push -- lib/data/db.dart test/data/migration_v2_interrupted_test.dart` non è necessario; basta la review del diff:

```bash
git diff lib/data/db.dart | head -80          # migrazione v1→v2 dentro transaction + idempotente
git diff ios/KiteWatch/Info.plist             # UIBackgroundModes location + NSMotionUsageDescription
git diff android/app/src/main/AndroidManifest.xml   # INTERNET
git diff ios/Runner/Info.plist                # NSPhotoLibraryUsageDescription
```

Atteso: nessun file estraneo al perimetro dei 7 fix + tooling; nessuna credenziale nel diff (`git diff | grep -i "eyJ\|password\|secret"` vuoto).

- [ ] **Step 3: Implementazione minima** — nessuna modifica di codice. Se `flutter analyze` o `flutter test` segnalano qualcosa, il fix va fatto qui prima del commit (mai committare rosso).

- [ ] **Step 4: Esegui e verifica che passi**

```bash
flutter analyze            # atteso: No issues found!
flutter test               # atteso: All tests passed! (360)
swift test --package-path ios/KiteWatchCore 2>&1 | grep Executed | tail -1   # atteso: 37 tests, 0 failures
```

- [ ] **Step 5: Commit** — tre commit logici, nell'ordine:

```bash
git add android/app/src/main/AndroidManifest.xml ios/KiteWatch/Info.plist ios/Runner/Info.plist \
        lib/data/db.dart test/data/migration_v2_interrupted_test.dart
git commit -m "fix(audit): background location + motion usage sul watch, INTERNET Android, photo library, migrazione v1→v2 atomica e idempotente (A1 A2 A3 A4 A7)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"

git add lib/ui/screens/home/home_screen.dart lib/ui/screens/onboarding/step3_home_spot.dart \
        test/ui/home_test.dart test/ui/onboarding_test.dart
git commit -m "fix(home): fascia spot collassata senza home spot, onboarding step 3 con 'Continue without one' (A101)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"

git add DEPLOY.md scripts/deploy_adhoc.sh ios/ExportOptions-AdHoc.plist ios/Flutter/Watch.xcconfig \
        ios/KiteWatch/Assets.xcassets ios/Runner.xcodeproj/project.pbxproj tool/add_watch_target.rb
git commit -m "build(ios): deploy Ad Hoc OTA con watch app, versione watch allineata a FLUTTER_BUILD_NUMBER (A31)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E0.2: Migration di integrità sul DB live + promozione dei CHECK

**Chiude:** N111
**Files:**
- Create: `supabase/migrations/20260905090000_integrity_validate.sql`
- Create: `tool/sql/smoke_integrity_hardening.sql`
- Create: `tool/sql/bonifica_session_metrics.sql`
- Commit (già scritta, untracked): `supabase/migrations/20260828090000_integrity_hardening.sql` (non modificarla: viene pushata così com'è)
- Test: `tool/sql/smoke_integrity_hardening.sql` (transazione + rollback sul DB live, stessa tecnica di `tool/sql/smoke_core_hardening.sql`)
**Interfaces:**
- Consumes: `tool/db.sh push|psql` (versione attuale, E0.3 lo riscrive dopo), helper `public.is_blocked_by(uuid)` da `20260804120041_social_hardening.sql`, trigger `blocked_users_sever_follows` e policy `follows_own`/`sessions_followers_select` dalla migration di agosto.
- Produces: DB live con 10 migration applicate (`supabase_migrations.schema_migrations` termina con `20260905090000`); gli 8 CHECK di `session_metrics` sono `VALID` (E1 e E2 possono contare sul fatto che il server rifiuta NaN/fuori range). Convenzione per gli smoke SQL successivi: `do $$ … exception when check_violation|insufficient_privilege then null; end $$;` per i casi che DEVONO fallire.

- [ ] **Step 1: Scrivi il test che fallisce** — `tool/sql/smoke_integrity_hardening.sql`:

```sql
-- Smoke test per 20260828090000_integrity_hardening + 20260905090000_integrity_validate.
-- Gira come ruolo "postgres" via `tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_integrity_hardening.sql`.
-- Stessa tecnica di smoke_core_hardening.sql: transazione + rollback, utenti finti in
-- auth.users dentro la transazione, `set local role` + set_config per impersonare
-- authenticated, blocchi do/exception per i casi che DEVONO fallire.

\set ON_ERROR_STOP on

begin;

-- ============================================================
-- Setup (ruolo postgres): utenti A e B + spot.
-- ============================================================
insert into auth.users (id, email) values
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'user-a-int@smoke.test'),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'user-b-int@smoke.test');

insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('cccccccc-cccc-4ccc-8ccc-cccccccccccc', 'Smoke Spot Integrity', 45.4, 9.2, 'IT', 'community', 'smoke');

-- Sessione "followers" di A.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","role":"authenticated"}', true);

insert into public.sessions
  (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values
  ('sess-int-a-0001', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'kite',
   'cccccccc-cccc-4ccc-8ccc-cccccccccccc', now(), 1200, 'followers', now());

-- ============================================================
-- 1. NaN su max_jump_m rifiutato (è il valore che schiaccia leaderboard_mv)
-- ============================================================
do $$
begin
  insert into public.session_metrics (session_id, max_jump_m, metrics)
  values ('sess-int-a-0001', 'NaN'::double precision, '{}'::jsonb);
  raise exception 'session_metrics_max_jump_plausible: NaN accettato';
exception when check_violation then
  null;
end $$;

-- 2. 999 kn rifiutato
do $$
begin
  insert into public.session_metrics (session_id, max_speed_kn, metrics)
  values ('sess-int-a-0001', 999, '{}'::jsonb);
  raise exception 'session_metrics_max_speed_plausible: 999 kn accettato';
exception when check_violation then
  null;
end $$;

-- 3. media > picco rifiutata
do $$
begin
  insert into public.session_metrics (session_id, avg_speed_kn, max_speed_kn, metrics)
  values ('sess-int-a-0001', 30, 20, '{}'::jsonb);
  raise exception 'session_metrics_avg_le_max: media 30 con picco 20 accettata';
exception when check_violation then
  null;
end $$;

-- 4. Valori plausibili accettati (il CHECK non deve bloccare l'uso normale)
insert into public.session_metrics
  (session_id, distance_m, max_speed_kn, avg_speed_kn, jump_count, max_jump_m, total_airtime_s, foil_time_s, metrics)
values
  ('sess-int-a-0001', 12000, 28.5, 16.2, 12, 9.4, 30.1, 0, '{}'::jsonb);

-- ============================================================
-- 5. Il blocco recide la follow: B segue A, poi A blocca B.
-- ============================================================
select set_config('request.jwt.claims', '{"sub":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb","role":"authenticated"}', true);
insert into public.follows (follower_id, followee_id)
values ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');

select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","role":"authenticated"}', true);
insert into public.blocked_users (blocker_id, blocked_id)
values ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');

reset role;
do $$
begin
  if exists (select 1 from public.follows
              where follower_id = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
                and followee_id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa') then
    raise exception 'sever_follows_on_block: la follow B→A è sopravvissuta al blocco';
  end if;
end $$;

-- 6. B (bloccato) non può ricreare la follow: RLS with check → 42501
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb","role":"authenticated"}', true);
do $$
begin
  insert into public.follows (follower_id, followee_id)
  values ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
  raise exception 'follows_own: follow ricreata nonostante il blocco';
exception when insufficient_privilege then
  null;
end $$;

-- 7. B non vede la sessione "followers" di A
do $$
begin
  if exists (select 1 from public.sessions where id = 'sess-int-a-0001') then
    raise exception 'sessions_followers_select: sessione followers di A visibile al bloccato';
  end if;
end $$;

reset role;
rollback;
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
tool/db.sh psql -Atc "select version from supabase_migrations.schema_migrations order by 1" | tail -1
# atteso: 20260804172633 (8 migration, la 20260828090000 NON è applicata)
tool/db.sh psql -Atc "select count(*) from public.session_metrics"   # atteso: 0 (nessuna bonifica necessaria)
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_integrity_hardening.sql
# atteso: ERROR:  session_metrics_max_jump_plausible: NaN accettato  (nessun CHECK sul DB live oggi)
```

- [ ] **Step 3: Implementazione minima** — `supabase/migrations/20260905090000_integrity_validate.sql`:

```sql
-- Promozione dei CHECK introdotti NOT VALID in 20260828090000_integrity_hardening.
-- Verificato il 2026-09-05: session_metrics ha 0 righe sul DB live, quindi non
-- c'è nulla da bonificare. Il blocco `do` è la cintura: se in futuro questa
-- migration girasse su un DB con righe fuori range, si ferma con un messaggio
-- che rimanda a tool/sql/bonifica_session_metrics.sql invece di fallire a metà
-- su un VALIDATE anonimo.

do $$
declare
  bad integer;
begin
  select count(*) into bad
    from public.session_metrics
   where (distance_m is not null and not (distance_m >= 0 and distance_m <= 500000 and distance_m <> 'NaN'::double precision))
      or (max_speed_kn is not null and not (max_speed_kn >= 0 and max_speed_kn <= 80 and max_speed_kn <> 'NaN'::double precision))
      or (avg_speed_kn is not null and not (avg_speed_kn >= 0 and avg_speed_kn <= 80 and avg_speed_kn <> 'NaN'::double precision))
      or (avg_speed_kn is not null and max_speed_kn is not null and avg_speed_kn > max_speed_kn)
      or (jump_count is not null and not (jump_count >= 0 and jump_count <= 10000))
      or (max_jump_m is not null and not (max_jump_m >= 0 and max_jump_m <= 40 and max_jump_m <> 'NaN'::double precision))
      or (total_airtime_s is not null and not (total_airtime_s >= 0 and total_airtime_s <= 86400 and total_airtime_s <> 'NaN'::double precision))
      or (foil_time_s is not null and not (foil_time_s >= 0 and foil_time_s <= 86400 and foil_time_s <> 'NaN'::double precision));
  if bad > 0 then
    raise exception 'integrity_validate: % righe di session_metrics fuori range — eseguire prima tool/sql/bonifica_session_metrics.sql', bad;
  end if;
end $$;

alter table public.session_metrics validate constraint session_metrics_distance_plausible;
alter table public.session_metrics validate constraint session_metrics_max_speed_plausible;
alter table public.session_metrics validate constraint session_metrics_avg_speed_plausible;
alter table public.session_metrics validate constraint session_metrics_avg_le_max;
alter table public.session_metrics validate constraint session_metrics_jump_count_plausible;
alter table public.session_metrics validate constraint session_metrics_max_jump_plausible;
alter table public.session_metrics validate constraint session_metrics_airtime_plausible;
alter table public.session_metrics validate constraint session_metrics_foil_time_plausible;
```

`tool/sql/bonifica_session_metrics.sql` (script una tantum, NON una migration; data honesty: il valore fuori range diventa NULL → in UI "—", mai un numero "aggiustato"):

```sql
-- Bonifica una tantum delle metriche fuori range PRIMA di 20260905090000_integrity_validate.
-- Uso: tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/bonifica_session_metrics.sql
-- Azzeramento a NULL (data honesty: in UI compare "—"), mai un valore corretto a mano.
begin;

update public.session_metrics set distance_m = null
 where distance_m is not null and not (distance_m >= 0 and distance_m <= 500000 and distance_m <> 'NaN'::double precision);
update public.session_metrics set max_speed_kn = null
 where max_speed_kn is not null and not (max_speed_kn >= 0 and max_speed_kn <= 80 and max_speed_kn <> 'NaN'::double precision);
update public.session_metrics set avg_speed_kn = null
 where avg_speed_kn is not null and not (avg_speed_kn >= 0 and avg_speed_kn <= 80 and avg_speed_kn <> 'NaN'::double precision);
update public.session_metrics set avg_speed_kn = null
 where avg_speed_kn is not null and max_speed_kn is not null and avg_speed_kn > max_speed_kn;
update public.session_metrics set jump_count = null
 where jump_count is not null and not (jump_count >= 0 and jump_count <= 10000);
update public.session_metrics set max_jump_m = null
 where max_jump_m is not null and not (max_jump_m >= 0 and max_jump_m <= 40 and max_jump_m <> 'NaN'::double precision);
update public.session_metrics set total_airtime_s = null
 where total_airtime_s is not null and not (total_airtime_s >= 0 and total_airtime_s <= 86400 and total_airtime_s <> 'NaN'::double precision);
update public.session_metrics set foil_time_s = null
 where foil_time_s is not null and not (foil_time_s >= 0 and foil_time_s <= 86400 and foil_time_s <> 'NaN'::double precision);

refresh materialized view concurrently public.leaderboard_mv;
commit;
```

(`public.leaderboard_mv` e il suo unique index `leaderboard_mv_period_sport_spot_metric_user_uidx` sono definiti in `supabase/migrations/20260804115519_leaderboard.sql:20,105`: `refresh … concurrently` è legittimo.)

- [ ] **Step 4: Esegui e verifica che passi**

```bash
# Prova in transazione delle due migration, nell'ordine, senza toccare il DB:
tool/db.sh psql -v ON_ERROR_STOP=1 -c begin \
  -f supabase/migrations/20260828090000_integrity_hardening.sql \
  -f supabase/migrations/20260905090000_integrity_validate.sql \
  -c rollback
# atteso: ALTER TABLE ×8, CREATE FUNCTION, CREATE TRIGGER, CREATE POLICY ×2, DO, ALTER TABLE ×8, ROLLBACK — nessun ERROR

tool/db.sh push
# atteso: "Applying migration 20260828090000_integrity_hardening.sql", "Applying migration 20260905090000_integrity_validate.sql", "Finished supabase db push."

tool/db.sh psql -Atc "select version from supabase_migrations.schema_migrations order by 1" | tail -2
# atteso: 20260828090000 / 20260905090000
tool/db.sh psql -Atc "select conname, convalidated from pg_constraint where conrelid = 'public.session_metrics'::regclass and contype = 'c' order by 1"
# atteso: 8 righe, tutte `t`

tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_integrity_hardening.sql
# atteso: nessun ERROR, ultima riga ROLLBACK
```

- [ ] **Step 5: Commit**

```bash
git add supabase/migrations/20260828090000_integrity_hardening.sql \
        supabase/migrations/20260905090000_integrity_validate.sql \
        tool/sql/smoke_integrity_hardening.sql tool/sql/bonifica_session_metrics.sql
git commit -m "feat(db): CHECK plausibilità session_metrics validati e blocco che recide le follow, pushati al DB live (N111, A25, A26)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E0.3: `tool/db.sh` — credenziali fuori da argv, parser `.env`, dump/restore e backup settimanale

**Chiude:** N110, N195
**Files:**
- Modify: `tool/db.sh:1-41` (riscrittura completa)
- Modify: `tool/gen_env_app.sh:17-24` (stesso parser al posto di `source`)
- Create: `.github/workflows/db-backup.yml`
- Modify: `.gitignore:60-63` (aggiunge `backups/`)
- Modify: `DEPLOY.md:146` (nuova sezione "Backup e restore" in coda)
- Modify: `docs/notes/dev-setup.md:21-30`
- Test: `test/tool/db_sh_test.dart`
**Interfaces:**
- Consumes: —
- Produces: `tool/db.sh {push|psql|dump|restore <file>}`, variabili d'ambiente opzionali `KITE_ENV_FILE` (default `<repo>/.env`) e `KITE_BACKUP_DIR` (default `<repo>/backups`), funzione bash `load_env` (parser chiave=valore senza `source`) riusata da `tool/gen_env_app.sh` (E0.8 vi aggiunge `SENTRY_DSN`). Ogni task SQL successivo (E1, E8, E9, E10) usa `tool/db.sh psql -v ON_ERROR_STOP=1 -c begin -f <file> -c rollback` e `tool/db.sh push` senza cambiare comando.
**Prerequisito [UTENTE]:** per il workflow settimanale di backup: su GitHub → Settings → Secrets and variables → Actions creare i secret `SUPABASE_DB_PASSWORD`, `SUPABASE_ACCESS_TOKEN` (da https://supabase.com/dashboard/account/tokens), `BACKUP_PASSPHRASE` (frase lunga, conservata nel password manager) e le variabili `SUPABASE_PROJECT_REF=xwjmljzunlhhexthtsuf`, `DB_BACKUP_ENABLED=true`. Senza `DB_BACKUP_ENABLED` il job resta saltato (verde), il codice compila e i test passano comunque.

- [ ] **Step 1: Scrivi il test che fallisce** — `test/tool/db_sh_test.dart`:

```dart
// Test di contratto per tool/db.sh: gira lo script vero con stub di psql/
// supabase/pg_dump nel PATH (stessa idea di test/tool/import_spots_test.dart:
// niente rete, niente DB). Verifica che la password NON compaia in argv
// (N110: visibile in `ps`/history) e che `.env` non venga eseguito come shell.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String _kStub = r'''#!/bin/sh
echo "ARGV: $*"
echo "PGPASSWORD: ${PGPASSWORD:-unset}"
echo "HACK: ${HACK:-unset}"
''';

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('kite_db_sh_');
  });
  tearDown(() async {
    await tmp.delete(recursive: true);
  });

  Future<ProcessResult> runDbSh(List<String> args) async {
    final File envFile = File('${tmp.path}/.env')
      ..writeAsStringSync(
        '# commento\n'
        'SUPABASE_PROJECT_REF=testref\n'
        'SUPABASE_DB_PASSWORD="s3cret-pw"\n'
        'HACK=\$(touch ${tmp.path}/pwned)\n',
      );
    final Directory bin = Directory('${tmp.path}/bin')..createSync();
    for (final String name in const ['psql', 'supabase', 'pg_dump', 'pg_restore']) {
      final File stub = File('${bin.path}/$name')..writeAsStringSync(_kStub);
      await Process.run('chmod', ['+x', stub.path]);
    }
    return Process.run(
      'bash',
      ['tool/db.sh', ...args],
      environment: <String, String>{
        'PATH': '${bin.path}:${Platform.environment['PATH']}',
        'KITE_ENV_FILE': envFile.path,
        'KITE_BACKUP_DIR': '${tmp.path}/backups',
        'HOME': tmp.path,
      },
    );
  }

  test('psql: URL senza password, password solo in PGPASSWORD', () async {
    final ProcessResult r = await runDbSh(['psql', '-c', 'select 1']);
    expect(r.exitCode, 0, reason: r.stderr.toString());
    final String out = r.stdout.toString();
    expect(out, contains('ARGV: postgresql://postgres@db.testref.supabase.co:5432/postgres -c select 1'));
    expect(out, contains('PGPASSWORD: s3cret-pw'));
    expect(out, isNot(contains('s3cret-pw@')));
  });

  test('push: --db-url senza password', () async {
    final ProcessResult r = await runDbSh(['push']);
    expect(r.exitCode, 0, reason: r.stderr.toString());
    expect(r.stdout.toString(), contains('ARGV: db push --db-url postgresql://postgres@db.testref.supabase.co:5432/postgres'));
    expect(r.stdout.toString(), isNot(contains('s3cret-pw@')));
  });

  test('.env non viene eseguito come shell: $(...) resta letterale', () async {
    final ProcessResult r = await runDbSh(['psql', '-c', 'select 1']);
    expect(r.exitCode, 0, reason: r.stderr.toString());
    expect(File('${tmp.path}/pwned').existsSync(), isFalse);
    expect(r.stdout.toString(), contains('HACK: \$(touch ${tmp.path}/pwned)'));
  });

  test('dump: pg_dump custom format in KITE_BACKUP_DIR, URL senza password', () async {
    final ProcessResult r = await runDbSh(['dump']);
    expect(r.exitCode, 0, reason: r.stderr.toString());
    final String out = r.stdout.toString();
    expect(out, contains('ARGV: postgresql://postgres@db.testref.supabase.co:5432/postgres -Fc --no-owner --no-privileges -n public -n auth -f ${tmp.path}/backups/kite_'));
    expect(out, isNot(contains('s3cret-pw@')));
  });

  test('restore senza KITE_CONFIRM_RESTORE=yes si rifiuta', () async {
    final ProcessResult r = await runDbSh(['restore', '${tmp.path}/x.dump']);
    expect(r.exitCode, 1);
    expect(r.stderr.toString(), contains('KITE_CONFIRM_RESTORE=yes'));
  });

  test('comando sconosciuto elenca i comandi disponibili', () async {
    final ProcessResult r = await runDbSh(['nope']);
    expect(r.exitCode, 1);
    expect(r.stderr.toString(), contains('push | psql | dump | restore'));
  });
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
flutter test test/tool/db_sh_test.dart
```

Atteso: i 6 test falliscono — il primo con `Expected: contains 'ARGV: postgresql://postgres@db.testref…'` / `Actual: 'ARGV: postgresql://postgres:s3cret-pw@…'` (oggi `KITE_ENV_FILE` è ignorato e db.sh esce con "manca …/.env" o usa il `.env` reale: in entrambi i casi rosso).

- [ ] **Step 3: Implementazione minima** — `tool/db.sh` (riscrittura):

```bash
#!/usr/bin/env bash
# Wrapper per operazioni DB su Supabase remoto (progetto reale, niente stack
# locale). Legge .env dalla repo root (o da $KITE_ENV_FILE) SENZA `source`,
# mette la password in PGPASSWORD e delega a `supabase db push` / `psql` /
# `pg_dump` / `pg_restore`. Uso:
#   tool/db.sh push                     # applica supabase/migrations/*.sql
#   tool/db.sh psql -c 'select 1'       # passthrough argomenti extra a psql
#   tool/db.sh dump                     # backups/kite_<UTC>.dump (pg_dump -Fc, public+auth)
#   KITE_CONFIRM_RESTORE=yes tool/db.sh restore backups/kite_<UTC>.dump
#
# Perché niente URL con password (N110): l'argv di psql/supabase è leggibile
# in `ps aux` e finisce nella history della shell. PGPASSWORD è letta da
# psql, pg_dump, pg_restore e dal driver pgx della CLI Supabase.
# Perché niente `source .env`: un .env manomesso eseguirebbe comandi
# arbitrari. Il parser sotto è lo stesso contratto di `_loadEnv` in
# tool/import_spots.dart (chiave=valore, commenti #, virgolette opzionali).
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
env_file="${KITE_ENV_FILE:-$repo_root/.env}"
backup_dir="${KITE_BACKUP_DIR:-$repo_root/backups}"

if [[ ! -f "$env_file" ]]; then
  echo "tool/db.sh: manca $env_file (copiare da .env.example e compilare)" >&2
  exit 1
fi

load_env() {
  local line key value
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line#"${line%%[![:space:]]*}"}"
    [[ -z "$line" || "$line" == \#* ]] && continue
    [[ "$line" == *=* ]] || continue
    key="${line%%=*}"
    value="${line#*=}"
    key="${key%"${key##*[![:space:]]}"}"
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"
    if [[ ${#value} -ge 2 && ( "$value" == \"*\" || "$value" == \'*\' ) ]]; then
      value="${value:1:${#value}-2}"
    fi
    [[ "$key" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue
    printf -v "$key" '%s' "$value"
    export "$key"
  done < "$env_file"
}
load_env

: "${SUPABASE_PROJECT_REF:?SUPABASE_PROJECT_REF mancante in $env_file}"
: "${SUPABASE_DB_PASSWORD:?SUPABASE_DB_PASSWORD mancante in $env_file}"

export PGPASSWORD="$SUPABASE_DB_PASSWORD"
DB_URL="postgresql://postgres@db.${SUPABASE_PROJECT_REF}.supabase.co:5432/postgres"

cmd="${1:-}"
shift || true

case "$cmd" in
  push)
    supabase db push --db-url "$DB_URL" "$@"
    ;;
  psql)
    psql "$DB_URL" "$@"
    ;;
  dump)
    mkdir -p "$backup_dir"
    out="$backup_dir/kite_$(date -u +%Y%m%dT%H%M%SZ).dump"
    pg_dump "$DB_URL" -Fc --no-owner --no-privileges -n public -n auth -f "$out" "$@"
    echo "tool/db.sh: dump scritto in $out"
    ;;
  restore)
    file="${1:-}"
    if [[ -z "$file" ]]; then
      echo "tool/db.sh: uso: KITE_CONFIRM_RESTORE=yes tool/db.sh restore <file.dump>" >&2
      exit 1
    fi
    if [[ "${KITE_CONFIRM_RESTORE:-}" != "yes" ]]; then
      echo "tool/db.sh: restore DISTRUTTIVO sul DB live ($SUPABASE_PROJECT_REF). Rilanciare con KITE_CONFIRM_RESTORE=yes" >&2
      exit 1
    fi
    pg_restore --no-owner --no-privileges -n public --clean --if-exists -d "$DB_URL" "$file"
    ;;
  *)
    echo "tool/db.sh: comando sconosciuto '$cmd' (usare: push | psql | dump | restore <file>)" >&2
    exit 1
    ;;
esac
```

`tool/gen_env_app.sh:17-24` — sostituire il blocco `set -a; source …; set +a` con lo stesso `load_env` (copiare la funzione così com'è, 20 righe: due script, nessuna libreria condivisa da sourcing — è proprio il `source` che si sta eliminando):

```bash
load_env() {
  local line key value
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line#"${line%%[![:space:]]*}"}"
    [[ -z "$line" || "$line" == \#* ]] && continue
    [[ "$line" == *=* ]] || continue
    key="${line%%=*}"
    value="${line#*=}"
    key="${key%"${key##*[![:space:]]}"}"
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"
    if [[ ${#value} -ge 2 && ( "$value" == \"*\" || "$value" == \'*\' ) ]]; then
      value="${value:1:${#value}-2}"
    fi
    [[ "$key" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue
    printf -v "$key" '%s' "$value"
    export "$key"
  done < "$env_file"
}
load_env
```

`.github/workflows/db-backup.yml`:

```yaml
name: DB backup

# Il free tier Supabase non ha backup automatici (N195). Ogni domenica: dump
# schema+dati via CLI (pg_dump nella versione giusta, dentro docker), copia del
# bucket `tracks`, cifratura simmetrica, artifact 90 giorni. Repo pubblico:
# l'artifact è scaricabile da chiunque abbia accesso in lettura, per questo
# NON viene mai caricato in chiaro. Restore: DEPLOY.md § Backup e restore.
# Gate su vars.DB_BACKUP_ENABLED: finché l'utente non configura i secret il
# job resta saltato (verde), nessun fallimento fantasma.
on:
  schedule:
    - cron: '0 3 * * 0'
  workflow_dispatch:

permissions:
  contents: read

jobs:
  backup:
    if: ${{ vars.DB_BACKUP_ENABLED == 'true' }}
    runs-on: ubuntu-latest
    env:
      SUPABASE_ACCESS_TOKEN: ${{ secrets.SUPABASE_ACCESS_TOKEN }}
      SUPABASE_DB_PASSWORD: ${{ secrets.SUPABASE_DB_PASSWORD }}
      PROJECT_REF: ${{ vars.SUPABASE_PROJECT_REF }}
    steps:
      - uses: supabase/setup-cli@v1
        with:
          version: 2.106.0

      - name: Dump schema + dati
        run: |
          DB_URL="postgresql://postgres:${SUPABASE_DB_PASSWORD}@db.${PROJECT_REF}.supabase.co:5432/postgres"
          mkdir -p backup
          supabase db dump --db-url "$DB_URL" -f backup/schema.sql
          supabase db dump --db-url "$DB_URL" --data-only -f backup/data.sql

      - name: Copia bucket tracks e avatars
        run: |
          supabase link --project-ref "$PROJECT_REF"
          mkdir -p backup/storage
          supabase storage cp -r ss:///tracks backup/storage/tracks --linked || echo "bucket tracks vuoto o assente"
          supabase storage cp -r ss:///avatars backup/storage/avatars --linked || echo "bucket avatars vuoto o assente"

      - name: Cifra
        env:
          BACKUP_PASSPHRASE: ${{ secrets.BACKUP_PASSPHRASE }}
        run: |
          tar czf backup.tgz backup
          printf '%s' "$BACKUP_PASSPHRASE" | gpg --batch --yes --symmetric --cipher-algo AES256 \
            --passphrase-fd 0 -o "kite-backup-$(date -u +%Y%m%d).tgz.gpg" backup.tgz
          rm -rf backup backup.tgz

      - uses: actions/upload-artifact@v4
        with:
          name: kite-backup-${{ github.run_id }}
          path: kite-backup-*.tgz.gpg
          retention-days: 90
          if-no-files-found: error
```

`.gitignore` — dopo la riga `supabase/.temp/`:

```
# Dump locali di tool/db.sh dump (contengono dati utente, mai committati)
backups/
```

`DEPLOY.md` — nuova sezione in coda:

```markdown
## Backup e restore

Il free tier Supabase non fa backup. Due livelli:

- **Locale, a comando**: `tool/db.sh dump` → `backups/kite_<UTC>.dump`
  (pg_dump custom format, schemi `public` + `auth`, senza owner/grant).
  Da lanciare **prima di ogni `tool/db.sh push`** e prima di ogni script in
  `tool/sql/` che scrive. `backups/` è gitignored.
- **Settimanale, GitHub Actions**: `.github/workflows/db-backup.yml`
  (domenica 03:00 UTC) — schema + dati + bucket `tracks`/`avatars`, cifrati
  con `BACKUP_PASSPHRASE`, artifact 90 giorni. Richiede i secret
  `SUPABASE_DB_PASSWORD`, `SUPABASE_ACCESS_TOKEN`, `BACKUP_PASSPHRASE` e le
  variabili `SUPABASE_PROJECT_REF`, `DB_BACKUP_ENABLED=true`. Vale il vincolo
  dei 60 giorni senza push dei workflow schedulati (vedi § Keep-alive).

Restore da dump locale (DISTRUTTIVO, ricrea `public` dal dump):

```bash
KITE_CONFIRM_RESTORE=yes tool/db.sh restore backups/kite_<UTC>.dump
```

Restore da artifact GitHub: scaricare, `gpg -d kite-backup-<data>.tgz.gpg > b.tgz`,
`tar xzf b.tgz`, poi `tool/db.sh psql -v ON_ERROR_STOP=1 -f backup/schema.sql`
su un progetto vuoto e `-f backup/data.sql`; i file storage si ricaricano con
`supabase storage cp -r backup/storage/tracks ss:///tracks --linked`.
```

`docs/notes/dev-setup.md:21-30` — aggiornare la sezione "Operazioni DB":

```markdown
## Operazioni DB

`tool/db.sh` legge `.env` (parser chiave=valore, niente `source`) e passa la
password SOLO via `PGPASSWORD`: l'URL di connessione non contiene credenziali,
quindi non finisce in `ps` né nella history.

```sh
tool/db.sh push               # applica supabase/migrations/*.sql
tool/db.sh psql -c 'select 1' # passthrough di argomenti extra a psql
tool/db.sh psql -f file.sql
tool/db.sh dump               # backups/kite_<UTC>.dump — prima di ogni push
```

Restore e backup settimanale: `DEPLOY.md` § Backup e restore.
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
flutter test test/tool/db_sh_test.dart          # atteso: 6 test verdi
ruby -ryaml -e 'YAML.load_file(".github/workflows/db-backup.yml"); puts "yaml ok"'
bash -n tool/db.sh tool/gen_env_app.sh
tool/db.sh psql -Atc 'select 1'                  # atteso: 1 (PGPASSWORD funziona con psql)
tool/db.sh push --dry-run                        # atteso: "Remote database is up to date." (pgx legge PGPASSWORD)
tool/db.sh dump && ls -la backups/               # atteso: kite_<UTC>.dump > 0 byte
pg_restore --list backups/kite_*.dump | grep -c "TABLE DATA public"   # atteso: >= 10
tool/gen_env_app.sh && cat .env.app              # atteso: SUPABASE_URL= e SUPABASE_ANON_KEY= valorizzate
git status --short | grep backups                # atteso: vuoto (gitignored)
```

Se `tool/db.sh push --dry-run` fallisse con errore di autenticazione (driver che ignora `PGPASSWORD`), la via che resta fuori da argv è `~/.pgpass`: in `push)` scrivere un file temporaneo `db.<ref>.supabase.co:5432:postgres:postgres:<password>` con `chmod 600`, esportare `PGPASSFILE` verso quel file e cancellarlo in `trap … EXIT`. Mai `-p`/`--password` (torna in argv). Documentare l'esito reale nel messaggio di commit.

- [ ] **Step 5: Commit**

```bash
git add tool/db.sh tool/gen_env_app.sh .github/workflows/db-backup.yml .gitignore DEPLOY.md docs/notes/dev-setup.md test/tool/db_sh_test.dart
git commit -m "fix(tooling): db.sh senza password in argv né source .env, dump/restore e backup settimanale cifrato (N110, N195)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E0.4: Analyzer stretto (strict-casts/inference/raw-types, unawaited/discarded futures)

**Chiude:** N17
**Files:**
- Modify: `analysis_options.yaml:10-25`
- Modify: `lib/main.dart:1-6` (import `dart:async`), `lib/main.dart:98-100`
- Modify: `lib/ui/screens/profile/profile_screen.dart:54` (import), `:130`
- Modify: `lib/ui/screens/session/session_detail_screen.dart:24` (import), `:1204`
- Modify: `lib/ui/screens/session/jump_replay_screen.dart:28` (import), `:125`, `:157`, `:234`, `:241`, `:343`
- Modify: `lib/data/community/leaderboard_providers.dart:96`, `:116`
- Modify: `lib/data/community/spot_repository.dart:256`
- Modify: `lib/data/sync/supabase_sync_api.dart:88`
- Modify: `test/data/feed_repository_test.dart:151-152`, `:279`
- Modify: `test/data/session_providers_test.dart:19-22`
- Test: `flutter analyze --fatal-infos` (è il gate stesso) + suite intera invariata
**Interfaces:**
- Consumes: —
- Produces: `analysis_options.yaml` con `strict-casts`, `strict-inference`, `strict-raw-types`, lint `unawaited_futures`, `discarded_futures`, `avoid_dynamic_calls`, `cancel_subscriptions`, `close_sinks`. Da qui in poi ogni `Future` non atteso va marcato `unawaited(...)` (import `dart:async`) e ogni `rpc`/`from` con tipo esplicito; E0.5 mette `flutter analyze --fatal-infos` in CI.

- [ ] **Step 1: Scrivi il test che fallisce** — il "test" è la configurazione stessa: `analysis_options.yaml` (contenuto completo):

```yaml
# Analyzer in modalità stretta (N17): cast impliciti da dynamic, inferenza
# fallita e tipi raw diventano errori; Future scartati o non attesi diventano
# lint. La CI (E0.5) gira `flutter analyze --fatal-infos`, quindi qui ogni
# info è bloccante.
include: package:flutter_lints/flutter.yaml

analyzer:
  language:
    strict-casts: true
    strict-inference: true
    strict-raw-types: true

linter:
  rules:
    - unawaited_futures
    - discarded_futures
    - avoid_dynamic_calls
    - cancel_subscriptions
    - close_sinks
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
flutter analyze --fatal-infos
```

Atteso: `16 issues found.` — 4 `inference_failure_on_function_invocation` (`rpc` in leaderboard_providers.dart:96,116, spot_repository.dart:256, supabase_sync_api.dart:88), 9 `discarded_futures` (main.dart:99, profile_screen.dart:130, jump_replay_screen.dart:125,157,234,241,343, session_detail_screen.dart:1204, session_providers_test.dart:21), 3 `inference_failure_on_collection_literal` (feed_repository_test.dart:151,152,279). Esito misurato oggi su copia del repo; se il conteggio differisce, l'elenco stampato è la lista da chiudere.

- [ ] **Step 3: Implementazione minima**

`lib/main.dart` — aggiungere `import 'dart:async';` come prima riga e:

```dart
  void _kickSync() {
    unawaited(ref.read(syncServiceProvider)?.drainOnce());
  }
```

`lib/ui/screens/profile/profile_screen.dart` — aggiungere `import 'dart:async';` prima di `import 'dart:typed_data';` (riga 54) e alla riga 130:

```dart
void _showToleranceSheet(BuildContext context, KiteColors colors) {
  unawaited(showModalBottomSheet<void>(
    context: context,
```

(chiudere la parentesi di `unawaited(` dopo la `)` finale di `showModalBottomSheet`.)

`lib/ui/screens/session/session_detail_screen.dart` — `import 'dart:async';` prima della riga 24 e stesso wrapping `unawaited(showModalBottomSheet<void>(…))` alla riga 1204.

`lib/ui/screens/session/jump_replay_screen.dart` — `import 'dart:async';` prima di `import 'dart:math' as math;` (riga 28); poi:

```dart
    _entrance.addStatusListener(_maybeStartPbSweep);
    unawaited(_entrance.forward());                       // riga 125
```
```dart
      _pbSweepStarted = true;
      unawaited(_pbSweep.forward());                      // riga 157
```
```dart
    unawaited(controller.forward());                      // riga 234
```
```dart
  void _fireApexHaptic() {
    try {
      unawaited(HapticFeedback.lightImpact());            // riga 241 (E0.7 lo riscrive con KiteLog)
    } catch (_) {
      // Test-safe no-op — see doc comment above.
    }
  }
```
```dart
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_pbSweep.forward());       // riga 343
      });
```

`lib/data/community/leaderboard_providers.dart:96` e `:116` — tipo esplicito, semantica invariata (il cast `as List` a valle resta):

```dart
    final dynamic result = await _client.rpc<dynamic>(
      'get_leaderboard',
```
```dart
    final dynamic result = await _client.rpc<dynamic>(
      'get_my_rank',
```

`lib/data/community/spot_repository.dart:256`:

```dart
    final dynamic result = await _client.rpc<dynamic>('join_spot_group', params: {'p_spot_id': spotId});
```

`lib/data/sync/supabase_sync_api.dart:88`:

```dart
    await _client.rpc<dynamic>(
      'update_session_meta',
```

`test/data/feed_repository_test.dart:151-152`:

```dart
    'reactions': reactionsField ?? const <dynamic>[],
    'comments': commentsField ?? const <dynamic>[],
```

e alla riga 279: `reactionsField: const <dynamic>[],`.

`test/data/session_providers_test.dart:19-22`:

```dart
  tearDown(() async {
    container.dispose();
    await db.close();
  });
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
flutter analyze --fatal-infos     # atteso: No issues found!
flutter test                      # atteso: All tests passed! (366 con E0.3)
```

- [ ] **Step 5: Commit**

```bash
git add analysis_options.yaml lib/main.dart lib/ui/screens/profile/profile_screen.dart \
        lib/ui/screens/session/session_detail_screen.dart lib/ui/screens/session/jump_replay_screen.dart \
        lib/data/community/leaderboard_providers.dart lib/data/community/spot_repository.dart \
        lib/data/sync/supabase_sync_api.dart test/data/feed_repository_test.dart test/data/session_providers_test.dart
git commit -m "chore(analyzer): strict-casts/inference/raw-types + unawaited/discarded_futures, 16 punti sistemati (N17)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E0.5: CI (Dart, Swift, Deno, shellcheck), Flutter pinnato, dependabot, upgrade patch

**Chiude:** A85, N202, N203
**Files:**
- Create: `.github/workflows/ci.yml`
- Create: `.github/dependabot.yml`
- Create: `.fvmrc`
- Modify: `pubspec.yaml:21-22` (vincolo `flutter:`), `pubspec.yaml:37-64` (versioni patch), `pubspec.lock` (rigenerato), `ios/Podfile.lock` (rigenerato da `pod install`)
- Modify: `scripts/deploy_adhoc.sh:57-63` (check versione Flutter nel preflight)
- Modify: `ios/Runner.xcodeproj/xcshareddata/xcschemes/KiteWatch.xcscheme:30-31` — NON toccare (Testables vuoto è opzionale nel finding; i test Swift girano via SwiftPM, non via scheme)
- Test: `test/tool/flutter_pin_test.dart`
**Interfaces:**
- Consumes: `flutter analyze --fatal-infos` verde da E0.4; `tool/db.sh`/`tool/gen_env_app.sh`/`scripts/deploy_adhoc.sh` da E0.3 (passano shellcheck).
- Produces: workflow `CI` su `push`/`pull_request` con job `flutter`, `swift`, `deno`, `shell`; `.fvmrc` `{"flutter": "3.41.7"}` come unica fonte della versione (letta da pubspec test, deploy preflight e CI); dependabot `pub` + `github-actions` settimanale con i major di `flutter_riverpod`/`go_router` ignorati (migrazioni pianificate a parte). Ogni task successivo che tocca `pubspec.yaml` deve restare dentro `flutter: ">=3.41.7 <3.42.0"`.
**Prerequisito [UTENTE]:** dopo il push del branch, su GitHub → Settings → Branches → aggiungere `CI / flutter`, `CI / swift`, `CI / deno` come required status check per `develop` (facoltativo ma è ciò che rende la CI un gate). Il codice e i test passano anche senza.

- [ ] **Step 1: Scrivi il test che fallisce** — `test/tool/flutter_pin_test.dart`:

```dart
// N202: la versione Flutter deve essere pinnata in tre posti coerenti fra
// loro — .fvmrc (fonte), pubspec environment.flutter (vincolo pub), e il
// preflight di scripts/deploy_adhoc.sh (check a runtime). Questo test tiene
// insieme i tre file senza rete e senza eseguire flutter.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('.fvmrc esiste e pinna una versione stable x.y.z', () {
    final File fvmrc = File('.fvmrc');
    expect(fvmrc.existsSync(), isTrue, reason: 'manca .fvmrc');
    final Map<String, dynamic> json = jsonDecode(fvmrc.readAsStringSync()) as Map<String, dynamic>;
    expect(json['flutter'], matches(RegExp(r'^\d+\.\d+\.\d+$')));
  });

  test('pubspec environment.flutter è [pin, minor successivo)', () {
    final String pin = (jsonDecode(File('.fvmrc').readAsStringSync()) as Map<String, dynamic>)['flutter'] as String;
    final List<String> parts = pin.split('.');
    final String nextMinor = '${parts[0]}.${int.parse(parts[1]) + 1}.0';
    final String pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('flutter: ">=$pin <$nextMinor"'));
  });

  test('deploy preflight legge la versione da .fvmrc', () {
    final String script = File('scripts/deploy_adhoc.sh').readAsStringSync();
    expect(script, contains('.fvmrc'));
    expect(script, contains('flutter --version'));
  });

  test('CI pinna la stessa versione di .fvmrc', () {
    final String pin = (jsonDecode(File('.fvmrc').readAsStringSync()) as Map<String, dynamic>)['flutter'] as String;
    final String ci = File('.github/workflows/ci.yml').readAsStringSync();
    expect(ci, contains('flutter-version: $pin'));
  });
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
flutter test test/tool/flutter_pin_test.dart
```

Atteso: 4 test rossi, il primo con `manca .fvmrc`.

- [ ] **Step 3: Implementazione minima**

`.fvmrc`:

```json
{
  "flutter": "3.41.7"
}
```

`pubspec.yaml:21-22`:

```yaml
environment:
  sdk: ^3.11.5
  flutter: ">=3.41.7 <3.42.0"
```

`pubspec.yaml` versioni (patch/minor risolvibili da `flutter pub outdated` del 2026-09-05): `drift: ^2.34.4`, `go_router: ^17.5.0`, `supabase_flutter: ^2.17.2`, `image: ^4.9.2`, `sqlite3: ^3.5.2`. Poi:

```bash
flutter pub upgrade                 # risolve i patch (gotrue 2.27.2, realtime_client 2.13.0, storage_client 2.8.0, postgrest 2.9.1)
dart pub upgrade build_daemon       # sblocca build_daemon 4.1.3 (ritirato) → ultima non ritirata
flutter pub outdated | grep -i retracted   # atteso: vuoto
cd ios && pod install && cd ..      # allinea Podfile.lock ai plugin aggiornati
```

`.github/dependabot.yml`:

```yaml
version: 2
updates:
  - package-ecosystem: pub
    directory: /
    schedule:
      interval: weekly
      day: monday
    open-pull-requests-limit: 5
    ignore:
      # Migrazioni pianificate a parte (API breaking): riverpod 3, go_router 18.
      - dependency-name: flutter_riverpod
        update-types: ["version-update:semver-major"]
      - dependency-name: go_router
        update-types: ["version-update:semver-major"]
  - package-ecosystem: github-actions
    directory: /
    schedule:
      interval: weekly
      day: monday
```

`.github/workflows/ci.yml`:

```yaml
name: CI

on:
  push:
    branches: [develop, main, 'feat/**', 'fix/**']
  pull_request:

concurrency:
  group: ci-${{ github.ref }}
  cancel-in-progress: true

permissions:
  contents: read

jobs:
  flutter:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: subosito/flutter-action@v2
        with:
          channel: stable
          flutter-version: 3.41.7
          cache: true
      - run: flutter pub get
      - run: flutter analyze --fatal-infos
      - run: flutter test --reporter expanded

  swift:
    # KiteWatchCore dichiara macOS fra le piattaforme: la suite XCTest gira
    # nativa senza simulatore watchOS.
    runs-on: macos-15
    steps:
      - uses: actions/checkout@v4
      - run: swift test --package-path ios/KiteWatchCore

  deno:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: denoland/setup-deno@v2
        with:
          deno-version: v2.x
      - run: deno test supabase/functions/weather/lib_test.ts

  shell:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - run: shellcheck -S warning tool/db.sh tool/gen_env_app.sh scripts/deploy_adhoc.sh
```

`scripts/deploy_adhoc.sh` — nel preflight, dopo il check disco (riga 63):

```bash
EXPECTED_FLUTTER=$(sed -n 's/.*"flutter": *"\([0-9.]*\)".*/\1/p' .fvmrc)
ACTUAL_FLUTTER=$(flutter --version 2>/dev/null | awk 'NR==1 {print $2}')
[[ "$ACTUAL_FLUTTER" == "$EXPECTED_FLUTTER" ]] \
  || die "Flutter $ACTUAL_FLUTTER installato, .fvmrc richiede $EXPECTED_FLUTTER.
   Con un engine diverso Podfile.lock e Generated.xcconfig cambiano e l'IPA non è riproducibile."
ok "flutter $ACTUAL_FLUTTER (= .fvmrc)"
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
flutter test test/tool/flutter_pin_test.dart     # atteso: 4 verdi
flutter analyze --fatal-infos                    # atteso: No issues found! (dopo l'upgrade: se supabase_flutter 2.17 deprecasse qualcosa, sistemare qui)
flutter test                                     # atteso: All tests passed!
ruby -ryaml -e 'YAML.load_file(".github/workflows/ci.yml"); YAML.load_file(".github/dependabot.yml"); puts "yaml ok"'
bash -n scripts/deploy_adhoc.sh
./scripts/deploy_adhoc.sh --no-upload 2>&1 | sed -n '1,12p'   # atteso: riga "✓ flutter 3.41.7 (= .fvmrc)" nel preflight (può poi fermarsi ai profili: non è questo il test)
git diff pubspec.lock | grep -c "^+.*version:"   # atteso: > 0 (patch applicati)
```

- [ ] **Step 5: Commit**

```bash
git add .fvmrc .github/workflows/ci.yml .github/dependabot.yml pubspec.yaml pubspec.lock ios/Podfile.lock \
        scripts/deploy_adhoc.sh test/tool/flutter_pin_test.dart
git commit -m "ci: workflow analyze/test Dart, Swift, Deno, shellcheck; Flutter 3.41.7 pinnato; dependabot; upgrade patch supabase/drift/go_router (A85, N202, N203)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E0.6: Guard sulle build release senza backend e copy onesta nel login sheet

**Chiude:** A46
**Files:**
- Create: `lib/app_bootstrap.dart`
- Create: `lib/ui/screens/misconfigured_build_screen.dart`
- Modify: `lib/main.dart:19-31`
- Modify: `lib/ui/foundation/widgets/login_sheet.dart:23-28`, `:113-114`, `:131`, `:134`
- Modify: `test/ui/login_sheet_test.dart:87-114`
- Modify: `docs/notes/dev-setup.md:9-19`
- Test: `test/app_bootstrap_test.dart`, `test/ui/login_sheet_test.dart`
**Interfaces:**
- Consumes: `SupabaseEnv.configured` (`lib/data/remote/supabase_env.dart:12`), `kiteDarkTheme`, `KiteText`, `context.kiteColors`.
- Produces: `enum BackendMode { configured, devOffline, releaseMisconfigured }`, `BackendMode resolveBackendMode({required bool configured, required bool releaseMode})`, getter `BackendMode get currentBackendMode`, widget `MisconfiguredBuildApp` (costanti `title`, `body`). `login_sheet.dart`: costante `_kBackendMissingExplainer` al posto di `_kOfflineExplainer` (E7 la porta in ARB). `main()` ora ha un ramo di uscita anticipata prima di `Supabase.initialize`, da preservare in E0.8.

- [ ] **Step 1: Scrivi il test che fallisce** — `test/app_bootstrap_test.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/app_bootstrap.dart';
import 'package:kite/ui/screens/misconfigured_build_screen.dart';

void main() {
  group('resolveBackendMode (A46)', () {
    test('define presenti → configured, in debug e in release', () {
      expect(resolveBackendMode(configured: true, releaseMode: false), BackendMode.configured);
      expect(resolveBackendMode(configured: true, releaseMode: true), BackendMode.configured);
    });

    test('nessun define in debug → devOffline (tracking senza login, spec §8)', () {
      expect(resolveBackendMode(configured: false, releaseMode: false), BackendMode.devOffline);
    });

    test('nessun define in release → releaseMisconfigured (build da non distribuire)', () {
      expect(resolveBackendMode(configured: false, releaseMode: true), BackendMode.releaseMisconfigured);
    });

    test('suite di test: nessun define e non release → devOffline', () {
      expect(currentBackendMode, BackendMode.devOffline);
    });
  });

  testWidgets('MisconfiguredBuildApp: titolo, causa e comando di rebuild, nessuna tab bar', (tester) async {
    await tester.pumpWidget(const MisconfiguredBuildApp());
    await tester.pumpAndSettle();
    expect(find.text(MisconfiguredBuildApp.title), findsOneWidget);
    expect(find.textContaining('SUPABASE_URL'), findsOneWidget);
    expect(find.textContaining('dart-define-from-file=.env.app'), findsOneWidget);
    expect(find.byType(BottomNavigationBar), findsNothing);
  });
}
```

E in `test/ui/login_sheet_test.dart:87-114` sostituire il secondo test con:

```dart
    testWidgets(
      'backend not configured: sheet says the BUILD lacks a backend (not '
      '"offline"), no Apple button, tap-outside dismiss resolves false',
      (tester) async {
        bool? result;
        await tester.pumpWidget(
          _harness(overrides: [], onResult: (bool r) => result = r),
        );

        await tester.tap(find.text('trigger'));
        await tester.pumpAndSettle();

        expect(find.text('Accedi'), findsOneWidget);
        expect(find.textContaining('compilata senza backend'), findsOneWidget);
        // A46: nessun check di rete esiste, quindi "serve una connessione"
        // sarebbe una bugia — la copy deve parlare della build.
        expect(find.textContaining('Serve una connessione'), findsNothing);
        expect(find.byType(SignInWithAppleButton), findsNothing);

        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();

        expect(result, isFalse);
      },
    );
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
flutter test test/app_bootstrap_test.dart test/ui/login_sheet_test.dart
```

Atteso: `test/app_bootstrap_test.dart` non compila (`Target of URI doesn't exist: 'package:kite/app_bootstrap.dart'`); in login_sheet_test il test "backend not configured" fallisce su `find.textContaining('compilata senza backend')` → `Expected: exactly one matching candidate / Actual: _TextWidgetFinder:<Found 0 widgets>`.

- [ ] **Step 3: Implementazione minima**

`lib/app_bootstrap.dart`:

```dart
/// Decide cosa fa `main()` prima di `runApp` in base a com'è stata compilata
/// la build (A46). Tre esiti, uno solo dei quali è un errore:
///
/// - [BackendMode.configured]: `--dart-define-from-file=.env.app` presente →
///   Supabase inizializzato, app completa.
/// - [BackendMode.devOffline]: nessun define, build debug/profile o suite di
///   test → app offline-only, zero crash (spec §8, tracking senza login).
/// - [BackendMode.releaseMisconfigured]: nessun define in una build RELEASE →
///   errore di packaging (archive da Xcode senza rigenerare Generated.xcconfig,
///   `flutter build ipa` a mano): l'app mostra solo [MisconfiguredBuildApp],
///   così un tester non può scambiare una build rotta per "feed vuoto".
library;

import 'package:flutter/foundation.dart';

import 'data/remote/supabase_env.dart';

enum BackendMode { configured, devOffline, releaseMisconfigured }

/// Pura: testabile senza toccare `kReleaseMode`.
BackendMode resolveBackendMode({required bool configured, required bool releaseMode}) {
  if (configured) return BackendMode.configured;
  return releaseMode ? BackendMode.releaseMisconfigured : BackendMode.devOffline;
}

BackendMode get currentBackendMode =>
    resolveBackendMode(configured: SupabaseEnv.configured, releaseMode: kReleaseMode);
```

`lib/ui/screens/misconfigured_build_screen.dart`:

```dart
/// Unica schermata di una build release compilata senza backend (A46). Non è
/// una schermata di prodotto: non ha navigazione, non ha retry — l'unica
/// azione possibile è ricompilare. Copy in italiano hardcoded di proposito:
/// la vede solo chi distribuisce la build, mai un utente App Store (E7 non
/// la localizza).
library;

import 'package:flutter/material.dart';

import '../foundation/theme.dart';
import '../foundation/tokens.dart';
import '../foundation/typography.dart';
import '../foundation/widgets/kite_context.dart';

class MisconfiguredBuildApp extends StatelessWidget {
  const MisconfiguredBuildApp({super.key});

  static const String title = 'Build non configurata';
  static const String body =
      'Questa build è stata compilata senza SUPABASE_URL e SUPABASE_ANON_KEY: '
      'login, feed, meteo e sync non possono funzionare. Non è un problema di rete.\n\n'
      'Ricompila con scripts/deploy_adhoc.sh oppure con '
      'flutter build ipa --release --dart-define-from-file=.env.app '
      '(mai Product > Archive da Xcode senza prima rigenerare Generated.xcconfig).';

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Kite',
      theme: kiteLightTheme,
      darkTheme: kiteDarkTheme,
      themeMode: ThemeMode.system,
      home: Builder(
        builder: (BuildContext context) {
          final KiteColors colors = context.kiteColors;
          return Scaffold(
            backgroundColor: colors.bgInk,
            body: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(KiteSpacing.s5),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(title, style: KiteText.titleSm(color: colors.textPrimary)),
                    const SizedBox(height: KiteSpacing.s3),
                    Text(body, style: KiteText.body(color: colors.textSecondary)),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
```

(`bgInk` è il token di sfondo base in `lib/ui/foundation/tokens.dart:45`; `bgRaised` (:51) è quello dei sheet.)

`lib/main.dart:19-31`:

```dart
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final BackendMode backendMode = currentBackendMode;
  if (backendMode == BackendMode.releaseMisconfigured) {
    // A46: una release senza define era una build "sana" all'apparenza ma
    // offline-only, senza alcun segnale. È un errore di packaging, non uno
    // stato d'uso: si mostra la schermata di errore e nient'altro.
    runApp(const MisconfiguredBuildApp());
    return;
  }
  // Backend condizionale: senza --dart-define-from-file=.env.app una build
  // debug parte offline-only, zero crash (spec §8 — tracking senza login).
  if (backendMode == BackendMode.configured) {
    await Supabase.initialize(
      url: SupabaseEnv.url,
      publishableKey: SupabaseEnv.anonKey,
    );
  }
```

con gli import `import 'app_bootstrap.dart';` e `import 'ui/screens/misconfigured_build_screen.dart';`.

`lib/ui/foundation/widgets/login_sheet.dart:23-28`:

```dart
/// Data-honesty copy (global-constraints.md) for when
/// [supabaseClientProvider] is `null`. That is a compile-time fact (no
/// `--dart-define`), NOT a network state — the app has no reachability check
/// (A46), so the copy names the build, never "offline".
const String _kBackendMissingExplainer =
    'Accesso non disponibile: questa build è stata compilata senza backend. '
    'Il tracking resta libero.';
```

e alle righe 113-134: `final bool backendMissing = repo == null;`, `backendMissing ? _kBackendMissingExplainer : _kExplainer`, `if (!backendMissing) ...[`.

`docs/notes/dev-setup.md:9-19` — aggiungere dopo il blocco run:

```markdown
### Build release

Sempre e solo via script: `./scripts/deploy_adhoc.sh --no-upload` (Ad Hoc) —
il preflight rifiuta di partire senza `.env.app`. Se proprio serve a mano:

```sh
tool/gen_env_app.sh && flutter build ipa --release --dart-define-from-file=.env.app
```

**Mai Product > Archive da Xcode**: `ios/Flutter/Generated.xcconfig` riusa i
`DART_DEFINES` dell'ultima build, che può essere stata un `flutter run` senza
define. Una release compilata così mostra solo la schermata "Build non
configurata" (`lib/ui/screens/misconfigured_build_screen.dart`) invece di
fingere un feed vuoto. Dettagli: `DEPLOY.md`.
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
flutter test test/app_bootstrap_test.dart test/ui/login_sheet_test.dart   # atteso: verdi
flutter analyze --fatal-infos && flutter test                             # atteso: 0 issue, suite verde
flutter build ios --release --no-codesign 2>&1 | tail -2                  # atteso: build ok (senza define: al lancio mostrerebbe MisconfiguredBuildApp)
```

- [ ] **Step 5: Commit**

```bash
git add lib/app_bootstrap.dart lib/ui/screens/misconfigured_build_screen.dart lib/main.dart \
        lib/ui/foundation/widgets/login_sheet.dart test/app_bootstrap_test.dart test/ui/login_sheet_test.dart docs/notes/dev-setup.md
git commit -m "fix(bootstrap): release senza dart-define mostra 'Build non configurata', login sheet non finge di essere offline (A46)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E0.7: `KiteLog` e fine dei `catch (_)` muti

**Chiude:** N191
**Files:**
- Create: `lib/core/kite_log.dart`
- Modify: `lib/ui/foundation/widgets/report_block_sheet.dart:110`, `:155`
- Modify: `lib/ui/foundation/widgets/mini_profile_sheet.dart:107`
- Modify: `lib/ui/foundation/widgets/login_sheet.dart:79`
- Modify: `lib/ui/screens/feed/post_detail_screen.dart:98`
- Modify: `lib/ui/screens/profile/profile_screen.dart:520`, `:551`
- Modify: `lib/ui/screens/spot/spot_screen.dart:521`, `:533`
- Modify: `lib/ui/screens/session/jump_replay_screen.dart:239-245`
- Modify: `lib/data/community/profile_repository.dart:273`, `:499`, `:511`
- Modify: `lib/data/community/weather_providers.dart:207`
- Modify: `lib/data/community/spot_repository.dart:164`, `:179`, `:311`
- Modify: `docs/notes/fase1b-vincoli-da-review.md:46` (voce chiusa)
- Test: `test/core/kite_log_test.dart`, `test/core/no_silent_catch_test.dart`
**Interfaces:**
- Consumes: `unawaited` (E0.4), fake `WeatherApi`/`SpotApi` come in `test/data/weather_providers_test.dart`.
- Produces: `enum KiteLogLevel { debug, info, warning, error }`; `class KiteLogRecord { level, tag, message, error, stackTrace, time, forward }`; `typedef KiteLogSink = void Function(KiteLogRecord record)`; `KiteLog.d/i/w/e(String tag, String message, {Object? error, StackTrace? stackTrace, bool forward = true})`, `KiteLog.addSink(sink)`, `KiteLog.removeSink(sink)`. Regola di casa per tutti gli epic successivi: `catch (e, st) { KiteLog.w('<tag>', '<cosa stavo facendo>', error: e, stackTrace: st); … }` — mai `catch (_)` (il test `no_silent_catch_test.dart` lo fa rispettare). E0.8 registra il sink Sentry; `forward: false` è riservato agli handler globali che Sentry osserva già da solo.

- [ ] **Step 1: Scrivi il test che fallisce** — `test/core/no_silent_catch_test.dart`:

```dart
// N191: nessun `catch (_)` in lib/ — ogni eccezione ingoiata deve almeno
// passare da KiteLog. Grep statico, gira dentro `flutter test` così la CI
// (E0.5) lo fa rispettare senza un lint custom.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('lib/ non contiene catch (_) muti', () {
    final RegExp silent = RegExp(r'catch\s*\(\s*_\s*\)');
    final List<String> offenders = [];
    for (final FileSystemEntity entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart') || entity.path.endsWith('.g.dart')) continue;
      final List<String> lines = entity.readAsLinesSync();
      for (int i = 0; i < lines.length; i++) {
        if (silent.hasMatch(lines[i])) offenders.add('${entity.path}:${i + 1}');
      }
    }
    expect(offenders, isEmpty, reason: 'catch (_) muti: usa catch (e, st) + KiteLog.w(...)');
  });
}
```

`test/core/kite_log_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/core/kite_log.dart';
import 'package:kite/data/community/spot_repository.dart';
import 'package:kite/data/community/weather_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class _ThrowingWeatherApi implements WeatherApi {
  @override
  Future<List<Map<String, dynamic>>> fetchHourly({required double lat, required double lon}) async {
    throw const FormatException('payload inatteso');
  }
}

class _FakeSpotApi implements SpotApi {
  @override
  Future<Map<String, dynamic>?> fetchById(String id) async =>
      {'id': id, 'name': 'Lo Stagnone', 'lat': 37.86, 'lon': 12.46, 'country': 'IT'};

  @override
  Future<List<Map<String, dynamic>>> searchByName(String query, {int limit = 20}) async => const [];
}

void main() {
  group('KiteLog', () {
    test('un sink riceve livello, tag, messaggio, errore e stack', () {
      final List<KiteLogRecord> got = [];
      void sink(KiteLogRecord r) => got.add(r);
      KiteLog.addSink(sink);
      addTearDown(() => KiteLog.removeSink(sink));

      final StackTrace st = StackTrace.current;
      KiteLog.w('weather', 'fetch fallito', error: const FormatException('x'), stackTrace: st);

      expect(got, hasLength(1));
      expect(got.single.level, KiteLogLevel.warning);
      expect(got.single.tag, 'weather');
      expect(got.single.message, 'fetch fallito');
      expect(got.single.error, isA<FormatException>());
      expect(got.single.stackTrace, same(st));
      expect(got.single.forward, isTrue);
    });

    test('un sink che lancia non blocca gli altri', () {
      final List<KiteLogRecord> got = [];
      void bad(KiteLogRecord r) => throw StateError('sink rotto');
      void good(KiteLogRecord r) => got.add(r);
      KiteLog.addSink(bad);
      KiteLog.addSink(good);
      addTearDown(() {
        KiteLog.removeSink(bad);
        KiteLog.removeSink(good);
      });

      KiteLog.i('test', 'ciao');
      expect(got.map((KiteLogRecord r) => r.message), contains('ciao'));
    });

    test('removeSink: dopo la rimozione non arriva più nulla', () {
      final List<KiteLogRecord> got = [];
      void sink(KiteLogRecord r) => got.add(r);
      KiteLog.addSink(sink);
      KiteLog.removeSink(sink);
      KiteLog.e('test', 'perso');
      expect(got, isEmpty);
    });
  });

  test('weatherProvider: errore → null (data honesty) E un warning in KiteLog, non silenzio', () async {
    final List<KiteLogRecord> got = [];
    void sink(KiteLogRecord r) => got.add(r);
    KiteLog.addSink(sink);
    addTearDown(() => KiteLog.removeSink(sink));

    final ProviderContainer container = ProviderContainer(
      overrides: [
        weatherApiProvider.overrideWithValue(_ThrowingWeatherApi()),
        spotApiProvider.overrideWithValue(_FakeSpotApi()),
      ],
    );
    addTearDown(container.dispose);

    final WeatherSnapshot? snap = await container.read(weatherProvider('spot-1').future);
    expect(snap, isNull);
    expect(got.where((KiteLogRecord r) => r.tag == 'weather' && r.level == KiteLogLevel.warning), hasLength(1));
    expect(got.single.error, isA<FormatException>());
  });
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
flutter test test/core/
```

Atteso: `kite_log_test.dart` non compila (`package:kite/core/kite_log.dart` inesistente); `no_silent_catch_test.dart` rosso con i 17 percorsi `file:riga` elencati in `reason`.

- [ ] **Step 3: Implementazione minima**

`lib/core/kite_log.dart`:

```dart
/// Logger strutturato dell'app (N191). Nessuna dipendenza: `dart:developer`
/// per la console (visibile in `flutter run`/DevTools, muto in release) più
/// una lista di sink — E0.8 registra quello Sentry. Un sink che lancia viene
/// isolato: il logging non deve mai essere la causa di un crash.
///
/// Regola di casa: mai `catch (_)`. Sempre
/// `catch (e, st) { KiteLog.w('<tag>', '<cosa stavo facendo>', error: e, stackTrace: st); … }`
/// e poi il comportamento onesto verso l'utente (null/empty state/SnackBar).
library;

import 'dart:developer' as developer;

enum KiteLogLevel { debug, info, warning, error }

class KiteLogRecord {
  const KiteLogRecord({
    required this.level,
    required this.tag,
    required this.message,
    required this.time,
    this.error,
    this.stackTrace,
    this.forward = true,
  });

  final KiteLogLevel level;
  final String tag;
  final String message;
  final DateTime time;
  final Object? error;
  final StackTrace? stackTrace;

  /// `false` solo per gli handler globali (`CrashReporting.installGlobalHandlers`):
  /// Sentry li osserva già con le proprie integrazioni, un sink che li
  /// inoltrasse produrrebbe doppioni.
  final bool forward;
}

typedef KiteLogSink = void Function(KiteLogRecord record);

abstract final class KiteLog {
  static final List<KiteLogSink> _sinks = <KiteLogSink>[];

  static void addSink(KiteLogSink sink) => _sinks.add(sink);

  static void removeSink(KiteLogSink sink) => _sinks.remove(sink);

  static void d(String tag, String message, {Object? error, StackTrace? stackTrace, bool forward = true}) =>
      _emit(KiteLogLevel.debug, tag, message, error, stackTrace, forward);

  static void i(String tag, String message, {Object? error, StackTrace? stackTrace, bool forward = true}) =>
      _emit(KiteLogLevel.info, tag, message, error, stackTrace, forward);

  static void w(String tag, String message, {Object? error, StackTrace? stackTrace, bool forward = true}) =>
      _emit(KiteLogLevel.warning, tag, message, error, stackTrace, forward);

  static void e(String tag, String message, {Object? error, StackTrace? stackTrace, bool forward = true}) =>
      _emit(KiteLogLevel.error, tag, message, error, stackTrace, forward);

  // Livelli numerici di package:logging (FINE 500, INFO 800, WARNING 900,
  // SEVERE 1000) così DevTools li colora come si aspetta.
  static const List<int> _developerLevels = <int>[500, 800, 900, 1000];

  static void _emit(
    KiteLogLevel level,
    String tag,
    String message,
    Object? error,
    StackTrace? stackTrace,
    bool forward,
  ) {
    final KiteLogRecord record = KiteLogRecord(
      level: level,
      tag: tag,
      message: message,
      time: DateTime.now(),
      error: error,
      stackTrace: stackTrace,
      forward: forward,
    );
    developer.log(
      message,
      name: 'kite.$tag',
      level: _developerLevels[level.index],
      time: record.time,
      error: error,
      stackTrace: stackTrace,
    );
    for (final KiteLogSink sink in List<KiteLogSink>.of(_sinks)) {
      try {
        sink(record);
      } catch (sinkError, sinkStack) {
        developer.log('sink KiteLog fallito', name: 'kite.log', level: 1000, error: sinkError, stackTrace: sinkStack);
      }
    }
  }
}
```

Sostituzioni, una per sito (import `import '../../core/kite_log.dart';` con il numero di `../` corretto per ciascun file; il commento esistente resta):

`report_block_sheet.dart:110`:
```dart
    } catch (e, st) {
      KiteLog.w('report', 'invio segnalazione fallito', error: e, stackTrace: st);
      if (mounted) _toast(_kReportErrorText);
```
`report_block_sheet.dart:155`:
```dart
    } catch (e, st) {
      KiteLog.w('block', 'blocco utente fallito', error: e, stackTrace: st);
      if (mounted) _toast(_kBlockErrorText);
```
`mini_profile_sheet.dart:107`:
```dart
    } catch (e, st) {
      KiteLog.w('follow', 'toggle follow fallito', error: e, stackTrace: st);
      _toast('Aggiornamento non riuscito. Riprova.');
```
`login_sheet.dart:79`:
```dart
    } catch (e, st) {
      KiteLog.w('auth', 'sign in with Apple fallito lato Supabase', error: e, stackTrace: st);
      _showRetry(repo);
```
`post_detail_screen.dart:98`:
```dart
    } catch (e, st) {
      KiteLog.w('reaction', 'toggle reazione fallito', error: e, stackTrace: st);
      if (mounted) _showToast(context, 'Non è stato possibile aggiornare la reazione. Riprova.');
```
`profile_screen.dart:520`:
```dart
    } catch (e, st) {
      KiteLog.w('avatar', 'upload avatar fallito', error: e, stackTrace: st);
      if (mounted) setState(() => _error = 'Caricamento avatar non riuscito. Riprova.');
```
`profile_screen.dart:551`:
```dart
    } catch (e, st) {
      KiteLog.w('profile', 'salvataggio profilo fallito', error: e, stackTrace: st);
      if (mounted) setState(() => _error = 'Salvataggio non riuscito. Riprova.');
```
`spot_screen.dart:521` / `:533`:
```dart
    } catch (e, st) {
      KiteLog.w('spot_group', 'join gruppo fallito', error: e, stackTrace: st);
      if (mounted) _toast('Impossibile unirsi al gruppo. Riprova.');
```
```dart
    } catch (e, st) {
      KiteLog.w('spot_group', 'leave gruppo fallito', error: e, stackTrace: st);
      if (mounted) _toast('Impossibile lasciare il gruppo. Riprova.');
```
`jump_replay_screen.dart:237-245` (il try/catch sincrono non intercettava comunque un errore asincrono del canale):
```dart
  /// ui-spec §1.7: "haptic tick at apex". Un canale piattaforma assente o
  /// mock (widget test) non deve mai fermare il replay: l'errore va nel log,
  /// il playback continua.
  void _fireApexHaptic() {
    unawaited(
      HapticFeedback.lightImpact().catchError((Object e, StackTrace st) {
        KiteLog.w('replay', 'haptic apex non disponibile', error: e, stackTrace: st);
      }),
    );
  }
```
`profile_repository.dart:273`:
```dart
  } catch (e, st) {
    KiteLog.w('avatar', 'decode immagine fallito', error: e, stackTrace: st);
    decoded = null;
  }
```
`profile_repository.dart:499`:
```dart
  } catch (e, st) {
    KiteLog.w('profile', 'fetch profilo proprio fallito', error: e, stackTrace: st);
    return null;
  }
```
`profile_repository.dart:511`:
```dart
  } catch (e, st) {
    KiteLog.w('profile', 'counts follower fallito per $userId', error: e, stackTrace: st);
    return const ProfileCounts(followers: 0, following: 0);
  }
```
`weather_providers.dart:207`:
```dart
  } catch (e, st) {
    KiteLog.w('weather', 'fetch meteo fallito per spot $spotId', error: e, stackTrace: st);
    return null;
  }
```
`spot_repository.dart:164` / `:179` / `:311`:
```dart
  } catch (e, st) {
    KiteLog.w('spot', 'fetch spot $spotId fallito', error: e, stackTrace: st);
    return null;
  }
```
```dart
  } catch (e, st) {
    KiteLog.w('spot', 'ricerca spot "$query" fallita', error: e, stackTrace: st);
    return const [];
  }
```
```dart
  } catch (e, st) {
    KiteLog.w('spot_group', 'fetch gruppo spot $spotId fallito', error: e, stackTrace: st);
    return null;
  }
```

`docs/notes/fase1b-vincoli-da-review.md:46` — sostituire la voce con: `- ~~Pattern \`catch (_)\` bare sistemico~~ — chiuso in E0.7 (\`KiteLog\`, test \`no_silent_catch_test.dart\`).`

- [ ] **Step 4: Esegui e verifica che passi**

```bash
flutter test test/core/                  # atteso: 5 verdi
grep -rn "catch (_)" lib/ | wc -l        # atteso: 0
flutter analyze --fatal-infos && flutter test   # atteso: 0 issue, suite verde (jump_replay_test incluso)
```

- [ ] **Step 5: Commit**

```bash
git add lib/core/kite_log.dart lib/ui lib/data test/core docs/notes/fase1b-vincoli-da-review.md
git commit -m "feat(log): KiteLog strutturato con sink, 17 catch (_) sostituiti da catch (e, st) + log, test anti-catch-muto (N191)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E0.8: Crash reporting Sentry, handler globali, simboli

**Chiude:** — (completa N191, già in E0.7)
**Files:**
- Modify: `pubspec.yaml:45-50` (`sentry_flutter: ^9.29.0`), `pubspec.lock`, `ios/Podfile.lock`
- Create: `lib/core/crash_reporting.dart`
- Modify: `lib/main.dart:19-46`
- Modify: `tool/gen_env_app.sh:26-29` (riga `SENTRY_DSN` opzionale)
- Modify: `.env.example:7` (aggiunge `SENTRY_DSN`, `SENTRY_AUTH_TOKEN`, `SENTRY_ORG`, `SENTRY_PROJECT`)
- Modify: `ios/ExportOptions-AdHoc.plist:24-25` (`uploadSymbols` → true)
- Modify: `scripts/deploy_adhoc.sh:134` (upload dSYM a Sentry se configurato)
- Modify: `DEPLOY.md` (sezione "Crash reporting")
- Test: `test/core/crash_reporting_test.dart`
**Interfaces:**
- Consumes: `KiteLog`, `KiteLogRecord.forward` (E0.7); `currentBackendMode`/`MisconfiguredBuildApp` (E0.6).
- Produces: `CrashReporting.dsn` (`String.fromEnvironment('SENTRY_DSN')`), `CrashReporting.enabled`, `CrashReporting.installGlobalHandlers()`, `CrashReporting.sentrySink(KiteLogRecord)`, `Future<void> CrashReporting.run(FutureOr<void> Function() appRunner)`. `main()` incapsula tutto il bootstrap dentro `CrashReporting.run`. Senza `SENTRY_DSN` (test, run locale) Sentry non viene inizializzato e tutto resta un no-op: nessun test dipende dal DSN.
**Prerequisito [UTENTE]:** creare il progetto Flutter su https://sentry.io (free tier), copiare il DSN in `.env` come `SENTRY_DSN=…` e rigenerare `.env.app` (`tool/gen_env_app.sh`). Facoltativo, per gli stack simbolicati nativi: `SENTRY_AUTH_TOKEN`, `SENTRY_ORG`, `SENTRY_PROJECT` in `.env` e `brew install getsentry/tools/sentry-cli`.

- [ ] **Step 1: Scrivi il test che fallisce** — `test/core/crash_reporting_test.dart`:

```dart
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/core/crash_reporting.dart';
import 'package:kite/core/kite_log.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('senza --dart-define SENTRY_DSN il reporting è spento', () {
    expect(CrashReporting.dsn, isEmpty);
    expect(CrashReporting.enabled, isFalse);
  });

  test('installGlobalHandlers: FlutterError → KiteLog(uncaught, forward=false) e handler precedente in catena', () {
    final FlutterExceptionHandler? original = FlutterError.onError;
    final List<FlutterErrorDetails> chained = [];
    FlutterError.onError = chained.add;
    final List<KiteLogRecord> got = [];
    void sink(KiteLogRecord r) => got.add(r);
    KiteLog.addSink(sink);
    addTearDown(() {
      FlutterError.onError = original;
      KiteLog.removeSink(sink);
    });

    CrashReporting.installGlobalHandlers();
    final FlutterErrorDetails details = FlutterErrorDetails(
      exception: StateError('boom'),
      stack: StackTrace.current,
      library: 'test',
    );
    FlutterError.onError!(details);

    expect(got, hasLength(1));
    expect(got.single.tag, 'uncaught');
    expect(got.single.level, KiteLogLevel.error);
    expect(got.single.error, isA<StateError>());
    expect(got.single.forward, isFalse);
    expect(chained.single, same(details));
  });

  test('installGlobalHandlers: PlatformDispatcher.onError → KiteLog e handled=true', () {
    final ErrorCallback? original = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = null;
    final List<KiteLogRecord> got = [];
    void sink(KiteLogRecord r) => got.add(r);
    KiteLog.addSink(sink);
    addTearDown(() {
      PlatformDispatcher.instance.onError = original;
      KiteLog.removeSink(sink);
    });

    CrashReporting.installGlobalHandlers();
    final bool handled = PlatformDispatcher.instance.onError!(const FormatException('async'), StackTrace.current);

    expect(handled, isTrue);
    expect(got.single.tag, 'uncaught');
    expect(got.single.error, isA<FormatException>());
    expect(got.single.forward, isFalse);
  });

  test('sentrySink ignora forward=false e livelli sotto warning senza lanciare', () {
    final DateTime now = DateTime.now();
    expect(
      () => CrashReporting.sentrySink(KiteLogRecord(level: KiteLogLevel.error, tag: 'uncaught', message: 'x', time: now, forward: false)),
      returnsNormally,
    );
    expect(
      () => CrashReporting.sentrySink(KiteLogRecord(level: KiteLogLevel.info, tag: 'sync', message: 'ok', time: now)),
      returnsNormally,
    );
    // Sentry non inizializzato → NoOpHub: nessun invio, nessuna eccezione.
    expect(
      () => CrashReporting.sentrySink(KiteLogRecord(level: KiteLogLevel.warning, tag: 'weather', message: 'fail', time: now, error: const FormatException('x'))),
      returnsNormally,
    );
  });

  test('run senza DSN esegue appRunner una volta e installa gli handler', () async {
    final FlutterExceptionHandler? original = FlutterError.onError;
    addTearDown(() => FlutterError.onError = original);
    int calls = 0;
    await CrashReporting.run(() async => calls++);
    expect(calls, 1);
    expect(FlutterError.onError, isNot(same(original)));
  });
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
flutter test test/core/crash_reporting_test.dart
```

Atteso: errore di compilazione `Target of URI doesn't exist: 'package:kite/core/crash_reporting.dart'`.

- [ ] **Step 3: Implementazione minima**

`pubspec.yaml` — sotto `image: ^4.9.1` (o la versione portata da E0.5):

```yaml
  sentry_flutter: ^9.29.0
```

poi `flutter pub get && (cd ios && pod install)`.

`lib/core/crash_reporting.dart`:

```dart
/// Crash reporting (spec §4.4: Sentry free tier) + handler globali (N191).
///
/// Tre livelli, dal più basso:
/// 1. [installGlobalHandlers]: `FlutterError.onError` e
///    `PlatformDispatcher.onError` passano da [KiteLog] con tag `uncaught`
///    (e `forward: false`: Sentry li vede già con le proprie integrazioni).
///    Funziona anche senza DSN — in `flutter run` gli errori arrivano in
///    console strutturati, in release almeno non spariscono nel nulla.
/// 2. [sentrySink]: ogni `KiteLog.w/e` con `error` diventa un evento Sentry
///    (un `catch (e, st)` onesto è esattamente ciò che vogliamo vedere in
///    produzione, non solo i crash). Senza init è un no-op (`NoOpHub`).
/// 3. [run]: `SentryFlutter.init` con `appRunner`, solo se `SENTRY_DSN` è
///    nei `--dart-define` (`tool/gen_env_app.sh` lo copia da `.env`).
///
/// Privacy: `sendDefaultPii = false`, niente screenshot né view hierarchy —
/// stessa linea del coach (spec §4.4: mai PII a terzi).
library;

import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import 'kite_log.dart';

abstract final class CrashReporting {
  static const String dsn = String.fromEnvironment('SENTRY_DSN');

  static bool get enabled => dsn.isNotEmpty;

  static void installGlobalHandlers() {
    final FlutterExceptionHandler? previousFlutterHandler = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      KiteLog.e(
        'uncaught',
        'FlutterError: ${details.exceptionAsString()}',
        error: details.exception,
        stackTrace: details.stack,
        forward: false,
      );
      previousFlutterHandler?.call(details);
    };

    final ErrorCallback? previousPlatformHandler = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      KiteLog.e('uncaught', 'errore asincrono non gestito', error: error, stackTrace: stack, forward: false);
      return previousPlatformHandler?.call(error, stack) ?? true;
    };
  }

  static void sentrySink(KiteLogRecord record) {
    if (!record.forward || record.level.index < KiteLogLevel.warning.index) return;
    final SentryLevel level = record.level == KiteLogLevel.error ? SentryLevel.error : SentryLevel.warning;
    if (record.error != null) {
      unawaited(
        Sentry.captureException(
          record.error,
          stackTrace: record.stackTrace,
          withScope: (Scope scope) {
            scope.level = level;
            scope.setTag('kite.tag', record.tag);
            scope.setContexts('kite', <String, String>{'message': record.message});
          },
        ),
      );
    } else {
      unawaited(Sentry.captureMessage('${record.tag}: ${record.message}', level: level));
    }
  }

  /// Sostituisce `runApp` diretto in `main()`. [appRunner] fa tutto il
  /// bootstrap (Supabase, DB, `runApp`), così anche un'eccezione durante
  /// l'inizializzazione finisce nel report.
  static Future<void> run(FutureOr<void> Function() appRunner) async {
    installGlobalHandlers();
    KiteLog.addSink(sentrySink);
    if (!enabled) {
      await appRunner();
      return;
    }
    await SentryFlutter.init(
      (SentryFlutterOptions options) {
        options.dsn = dsn;
        options.environment = kReleaseMode ? 'release' : 'debug';
        options.sendDefaultPii = false;
        options.attachScreenshot = false;
        options.attachViewHierarchy = false;
        options.tracesSampleRate = 0;
        options.enableAutoSessionTracking = true;
      },
      appRunner: appRunner,
    );
  }
}
```

`lib/main.dart:19-46`:

```dart
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final BackendMode backendMode = currentBackendMode;
  if (backendMode == BackendMode.releaseMisconfigured) {
    runApp(const MisconfiguredBuildApp());
    return;
  }
  await CrashReporting.run(() async {
    // Backend condizionale: senza --dart-define-from-file=.env.app una build
    // debug parte offline-only, zero crash (spec §8 — tracking senza login).
    if (backendMode == BackendMode.configured) {
      await Supabase.initialize(
        url: SupabaseEnv.url,
        publishableKey: SupabaseEnv.anonKey,
      );
    }
    final db = KiteDb(driftDatabase(name: 'kite'));
    final repository = SessionRepository(db);
    MethodChannelWatchSync(onPayload: repository.ingestWatchPayload);
    final prefs = await SharedPreferences.getInstance();
    await seedDevDataIfEmpty(db);
    runApp(
      ProviderScope(
        overrides: [
          kiteDbProvider.overrideWithValue(db),
          sessionRepositoryProvider.overrideWithValue(repository),
          preferencesProvider.overrideWithValue(KitePreferences(prefs)),
        ],
        child: const KiteApp(),
      ),
    );
  });
}
```

con `import 'core/crash_reporting.dart';`.

`tool/gen_env_app.sh:26-29`:

```bash
{
  echo "SUPABASE_URL=${SUPABASE_URL}"
  echo "SUPABASE_ANON_KEY=${SUPABASE_ANON_KEY}"
  # Opzionale: senza SENTRY_DSN l'app parte con il crash reporting spento.
  [[ -n "${SENTRY_DSN:-}" ]] && echo "SENTRY_DSN=${SENTRY_DSN}"
} > "$out_file"
```

`.env.example` — in coda:

```
# Crash reporting (E0.8). SENTRY_DSN è pubblico by design (finisce nel binario).
SENTRY_DSN=
# Solo per l'upload dei dSYM da scripts/deploy_adhoc.sh (facoltativo, mai nel binario).
SENTRY_AUTH_TOKEN=
SENTRY_ORG=
SENTRY_PROJECT=
```

`ios/ExportOptions-AdHoc.plist:24-25`: `<key>uploadSymbols</key><true/>`.

`scripts/deploy_adhoc.sh` — dopo la riga `ok "IPA: …"` (134):

```bash
# dSYM verso Sentry, solo se configurato: senza simboli gli stack nativi
# (watch bridge, plugin) arrivano come indirizzi.
if command -v sentry-cli >/dev/null && [[ -n "${SENTRY_AUTH_TOKEN:-}" && -n "${SENTRY_ORG:-}" && -n "${SENTRY_PROJECT:-}" ]]; then
  ARCHIVE=$(find build/ios/archive -name '*.xcarchive' -maxdepth 1 2>/dev/null | head -1)
  [[ -n "$ARCHIVE" ]] && SENTRY_AUTH_TOKEN="$SENTRY_AUTH_TOKEN" sentry-cli debug-files upload \
      --org "$SENTRY_ORG" --project "$SENTRY_PROJECT" "$ARCHIVE/dSYMs" \
    && ok "dSYM caricati su Sentry" || die "upload dSYM fallito"
else
  echo "  – dSYM non caricati (sentry-cli o SENTRY_AUTH_TOKEN/ORG/PROJECT assenti)"
fi
```

e nel preflight, dopo il check di `.env.app`, caricare `.env` con la stessa `load_env` di E0.3 (copiare la funzione; `env_file="$ROOT/.env"`), così `SENTRY_*` sono disponibili senza `source`.

`DEPLOY.md` — nuova sezione:

```markdown
## Crash reporting

`SENTRY_DSN` in `.env` → `tool/gen_env_app.sh` lo mette in `.env.app` → il
binario lo legge con `String.fromEnvironment`. Senza DSN l'app parte con il
reporting spento (nessun errore, nessun invio). Gli errori non fatali dei
`catch (e, st)` arrivano come eventi warning/error con tag `kite.tag`; i
crash con le integrazioni native. `uploadSymbols=true` nell'ExportOptions e
`sentry-cli debug-files upload` nello script (se `SENTRY_AUTH_TOKEN`,
`SENTRY_ORG`, `SENTRY_PROJECT` sono in `.env`) simbolicano gli stack nativi.
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
flutter test test/core/crash_reporting_test.dart   # atteso: 5 verdi
flutter analyze --fatal-infos && flutter test      # atteso: 0 issue, suite verde (smoke_test.dart usa KiteApp direttamente: invariato)
tool/gen_env_app.sh && grep -c SENTRY_DSN .env.app # atteso: 0 finché l'utente non mette il DSN in .env, 1 dopo
flutter build ios --release --no-codesign --dart-define-from-file=.env.app 2>&1 | tail -1   # atteso: build ok con il pod Sentry
```

- [ ] **Step 5: Commit**

```bash
git add pubspec.yaml pubspec.lock ios/Podfile.lock lib/core/crash_reporting.dart lib/main.dart \
        tool/gen_env_app.sh .env.example ios/ExportOptions-AdHoc.plist scripts/deploy_adhoc.sh DEPLOY.md \
        test/core/crash_reporting_test.dart
git commit -m "feat(observability): Sentry via SENTRY_DSN, handler globali FlutterError/PlatformDispatcher su KiteLog, dSYM upload nel deploy (N191)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E0.9: Keep-alive Supabase resiliente e runbook di rotazione dei segreti

**Chiude:** N196, N192
**Files:**
- Modify: `.github/workflows/supabase-keepalive.yml:1-20` (riscrittura)
- Create: `docs/ops/n8n-supabase-keepalive.json`
- Create: `docs/notes/secrets-rotation.md`
- Modify: `.env.example:1-7` (commenti su cosa ruotare e dove vive ogni chiave)
- Modify: `DEPLOY.md` (sezione "Keep-alive Supabase")
- Modify: `docs/notes/dev-setup.md:3-7` (link al runbook)
- Test: validazione YAML/JSON + `bash -n` (nessun codice Dart)
**Interfaces:**
- Consumes: `tool/db.sh` con `PGPASSWORD` (E0.3) come passo del runbook.
- Produces: workflow keep-alive con retry, timeout e issue automatica su fallimento; workflow n8n importabile; runbook `docs/notes/secrets-rotation.md` che E13 richiama fra le azioni [UTENTE].
**Prerequisito [UTENTE]:** (a) rotazione: dal dashboard Supabase → Settings → Database → "Reset database password" e aggiornare `SUPABASE_DB_PASSWORD` in `.env`; Settings → API Keys → creare `sb_publishable_…` e `sb_secret_…`, sostituirli in `.env` (`SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`), `tool/gen_env_app.sh`, rebuild, aggiornare la chiave in `supabase-keepalive.yml` e nel workflow n8n, infine disabilitare le legacy JWT keys; (b) keep-alive fuori da GitHub: importare `docs/ops/n8n-supabase-keepalive.json` su l'istanza n8n self-hosted (URL nel file credenziali), attivarlo e impostare un Error Workflow con notifica mail — oppure rendere privato il repo (i workflow schedulati dei repo privati non vengono disabilitati dopo 60 giorni); (c) dopo il push: `gh workflow run supabase-keepalive.yml` e verificare che il run sia verde.

- [ ] **Step 1: Scrivi il test che fallisce** — script di verifica statica, da lanciare così com'è (non un file del repo):

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
ruby -ryaml -e '
  w = YAML.load_file(".github/workflows/supabase-keepalive.yml")
  steps = w["jobs"]["ping"]["steps"]
  abort "manca step di alert su failure" unless steps.any? { |s| s["if"] == "failure()" }
  abort "manca permissions.issues: write" unless w.dig("permissions", "issues") == "write"
  abort "curl senza --retry" unless steps.first["run"].include?("--retry")
  puts "keepalive ok"'
test -f docs/ops/n8n-supabase-keepalive.json && python3 -c "import json; json.load(open('docs/ops/n8n-supabase-keepalive.json')); print('n8n json ok')"
test -f docs/notes/secrets-rotation.md && grep -q "sb_secret_" docs/notes/secrets-rotation.md && echo "runbook ok"
```

- [ ] **Step 2: Esegui e verifica che fallisca** — lo script sopra termina con `manca step di alert su failure`; i due `test -f` falliscono (file assenti).

- [ ] **Step 3: Implementazione minima**

`.github/workflows/supabase-keepalive.yml`:

```yaml
name: Supabase keep-alive

# Il free tier Supabase mette in pausa i progetti senza attività per 7 giorni.
# Ping innocuo lunedì e giovedì, ben sotto la soglia anche nella settimana
# peggiore.
#
# Due limiti noti (N196):
# - GitHub DISABILITA gli scheduled workflow dei repo PUBBLICI dopo 60 giorni
#   senza push. Per questo il ping è duplicato fuori da GitHub
#   (docs/ops/n8n-supabase-keepalive.json) — vedi DEPLOY.md § Keep-alive.
# - Un ping fallito apre (o commenta) una issue "Supabase keep-alive fallito":
#   la mail di GitHub sul workflow rosso da sola passa inosservata.
#
# La anon key qui sotto è pubblica by design (è nel binario dell'app). Se si
# ruota il JWT secret / si migra a sb_publishable_ va aggiornata anche qui:
# docs/notes/secrets-rotation.md.
on:
  schedule:
    - cron: '0 8 * * 1,4'
  workflow_dispatch:

permissions:
  contents: read
  issues: write

jobs:
  ping:
    runs-on: ubuntu-latest
    steps:
      - name: Ping Supabase REST
        run: |
          curl --fail --silent --show-error --retry 3 --retry-all-errors --max-time 30 \
            "https://xwjmljzunlhhexthtsuf.supabase.co/rest/v1/spots?select=id&limit=1" \
            -H "apikey: eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Inh3am1sanp1bmxoaGV4dGh0c3VmIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODU4MjkxNTAsImV4cCI6MjEwMTQwNTE1MH0.AOfW3ULLBs0TNjMNxAhnYNmIKugCt0PShKfLj1tmTlU"

      - name: Apri o aggiorna la issue di alert
        if: failure()
        uses: actions/github-script@v7
        with:
          script: |
            const title = 'Supabase keep-alive fallito';
            const body = [
              `Run: ${context.serverUrl}/${context.repo.owner}/${context.repo.repo}/actions/runs/${context.runId}`,
              '',
              'Se il progetto è in pausa: dashboard Supabase → Restore project.',
              'Poi verificare il ping n8n (docs/ops/n8n-supabase-keepalive.json) e DEPLOY.md § Keep-alive.',
            ].join('\n');
            const { data: open } = await github.rest.issues.listForRepo({
              owner: context.repo.owner, repo: context.repo.repo, state: 'open', per_page: 50,
            });
            const existing = open.find((i) => i.title === title);
            if (existing) {
              await github.rest.issues.createComment({
                owner: context.repo.owner, repo: context.repo.repo, issue_number: existing.number, body,
              });
            } else {
              await github.rest.issues.create({ owner: context.repo.owner, repo: context.repo.repo, title, body });
            }
```

`docs/ops/n8n-supabase-keepalive.json` (import: n8n → Workflows → Import from file):

```json
{
  "name": "Kite – Supabase keep-alive",
  "nodes": [
    {
      "parameters": {
        "rule": {
          "interval": [
            { "field": "cronExpression", "expression": "0 8 * * 1,4" }
          ]
        }
      },
      "name": "Lun/Gio 08:00",
      "type": "n8n-nodes-base.scheduleTrigger",
      "typeVersion": 1.2,
      "position": [0, 0]
    },
    {
      "parameters": {
        "url": "https://xwjmljzunlhhexthtsuf.supabase.co/rest/v1/spots?select=id&limit=1",
        "sendHeaders": true,
        "headerParameters": {
          "parameters": [
            { "name": "apikey", "value": "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Inh3am1sanp1bmxoaGV4dGh0c3VmIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODU4MjkxNTAsImV4cCI6MjEwMTQwNTE1MH0.AOfW3ULLBs0TNjMNxAhnYNmIKugCt0PShKfLj1tmTlU" }
          ]
        },
        "options": { "timeout": 30000 }
      },
      "name": "Ping Supabase REST",
      "type": "n8n-nodes-base.httpRequest",
      "typeVersion": 4.2,
      "position": [260, 0]
    }
  ],
  "connections": {
    "Lun/Gio 08:00": {
      "main": [[{ "node": "Ping Supabase REST", "type": "main", "index": 0 }]]
    }
  },
  "settings": { "executionOrder": "v1" }
}
```

`docs/notes/secrets-rotation.md`:

```markdown
# Rotazione dei segreti — runbook

Perché esiste: il 2026-08-04 service_role key e password DB sono finite in una
trascrizione di chat (N192). Finché non vengono ruotate, chi la legge ha
bypass RLS totale e accesso superuser al DB live `xwjmljzunlhhexthtsuf`.

## Dove vive ogni segreto

| Segreto | Dove | Chi lo usa |
|---|---|---|
| `SUPABASE_DB_PASSWORD` | `.env`, secret GitHub `SUPABASE_DB_PASSWORD` (backup) | `tool/db.sh`, `db-backup.yml` |
| `SUPABASE_SERVICE_ROLE_KEY` → `sb_secret_…` | `.env` | `tool/import_spots.dart`, Edge Function (env automatica) |
| `SUPABASE_ANON_KEY` → `sb_publishable_…` | `.env`, `.env.app`, binario app, `supabase-keepalive.yml`, workflow n8n | app, keep-alive |
| `SUPABASE_ACCESS_TOKEN` | `.env` (opzionale), secret GitHub | `supabase functions deploy`, backup |
| `DEEPSEEK_API_KEY` | `.env`, `supabase secrets` | Edge Function `coach` (E10) |
| `SENTRY_DSN` (pubblico), `SENTRY_AUTH_TOKEN` | `.env` | app, upload dSYM |
| `BACKUP_PASSPHRASE` | secret GitHub + password manager | `db-backup.yml` |

## Procedura (ordine obbligato)

1. **Password DB** — dashboard → Project Settings → Database → Reset database
   password. Aggiornare `.env` e il secret GitHub. Verifica: `tool/db.sh psql -Atc 'select 1'`.
   Indipendente dal JWT: farlo SUBITO.
2. **Nuove API key** — Project Settings → API Keys → "Create new API keys":
   una `sb_publishable_…` e una `sb_secret_…`. In `.env`:
   `SUPABASE_ANON_KEY=sb_publishable_…`, `SUPABASE_SERVICE_ROLE_KEY=sb_secret_…`.
   `supabase_flutter` 2.17 accetta la publishable in `publishableKey` (già il
   parametro usato in `lib/main.dart`).
3. `tool/gen_env_app.sh` → rebuild e nuovo deploy (`scripts/deploy_adhoc.sh`):
   il binario con la vecchia anon key smette di funzionare al passo 5.
4. Aggiornare la chiave in `.github/workflows/supabase-keepalive.yml` e nel
   workflow n8n (`docs/ops/n8n-supabase-keepalive.json` → re-import).
5. Project Settings → API Keys → Legacy → **Disable** JWT-based keys. Da qui
   la service_role esposta è morta. Il JWT secret in sé non serve più ruotarlo.
6. `DEEPSEEK_API_KEY`: rigenerare sul portale DeepSeek, poi
   `supabase secrets set DEEPSEEK_API_KEY=…` e `.env`.
7. Annotare data e chi ha ruotato in fondo a questo file.

## Storico

- 2026-09-05: runbook scritto; rotazione NON ancora eseguita (azione utente).
```

`.env.example` — riga di testa:

```
# Kite — template credenziali (copiare in .env e compilare; .env MAI committato)
# Rotazione e mappa di dove vive ogni chiave: docs/notes/secrets-rotation.md
```

`DEPLOY.md` — sezione "Keep-alive Supabase":

```markdown
## Keep-alive Supabase

Free tier: 7 giorni senza attività → progetto in pausa → login, feed, meteo
e sync morti per tutti. Due ping indipendenti:

1. `.github/workflows/supabase-keepalive.yml` (lun/gio 08:00 UTC). Apre una
   issue se fallisce. **Limite**: repo pubblico → GitHub disabilita lo
   schedule dopo 60 giorni senza push. Ultimo push su origin: 2026-08-04 →
   scadenza ~2026-10-03 se non si pusha prima.
2. Workflow n8n `docs/ops/n8n-supabase-keepalive.json` sull'istanza che ospita
   l'IPA Store. Non dipende da GitHub. Da importare e attivare a mano.

Se il progetto è già in pausa: dashboard → Restore. I dati restano (fino a
90 giorni di pausa sul free tier), ma il ripristino richiede minuti.
```

`docs/notes/dev-setup.md:3-7` — aggiungere: `Rotazione: \`docs/notes/secrets-rotation.md\`.`

- [ ] **Step 4: Esegui e verifica che passi** — rilanciare lo script dello Step 1: atteso `keepalive ok`, `n8n json ok`, `runbook ok`. Inoltre:

```bash
ruby -ryaml -e 'YAML.load_file(".github/workflows/supabase-keepalive.yml"); puts "yaml ok"'
curl -sf --max-time 30 "https://xwjmljzunlhhexthtsuf.supabase.co/rest/v1/spots?select=id&limit=1" \
  -H "apikey: $(grep '^SUPABASE_ANON_KEY=' .env | cut -d= -f2-)" | head -c 80   # atteso: [{"id":"…"}] — il ping stesso funziona
git diff --stat   # atteso: nessun file in lib/ toccato
```

- [ ] **Step 5: Commit**

```bash
git add .github/workflows/supabase-keepalive.yml docs/ops/n8n-supabase-keepalive.json \
        docs/notes/secrets-rotation.md .env.example DEPLOY.md docs/notes/dev-setup.md
git commit -m "ops: keep-alive con retry e issue su fallimento, ping n8n importabile, runbook rotazione segreti (N196, N192)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```
