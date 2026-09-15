## E1 — Sync, auth e strato dati: correttezza e recupero

Ogni provider remoto recupera dagli errori transitori, il worker di sync riparte dopo un 401 e distingue offline da token invalido, l'outbox ha dead-letter e limite tentativi, spot/note/feeling/condizioni hanno un percorso di scrittura, lo storico si ripopola dopo reinstall, il DB locale conosce l'owner delle pubblicazioni, il meteo usa il fuso dello spot e `SupabaseSyncApi` è testata.

**Ordine e dipendenze:** E1.1 → E1.2 → E1.3 → E1.4 → E1.5 → E1.6 → E1.7 → E1.8 → E1.9 → E1.10 → E1.11 → E1.12 → E1.13 → E1.14 → E1.15 → E1.16 → E1.17. Tutto l'epic parte dopo E0 (serve `KiteLog` — firma assunta `KiteLog.warn(String tag, String message, {Object? error, StackTrace? stackTrace})` / `KiteLog.error(...)` — e la migration `20260828090000_integrity_hardening.sql` applicata). E1.4 e E1.16 pushano una migration ciascuno, prima di quelle di E8; E1.8 cambia il payload della Edge Function `weather` (E8 la estende senza riscriverla). E1.10 (condizioni all'ingest) dipende da E1.8 e E1.9. L'editor UI di spot/note/feeling (E4) consuma `SessionDao.updateAnnotations` prodotto in E1.10; il signOut (E4) consuma `KitePreferences.clearOnboardingOwner` prodotto in E1.7; il quad condizioni in Session Detail viene reso reale in E1.10 (E5 non deve ritoccarlo).

**Difetti coperti**

- E1.1 (schema Drift v3 e igiene migrazioni): N115 PRAGMA foreign_keys no-op in transazione; N116 test migrazione interrotta non copre la finestra reale; N8 nessuno snapshot drift_dev/SchemaVerifier.
- E1.2 (proiezioni DAO, parser versionato, clock): A39 watchSessions rilegge track_json; N261 metricsJson ridecodificato a ogni emissione; N267 sessionById per i percorsi metadato; A40 sessionDetailProvider mai liberato; A41 thirtyDayStats congela DateTime.now(); C4 blob metriche senza lettura versionata.
- E1.3 (ingest in isolate, traccia compatta): A42 ingest sincrono sull'isolate UI; N262 traccia JSON a piena precisione.
- E1.4 (SupabaseSyncApi: classificazione errori, RPC atomica): A43 zero test su SupabaseSyncApi; N143 AuthRetryableFetchException scambiata per 401; N100 23514 non permanente; N114 nessun cap client su max_jump_m; N149 upsert senza verifica esito; N150 pubblicazione non atomica.
- E1.5 (SyncService: ripresa auth, dead-letter, owner, scheduler): A12 pausa auth irreversibile; A44 outbox senza dead-letter; N142 outbox senza owner; N144 nessun retry a foreground; A93 gzip sull'isolate UI; N13 payload gzip mai verificato; N14 FakeSyncApi non fedele.
- E1.6 (UI stato sync e test publish): N3 flusso "Pubblica sessione" senza widget test.
- E1.7 (auth: seam Apple, Keychain, env iniettabile, owner onboarding): N10 login non testabile; N147 sessione in NSUserDefaults; N18 bootstrap Supabase non testato; N146 prefs onboarding spinte su qualunque utente.
- E1.8 (meteo: fuso spot, parsing tollerante, best window, cache): A10 meteo congelato; A11 e A90 fuso del telefono; A38 parsing null-unsafe; A45 best window nel passato; N305 cache congela "Now".
- E1.9 (spot: autoDispose, errori reali, coordinate condivise): A9 errori transitori cacheati come "non trovato"; A89 spotSearchProvider mai liberato; N265 tripla fetch della riga spot.
- E1.10 (spot e condizioni all'ingest, annotazioni): A13 nessun writer di spotId/notes/feeling; N45 e N88 condizioni mai salvate.
- E1.11 (feed lista): A8 refresh non recupera; A35 refresh distruttivo; A88 loadMore sovrascrive refresh; A34 contatori divergenti; N2 nessun test errori feed; N325 doppia fetch al login; C0 sessioni private nel feed.
- E1.12 (post aperto): A33 callback realtime su ref disposto; N11 realtime non testabile; N297 invalidate dopo await con WidgetRef; N258 realtime che rifetcha tutto; N121 blocco non aggiorna mini-profilo.
- E1.13 (profilo): N310 errori inghiottiti in myProfile/counts; A37 contatore FOLLOWING fermo; N264 round trip sequenziali; N260 family senza autoDispose.
- E1.14 (leaderboard): A36 sport forzato a wing senza selettore; N259 leaderboard mai invalidata.
- E1.15 (commenti paginati e avatar): N257 fetchComments senza limit; N67 e N270 avatar mai renderizzato.
- E1.16 (pull own sessions): N141 storico vuoto dopo reinstall.
- E1.17 (contract test Supabase*Api): N0 stringhe PostgREST mai verificate.

Nota generale sulle righe: i numeri citati in **Files** sono quelli letti oggi (HEAD `c54f8ce` + working tree). Dopo E0 e i task precedenti dello stesso epic possono slittare di poche righe: cercare l'ancora di codice citata, non il numero.

---

### Task E1.1: Schema Drift v3 e igiene delle migrazioni

**Chiude:** N115, N116, N8
**Files:**
- Modify: `pubspec.yaml:38` (`drift: ^2.34.3` → `^2.34.4`), `pubspec.yaml:58` (`drift_dev: ^2.34.0` → `^2.34.6`) — verificato oggi: con la coppia lockata (drift 2.34.3 / drift_dev 2.34.0) `dart run drift_dev schema` non compila (`_GenerateFromScratchDrift3 is missing implementations`), la coppia 2.34.4/2.34.6 è l'ultima pubblicata.
- Modify: `lib/data/db.dart:38-51` (nuove colonne `Sessions`), `:80-92` (`SyncOutbox.userId`), `:101-149` (`schemaVersion` 3, `onUpgrade` con PRAGMA fuori transazione e passo `from < 3` idempotente)
- Create: `drift_schemas/drift_schema_v1.json`, `drift_schemas/drift_schema_v2.json`, `drift_schemas/drift_schema_v3.json` (generati), `test/drift/generated/schema.dart` + `schema_v1.dart`/`schema_v2.dart`/`schema_v3.dart` (generati da drift_dev)
- Test: `test/data/migration_schema_test.dart` (nuovo), `test/data/migration_v2_interrupted_test.dart:104-138` (aggiunta due casi)
**Interfaces:**
- Consumes: nulla (primo task dell'epic)
- Produces: `KiteDb.schemaVersion == 3`; colonne `Sessions.syncError` (`String?`), `Sessions.publishedByUserId` (`String?`), `Sessions.conditionsJson` (`String?`), `SyncOutbox.userId` (`String?`); valore `'failed'` ammesso in `Sessions.syncStatus`; `GeneratedHelper` in `test/drift/generated/schema.dart`

- [ ] **Step 1: Scrivi il test che fallisce**

`test/data/migration_v2_interrupted_test.dart` — aggiungere in fondo a `main()` (dopo il test "migrazione completata"):

```dart
  test(
    'migrazione con FK attive e una riga in session_gear: alterTable non fallisce (N115)',
    () async {
      // Riga figlia che referenzia sessions: con foreign_keys=ON dentro una
      // transazione il DROP TABLE di alterTable fallirebbe con constraint 19.
      raw.execute("INSERT INTO gear_items (id, kind, name, size_label) VALUES ('g1','kite','K','9')");
      raw.execute("INSERT INTO session_gear (session_id, gear_id) VALUES ('session-kite','g1')");
      raw.execute('PRAGMA foreign_keys = ON;');

      final db = _openKiteDb(raw);
      final rows = await db.sessionDao.allSessions();
      expect(rows, hasLength(2));
      expect(await db.select(db.sessionGear).get(), hasLength(1));
      expect(raw.select('PRAGMA user_version;').single.values.single, 3);
      // Il pragma viene riacceso dopo la migrazione.
      expect(raw.select('PRAGMA foreign_keys;').single.values.single, 1);
      await db.close();
    },
  );

  test(
    'finestra residua reale: sync_outbox già creata, colonne v3 già presenti, '
    'user_version ancora 1 → la riapertura riesce (N116)',
    () async {
      final first = _openKiteDb(raw);
      await first.sessionDao.allSessions();
      await first.close();

      // Crash fra il commit della transazione di onUpgrade e la scrittura di
      // user_version: tutto lo schema è già v3, la versione dice ancora 1.
      raw.execute('PRAGMA user_version = 1;');

      final second = _openKiteDb(raw);
      final rows = {for (final r in await second.sessionDao.allSessions()) r.id: r};
      expect(rows['session-kite']!.sport, Sport.kite);
      expect(rows['session-kite']!.syncError, isNull);
      expect(raw.select('PRAGMA user_version;').single.values.single, 3);
      await second.close();
    },
  );
```

`test/data/migration_schema_test.dart` (nuovo):

```dart
// Verifica generata da drift_dev (N8): ogni versione di schema ha uno
// snapshot in drift_schemas/ e la migrazione da ognuna a quella corrente
// produce esattamente lo schema che onCreate produrrebbe da zero.
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';

import '../drift/generated/schema.dart';

void main() {
  late SchemaVerifier verifier;

  setUpAll(() => verifier = SchemaVerifier(GeneratedHelper()));

  for (final int from in const [1, 2]) {
    test('migrazione v$from → v3 coincide con lo schema atteso', () async {
      final connection = await verifier.startAt(from);
      final KiteDb db = KiteDb(connection);
      addTearDown(db.close);
      await verifier.migrateAndValidate(db, 3);
    });
  }

  test('un DB creato da zero è già v3', () async {
    final connection = await verifier.startAt(3);
    final KiteDb db = KiteDb(connection);
    addTearDown(db.close);
    await verifier.migrateAndValidate(db, 3);
  });
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```
flutter test test/data/migration_v2_interrupted_test.dart
flutter test test/data/migration_schema_test.dart
```
Atteso: il primo fallisce con `SqliteException(19): FOREIGN KEY constraint failed` nel test N115 e con `The getter 'syncError' isn't defined` in compilazione; il secondo non compila (`Target of URI doesn't exist: '../drift/generated/schema.dart'`).

- [ ] **Step 3: Implementazione minima**

`pubspec.yaml`: `drift: ^2.34.4`, `drift_dev: ^2.34.6`, poi `flutter pub upgrade drift drift_dev`.

Prima di toccare `db.dart`, congelare v2 (schema corrente) e v1 (commit `16614c6`):

```
mkdir -p drift_schemas test/drift/generated
dart run drift_dev schema dump lib/data/db.dart drift_schemas/drift_schema_v2.json
git worktree add ../kite-schema-v1 16614c6
sed -i '' 's/drift_dev: .*/drift_dev: ^2.34.6/; s/^  drift: .*/  drift: ^2.34.4/' ../kite-schema-v1/pubspec.yaml
(cd ../kite-schema-v1 && flutter pub get && dart run drift_dev schema dump lib/data/db.dart ../kite/drift_schemas/drift_schema_v1.json)
git worktree remove ../kite-schema-v1 --force
```

`lib/data/db.dart`:

```dart
  /// Stato di sincronizzazione con Supabase: `local` (mai inviata),
  /// `queued` (in coda in [SyncOutbox]), `synced` o `failed` (dead-letter:
  /// tentativi esauriti o errore permanente — vedi [syncError]).
  TextColumn get syncStatus => text().withDefault(const Constant('local'))();

  /// Ultimo errore di sync leggibile dall'utente; valorizzato solo con
  /// [syncStatus] = `failed`, azzerato da un nuovo tentativo.
  TextColumn get syncError => text().nullable()();

  /// Id dell'utente Supabase che ha pubblicato la sessione, catturato al
  /// momento dell'enqueue e non a drain time: una coda accumulata da A non
  /// può mai essere caricata a nome di B.
  TextColumn get publishedByUserId => text().nullable()();

  /// Snapshot delle condizioni meteo all'ora di inizio (JSON di
  /// `SessionConditions`), `null` finché l'arricchimento non è riuscito.
  TextColumn get conditionsJson => text().nullable()();
```

In `SyncOutbox`, dopo `refId`:

```dart
  /// Utente per cui l'entry è stata accodata (stesso valore di
  /// `Sessions.publishedByUserId`); `null` solo per entry create prima di v3.
  TextColumn get userId => text().nullable()();
```

`KiteDb`:

```dart
  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (Migrator m, int from, int to) async {
      // alterTable spegne `foreign_keys` da sé SOLO se non è già dentro una
      // transazione: dentro la nostra il PRAGMA sarebbe un no-op e con FK
      // attive il DROP TABLE della ricostruzione fallirebbe (N115). Lo
      // spegniamo prima, riaccendiamo dopo, come documenta drift stesso.
      await customStatement('PRAGMA foreign_keys = OFF');
      try {
        await m.database.transaction(() async {
          if (from < 2) {
            await m.alterTable(
              TableMigration(
                sessions,
                newColumns: [
                  sessions.spotId,
                  sessions.visibility,
                  sessions.publishedAt,
                  sessions.clientUpdatedAt,
                  sessions.syncStatus,
                  sessions.feeling,
                  sessions.metricsVersion,
                  sessions.trackVersion,
                ],
                columnTransformer: {
                  sessions.sport: const CustomExpression<String>(
                    "CASE WHEN typeof(sport) = 'integer' "
                    "THEN (CASE sport WHEN 0 THEN 'kite' WHEN 1 THEN 'wing' END) "
                    "ELSE sport END",
                  ),
                },
              ),
            );
            await m.createTable(syncOutbox);
          }
          if (from < 3) {
            // Idempotente (N116): se il processo muore dopo il commit ma
            // prima di user_version=3, alla riapertura le colonne esistono
            // già e ADD COLUMN fallirebbe.
            await _addColumnIfMissing(m, sessions, sessions.syncError);
            await _addColumnIfMissing(m, sessions, sessions.publishedByUserId);
            await _addColumnIfMissing(m, sessions, sessions.conditionsJson);
            await _addColumnIfMissing(m, syncOutbox, syncOutbox.userId);
          }
        });
      } finally {
        await customStatement('PRAGMA foreign_keys = ON');
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  Future<void> _addColumnIfMissing(
    Migrator m,
    TableInfo<Table, dynamic> table,
    GeneratedColumn<Object> column,
  ) async {
    final List<QueryRow> info = await customSelect(
      'PRAGMA table_info(${table.actualTableName})',
    ).get();
    final bool exists = info.any((QueryRow r) => r.read<String>('name') == column.name);
    if (!exists) await m.addColumn(table, column);
  }
```

Rigenerare e congelare v3, poi generare gli helper di test:

```
dart run build_runner build --delete-conflicting-outputs
dart run drift_dev schema dump lib/data/db.dart drift_schemas/drift_schema_v3.json
dart run drift_dev schema generate drift_schemas/ test/drift/generated/
```

Regola per i task successivi che alzano `schemaVersion`: nuovo `drift_schemas/drift_schema_vN.json` + rigenerazione di `test/drift/generated/` nello stesso commit, e il ciclo `for (from in [1..N-1])` del test si estende da solo.

- [ ] **Step 4: Esegui e verifica che passi**

```
flutter test test/data/migration_v2_interrupted_test.dart test/data/migration_v2_test.dart test/data/migration_schema_test.dart
flutter analyze
flutter test
```
Atteso: tutti verdi; `flutter analyze` 0 issue.

- [ ] **Step 5: Commit**

```
git add pubspec.yaml pubspec.lock lib/data/db.dart lib/data/db.g.dart drift_schemas test/drift test/data/migration_schema_test.dart test/data/migration_v2_interrupted_test.dart
git commit -m "feat(db): schema v3 (sync_error, published_by, conditions, outbox user) + snapshot drift_dev e migrazione FK-safe

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E1.2: SessionDao proiettato, parser metriche versionato, clock dell'app

**Chiude:** A39, N261, N267, A40, A41, C4
**Files:**
- Modify: `lib/data/session_dao.dart:42-51` (nuove query proiettate), `lib/data/session_providers.dart:27-87` (`SessionListItem` da `SessionMeta` con cache per riga), `:142-167` (`sessionDetailProvider` autoDispose), `:441-448` (`thirtyDayStatsProvider` su `appClockProvider`), `lib/domain/session_metrics.dart:30-44` (parser versionato), `lib/main.dart:91-94` (invalidazione clock su resume), `lib/ui/screens/home/home_screen.dart:88-92` (thumbnail da `lastSessionTrackProvider`)
- Create: `lib/domain/track_codec.dart`, `test/fixtures/metrics_v1.json`
- Test: `test/data/session_dao_test.dart`, `test/data/session_providers_test.dart`, `test/domain/session_metrics_test.dart` (nuovo)
**Interfaces:**
- Consumes: colonne v3 di E1.1; `KiteLog.warn` (E0)
- Produces: `class SessionMeta` (tutte le colonne di `Sessions` tranne `metricsJson`/`trackJson` più `metricsJson`), `SessionDao.watchSessionMetas()`, `SessionDao.metaById(String)`, `SessionDao.trackJsonById(String)`; `SessionListItem.tryFromMeta(SessionMeta)`; `appClockProvider` (`Provider<DateTime>`); `sessionDetailProvider` autoDispose; `lastSessionTrackProvider(sessionId)`; `SessionMetrics.fromJson(json, {int version})` + `SessionMetrics.currentVersion`; `decodeTrack(String)`, `downsampleTrack(List<TrackPoint>, int)` in `track_codec.dart`

- [ ] **Step 1: Scrivi il test che fallisce**

`test/data/session_dao_test.dart` — aggiungere:

```dart
  test('watchSessionMetas non legge track_json e proietta le colonne di stato', () async {
    final s = buildKiteSession();
    final r = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(
        summary: s.payload.summary, metrics: r.metrics, cleanedTrack: r.cleanedTrack, spotName: 'Talamone');

    final List<SessionMeta> metas = await db.sessionDao.watchSessionMetas().first;
    expect(metas.single.id, 'synth-kite-1');
    expect(metas.single.spotName, 'Talamone');
    expect(metas.single.syncStatus, 'local');
    expect(metas.single.syncError, isNull);
    expect(metas.single.metricsJson, contains('jumps'));
  });

  test('metaById e trackJsonById separano metadati e traccia', () async {
    final s = buildKiteSession();
    final r = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(
        summary: s.payload.summary, metrics: r.metrics, cleanedTrack: r.cleanedTrack);

    final SessionMeta? meta = await db.sessionDao.metaById('synth-kite-1');
    expect(meta!.durationS, s.payload.summary.durationS);
    final String? track = await db.sessionDao.trackJsonById('synth-kite-1');
    expect(track, startsWith('['));
    expect(await db.sessionDao.metaById('nope'), isNull);
    expect(await db.sessionDao.trackJsonById('nope'), isNull);
  });
```

`test/data/session_providers_test.dart` — aggiungere:

```dart
  test('sessionsStreamProvider riusa gli item non cambiati fra due emissioni (N261)', () async {
    await seedDevDataIfEmpty(db);
    final List<SessionListItem> first = await container.read(sessionsStreamProvider.future);
    final SessionListItem pbBefore = first.firstWhere((s) => s.id == 'dev-seed-wing-pb');

    // Scrittura su un'altra riga: lo stream riemette tutto, ma l'item della
    // PB deve essere la stessa istanza (nessuna ridecodifica).
    await (db.update(db.sessions)..where((t) => t.id.equals('dev-seed-kite-1')))
        .write(const SessionsCompanion(syncStatus: Value('queued')));
    final List<SessionListItem> second = await container
        .read(sessionsStreamProvider.stream)
        .firstWhere((l) => l.any((s) => s.id == 'dev-seed-kite-1' && s.syncStatus == 'queued'));
    final SessionListItem pbAfter = second.firstWhere((s) => s.id == 'dev-seed-wing-pb');
    expect(identical(pbBefore, pbAfter), isTrue);
  });

  test('thirtyDayStatsProvider segue appClockProvider (A41)', () async {
    await seedDevDataIfEmpty(db);
    await container.read(sessionsStreamProvider.future);
    final ThirtyDayStats now = container.read(thirtyDayStatsProvider);
    expect(now.sessionCount, 4);

    final ProviderContainer later = ProviderContainer(
      overrides: [
        kiteDbProvider.overrideWithValue(db),
        appClockProvider.overrideWithValue(DateTime.now().add(const Duration(days: 45))),
      ],
    );
    addTearDown(later.dispose);
    await later.read(sessionsStreamProvider.future);
    expect(later.read(thirtyDayStatsProvider).sessionCount, 0);
  });

  test('sessionDetailProvider è autoDispose: senza listener viene rilasciato (A40)', () async {
    await seedDevDataIfEmpty(db);
    final ProviderSubscription<AsyncValue<SessionDetail?>> sub =
        container.listen(sessionDetailProvider('dev-seed-wing-pb'), (_, _) {});
    await container.read(sessionDetailProvider('dev-seed-wing-pb').future);
    sub.close();
    // keepAlive di 2 minuti dopo l'ultimo listener, poi dispose.
    expect(container.exists(sessionDetailProvider('dev-seed-wing-pb')), isTrue);
  });

  test('lastSessionTrackProvider sottocampiona la traccia a ≤ 240 punti', () async {
    await seedDevDataIfEmpty(db);
    final List<TrackPoint> track =
        await container.read(lastSessionTrackProvider('dev-seed-wing-pb').future);
    expect(track, isNotEmpty);
    expect(track.length, lessThanOrEqualTo(240));
  });
```

(Import aggiuntivi: `package:drift/drift.dart` per `Value`/`SessionsCompanion`, `package:kite/domain/track_point.dart`.)

`test/domain/session_metrics_test.dart` (nuovo):

```dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/session_metrics.dart';

void main() {
  test('un blob v1 congelato si decodifica ancora (C4)', () {
    final Map<String, dynamic> json =
        (jsonDecode(File('test/fixtures/metrics_v1.json').readAsStringSync()) as Map)
            .cast<String, dynamic>();
    final SessionMetrics m = SessionMetrics.fromJson(json, version: 1);
    expect(m.jumps, hasLength(2));
    expect(m.speed.maxSpeedMs, closeTo(12.0, 0.001));
  });

  test('campi lista assenti valgono [] e foil assente vale null', () {
    final SessionMetrics m = SessionMetrics.fromJson({
      'speed': {'maxSpeedMs': 1.0, 'avgMovingSpeedMs': 1.0, 'distanceM': 10.0, 'movingTimeS': 5},
    }, version: 1);
    expect(m.jumps, isEmpty);
    expect(m.maneuvers, isEmpty);
    expect(m.issues, isEmpty);
    expect(m.foil, isNull);
  });

  test('una versione futura viene rifiutata esplicitamente', () {
    expect(
      () => SessionMetrics.fromJson(const {}, version: SessionMetrics.currentVersion + 1),
      throwsA(isA<UnsupportedMetricsVersion>()),
    );
  });
}
```

`test/fixtures/metrics_v1.json` (congelato dal fixture `buildKiteSession()`; generarlo una volta con `flutter test --plain-name "insert e lettura sessione completa"` stampando `rows.single.metricsJson`, oppure con il contenuto minimo qui sotto):

```json
{"speed":{"maxSpeedMs":12.0,"avgMovingSpeedMs":9.4,"distanceM":2300.0,"movingTimeS":240},
 "jumps":[{"tTakeoffMs":30000,"airtimeMs":1400,"heightM":2.8,"landingPeakG":2.1},
          {"tTakeoffMs":90000,"airtimeMs":1500,"heightM":3.1,"landingPeakG":2.4}],
 "maneuvers":[],"foil":null,"issues":[]}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```
flutter test test/data/session_dao_test.dart test/data/session_providers_test.dart test/domain/session_metrics_test.dart
```
Atteso: errori di compilazione `Undefined class 'SessionMeta'`, `The method 'watchSessionMetas' isn't defined`, `Undefined name 'appClockProvider'`, `Undefined name 'lastSessionTrackProvider'`, `No named parameter with the name 'version'`.

- [ ] **Step 3: Implementazione minima**

`lib/domain/session_metrics.dart`:

```dart
/// Lanciata quando un blob dichiara una versione più recente di quella che
/// questa build sa leggere (app downgrade, o riga sincronizzata da una
/// versione futura via pull).
class UnsupportedMetricsVersion implements Exception {
  const UnsupportedMetricsVersion(this.found);
  final int found;
  @override
  String toString() =>
      'UnsupportedMetricsVersion: $found > ${SessionMetrics.currentVersion}';
}

class SessionMetrics {
  /// Versione del formato di [toJson]. Alzarla a ogni modifica del blob e
  /// gestire il vecchio formato in [fromJson] (lettura lazy, mai migrazione
  /// di massa delle righe locali).
  static const int currentVersion = 1;
  ...
  /// [version] è `Sessions.metricsVersion` (o `metrics.v` lato server). I
  /// campi lista assenti valgono `[]`, `foil` assente vale `null`: un blob
  /// v1 scritto da una build precedente non può mai rendere illeggibile lo
  /// storico (C4). Solo `speed` resta obbligatorio: senza velocità il blob è
  /// corrotto, non "vecchio".
  factory SessionMetrics.fromJson(Map<String, dynamic> j, {int version = currentVersion}) {
    if (version > currentVersion) throw UnsupportedMetricsVersion(version);
    final Object? speed = j['speed'];
    if (speed is! Map) {
      throw FormatException('metrics blob senza speed (version $version)');
    }
    return SessionMetrics(
      speed: SpeedStats.fromJson(speed.cast<String, dynamic>()),
      jumps: _list(j['jumps'], Jump.fromJson),
      maneuvers: _list(j['maneuvers'], Maneuver.fromJson),
      foil: j['foil'] is Map
          ? FoilMetrics.fromJson((j['foil'] as Map).cast<String, dynamic>())
          : null,
      issues: _list(j['issues'], RidingIssue.fromJson),
    );
  }

  static List<T> _list<T>(Object? raw, T Function(Map<String, dynamic>) parse) {
    if (raw is! List) return const [];
    return [for (final Object? e in raw) if (e is Map) parse(e.cast<String, dynamic>())];
  }
}
```

`lib/domain/track_codec.dart` (nuovo):

```dart
/// Codifica/decodifica della traccia GPS persistita in `Sessions.trackJson`.
/// Puro Dart: usato sia sull'isolate UI sia dentro `Isolate.run`.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'track_point.dart';

List<TrackPoint> decodeTrack(String json) => [
  for (final Object? e in jsonDecode(json) as List)
    TrackPoint.fromJson((e as Map).cast<String, dynamic>()),
];

/// Al massimo [maxPoints] punti, equispaziati per indice, primo e ultimo
/// sempre inclusi — per thumbnail/anteprime, mai per il calcolo metriche.
List<TrackPoint> downsampleTrack(List<TrackPoint> track, int maxPoints) {
  if (track.length <= maxPoints || maxPoints < 2) return track;
  final double step = (track.length - 1) / (maxPoints - 1);
  return [for (int i = 0; i < maxPoints; i++) track[math.min(track.length - 1, (i * step).round())]];
}
```

`lib/data/session_dao.dart` — aggiungere (import `../domain/sport.dart`):

```dart
/// Riga `Sessions` senza `trackJson`: tutto ciò che lista, Home, sync dei
/// metadati e dettaglio (prima di aprire la traccia) leggono. Il blob della
/// traccia (~1,3 MB per 3 h) viaggia solo via [SessionDao.trackJsonById] e
/// [SessionDao.sessionById].
class SessionMeta {
  const SessionMeta({
    required this.id,
    required this.sport,
    required this.startedAt,
    required this.durationS,
    required this.spotName,
    required this.spotId,
    required this.notes,
    required this.feeling,
    required this.metricsJson,
    required this.metricsVersion,
    required this.trackVersion,
    required this.visibility,
    required this.publishedAt,
    required this.clientUpdatedAt,
    required this.syncStatus,
    required this.syncError,
    required this.publishedByUserId,
    required this.conditionsJson,
  });

  final String id;
  final Sport sport;
  final DateTime startedAt;
  final int durationS;
  final String? spotName;
  final String? spotId;
  final String? notes;
  final int? feeling;
  final String metricsJson;
  final int metricsVersion;
  final int trackVersion;
  final String visibility;
  final DateTime? publishedAt;
  final DateTime? clientUpdatedAt;
  final String syncStatus;
  final String? syncError;
  final String? publishedByUserId;
  final String? conditionsJson;
}
```

dentro `SessionDao`:

```dart
  List<Expression<Object>> get _metaColumns => [
    sessions.id, sessions.sport, sessions.startedAt, sessions.durationS,
    sessions.spotName, sessions.spotId, sessions.notes, sessions.feeling,
    sessions.metricsJson, sessions.metricsVersion, sessions.trackVersion,
    sessions.visibility, sessions.publishedAt, sessions.clientUpdatedAt,
    sessions.syncStatus, sessions.syncError, sessions.publishedByUserId,
    sessions.conditionsJson,
  ];

  SessionMeta _metaFromRow(TypedResult r) => SessionMeta(
    id: r.read(sessions.id)!,
    sport: r.readWithConverter(sessions.sport)!,
    startedAt: r.read(sessions.startedAt)!,
    durationS: r.read(sessions.durationS)!,
    spotName: r.read(sessions.spotName),
    spotId: r.read(sessions.spotId),
    notes: r.read(sessions.notes),
    feeling: r.read(sessions.feeling),
    metricsJson: r.read(sessions.metricsJson)!,
    metricsVersion: r.read(sessions.metricsVersion)!,
    trackVersion: r.read(sessions.trackVersion)!,
    visibility: r.read(sessions.visibility)!,
    publishedAt: r.read(sessions.publishedAt),
    clientUpdatedAt: r.read(sessions.clientUpdatedAt),
    syncStatus: r.read(sessions.syncStatus)!,
    syncError: r.read(sessions.syncError),
    publishedByUserId: r.read(sessions.publishedByUserId),
    conditionsJson: r.read(sessions.conditionsJson),
  );

  /// Lista reattiva senza `track_json` (A39). Sostituisce [watchSessions]
  /// per ogni consumer: la vecchia query resta solo per i test legacy.
  Stream<List<SessionMeta>> watchSessionMetas() =>
      (selectOnly(sessions)
            ..addColumns(_metaColumns)
            ..orderBy([OrderingTerm.desc(sessions.startedAt)]))
          .watch()
          .map((rows) => rows.map(_metaFromRow).toList());

  /// Metadati di una sessione senza il blob traccia (N267).
  Future<SessionMeta?> metaById(String id) async {
    final TypedResult? r = await (selectOnly(sessions)
          ..addColumns(_metaColumns)
          ..where(sessions.id.equals(id)))
        .getSingleOrNull();
    return r == null ? null : _metaFromRow(r);
  }

  /// Solo il blob traccia (per gzip/upload, thumbnail, dettaglio).
  Future<String?> trackJsonById(String id) async {
    final TypedResult? r = await (selectOnly(sessions)
          ..addColumns([sessions.trackJson])
          ..where(sessions.id.equals(id)))
        .getSingleOrNull();
    return r?.read(sessions.trackJson);
  }
```

`lib/data/session_providers.dart` — `SessionListItem`:

```dart
class SessionListItem {
  const SessionListItem({
    required this.id, required this.sport, required this.startedAt, required this.durationS,
    required this.spotName, required this.spotId, required this.metrics, required this.visibility,
    required this.syncStatus, required this.syncError, required this.publishedAt,
    required int fingerprint,
  }) : _fingerprint = fingerprint;

  // ...campi esistenti + i nuovi:
  final String? spotId;
  final String? syncError;

  /// Hash delle colonne da cui l'item è derivato — `sessionsStreamProvider`
  /// riusa l'istanza quando coincide (N261: niente ridecodifica di
  /// `metricsJson` per righe non toccate).
  final int _fingerprint;

  static int fingerprintOf(SessionMeta m) => Object.hash(
    m.metricsJson.length, m.metricsJson.hashCode, m.metricsVersion, m.spotName, m.spotId,
    m.visibility, m.syncStatus, m.syncError, m.publishedAt, m.durationS, m.startedAt,
  );

  bool matches(SessionMeta m) => _fingerprint == fingerprintOf(m);

  /// `null` se il blob metriche non è decodificabile: la riga viene esclusa
  /// dalla lista e loggata, invece di far saltare l'intera Home (C4).
  static SessionListItem? tryFromMeta(SessionMeta m) {
    try {
      return SessionListItem(
        id: m.id, sport: m.sport, startedAt: m.startedAt, durationS: m.durationS,
        spotName: m.spotName, spotId: m.spotId,
        metrics: SessionMetrics.fromJson(
          (jsonDecode(m.metricsJson) as Map).cast<String, dynamic>(),
          version: m.metricsVersion,
        ),
        visibility: m.visibility, syncStatus: m.syncStatus, syncError: m.syncError,
        publishedAt: m.publishedAt, fingerprint: fingerprintOf(m),
      );
    } catch (e, st) {
      KiteLog.warn('sessions', 'metricsJson illeggibile per ${m.id} (v${m.metricsVersion})', error: e, stackTrace: st);
      return null;
    }
  }
}

final sessionsStreamProvider = StreamProvider<List<SessionListItem>>((ref) {
  final KiteDb db = ref.watch(kiteDbProvider);
  final Map<String, SessionListItem> cache = {};
  return db.sessionDao.watchSessionMetas().map((List<SessionMeta> metas) {
    final List<SessionListItem> items = [];
    final Set<String> seen = {};
    for (final SessionMeta m in metas) {
      seen.add(m.id);
      final SessionListItem? cached = cache[m.id];
      final SessionListItem? item =
          (cached != null && cached.matches(m)) ? cached : SessionListItem.tryFromMeta(m);
      if (item == null) continue;
      cache[m.id] = item;
      items.add(item);
    }
    cache.removeWhere((String id, _) => !seen.contains(id));
    return items;
  });
});
```

`sessionDetailProvider`:

```dart
final sessionDetailProvider = FutureProvider.autoDispose.family<SessionDetail?, String>((ref, id) async {
  // Vive 2 minuti oltre l'ultimo listener: il back Jump Replay → Session
  // Detail non ripaga la decodifica, ma 20 sessioni aperte in fila non
  // restano in memoria per sempre (A40).
  final KeepAliveLink link = ref.keepAlive();
  Timer? timer;
  ref.onCancel(() => timer = Timer(const Duration(minutes: 2), link.close));
  ref.onResume(() => timer?.cancel());
  ref.onDispose(() => timer?.cancel());

  final KiteDb db = ref.watch(kiteDbProvider);
  final SessionRow? row = await db.sessionDao.sessionById(id);
  if (row == null) return null;
  ... (gear come oggi) ...
  return SessionDetail.fromRow(row, gear: gear);
});

/// Solo la traccia dell'ultima sessione, sottocampionata per la thumbnail
/// della Home (88 px): decodifica fuori dall'isolate UI, nessuna
/// `SessionDetail` completa trattenuta per un'anteprima.
final lastSessionTrackProvider = FutureProvider.autoDispose.family<List<TrackPoint>, String>((ref, id) async {
  final KiteDb db = ref.watch(kiteDbProvider);
  final String? json = await db.sessionDao.trackJsonById(id);
  if (json == null) return const [];
  return Isolate.run(() => downsampleTrack(decodeTrack(json), 240));
});

/// Istante corrente osservabile: `main.dart` lo invalida su resume, così i
/// rollup temporali si ricalcolano invece di restare congelati al primo
/// build (A41). Override nei test per un clock fisso.
final appClockProvider = Provider<DateTime>((ref) => DateTime.now());
```

In `SessionDetail.fromRow` passare `version: row.metricsVersion` a `SessionMetrics.fromJson` e usare `decodeTrack(row.trackJson)`. In `thirtyDayStatsProvider`: `final DateTime now = ref.watch(appClockProvider);`.

`lib/main.dart`:

```dart
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(appClockProvider);
      _kickSync();
    }
  }
```

`lib/ui/screens/home/home_screen.dart:88-92`:

```dart
    final AsyncValue<List<TrackPoint>> lastSessionTrackAsync = lastSession == null
        ? const AsyncValue.data(<TrackPoint>[])
        : ref.watch(lastSessionTrackProvider(lastSession.id));
    final List<TrackPoint> lastSessionTrack = lastSessionTrackAsync.valueOrNull ?? const [];
```

e alla riga 62 `final DateTime now = ref.watch(appClockProvider);`.

- [ ] **Step 4: Esegui e verifica che passi**

```
flutter test test/data/session_dao_test.dart test/data/session_providers_test.dart test/domain/session_metrics_test.dart test/ui/home_test.dart test/ui/session_detail_test.dart
flutter analyze && flutter test
```
Atteso: verdi, 0 issue.

- [ ] **Step 5: Commit**

```
git add lib/data/session_dao.dart lib/data/session_dao.g.dart lib/data/session_providers.dart lib/domain/session_metrics.dart lib/domain/track_codec.dart lib/main.dart lib/ui/screens/home/home_screen.dart test/
git commit -m "perf(data): proiezioni DAO senza track_json, cache lista sessioni, parser metriche versionato, clock invalidabile

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E1.3: Ingest fuori dall'isolate UI e traccia compatta

**Chiude:** A42, N262
**Files:**
- Modify: `lib/data/session_repository.dart:12-21`, `lib/data/session_dao.dart:20-40` (`insertFullSessionEncoded`), `lib/domain/track_codec.dart` (encoder compatto)
- Test: `test/data/session_repository_test.dart`, `test/domain/track_codec_test.dart` (nuovo)
**Interfaces:**
- Consumes: `decodeTrack` (E1.2)
- Produces: `encodeTrackCompact(List<TrackPoint>)`; `SessionDao.insertFullSessionEncoded({summary, metricsJson, trackJson, spotName, notes})`; `SessionRepository.ingestWatchPayload` (firma invariata) + `SessionRepository.onIngested` (`void Function(String sessionId)?`, usato da E1.10)

- [ ] **Step 1: Scrivi il test che fallisce**

`test/domain/track_codec_test.dart` (nuovo):

```dart
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/track_codec.dart';
import 'package:kite/domain/track_point.dart';

void main() {
  test('encodeTrackCompact: 6 decimali lat/lon, 2 su speed, chiavi null omesse', () {
    const TrackPoint p = TrackPoint(
      tMs: 1000, lat: 37.8612345678, lon: 12.4698765432, speedMs: 7.123456, accuracyM: null, baroAltM: 3.14159,
    );
    final String json = encodeTrackCompact([p]);
    final Map<String, dynamic> row = ((jsonDecode(json) as List).single as Map).cast<String, dynamic>();
    expect(row['lat'], 37.861235);
    expect(row['lon'], 12.469877);
    expect(row['speedMs'], 7.12);
    expect(row['baroAltM'], 3.14);
    expect(row.containsKey('accuracyM'), isFalse);
    // Round trip col decoder esistente.
    final List<TrackPoint> back = decodeTrack(json);
    expect(back.single.accuracyM, isNull);
    expect(back.single.lat, closeTo(37.861235, 1e-9));
  });

  test('il compatto è almeno il 30% più piccolo del toJson pieno su 3600 punti', () {
    final List<TrackPoint> track = [
      for (int i = 0; i < 3600; i++)
        TrackPoint(tMs: i * 1000, lat: 37.86 + i * 1e-5, lon: 12.46 + i * 1e-5, speedMs: 6.0 + (i % 7) / 3, baroAltM: null),
    ];
    final int full = jsonEncode(track.map((p) => p.toJson()).toList()).length;
    final int compact = encodeTrackCompact(track).length;
    expect(compact, lessThan(full * 0.7));
  });
}
```

`test/data/session_repository_test.dart` — aggiungere:

```dart
  test('ingest salva la traccia compatta e chiama onIngested (A42/N262)', () async {
    final s = buildKiteSession();
    String? ingested;
    repo.onIngested = (String id) => ingested = id;
    final String id = await repo.ingestWatchPayload(s.payload.toJson());
    expect(ingested, id);
    final String? track = await db.sessionDao.trackJsonById(id);
    expect(track, isNot(contains('"accuracyM":null')));
  });

  test('payload malformato dentro l\'isolate riemerge come FormatException, mai RemoteError', () async {
    final Map<String, dynamic> j = buildKiteSession().payload.toJson();
    (j['track'] as List)[0] = {'tMs': 'x'};
    await expectLater(repo.ingestWatchPayload(j), throwsA(isA<FormatException>()));
    expect(await db.sessionDao.allSessions(), isEmpty);
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```
flutter test test/domain/track_codec_test.dart test/data/session_repository_test.dart
```
Atteso: `The function 'encodeTrackCompact' isn't defined`, `The setter 'onIngested' isn't defined`.

- [ ] **Step 3: Implementazione minima**

`lib/domain/track_codec.dart` — aggiungere:

```dart
double _round(double v, int decimals) {
  final num f = math.pow(10, decimals);
  return (v * f).round() / f;
}

/// Traccia persistita: lat/lon a 6 decimali (≈11 cm), velocità a 2,
/// baro/accuracy a 2/1, chiavi null omesse (N262). `TrackPoint.toJson`
/// resta a piena precisione per il contratto watch → app.
String encodeTrackCompact(List<TrackPoint> track) => jsonEncode([
  for (final TrackPoint p in track)
    {
      'tMs': p.tMs,
      'lat': _round(p.lat, 6),
      'lon': _round(p.lon, 6),
      'speedMs': _round(p.speedMs, 2),
      if (p.accuracyM != null) 'accuracyM': _round(p.accuracyM!, 1),
      if (p.baroAltM != null) 'baroAltM': _round(p.baroAltM!, 2),
    },
]);
```

`lib/data/session_dao.dart`:

```dart
  Future<void> insertFullSession({
    required SessionSummary summary,
    required SessionMetrics metrics,
    required List<TrackPoint> cleanedTrack,
    String? spotName,
    String? notes,
  }) => insertFullSessionEncoded(
    summary: summary,
    metricsJson: jsonEncode(metrics.toJson()),
    trackJson: encodeTrackCompact(cleanedTrack),
    spotName: spotName,
    notes: notes,
  );

  /// Variante con blob già serializzati (da un `Isolate.run`): l'isolate UI
  /// non paga né l'encode né la copia degli oggetti.
  Future<void> insertFullSessionEncoded({
    required SessionSummary summary,
    required String metricsJson,
    required String trackJson,
    String? spotName,
    String? notes,
  }) {
    return into(sessions).insert(
      SessionsCompanion.insert(
        id: summary.id,
        sport: summary.sport,
        startedAt: summary.startedAt,
        durationS: summary.durationS,
        spotName: Value(spotName),
        notes: Value(notes),
        metricsJson: metricsJson,
        trackJson: trackJson,
        metricsVersion: const Value(SessionMetrics.currentVersion),
      ),
      mode: InsertMode.insertOrIgnore,
    );
  }
```

`lib/data/session_repository.dart`:

```dart
import 'dart:convert';
import 'dart:isolate';

import '../domain/session_summary.dart';
import '../domain/track_codec.dart';
import '../domain/watch_payload.dart';
import '../metrics/metrics_engine.dart';
import 'db.dart';

/// Risultato serializzato dell'analisi, unico oggetto che attraversa il
/// confine dell'isolate (solo stringhe e valori primitivi).
class IngestOutcome {
  const IngestOutcome({required this.summary, required this.metricsJson, required this.trackJson});
  final SessionSummary summary;
  final String metricsJson;
  final String trackJson;
}

/// Pipeline di ingest: payload JSON dal watch → parse (con controllo schema)
/// → motore metriche → persistenza locale. Idempotente sull'id sessione.
/// Parse + analisi + encode girano in `Isolate.run` (A42): una sessione di
/// 4 h non blocca più l'isolate UI per l'intera pipeline.
class SessionRepository {
  SessionRepository(this.db);

  final KiteDb db;

  /// Notifica post-persistenza (E1.10 vi aggancia l'arricchimento spot/
  /// condizioni). Mai invocata se l'insert è stato ignorato per id duplicato?
  /// Sì, invocata comunque: l'arricchimento è idempotente.
  void Function(String sessionId)? onIngested;

  static IngestOutcome analyzeForIngest(Map<String, dynamic> json) {
    try {
      final WatchPayload payload = WatchPayload.fromJson(json);
      final result = analyzeSession(payload);
      return IngestOutcome(
        summary: payload.summary,
        metricsJson: jsonEncode(result.metrics.toJson()),
        trackJson: encodeTrackCompact(result.cleanedTrack),
      );
    } on TypeError catch (e) {
      // TypeError non è trasferibile fra isolate (diventerebbe un
      // RemoteError opaco): lo traduciamo in una FormatException che
      // `watch_sync.dart` mappa già su `malformed_payload`.
      throw FormatException('payload watch malformato: $e');
    }
  }

  Future<String> ingestWatchPayload(Map<String, dynamic> json) async {
    final IngestOutcome out = await Isolate.run(() => analyzeForIngest(json));
    await db.sessionDao.insertFullSessionEncoded(
      summary: out.summary,
      metricsJson: out.metricsJson,
      trackJson: out.trackJson,
    );
    onIngested?.call(out.summary.id);
    return out.summary.id;
  }
}
```

`UnsupportedSchemaError` e `FormatException` sono oggetti semplici e attraversano `Isolate.run` con il loro tipo: il test esistente «schema futuro → UnsupportedSchemaError» resta verde.

- [ ] **Step 4: Esegui e verifica che passi**

```
flutter test test/domain/track_codec_test.dart test/data/session_repository_test.dart test/data/session_dao_test.dart test/platform
flutter analyze && flutter test
```

- [ ] **Step 5: Commit**

```
git add lib/data/session_repository.dart lib/data/session_dao.dart lib/domain/track_codec.dart test/domain/track_codec_test.dart test/data/session_repository_test.dart
git commit -m "perf(ingest): analisi watch in Isolate.run e traccia persistita compatta

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E1.4: SupabaseSyncApi — classificazione errori, RPC `publish_session` atomica, limiti metriche

**Chiude:** A43, N143, N100, N114, N149, N150
**Files:**
- Create: `supabase/migrations/20260905120000_publish_session_rpc.sql`, `tool/sql/smoke_publish_session.sql`, `lib/data/sync/publish_limits.dart`, `test/fixtures/fake_sync_api.dart`, `test/data/supabase_sync_api_test.dart`
- Modify: `lib/data/sync/sync_api.dart:21-77` (interfaccia: `publishSession` al posto dei quattro upsert; `SyncPermanentException`), `lib/data/sync/supabase_sync_api.dart:18-131` (impl RPC + `classifySyncError`), `lib/data/sync/sync_service.dart:250-337` (`_publish` chiama `publishSession` con metriche sanificate), `lib/metrics/thresholds.dart` (limiti server specchiati), `test/data/sync_service_test.dart:18-131` (FakeSyncApi spostata in fixture), `test/data/sync_resume_provider_test.dart:70-107`
**Interfaces:**
- Consumes: `SessionMeta`/`trackJsonById` (E1.2) non ancora usati qui (E1.5 li adotta); `KiteLog`
- Produces: `SyncApi.publishSession({session, metrics, gear, gearIds})`; `SyncPermanentException(code, message)`; `Object classifySyncError(Object error)` (`@visibleForTesting`, top-level in `supabase_sync_api.dart`); costanti `kSyncAuthCodes`/`kSyncPermanentCodes`; `PublishMetrics sanitizeForPublish(SessionMetrics)` in `publish_limits.dart`; `kMaxPlausibleJumpM`, `kMaxPlausibleSpeedKn`, `kMaxPlausibleDistanceM`, `kMaxPlausibleAirtimeS`, `kMaxPlausibleFoilTimeS` in `thresholds.dart`; `FakeSyncApi` condivisa in `test/fixtures/fake_sync_api.dart` (con `failNextCall`, `sessions`, `metrics`, `gear`, `sessionGearLinks`, `uploadedTracks`, `callLog`, `onUploadTrack`); RPC server `public.publish_session(jsonb, jsonb, jsonb, text[]) returns text`

- [ ] **Step 1: Scrivi il test che fallisce**

`test/data/supabase_sync_api_test.dart` (nuovo):

```dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kite/data/sync/supabase_sync_api.dart';
import 'package:kite/data/sync/sync_api.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('classifySyncError (A43, N143, N100)', () {
    test('AuthRetryableFetchException (rete durante il refresh) → backoff, NON auth', () {
      final Object e = AuthRetryableFetchException(message: 'SocketException');
      expect(classifySyncError(e), same(e));
    });

    test('AuthSessionMissingException e AuthApiException → SyncAuthException', () {
      expect(classifySyncError(const AuthSessionMissingException()), isA<SyncAuthException>());
      expect(
        classifySyncError(const AuthApiException('Invalid Refresh Token', statusCode: '400')),
        isA<SyncAuthException>(),
      );
    });

    test('PostgrestException PGRST301 (JWT expired) → auth', () {
      expect(
        classifySyncError(const PostgrestException(message: 'JWT expired', code: 'PGRST301')),
        isA<SyncAuthException>(),
      );
    });

    test('42501 con "jwt" nel messaggio NON è auth: è permanente', () {
      final Object mapped = classifySyncError(
        const PostgrestException(message: 'permission denied (jwt role)', code: '42501'),
      );
      expect(mapped, isA<SyncPermanentException>());
      expect((mapped as SyncPermanentException).code, '42501');
    });

    test('23514 check_violation → permanente', () {
      expect(
        classifySyncError(const PostgrestException(message: 'violates check', code: '23514')),
        isA<SyncPermanentException>(),
      );
    });

    test('StorageException 401 → auth, 413 → permanente, 503 → backoff', () {
      expect(classifySyncError(const StorageException('x', statusCode: '401')), isA<SyncAuthException>());
      expect(classifySyncError(const StorageException('x', statusCode: '413')), isA<SyncPermanentException>());
      final Object e = const StorageException('x', statusCode: '503');
      expect(classifySyncError(e), same(e));
    });

    test('SocketException e ClientException passano invariati (backoff)', () {
      final Object s = const SocketException('down');
      final Object c = http.ClientException('reset');
      expect(classifySyncError(s), same(s));
      expect(classifySyncError(c), same(c));
    });
  });

  group('publishSession RPC (N150)', () {
    test('una sola chiamata rpc/publish_session con i tre payload e gli id gear', () async {
      final List<http.Request> requests = [];
      final SupabaseClient client = SupabaseClient(
        'http://localhost:54321',
        'anon-key',
        httpClient: MockClient((http.Request req) async {
          requests.add(req);
          return http.Response('"inserted"', 200, headers: {'content-type': 'application/json'});
        }),
      );
      addTearDown(client.dispose);
      final SupabaseSyncApi api = SupabaseSyncApi(client);

      await api.publishSession(
        session: RemoteSession(
          id: 'synth-kite-1', userId: 'user-1', sport: 'kite', spotId: null,
          startedAt: DateTime.utc(2026, 8, 1, 10), durationS: 240, visibility: 'public',
          notes: null, feeling: null, conditions: null,
          publishedAt: DateTime.utc(2026, 8, 1, 12), clientUpdatedAt: DateTime.utc(2026, 8, 1, 12),
        ),
        metrics: const RemoteMetrics(
          sessionId: 'synth-kite-1', metricsVersion: 1, distanceM: 2300, maxSpeedKn: 23.3,
          avgSpeedKn: 18.2, jumpCount: 2, maxJumpM: 3.1, totalAirtimeS: 2.9, foilTimeS: null,
          metrics: {'v': 1}, trackRef: 'user-1/synth-kite-1.json.gz', trackVersion: 1,
        ),
        gear: const [RemoteGear(id: 'gear-1', userId: 'user-1', kind: 'kite', name: 'K', sizeLabel: '9')],
        gearIds: const ['gear-1'],
      );

      expect(requests, hasLength(1));
      expect(requests.single.url.path, '/rest/v1/rpc/publish_session');
      final Map<String, dynamic> body = (jsonDecode(requests.single.body) as Map).cast<String, dynamic>();
      expect(body['p_session']['id'], 'synth-kite-1');
      expect(body['p_session']['started_at'], '2026-08-01T10:00:00.000Z');
      expect(body['p_metrics']['track_ref'], 'user-1/synth-kite-1.json.gz');
      expect(body['p_gear'], hasLength(1));
      expect(body['p_gear_ids'], ['gear-1']);
    });

    test('un esito diverso da inserted/exists è permanente (N149)', () async {
      final SupabaseClient client = SupabaseClient(
        'http://localhost:54321', 'anon-key',
        httpClient: MockClient((_) async => http.Response('null', 200, headers: {'content-type': 'application/json'})),
      );
      addTearDown(client.dispose);
      await expectLater(
        SupabaseSyncApi(client).publishSession(
          session: _anySession(), metrics: _anyMetrics(), gear: const [], gearIds: const [],
        ),
        throwsA(isA<SyncPermanentException>()),
      );
    });
  });
}

RemoteSession _anySession() => RemoteSession(
  id: 's1', userId: 'user-1', sport: 'kite', spotId: null, startedAt: DateTime.utc(2026), durationS: 1,
  visibility: 'private', notes: null, feeling: null, conditions: null,
  publishedAt: DateTime.utc(2026), clientUpdatedAt: DateTime.utc(2026),
);
RemoteMetrics _anyMetrics() => const RemoteMetrics(
  sessionId: 's1', metricsVersion: 1, distanceM: 0, maxSpeedKn: 0, avgSpeedKn: 0, jumpCount: 0,
  maxJumpM: null, totalAirtimeS: 0, foilTimeS: null, metrics: {'v': 1}, trackRef: 'user-1/s1.json.gz', trackVersion: 1,
);
```

`test/data/sync_service_test.dart` — nel test «runs the fixed step order…» sostituire l'assert sul `callLog` con:

```dart
        expect(fake.callLog, ['uploadTrack:$id', 'publishSession:$id']);
        // Sanificazione (N114): nessun salto oltre il limite server.
        expect(fake.metrics[id]!.maxJumpM, lessThanOrEqualTo(kMaxPlausibleJumpM));
```

e aggiungere il test:

```dart
  test('un salto barometrico implausibile viene scartato prima della pubblicazione (N114)', () async {
    final String id = await seedSession();
    // Inietta un salto da 55 m nel blob locale.
    final SessionRow row = (await db.sessionDao.sessionById(id))!;
    final Map<String, dynamic> m = (jsonDecode(row.metricsJson) as Map).cast<String, dynamic>();
    (m['jumps'] as List).add({'tTakeoffMs': 1, 'airtimeMs': 900, 'heightM': 55.0, 'landingPeakG': 2.0});
    await (db.update(db.sessions)..where((t) => t.id.equals(id)))
        .write(SessionsCompanion(metricsJson: Value(jsonEncode(m))));

    final FakeSyncApi fake = FakeSyncApi();
    final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);
    await service.publishSession(id, 'public');
    await service.drainOnce();

    expect(fake.metrics[id]!.jumpCount, 2);
    expect(fake.metrics[id]!.maxJumpM, lessThan(kMaxPlausibleJumpM));
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```
flutter test test/data/supabase_sync_api_test.dart test/data/sync_service_test.dart
```
Atteso: `The function 'classifySyncError' isn't defined`, `The method 'publishSession' isn't defined for the type 'SupabaseSyncApi'`, `Undefined name 'kMaxPlausibleJumpM'`.

- [ ] **Step 3: Implementazione minima**

`supabase/migrations/20260905120000_publish_session_rpc.sql`:

```sql
-- Pubblicazione atomica di una sessione (audit N150/N149).
--
-- Prima: 4 richieste REST separate (sessions, session_metrics, gear,
-- session_gear delete+insert). Una caduta di rete fra la prima e la seconda
-- lasciava una sessione pubblica senza metriche nel feed di tutti; un
-- insert-or-ignore su un id già preso da un altro utente rispondeva 201
-- vuoto e il client marcava la riga "synced" senza che esistesse a suo nome.
-- Ora: una sola RPC security definer, tutto in una transazione, che verifica
-- che l'id non appartenga a un altro utente e restituisce l'esito.
create or replace function public.publish_session(
  p_session jsonb,
  p_metrics jsonb,
  p_gear jsonb default '[]'::jsonb,
  p_gear_ids text[] default '{}'::text[]
) returns text
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  v_id text := p_session->>'id';
  v_owner uuid;
  v_inserted boolean := false;
begin
  if v_uid is null then
    raise exception 'auth required' using errcode = '42501';
  end if;
  if v_id is null or (p_session->>'user_id')::uuid is distinct from v_uid then
    raise exception 'user_id mismatch' using errcode = '42501';
  end if;

  select s.user_id into v_owner from public.sessions s where s.id = v_id;
  if v_owner is not null and v_owner <> v_uid then
    raise exception 'session % owned by another user', v_id using errcode = '42501';
  end if;

  if v_owner is null then
    insert into public.sessions (
      id, user_id, sport, spot_id, started_at, duration_s, visibility, notes, feeling,
      conditions, published_at, client_updated_at
    ) values (
      v_id, v_uid, p_session->>'sport', nullif(p_session->>'spot_id', '')::uuid,
      (p_session->>'started_at')::timestamptz, (p_session->>'duration_s')::integer,
      p_session->>'visibility', p_session->>'notes', (p_session->>'feeling')::smallint,
      nullif(p_session->'conditions', 'null'::jsonb),
      coalesce((p_session->>'published_at')::timestamptz, now()),
      (p_session->>'client_updated_at')::timestamptz
    ) on conflict (id) do nothing;
    v_inserted := true;
  end if;

  insert into public.session_metrics (
    session_id, metrics_version, distance_m, max_speed_kn, avg_speed_kn, jump_count,
    max_jump_m, total_airtime_s, foil_time_s, metrics, track_ref, track_version
  ) values (
    v_id, coalesce((p_metrics->>'metrics_version')::integer, 1),
    (p_metrics->>'distance_m')::double precision, (p_metrics->>'max_speed_kn')::double precision,
    (p_metrics->>'avg_speed_kn')::double precision, (p_metrics->>'jump_count')::integer,
    (p_metrics->>'max_jump_m')::double precision, (p_metrics->>'total_airtime_s')::double precision,
    (p_metrics->>'foil_time_s')::double precision, p_metrics->'metrics',
    p_metrics->>'track_ref', coalesce((p_metrics->>'track_version')::integer, 1)
  ) on conflict (session_id) do nothing;

  insert into public.gear (id, user_id, kind, name, size_label)
  select g->>'id', v_uid, g->>'kind', g->>'name', coalesce(g->>'size_label', '')
    from jsonb_array_elements(coalesce(p_gear, '[]'::jsonb)) g
  on conflict (id) do nothing;

  delete from public.session_gear where session_id = v_id;
  insert into public.session_gear (session_id, gear_id)
  select v_id, gid
    from unnest(coalesce(p_gear_ids, '{}'::text[])) gid
   where exists (select 1 from public.gear g where g.id = gid and g.user_id = v_uid);

  return case when v_inserted then 'inserted' else 'exists' end;
end $$;

revoke execute on function public.publish_session(jsonb, jsonb, jsonb, text[]) from public, anon;
grant execute on function public.publish_session(jsonb, jsonb, jsonb, text[]) to authenticated;
```

`tool/sql/smoke_publish_session.sql`:

```sql
-- Smoke post-push: la funzione esiste, è security definer, anon non può eseguirla.
select proname, prosecdef from pg_proc where proname = 'publish_session';
select has_function_privilege('anon', 'public.publish_session(jsonb,jsonb,jsonb,text[])', 'execute') as anon_can_exec;
select has_function_privilege('authenticated', 'public.publish_session(jsonb,jsonb,jsonb,text[])', 'execute') as auth_can_exec;
```
Atteso: una riga con `prosecdef = t`, `anon_can_exec = f`, `auth_can_exec = t`.

`lib/metrics/thresholds.dart` — aggiungere in fondo:

```dart
// Limiti specchiati dai CHECK di supabase/migrations/20260828090000_
// integrity_hardening.sql: il client scarta/clampa PRIMA dell'upload, così
// un glitch barometrico non trasforma la pubblicazione in un 23514 perenne.
const double kMaxPlausibleJumpM = 40;
const double kMaxPlausibleSpeedKn = 80;
const double kMaxPlausibleDistanceM = 500000;
const double kMaxPlausibleAirtimeS = 86400;
const double kMaxPlausibleFoilTimeS = 86400;
```

`lib/data/sync/publish_limits.dart` (nuovo):

```dart
/// Sanificazione delle metriche denormalizzate prima della pubblicazione
/// (N100/N114): stessi limiti dei CHECK server. I salti oltre
/// [kMaxPlausibleJumpM] vengono scartati dal conteggio/airtime; i restanti
/// valori vengono clampati. Il blob `metrics` jsonb resta quello locale
/// (non ha CHECK), così il dato grezzo non va perso.
library;

import 'dart:math' as math;

import '../../domain/jump.dart';
import '../../domain/session_metrics.dart';
import '../../metrics/thresholds.dart';

const double _kMsToKt = 1.9438444924;

class PublishMetrics {
  const PublishMetrics({
    required this.distanceM,
    required this.maxSpeedKn,
    required this.avgSpeedKn,
    required this.jumpCount,
    required this.maxJumpM,
    required this.totalAirtimeS,
    required this.foilTimeS,
    required this.droppedJumps,
  });

  final double distanceM;
  final double maxSpeedKn;
  final double avgSpeedKn;
  final int jumpCount;
  final double? maxJumpM;
  final double totalAirtimeS;
  final double? foilTimeS;

  /// Quanti salti sono stati esclusi perché implausibili (per il log).
  final int droppedJumps;
}

double _clamp(double v, double max) => v.isNaN ? 0 : math.min(math.max(v, 0), max);

PublishMetrics sanitizeForPublish(SessionMetrics m) {
  final List<Jump> plausible = [
    for (final Jump j in m.jumps)
      if (!j.heightM.isNaN && j.heightM >= 0 && j.heightM <= kMaxPlausibleJumpM) j,
  ];
  double? maxJumpM;
  var airtimeMs = 0;
  for (final Jump j in plausible) {
    if (maxJumpM == null || j.heightM > maxJumpM) maxJumpM = j.heightM;
    airtimeMs += j.airtimeMs;
  }
  final double maxKn = _clamp(m.speed.maxSpeedMs * _kMsToKt, kMaxPlausibleSpeedKn);
  final double avgKn = math.min(_clamp(m.speed.avgMovingSpeedMs * _kMsToKt, kMaxPlausibleSpeedKn), maxKn);
  return PublishMetrics(
    distanceM: _clamp(m.speed.distanceM, kMaxPlausibleDistanceM),
    maxSpeedKn: maxKn,
    avgSpeedKn: avgKn,
    jumpCount: plausible.length,
    maxJumpM: maxJumpM,
    totalAirtimeS: _clamp(airtimeMs / 1000, kMaxPlausibleAirtimeS),
    foilTimeS: m.foil == null ? null : _clamp(m.foil!.foilTimeS.toDouble(), kMaxPlausibleFoilTimeS),
    droppedJumps: m.jumps.length - plausible.length,
  );
}
```

`lib/data/sync/sync_api.dart` — interfaccia:

```dart
abstract interface class SyncApi {
  /// Storage bucket `tracks`, path `<userId>/<sessionId>.json.gz` (upsert).
  Future<String> uploadTrack(String sessionId, String userId, List<int> gzipBytes);

  /// RPC `publish_session` (security definer, una transazione): inserisce
  /// sessione + metriche + gear + link in un colpo solo, insert-or-ignore
  /// sulla sessione/metriche, verifica che l'id non appartenga a un altro
  /// utente (→ 42501 → [SyncPermanentException]). Idempotente: una seconda
  /// chiamata per lo stesso id risponde `exists` senza toccare nulla.
  Future<void> publishSession({
    required RemoteSession session,
    required RemoteMetrics metrics,
    required List<RemoteGear> gear,
    required List<String> gearIds,
  });

  Future<void> updateSessionMeta({...invariato...});
}

/// Errore che nessun retry potrà mai risolvere (CHECK violato, RLS, id già
/// preso da un altro utente, payload rifiutato dal server): `SyncService`
/// porta l'entry in dead-letter subito, senza consumare i tentativi.
class SyncPermanentException implements Exception {
  const SyncPermanentException(this.code, this.message);
  final String code;
  final String message;
  @override
  String toString() => 'SyncPermanentException($code): $message';
}
```

`RemoteSession` acquista `final Map<String, dynamic>? conditions;` (parametro nominato obbligatorio, serializzato come `'conditions': conditions`) — E1.10 lo popola, qui vale `null`.

`lib/data/sync/supabase_sync_api.dart`:

```dart
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'sync_api.dart';

/// Codici PostgREST/GoTrue che significano "il token non vale più".
const Set<String> kSyncAuthCodes = {'401', 'PGRST301', 'PGRST303'};

/// Codici Postgres/PostgREST che nessun retry cambierà.
const Set<String> kSyncPermanentCodes = {
  '22003', '22P02', // valore fuori range / testo non convertibile
  '23502', '23503', '23505', '23514', // not null, FK, unique, check
  '42501', '42703', '42883', // RLS/permessi, colonna o funzione inesistente
  'P0001', // raise exception nelle RPC (owner mismatch)
  'PGRST100', 'PGRST102', 'PGRST200', 'PGRST202', 'PGRST204', // query/payload malformati
};

/// Mappa un'eccezione di `supabase_flutter` nella classe che `SyncService`
/// capisce: [SyncAuthException] (pausa fino al prossimo sign-in),
/// [SyncPermanentException] (dead-letter), oppure l'eccezione stessa
/// (transitoria → backoff). Pura, testata in isolamento (A43).
@visibleForTesting
Object classifySyncError(Object error) {
  // Rete assente durante il refresh del token: gotrue la modella come
  // sottotipo di AuthException, ma è un problema di rete, non di sessione
  // (N143).
  if (error is AuthRetryableFetchException) return error;
  if (error is AuthException) return SyncAuthException(error.message);
  if (error is PostgrestException) {
    final String? code = error.code;
    if (code != null && kSyncAuthCodes.contains(code)) return SyncAuthException(error.message);
    if (code != null && kSyncPermanentCodes.contains(code)) {
      return SyncPermanentException(code, error.message);
    }
    return error;
  }
  if (error is StorageException) {
    final String? status = error.statusCode;
    if (status == '401') return SyncAuthException(error.message);
    if (status == '400' || status == '403' || status == '413' || status == '415') {
      return SyncPermanentException('storage_$status', error.message);
    }
    return error;
  }
  // SocketException, http.ClientException, TimeoutException, FunctionException…
  if (error is SocketException || error is http.ClientException) return error;
  return error;
}

class SupabaseSyncApi implements SyncApi {
  SupabaseSyncApi(this._client);

  final SupabaseClient _client;

  @override
  Future<void> publishSession({
    required RemoteSession session,
    required RemoteMetrics metrics,
    required List<RemoteGear> gear,
    required List<String> gearIds,
  }) => _guarded(() async {
    final dynamic result = await _client.rpc(
      'publish_session',
      params: {
        'p_session': session.toJson(),
        'p_metrics': metrics.toJson(),
        'p_gear': [for (final RemoteGear g in gear) g.toJson()],
        'p_gear_ids': gearIds,
      },
    );
    if (result != 'inserted' && result != 'exists') {
      throw SyncPermanentException('bad_rpc_result', 'publish_session ha risposto: $result');
    }
  });

  @override
  Future<String> uploadTrack(String sessionId, String userId, List<int> gzipBytes) async {
    ...invariato...
  }

  @override
  Future<void> updateSessionMeta({...}) => _guarded(() async { ...invariato... });

  Future<T> _guarded<T>(Future<T> Function() action) async {
    try {
      return await action();
    } catch (error, stackTrace) {
      final Object mapped = classifySyncError(error);
      if (identical(mapped, error)) rethrow;
      Error.throwWithStackTrace(mapped, stackTrace);
    }
  }
}
```

`lib/data/sync/sync_service.dart` — `_publish`, dalla riga 291 (dopo `uploadTrack`) sostituire tutto fino alla scrittura `synced` con:

```dart
    final PublishMetrics pm = sanitizeForPublish(metrics);
    if (pm.droppedJumps > 0) {
      KiteLog.warn('sync', 'sessione ${row.id}: ${pm.droppedJumps} salti oltre ${kMaxPlausibleJumpM}m esclusi dalla pubblicazione');
    }

    final List<String> gearIds = await _linkedGearIds(row.id);
    final List<GearRow> gearRows = gearIds.isEmpty
        ? const []
        : await (db.select(db.gearItems)..where((t) => t.id.isIn(gearIds))).get();

    await api.publishSession(
      session: RemoteSession(
        id: row.id, userId: userId, sport: row.sport.name, spotId: row.spotId,
        startedAt: row.startedAt, durationS: row.durationS, visibility: row.visibility,
        notes: row.notes, feeling: row.feeling, conditions: null,
        publishedAt: publishedAt, clientUpdatedAt: clientUpdatedAt,
      ),
      metrics: RemoteMetrics(
        sessionId: row.id, metricsVersion: row.metricsVersion,
        distanceM: pm.distanceM, maxSpeedKn: pm.maxSpeedKn, avgSpeedKn: pm.avgSpeedKn,
        jumpCount: pm.jumpCount, maxJumpM: pm.maxJumpM, totalAirtimeS: pm.totalAirtimeS,
        foilTimeS: pm.foilTimeS,
        metrics: {'v': row.metricsVersion, ...metrics.toJson()},
        trackRef: trackRef, trackVersion: row.trackVersion,
      ),
      gear: [
        for (final GearRow g in gearRows)
          RemoteGear(id: g.id, userId: userId, kind: g.kind, name: g.name, sizeLabel: g.sizeLabel),
      ],
      gearIds: gearIds,
    );

    await (db.update(db.sessions)..where((t) => t.id.equals(row.id))).write(
      const SessionsCompanion(syncStatus: Value('synced')),
    );
```

(rimuovere il calcolo locale di `maxJumpM`/`totalAirtimeMs` e la costante `_kMsToKt` di `sync_service.dart`, ora in `publish_limits.dart`).

`test/fixtures/fake_sync_api.dart` (nuovo; sostituisce la classe interna di `sync_service_test.dart`, che ora la importa con `import '../fixtures/fake_sync_api.dart';` — idem `sync_resume_provider_test.dart` che cancella la propria `_FakeSyncApi` e usa `failNextCall('uploadTrack', const SyncAuthException('expired'))`):

```dart
import 'package:kite/data/sync/sync_api.dart';

/// Fake fedele al contratto server (N14): `publishSession` è insert-or-
/// ignore (una seconda chiamata per lo stesso id NON sovrascrive) e rifiuta
/// con [SyncPermanentException] un id già registrato da un altro utente,
/// come fa la RPC `publish_session`.
class FakeSyncApi implements SyncApi {
  final Map<String, RemoteSession> sessions = {};
  final Map<String, RemoteMetrics> metrics = {};
  final Map<String, RemoteGear> gear = {};
  final Map<String, List<String>> sessionGearLinks = {};
  final Map<String, List<int>> uploadedTracks = {};
  final List<String> uploadTrackCalls = [];
  final List<UpdateMetaCall> updateSessionMetaCalls = [];
  final List<String> callLog = [];
  final Map<String, Object> _failNext = {};

  Future<void> Function(String sessionId)? onUploadTrack;

  void failNextCall(String method, Object error) => _failNext[method] = error;

  void _maybeThrow(String method) {
    final Object? error = _failNext.remove(method);
    if (error != null) throw error;
  }

  @override
  Future<String> uploadTrack(String sessionId, String userId, List<int> gzipBytes) async {
    uploadTrackCalls.add(sessionId);
    if (onUploadTrack != null) await onUploadTrack!(sessionId);
    _maybeThrow('uploadTrack');
    final String path = '$userId/$sessionId.json.gz';
    uploadedTracks[path] = gzipBytes;
    callLog.add('uploadTrack:$sessionId');
    return path;
  }

  @override
  Future<void> publishSession({
    required RemoteSession session,
    required RemoteMetrics metrics,
    required List<RemoteGear> gear,
    required List<String> gearIds,
  }) async {
    _maybeThrow('publishSession');
    final RemoteSession? existing = sessions[session.id];
    if (existing != null && existing.userId != session.userId) {
      throw const SyncPermanentException('42501', 'session owned by another user');
    }
    sessions.putIfAbsent(session.id, () => session);
    this.metrics.putIfAbsent(session.id, () => metrics);
    for (final RemoteGear g in gear) {
      this.gear.putIfAbsent(g.id, () => g);
    }
    sessionGearLinks[session.id] = List.of(gearIds);
    callLog.add('publishSession:${session.id}');
  }

  @override
  Future<void> updateSessionMeta({
    required String sessionId, String? notes, int? feeling,
    required String visibility, required DateTime clientUpdatedAt,
  }) async {
    _maybeThrow('updateSessionMeta');
    updateSessionMetaCalls.add(UpdateMetaCall(
      sessionId: sessionId, notes: notes, feeling: feeling, visibility: visibility, clientUpdatedAt: clientUpdatedAt,
    ));
    callLog.add('updateSessionMeta:$sessionId');
  }
}

class UpdateMetaCall {
  const UpdateMetaCall({
    required this.sessionId, required this.notes, required this.feeling,
    required this.visibility, required this.clientUpdatedAt,
  });
  final String sessionId;
  final String? notes;
  final int? feeling;
  final String visibility;
  final DateTime clientUpdatedAt;
}
```

Nei test esistenti: `fake.failNextCall('upsertSession', …)` → `failNextCall('publishSession', …)`; gli assert `fake.gear.keys` e `fake.sessionGearLinks[id]` restano validi.

- [ ] **Step 4: Esegui e verifica che passi**

```
tool/db.sh psql -v ON_ERROR_STOP=1 -c begin -f supabase/migrations/20260905120000_publish_session_rpc.sql -c rollback
tool/db.sh push
tool/db.sh psql -f tool/sql/smoke_publish_session.sql
flutter test test/data/supabase_sync_api_test.dart test/data/sync_service_test.dart test/data/sync_resume_provider_test.dart
flutter analyze && flutter test
```
Atteso: prova in transazione senza errori, push applica una sola migration nuova, smoke come sopra, suite verde.

- [ ] **Step 5: Commit**

```
git add supabase/migrations/20260905120000_publish_session_rpc.sql tool/sql/smoke_publish_session.sql lib/data/sync lib/metrics/thresholds.dart test/fixtures/fake_sync_api.dart test/data/supabase_sync_api_test.dart test/data/sync_service_test.dart test/data/sync_resume_provider_test.dart
git commit -m "fix(sync): classificazione auth/permanente/transitoria, RPC publish_session atomica, cap metriche client

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E1.5: SyncService — ripresa dopo 401, dead-letter, owner, scheduler dei retry, gzip fuori isolate

**Chiude:** A12, A44, N142, N144, A93, N13, N14
**Files:**
- Create: `lib/data/sync/sync_scheduler.dart`, `test/data/sync_scheduler_test.dart`
- Modify: `lib/data/sync/sync_service.dart:39-134` (owner, `nextDueAt`, `onDrainFinished`, `retryFailed`/`discardFailed`), `:211-248` (dead-letter), `:255-268` (gzip in isolate, `metaById`), `:351-368` (`_pushMeta` via `metaById`), `lib/data/sync/outbox_dao.dart:16-44` (`enqueue(userId:)`, `nextDueAt`, rimozione `pendingFor`), `lib/data/remote/auth_repository.dart:115-124` (`authEvents`), `lib/data/remote/supabase_providers.dart:87-99` (`syncResumeProvider` su `authEvents`), `lib/main.dart:61-100` (scheduler + resume su foreground)
- Test: `test/data/sync_service_test.dart`, `test/data/sync_resume_provider_test.dart`, `test/data/sync_scheduler_test.dart`
**Interfaces:**
- Consumes: `SyncPermanentException`, `FakeSyncApi` (E1.4); `SessionMeta`/`metaById`/`trackJsonById` (E1.2)
- Produces: `SyncService.nextDueAt()`, `SyncService.onDrainFinished` (`void Function()?`), `SyncService.retryFailed(String id)`, `SyncService.discardFailed(String id)`, `kMaxSyncAttempts = 8`, `SyncOwnerMismatchException`; `OutboxDao.nextDueAt()`, `OutboxDao.enqueue({kind, refId, now, userId})`; `AuthRepository.authEvents` (`Stream<AuthState>`); `SyncScheduler(SyncService, {createTimer, now})` con `kick()`/`cancel()`; `syncStatus == 'failed'` + `syncError` scritti dal worker (consumati da E1.6)

- [ ] **Step 1: Scrivi il test che fallisce**

`test/data/sync_service_test.dart` — aggiungere:

```dart
  group('dead-letter (A44)', () {
    test('un errore permanente porta subito la riga a failed con syncError leggibile', () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      fake.failNextCall('publishSession', const SyncPermanentException('23514', 'violates check max_jump_m'));
      final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);

      await service.publishSession(id, 'public');
      await service.drainOnce();

      final SessionMeta meta = (await db.sessionDao.metaById(id))!;
      expect(meta.syncStatus, 'failed');
      expect(meta.syncError, contains('23514'));
      expect(await OutboxDao(db).dueEntries(DateTime.now().add(const Duration(days: 365))), isEmpty);
    });

    test('dopo kMaxSyncAttempts fallimenti transitori la riga va in failed', () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      DateTime clock = DateTime.utc(2026, 1, 1);
      final SyncService service = SyncService(
        db: db, api: fake, now: () => clock, currentUserId: () => 'user-1', autoDrain: false, random: math.Random(1),
      );
      await service.publishSession(id, 'public');
      for (int i = 0; i < kMaxSyncAttempts; i++) {
        fake.failNextCall('uploadTrack', Exception('blip $i'));
        await service.drainOnce();
        clock = clock.add(const Duration(hours: 1));
      }
      expect((await db.sessionDao.metaById(id))!.syncStatus, 'failed');
      expect(fake.uploadTrackCalls, hasLength(kMaxSyncAttempts));
    });

    test('retryFailed rimette in coda e discardFailed riporta a local', () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      fake.failNextCall('publishSession', const SyncPermanentException('42501', 'rls'));
      final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);
      await service.publishSession(id, 'public');
      await service.drainOnce();
      expect((await db.sessionDao.metaById(id))!.syncStatus, 'failed');

      await service.retryFailed(id);
      expect((await db.sessionDao.metaById(id))!.syncStatus, 'queued');
      await service.drainOnce();
      expect((await db.sessionDao.metaById(id))!.syncStatus, 'synced');

      final String id2 = await seedWingSession();
      fake.failNextCall('publishSession', const SyncPermanentException('42501', 'rls'));
      await service.publishSession(id2, 'public');
      await service.drainOnce();
      await service.discardFailed(id2);
      final SessionMeta m2 = (await db.sessionDao.metaById(id2))!;
      expect(m2.syncStatus, 'local');
      expect(m2.syncError, isNull);
    });
  });

  test('owner catturato all\'enqueue: un altro utente al drain non carica nulla (N142)', () async {
    final String id = await seedSession();
    final FakeSyncApi fake = FakeSyncApi();
    String current = 'user-A';
    final SyncService service = SyncService(db: db, api: fake, currentUserId: () => current, autoDrain: false);
    await service.publishSession(id, 'public');
    expect((await db.sessionDao.metaById(id))!.publishedByUserId, 'user-A');

    current = 'user-B';
    await service.drainOnce();
    expect(fake.uploadTrackCalls, isEmpty);
    expect(service.authPaused, isFalse);
    final SyncOutboxData entry = (await OutboxDao(db).dueEntries(DateTime.now().add(const Duration(days: 1)))).single;
    expect(entry.lastError, contains('user-A'));
    expect((await db.sessionDao.metaById(id))!.syncStatus, 'queued');

    current = 'user-A';
    await service.drainOnce();
    expect(fake.uploadTrackCalls, [id]);
    expect(fake.sessions[id]!.userId, 'user-A');
  });

  test('il payload gzip caricato è la traccia pulita, decodificabile (N13)', () async {
    final String id = await seedSession();
    final FakeSyncApi fake = FakeSyncApi();
    final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);
    await service.publishSession(id, 'public');
    await service.drainOnce();

    final List<int> bytes = fake.uploadedTracks['user-1/$id.json.gz']!;
    final List<dynamic> json = jsonDecode(utf8.decode(gzip.decode(bytes))) as List<dynamic>;
    final analyzed = analyzeSession(buildKiteSession().payload);
    expect(json.length, analyzed.cleanedTrack.length);
    expect((json.first as Map)['tMs'], analyzed.cleanedTrack.first.tMs);
    expect(fake.metrics[id]!.trackVersion, 1);
  });

  test('retry con riga locale cambiata: il remoto conserva il primo valore (N14)', () async {
    final String id = await seedSession();
    final FakeSyncApi fake = FakeSyncApi();
    final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);
    await service.publishSession(id, 'public');
    await service.drainOnce();
    // Seconda pubblicazione "forzata" con altra visibilità: la fake ignora.
    await service.discardFailed(id); // riporta a local per il test
    await service.publishSession(id, 'private');
    await service.drainOnce();
    expect(fake.sessions[id]!.visibility, 'public');
  });

  test('nextDueAt: null a coda vuota, now per entry fresche, il min dei nextRetryAt altrimenti', () async {
    final String id = await seedSession();
    final FakeSyncApi fake = FakeSyncApi();
    DateTime clock = DateTime.utc(2026, 1, 1, 10);
    final SyncService service = SyncService(
      db: db, api: fake, now: () => clock, currentUserId: () => 'user-1', autoDrain: false, random: math.Random(3),
    );
    expect(await service.nextDueAt(), isNull);
    await service.publishSession(id, 'public');
    expect(await service.nextDueAt(), clock);
    fake.failNextCall('uploadTrack', Exception('blip'));
    await service.drainOnce();
    final DateTime? next = await service.nextDueAt();
    expect(next, isNotNull);
    expect(next!.isAfter(clock), isTrue);
  });
```

(import aggiuntivi: `dart:convert`, `dart:io`, `package:kite/data/session_dao.dart`.)

`test/data/sync_resume_provider_test.dart` — aggiungere:

```dart
  test('initialSession + tokenRefreshed dello STESSO utente riattivano il worker (A12)', () async {
    final KiteDb db = KiteDb(NativeDatabase.memory());
    addTearDown(db.close);
    final SynthSession synth = buildKiteSession();
    final analyzed = analyzeSession(synth.payload);
    await db.sessionDao.insertFullSession(
      summary: synth.payload.summary, metrics: analyzed.metrics, cleanedTrack: analyzed.cleanedTrack,
    );
    final String sessionId = synth.payload.summary.id;

    final FakeSyncApi api = FakeSyncApi();
    final SyncService sync = SyncService(db: db, api: api, currentUserId: () => 'user-1', autoDrain: false);
    final _FakeAuthClient authClient = _FakeAuthClient();
    addTearDown(authClient.close);
    final ProviderContainer container = ProviderContainer(overrides: [
      authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(authClient)),
      syncServiceProvider.overrideWithValue(sync),
    ]);
    addTearDown(container.dispose);
    container.read(syncResumeProvider);

    // Sessione già presente all'avvio.
    authClient.emit(AuthState(AuthChangeEvent.initialSession, _session(_user('user-1'))));
    await Future<void>.delayed(Duration.zero);

    // Token scaduto: il drain va in pausa.
    api.failNextCall('uploadTrack', const SyncAuthException('expired'));
    await sync.publishSession(sessionId, 'public');
    await sync.drainOnce();
    expect(sync.authPaused, isTrue);

    // supabase_flutter rinnova il token da solo: stesso user id.
    authClient.emit(AuthState(AuthChangeEvent.tokenRefreshed, _session(_user('user-1'))));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    expect(sync.authPaused, isFalse);
    expect((await db.sessionDao.metaById(sessionId))!.syncStatus, 'synced');
  });
```

`test/data/sync_scheduler_test.dart` (nuovo):

```dart
import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/sync/sync_scheduler.dart';
import 'package:kite/data/sync/sync_service.dart';
import 'package:kite/metrics/metrics_engine.dart';

import '../fixtures/fake_sync_api.dart';
import '../fixtures/synth.dart';

/// Timer manuale: registra durata e callback, il test lo fa scattare.
class _ManualTimer implements Timer {
  _ManualTimer(this.duration, this.callback);
  final Duration duration;
  final void Function() callback;
  bool _active = true;
  void fire() { if (_active) { _active = false; callback(); } }
  @override void cancel() => _active = false;
  @override bool get isActive => _active;
  @override int get tick => 0;
}

void main() {
  test('dopo un fallimento arma un timer sul nextRetryAt e al tick ridrena (N144)', () async {
    final KiteDb db = KiteDb(NativeDatabase.memory());
    addTearDown(db.close);
    final SynthSession s = buildKiteSession();
    final analyzed = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(summary: s.payload.summary, metrics: analyzed.metrics, cleanedTrack: analyzed.cleanedTrack);

    DateTime clock = DateTime.utc(2026, 1, 1, 10);
    final FakeSyncApi api = FakeSyncApi();
    final SyncService sync = SyncService(db: db, api: api, now: () => clock, currentUserId: () => 'user-1', autoDrain: false);
    final List<_ManualTimer> timers = [];
    final SyncScheduler scheduler = SyncScheduler(
      sync,
      now: () => clock,
      createTimer: (Duration d, void Function() cb) { final t = _ManualTimer(d, cb); timers.add(t); return t; },
    );

    api.failNextCall('uploadTrack', Exception('blip'));
    await sync.publishSession(s.payload.summary.id, 'public');
    await scheduler.kick();

    expect(timers, hasLength(1));
    expect(timers.single.duration.inSeconds, greaterThan(0));

    clock = clock.add(timers.single.duration + const Duration(seconds: 1));
    timers.single.fire();
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    expect(api.uploadTrackCalls, hasLength(2));
    expect((await db.sessionDao.metaById(s.payload.summary.id))!.syncStatus, 'synced');
    // Coda vuota: nessun nuovo timer armato.
    expect(timers.where((t) => t.isActive), isEmpty);

    scheduler.cancel();
  });
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```
flutter test test/data/sync_service_test.dart test/data/sync_resume_provider_test.dart test/data/sync_scheduler_test.dart
```
Atteso: `Undefined name 'kMaxSyncAttempts'`, `The method 'retryFailed' isn't defined`, `Target of URI doesn't exist: 'package:kite/data/sync/sync_scheduler.dart'`; il test A12 (dopo aver rimosso i simboli mancanti) fallisce su `expect(sync.authPaused, isFalse)`.

- [ ] **Step 3: Implementazione minima**

`lib/data/sync/outbox_dao.dart`:

```dart
  Future<void> enqueue({
    required String kind,
    required String refId,
    required DateTime now,
    String? userId,
  }) => into(syncOutbox).insert(
    SyncOutboxCompanion.insert(kind: kind, refId: refId, createdAt: now, userId: Value(userId)),
  );

  // `pendingFor` rimosso (senza chiamanti dal fix round 1).

  /// Istante del prossimo tentativo utile: `null` a coda vuota, [now] se
  /// esiste almeno un'entry mai fallita, altrimenti il minimo `nextRetryAt`.
  Future<DateTime?> nextDueAt(DateTime now) async {
    final List<SyncOutboxData> all = await select(syncOutbox).get();
    if (all.isEmpty) return null;
    DateTime? min;
    for (final SyncOutboxData e in all) {
      final DateTime due = e.nextRetryAt ?? now;
      if (min == null || due.isBefore(min)) min = due;
    }
    return min!.isBefore(now) ? now : min;
  }

  Future<void> removeByRef({required String kind, required String refId}) =>
      (delete(syncOutbox)..where((t) => t.kind.equals(kind) & t.refId.equals(refId))).go();
```

`lib/data/sync/sync_service.dart` (parti nuove/cambiate):

```dart
import 'dart:isolate';
import '../../metrics/thresholds.dart';
import '../session_dao.dart';
import 'publish_limits.dart';

/// Oltre questo numero di fallimenti transitori l'entry va in dead-letter.
const int kMaxSyncAttempts = 8;

/// L'entry è stata accodata da un utente diverso da quello ora loggato:
/// resta in coda (nessun tentativo consumato), riprovata fra un'ora o al
/// ritorno di quell'account. Non mette in pausa il worker.
class SyncOwnerMismatchException implements Exception {
  const SyncOwnerMismatchException(this.owner);
  final String owner;
  @override
  String toString() => 'SyncOwnerMismatchException: pubblicata con un altro account ($owner)';
}

class SyncService {
  ...
  /// Invocata alla fine di ogni [drainOnce] (anche senza entry): il
  /// `SyncScheduler` la usa per riarmare il timer sul prossimo retry.
  void Function()? onDrainFinished;

  Future<DateTime?> nextDueAt() => _outboxDao.nextDueAt(_now());

  Future<void> publishSession(String id, String visibility) async {
    final String? userId = _currentUserId();
    if (userId == null) {
      throw StateError('publishSession richiede un utente autenticato (gate ensureSignedIn)');
    }
    var didEnqueue = false;
    await db.transaction(() async {
      final SessionMeta? row = await db.sessionDao.metaById(id);
      if (row == null) return;
      if (row.syncStatus == 'synced' || row.syncStatus == 'queued') return;
      final DateTime now = _now();
      await (db.update(db.sessions)..where((t) => t.id.equals(id))).write(
        SessionsCompanion(
          visibility: Value(visibility),
          clientUpdatedAt: Value(now),
          publishedAt: Value(row.publishedAt ?? now),
          publishedByUserId: Value(userId),
          syncStatus: const Value('queued'),
          syncError: const Value(null),
        ),
      );
      await _outboxDao.enqueue(kind: _kKindPublishSession, refId: id, now: now, userId: userId);
      didEnqueue = true;
    });
    if (didEnqueue) _kick();
  }

  /// Dead-letter → coda: azzera l'errore, rimette `queued`, riaccoda.
  Future<void> retryFailed(String id) async {
    final String? userId = _currentUserId();
    if (userId == null) throw StateError('retryFailed richiede un utente autenticato');
    await db.transaction(() async {
      final SessionMeta? row = await db.sessionDao.metaById(id);
      if (row == null || row.syncStatus != 'failed') return;
      final DateTime now = _now();
      await (db.update(db.sessions)..where((t) => t.id.equals(id))).write(
        SessionsCompanion(
          syncStatus: const Value('queued'), syncError: const Value(null),
          publishedByUserId: Value(row.publishedByUserId ?? userId), clientUpdatedAt: Value(now),
        ),
      );
      await _outboxDao.removeByRef(kind: _kKindPublishSession, refId: id);
      await _outboxDao.enqueue(kind: _kKindPublishSession, refId: id, now: now, userId: row.publishedByUserId ?? userId);
    });
    _kick();
  }

  /// Dead-letter → locale: la sessione torna ripubblicabile (anche con
  /// un'altra visibilità). `publishedAt` resta: la riga remota, se esiste,
  /// è insert-or-ignore.
  Future<void> discardFailed(String id) async {
    await db.transaction(() async {
      final SessionMeta? row = await db.sessionDao.metaById(id);
      if (row == null || (row.syncStatus != 'failed' && row.syncStatus != 'synced')) return;
      await (db.update(db.sessions)..where((t) => t.id.equals(id))).write(
        const SessionsCompanion(syncStatus: Value('local'), syncError: Value(null)),
      );
      await _outboxDao.removeByRef(kind: _kKindPublishSession, refId: id);
    });
  }

  Future<void> updateMeta(String id, {String? notes, int? feeling, String? visibility}) async {
    final SessionMeta? row = await db.sessionDao.metaById(id);
    ...invariato, ma `enqueue(..., userId: row.publishedByUserId)`...
  }

  Future<void> drainOnce() async {
    if (_draining || _authPaused) {
      onDrainFinished?.call();
      return;
    }
    _draining = true;
    try {
      ...invariato...
    } finally {
      _draining = false;
      _kickPending = false;
      onDrainFinished?.call();
    }
  }

  Future<void> _processEntry(SyncOutboxData entry) async {
    try {
      switch (entry.kind) { ...invariato... }
      await _outboxDao.remove(entry.id);
    } on SyncAuthException {
      _authPaused = true;
    } on SyncOwnerMismatchException catch (e) {
      await _outboxDao.recordFailedAttempt(
        id: entry.id, attempts: entry.attempts, // nessun tentativo consumato
        nextRetryAt: _now().add(const Duration(hours: 1)), lastError: e.toString(),
      );
    } on SyncPermanentException catch (e) {
      await _deadLetter(entry, e);
    } catch (error, stackTrace) {
      KiteLog.warn('sync', 'entry ${entry.id} (${entry.kind}) fallita, tentativo ${entry.attempts + 1}', error: error, stackTrace: stackTrace);
      await _scheduleRetry(entry, error);
    }
  }

  Future<void> _scheduleRetry(SyncOutboxData entry, Object error) async {
    final int attempts = entry.attempts + 1;
    if (attempts >= kMaxSyncAttempts) {
      await _deadLetter(entry, error, attempts: attempts);
      return;
    }
    ...backoff invariato con `attempts`...
  }

  /// Rimuove l'entry e marca la riga `failed` con l'errore leggibile (A44).
  Future<void> _deadLetter(SyncOutboxData entry, Object error, {int? attempts}) async {
    final String reason = attempts == null
        ? error.toString()
        : 'Tentativi esauriti ($attempts): $error';
    KiteLog.error('sync', 'dead-letter ${entry.kind}:${entry.refId} — $reason');
    await db.transaction(() async {
      await _outboxDao.remove(entry.id);
      if (entry.kind == _kKindPublishSession) {
        await (db.update(db.sessions)..where((t) => t.id.equals(entry.refId))).write(
          SessionsCompanion(syncStatus: const Value('failed'), syncError: Value(reason)),
        );
      }
    });
  }

  Future<void> _publish(SyncOutboxData entry) async {
    final SessionMeta? row = await db.sessionDao.metaById(entry.refId);
    if (row == null) return;
    if (row.syncStatus == 'synced') return;

    final String? userId = _currentUserId();
    if (userId == null) throw const SyncAuthException('Non autenticato.');
    final String? owner = row.publishedByUserId ?? entry.userId;
    if (owner != null && owner != userId) throw SyncOwnerMismatchException(owner);

    final SessionMetrics metrics = SessionMetrics.fromJson(
      (jsonDecode(row.metricsJson) as Map).cast<String, dynamic>(),
      version: row.metricsVersion,
    );
    final String? trackJson = await db.sessionDao.trackJsonById(row.id);
    if (trackJson == null) return;
    // gzip di ~1,3 MB fuori dall'isolate UI (A93).
    final List<int> gzipBytes = await Isolate.run(() => gzip.encode(utf8.encode(trackJson)));

    final String trackRef = await api.uploadTrack(row.id, userId, gzipBytes);
    ...resto come lasciato da E1.4 (row è SessionMeta: stessi nomi di campo)...
  }

  Future<void> _pushMeta(SyncOutboxData entry) async {
    final SessionMeta? row = await db.sessionDao.metaById(entry.refId);
    ...invariato...
  }
}
```

`lib/data/sync/sync_scheduler.dart` (nuovo):

```dart
/// Riarma un `Timer` sul prossimo `nextRetryAt` dell'outbox dopo ogni drain
/// (N144): finché l'app è in foreground i retry partono da soli, senza
/// aspettare un resume. Vive fuori da `SyncService` (che resta puro/testabile
/// senza timer). `main.dart` lo cancella su pause/dispose.
library;

import 'dart:async';

import 'sync_service.dart';

typedef TimerFactory = Timer Function(Duration delay, void Function() callback);

class SyncScheduler {
  SyncScheduler(this._sync, {TimerFactory? createTimer, DateTime Function()? now})
    : _createTimer = createTimer ?? ((Duration d, void Function() cb) => Timer(d, cb)),
      _now = now ?? DateTime.now {
    _sync.onDrainFinished = () => unawaited(_armNext());
  }

  final SyncService _sync;
  final TimerFactory _createTimer;
  final DateTime Function() _now;
  Timer? _timer;

  /// Drena subito e riarma. Idempotente: un kick mentre un timer è armato
  /// lo sostituisce.
  Future<void> kick() async {
    _timer?.cancel();
    _timer = null;
    await _sync.drainOnce(); // → onDrainFinished → _armNext
  }

  Future<void> _armNext() async {
    _timer?.cancel();
    _timer = null;
    if (_sync.authPaused) return;
    final DateTime? next = await _sync.nextDueAt();
    if (next == null) return;
    final Duration delay = next.difference(_now());
    _timer = _createTimer(delay.isNegative ? Duration.zero : delay, () => unawaited(kick()));
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
  }
}
```

`lib/data/remote/auth_repository.dart` — accanto a `userChanges`:

```dart
  /// Eventi auth grezzi, senza de-duplica per user id: `syncResumeProvider`
  /// ha bisogno anche di `tokenRefreshed` (stesso utente, token nuovo) per
  /// riattivare un worker in pausa (A12).
  Stream<AuthState> get authEvents => _auth.onAuthStateChange;
```

`lib/data/remote/supabase_providers.dart`:

```dart
const Set<AuthChangeEvent> _kResumeEvents = {
  AuthChangeEvent.initialSession, AuthChangeEvent.signedIn, AuthChangeEvent.tokenRefreshed,
};

/// Riattiva il worker su OGNI evento che porta una sessione valida — anche
/// un `tokenRefreshed` con lo stesso user id, che `authUserProvider`
/// (`.distinct` per id) filtrerebbe (A12).
final syncResumeProvider = Provider<void>((ref) {
  final AuthRepository? repo = ref.watch(authRepositoryProvider);
  if (repo == null) return;
  final StreamSubscription<AuthState> sub = repo.authEvents.listen((AuthState state) {
    if (state.session == null || !_kResumeEvents.contains(state.event)) return;
    final SyncService? sync = ref.read(syncServiceProvider);
    if (sync == null) return;
    sync.resumeAfterAuth();
    unawaited(sync.drainOnce());
  });
  ref.onDispose(sub.cancel);
});
```

`lib/main.dart` (`_KiteAppState`):

```dart
  SyncScheduler? _scheduler;

  @override
  void dispose() {
    _scheduler?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        ref.invalidate(appClockProvider);
        _kickSync();
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _scheduler?.cancel();
      default:
        break;
    }
  }

  /// Foreground/avvio: se c'è un utente, un worker eventualmente in pausa
  /// riparte (A12: il token è già stato rinnovato da supabase_flutter) e il
  /// drain viene armato dallo scheduler (N144).
  void _kickSync() {
    final SyncService? sync = ref.read(syncServiceProvider);
    if (sync == null) return;
    if (ref.read(authUserProvider).valueOrNull != null) sync.resumeAfterAuth();
    (_scheduler ??= SyncScheduler(sync)).kick();
  }
```

- [ ] **Step 4: Esegui e verifica che passi**

```
flutter test test/data/sync_service_test.dart test/data/sync_resume_provider_test.dart test/data/sync_scheduler_test.dart
flutter analyze && flutter test
```

- [ ] **Step 5: Commit**

```
git add lib/data/sync lib/data/remote lib/main.dart test/data
git commit -m "fix(sync): ripresa dopo 401 su tokenRefreshed, dead-letter con syncError, owner dell'outbox, scheduler retry, gzip in isolate

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E1.6: Session Detail — stato sync `failed` con Riprova e widget test del flusso di pubblicazione

**Chiude:** N3
**Files:**
- Modify: `lib/ui/screens/session/session_detail_screen.dart:152-154` (`liveSyncError`), `:283-288` (passaggio a `_PublishSection`), `:1456-1466` (nuovi campi), `:1521-1544` (rendering per stato), `:1549-1572` (`_SyncStatusRow` con `failed` + azioni)
- Test: `test/ui/session_publish_test.dart` (nuovo)
**Interfaces:**
- Consumes: `SyncService.retryFailed`/`discardFailed`, `syncStatus == 'failed'`, `SessionListItem.syncError` (E1.5/E1.2); `FakeSyncApi` (E1.4)
- Produces: nessuna API nuova; copy UI: `'In coda…'`, `'Pubblicata'`, `'Pubblicazione non riuscita'`, azioni `'RIPROVA'` e `'RIPORTA A LOCALE'`

- [ ] **Step 1: Scrivi il test che fallisce**

`test/ui/session_publish_test.dart` (nuovo):

```dart
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/data/remote/auth_repository.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:kite/data/session_dao.dart';
import 'package:kite/data/sync/sync_api.dart';
import 'package:kite/data/sync/sync_service.dart';
import 'package:kite/metrics/metrics_engine.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/screens/session/session_detail_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../fixtures/fake_sync_api.dart';
import '../fixtures/synth.dart';

class _FakeAuthClient implements AuthClient {
  _FakeAuthClient(this._user);
  final User _user;
  @override
  User? get currentUser => _user;
  @override
  Stream<AuthState> get onAuthStateChange => Stream.value(
    AuthState(AuthChangeEvent.signedIn, Session(accessToken: 't', tokenType: 'bearer', user: _user)),
  );
  @override
  Future<AuthResponse> signInWithIdToken({required OAuthProvider provider, required String idToken, String? nonce}) =>
      throw UnimplementedError();
  @override
  Future<void> signOut() async {}
}

User _user(String id) => User(id: id, appMetadata: const {}, userMetadata: const {}, aud: 'authenticated', createdAt: '2026-08-04T00:00:00.000Z');

Widget _app(KiteDb db, SyncService sync, String sessionId) => ProviderScope(
  overrides: [
    kiteDbProvider.overrideWithValue(db),
    syncServiceProvider.overrideWithValue(sync),
    authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(_FakeAuthClient(_user('me')))),
  ],
  child: MaterialApp(theme: kiteDarkTheme, home: SessionDetailScreen(sessionId: sessionId)),
);

Future<void> _settle(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

void main() {
  late KiteDb db;
  late FakeSyncApi api;
  late SyncService sync;
  late String sessionId;

  setUp(() async {
    db = KiteDb(NativeDatabase.memory());
    final SynthSession s = buildKiteSession();
    final analyzed = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(summary: s.payload.summary, metrics: analyzed.metrics, cleanedTrack: analyzed.cleanedTrack, spotName: 'Talamone');
    sessionId = s.payload.summary.id;
    api = FakeSyncApi();
    sync = SyncService(db: db, api: api, currentUserId: () => 'me', autoDrain: false);
  });
  tearDown(() => db.close());

  testWidgets('Pubblica → In coda… → drain → Pubblicata (N3)', (tester) async {
    await tester.pumpWidget(_app(db, sync, sessionId));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Pubblica'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Pubblica sessione'));
    await tester.tap(find.text('Pubblica sessione'));
    await tester.pumpAndSettle();

    expect(find.text('In coda…'), findsOneWidget);
    final SessionMeta queued = (await db.sessionDao.metaById(sessionId))!;
    expect(queued.syncStatus, 'queued');
    expect(queued.visibility, 'public');
    expect(queued.publishedByUserId, 'me');

    await sync.drainOnce();
    await tester.pumpAndSettle();
    expect(find.text('Pubblicata'), findsOneWidget);
    expect(api.sessions.keys, [sessionId]);
    await _settle(tester);
  });

  testWidgets('errore permanente → "Pubblicazione non riuscita" con motivo e RIPROVA', (tester) async {
    api.failNextCall('publishSession', const SyncPermanentException('23514', 'max_jump_m fuori range'));
    await tester.pumpWidget(_app(db, sync, sessionId));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Pubblica sessione'));
    await tester.tap(find.text('Pubblica sessione'));
    await tester.pumpAndSettle();
    await sync.drainOnce();
    await tester.pumpAndSettle();

    expect(find.text('Pubblicazione non riuscita'), findsOneWidget);
    expect(find.textContaining('23514'), findsOneWidget);

    await tester.tap(find.text('RIPROVA'));
    await tester.pumpAndSettle();
    expect(find.text('In coda…'), findsOneWidget);
    await sync.drainOnce();
    await tester.pumpAndSettle();
    expect(find.text('Pubblicata'), findsOneWidget);
    await _settle(tester);
  });

  testWidgets('RIPORTA A LOCALE riespone il selettore di visibilità', (tester) async {
    api.failNextCall('publishSession', const SyncPermanentException('42501', 'rls'));
    await tester.pumpWidget(_app(db, sync, sessionId));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Pubblica sessione'));
    await tester.tap(find.text('Pubblica sessione'));
    await tester.pumpAndSettle();
    await sync.drainOnce();
    await tester.pumpAndSettle();

    await tester.tap(find.text('RIPORTA A LOCALE'));
    await tester.pumpAndSettle();
    expect(find.text('Pubblica sessione'), findsOneWidget);
    expect((await db.sessionDao.metaById(sessionId))!.syncStatus, 'local');
    await _settle(tester);
  });
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```
flutter test test/ui/session_publish_test.dart
```
Atteso: il primo test passa fino a `'In coda…'`/`'Pubblicata'` (già supportati) — se passa interamente, bene; il secondo fallisce su `find.text('Pubblicazione non riuscita')` (0 widget trovati), il terzo su `find.text('RIPORTA A LOCALE')`.

- [ ] **Step 3: Implementazione minima**

`session_detail_screen.dart` intorno alla riga 154:

```dart
    final String liveSyncStatus = liveSelf?.syncStatus ?? 'local';
    final String? liveSyncError = liveSelf?.syncError;
```

passaggio (:283-288): `syncError: liveSyncError,`. `_PublishSection` acquista `final String? syncError;` (nominato, opzionale).

Build di `_PublishSectionState` (:1521-1544):

```dart
  Future<void> _retry() async {
    final SyncService? sync = ref.read(syncServiceProvider);
    if (sync == null) return;
    final bool signedIn = await ensureSignedIn(context, ref);
    if (!signedIn || !mounted) return;
    await sync.retryFailed(widget.sessionId);
  }

  Future<void> _discard() async {
    final SyncService? sync = ref.read(syncServiceProvider);
    if (sync == null) return;
    await sync.discardFailed(widget.sessionId);
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = widget.colors;
    final bool neverPublished = widget.syncStatus == 'local';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MonoLabel('Condividi', color: colors.textTertiary),
        const SizedBox(height: 10),
        if (neverPublished) ...[
          KiteSegmentedControl(colors: colors, labels: _kVisibilityLabels, selectedIndex: _segmentIndex, onChanged: (int i) => setState(() => _segmentIndex = i)),
          const SizedBox(height: 12),
          KiteOutlineButton(colors: colors, label: _submitting ? 'Pubblicazione…' : 'Pubblica sessione', onPressed: _submitting ? null : _publish),
        ] else
          _SyncStatusRow(
            colors: colors,
            syncStatus: widget.syncStatus,
            syncError: widget.syncError,
            onRetry: _retry,
            onDiscard: _discard,
          ),
      ],
    );
  }
```

`_SyncStatusRow`:

```dart
/// "In coda…" (tertiary) / "Pubblicata" ([colors.ok]) / "Pubblicazione non
/// riuscita" ([colors.danger] — token esistente, nessun nuovo colore) con il
/// motivo salvato dal worker (`Sessions.syncError`) e due azioni testuali.
class _SyncStatusRow extends StatelessWidget {
  const _SyncStatusRow({
    required this.colors,
    required this.syncStatus,
    required this.syncError,
    required this.onRetry,
    required this.onDiscard,
  });

  final KiteColors colors;
  final String syncStatus;
  final String? syncError;
  final Future<void> Function() onRetry;
  final Future<void> Function() onDiscard;

  @override
  Widget build(BuildContext context) {
    final bool failed = syncStatus == 'failed';
    final bool queued = syncStatus == 'queued';
    final Color dotColor = failed ? colors.danger : (queued ? colors.textTertiary : colors.ok);
    final String label = failed ? 'Pubblicazione non riuscita' : (queued ? 'In coda…' : 'Pubblicata');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(width: 8, height: 8, decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle)),
            const SizedBox(width: 8),
            MonoLabel(label, color: colors.textSecondary),
          ],
        ),
        if (failed) ...[
          const SizedBox(height: 6),
          Text(
            syncError ?? '—',
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: KiteText.note(color: colors.textTertiary),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              TextButton(
                onPressed: onRetry,
                style: TextButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: colors.textPrimary),
                child: const Text('RIPROVA'),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: onDiscard,
                style: TextButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: colors.textSecondary),
                child: const Text('RIPORTA A LOCALE'),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
```

(Se il token `colors.danger` non esiste in `lib/ui/foundation/tokens.dart`, usare `colors.textPrimary` per il punto e lasciare il rosso fuori: ui-spec §1.3 vieta colori fuori token.)

- [ ] **Step 4: Esegui e verifica che passi**

```
flutter test test/ui/session_publish_test.dart test/ui/session_detail_test.dart
flutter analyze && flutter test
```

- [ ] **Step 5: Commit**

```
git add lib/ui/screens/session/session_detail_screen.dart test/ui/session_publish_test.dart
git commit -m "feat(session): stato di pubblicazione fallita con motivo, Riprova e Riporta a locale + widget test del publish

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E1.7: Auth — seam per Apple, sessione in Keychain, env iniettabile, owner dell'onboarding

**Chiude:** N10, N147, N18, N146
**Files:**
- Modify: `pubspec.yaml` (dipendenza `flutter_secure_storage: ^11.0.0` — versione verificata su pub.dev oggi), `lib/data/remote/auth_repository.dart:106-165`, `lib/data/remote/supabase_env.dart:1-13`, `lib/data/remote/supabase_providers.dart:14-29`, `lib/main.dart:19-30`, `lib/data/providers.dart:31-92` (`onboardingOwnerUid`), `lib/data/community/profile_repository.dart:629-653`
- Create: `lib/data/remote/secure_session_storage.dart`, `test/data/secure_session_storage_test.dart`, `test/data/supabase_bootstrap_test.dart`
- Test: `test/data/auth_repository_test.dart`, `test/ui/login_sheet_test.dart`, `test/data/profile_repository_test.dart`, `test/data/supabase_env_test.dart`
**Interfaces:**
- Consumes: `KitePreferences` (`lib/data/providers.dart`)
- Produces: `typedef AppleCredentialGetter = Future<AuthorizationCredentialAppleID> Function({required String nonce})`; `AuthRepository(SupabaseClient client, {AppleCredentialGetter? getAppleCredential})` e `AuthRepository.withAuthClient(AuthClient, {AppleCredentialGetter? getAppleCredential})`; `class SupabaseEnv { const SupabaseEnv({required String url, required String anonKey}); static const SupabaseEnv fromDefines; bool get configured; }` + `supabaseEnvProvider`; `SecureSessionStorage` (`LocalStorage`) e `abstract interface class SecureKeyValueStore`; `KitePreferences.onboardingOwnerUid` / `setOnboardingOwnerUid` / `clearOnboardingOwner()` (consumato dal signOut di E4)

**Prerequisito [UTENTE]:** nessuno per compilare; l'unico test end-to-end di Sign in with Apple resta il field test (E13).

- [ ] **Step 1: Scrivi il test che fallisce**

`test/data/auth_repository_test.dart` — aggiungere (accanto ai test esistenti su nonce; la fake `AuthClient` del file registra le chiamate a `signInWithIdToken`):

```dart
  test('signInWithApple: nonce hash ad Apple, raw a Supabase, idToken passato (N10)', () async {
    final _RecordingAuthClient client = _RecordingAuthClient();
    String? nonceSeenByApple;
    final AuthRepository repo = AuthRepository.withAuthClient(
      client,
      getAppleCredential: ({required String nonce}) async {
        nonceSeenByApple = nonce;
        return const AuthorizationCredentialAppleID(
          userIdentifier: 'apple-uid', givenName: null, familyName: null, email: null,
          authorizationCode: 'code', identityToken: 'id-token', state: null,
        );
      },
    );

    await repo.signInWithApple();

    expect(client.idTokens, ['id-token']);
    expect(client.nonces.single, isNotNull);
    expect(hashNonce(client.nonces.single!), nonceSeenByApple);
  });

  test('signInWithApple: identityToken assente → AuthRepositoryException, nessuna chiamata a Supabase', () async {
    final _RecordingAuthClient client = _RecordingAuthClient();
    final AuthRepository repo = AuthRepository.withAuthClient(
      client,
      getAppleCredential: ({required String nonce}) async => const AuthorizationCredentialAppleID(
        userIdentifier: 'apple-uid', givenName: null, familyName: null, email: null,
        authorizationCode: 'code', identityToken: null, state: null,
      ),
    );
    await expectLater(repo.signInWithApple(), throwsA(isA<AuthRepositoryException>()));
    expect(client.idTokens, isEmpty);
  });
```

con, nello stesso file:

```dart
class _RecordingAuthClient implements AuthClient {
  final List<String> idTokens = [];
  final List<String?> nonces = [];
  @override
  User? get currentUser => null;
  @override
  Stream<AuthState> get onAuthStateChange => const Stream.empty();
  @override
  Future<AuthResponse> signInWithIdToken({required OAuthProvider provider, required String idToken, String? nonce}) async {
    idTokens.add(idToken);
    nonces.add(nonce);
    return AuthResponse();
  }
  @override
  Future<void> signOut() async {}
}
```

`test/ui/login_sheet_test.dart` — aggiungere:

```dart
    testWidgets('tap su Apple con credenziale valida: pop(true), ensureSignedIn resolve true', (tester) async {
      bool? result;
      final AuthRepository repo = AuthRepository.withAuthClient(
        _FakeAuthClient(),
        getAppleCredential: ({required String nonce}) async => const AuthorizationCredentialAppleID(
          userIdentifier: 'u', givenName: null, familyName: null, email: null,
          authorizationCode: 'c', identityToken: 'tok', state: null,
        ),
      );
      await tester.pumpWidget(_harness(
        overrides: [authRepositoryProvider.overrideWithValue(repo)],
        onResult: (bool r) => result = r,
      ));
      await tester.tap(find.text('trigger'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SignInWithAppleButton));
      await tester.pumpAndSettle();
      expect(result, isTrue);
    });

    testWidgets('errore Apple non-cancel: SnackBar "Accesso non riuscito." con RIPROVA', (tester) async {
      final AuthRepository repo = AuthRepository.withAuthClient(
        _FakeAuthClient(),
        getAppleCredential: ({required String nonce}) async =>
            throw const SignInWithAppleAuthorizationException(code: AuthorizationErrorCode.failed, message: 'boom'),
      );
      await tester.pumpWidget(_harness(overrides: [authRepositoryProvider.overrideWithValue(repo)], onResult: (_) {}));
      await tester.tap(find.text('trigger'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SignInWithAppleButton));
      await tester.pumpAndSettle();
      expect(find.text('Accesso non riuscito.'), findsOneWidget);
      expect(find.text('RIPROVA'), findsOneWidget);
    });
```

(Il `_FakeAuthClient` del file deve restituire `AuthResponse()` da `signInWithIdToken` invece di lanciare `UnimplementedError`.)

`test/data/secure_session_storage_test.dart` (nuovo):

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/remote/secure_session_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemoryStore implements SecureKeyValueStore {
  final Map<String, String> data = {};
  @override
  Future<String?> read(String key) async => data[key];
  @override
  Future<void> write(String key, String value) async => data[key] = value;
  @override
  Future<void> delete(String key) async => data.remove(key);
}

void main() {
  const String key = 'sb-xwjmljzunlhhexthtsuf-auth-token';

  test('persist/read/remove passano dal Keychain store (N147)', () async {
    SharedPreferences.setMockInitialValues({});
    final _MemoryStore store = _MemoryStore();
    final SecureSessionStorage storage = SecureSessionStorage(persistSessionKey: key, store: store);
    await storage.initialize();
    expect(await storage.hasAccessToken(), isFalse);
    await storage.persistSession('{"access_token":"a"}');
    expect(store.data[key], '{"access_token":"a"}');
    expect(await storage.accessToken(), '{"access_token":"a"}');
    await storage.removePersistedSession();
    expect(await storage.hasAccessToken(), isFalse);
  });

  test('al primo avvio migra la sessione da SharedPreferences e la cancella da lì', () async {
    SharedPreferences.setMockInitialValues({key: '{"access_token":"legacy"}'});
    final _MemoryStore store = _MemoryStore();
    final SecureSessionStorage storage = SecureSessionStorage(persistSessionKey: key, store: store);
    await storage.initialize();
    expect(await storage.accessToken(), '{"access_token":"legacy"}');
    expect((await SharedPreferences.getInstance()).containsKey(key), isFalse);
  });
}
```

`test/data/supabase_bootstrap_test.dart` (nuovo):

```dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kite/data/remote/supabase_env.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _MemoryAsyncStorage extends GotrueAsyncStorage {
  final Map<String, String> _m = {};
  @override
  Future<String?> getItem({required String key}) async => _m[key];
  @override
  Future<void> setItem({required String key, required String value}) async => _m[key] = value;
  @override
  Future<void> removeItem({required String key}) async => _m.remove(key);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('env configurato + Supabase.initialize → supabaseClientProvider non null (N18)', () async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://localhost:54321',
      anonKey: 'test-anon',
      httpClient: MockClient((_) async => http.Response('[]', 200)),
      authOptions: FlutterAuthClientOptions(
        localStorage: const EmptyLocalStorage(),
        pkceAsyncStorage: _MemoryAsyncStorage(),
        detectSessionInUri: false,
      ),
    );
    addTearDown(() => Supabase.instance.dispose());

    final ProviderContainer container = ProviderContainer(overrides: [
      supabaseEnvProvider.overrideWithValue(const SupabaseEnv(url: 'http://localhost:54321', anonKey: 'test-anon')),
    ]);
    addTearDown(container.dispose);
    expect(container.read(supabaseClientProvider), isNotNull);
    expect(container.read(authRepositoryProvider), isNotNull);
    expect(container.read(syncServiceProvider), isNull, reason: 'kiteDbProvider non è overridato: il service non può nascere');
  });

  test('env vuoto → tutto null (offline-first)', () {
    final ProviderContainer container = ProviderContainer(overrides: [
      supabaseEnvProvider.overrideWithValue(const SupabaseEnv(url: '', anonKey: '')),
    ]);
    addTearDown(container.dispose);
    expect(container.read(supabaseClientProvider), isNull);
    expect(container.read(isSignedInProvider), isFalse);
  });
}
```

(Nel primo test l'aspettativa su `syncServiceProvider` va rimossa se leggerlo lancia `UnimplementedError` da `kiteDbProvider`: tenere le prime due `expect`.)

`test/data/profile_repository_test.dart` — aggiungere un test sul provider (con `ProviderContainer` e un `_FakeAuthClient` come in `sync_resume_provider_test.dart`):

```dart
  test('profileBootstrapProvider spinge le prefs solo per il primo utente del device (N146)', () async {
    SharedPreferences.setMockInitialValues({'pref_display_name': 'Enzo', 'pref_level': 'intermediate'});
    final KitePreferences prefs = KitePreferences(await SharedPreferences.getInstance());
    final FakeProfileApi api = FakeProfileApi()
      ..profiles['user-A'] = {'id': 'user-A', 'display_name': null, 'level': null, 'sports': [], 'home_spot_id': null}
      ..profiles['user-B'] = {'id': 'user-B', 'display_name': null, 'level': null, 'sports': [], 'home_spot_id': null};
    final _FakeAuthClient auth = _FakeAuthClient();
    final ProviderContainer container = ProviderContainer(overrides: [
      preferencesProvider.overrideWithValue(prefs),
      profileRepositoryProvider.overrideWithValue(ProfileRepository(api)),
      authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(auth)),
    ]);
    addTearDown(container.dispose);
    container.read(profileBootstrapProvider);

    auth.emit(AuthState(AuthChangeEvent.signedIn, _session(_user('user-A'))));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(api.profiles['user-A']!['display_name'], 'Enzo');
    expect(prefs.onboardingOwnerUid, 'user-A');

    auth.emit(AuthState(AuthChangeEvent.signedIn, _session(_user('user-B'))));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(api.profiles['user-B']!['display_name'], isNull);
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```
flutter test test/data/auth_repository_test.dart test/ui/login_sheet_test.dart test/data/secure_session_storage_test.dart test/data/supabase_bootstrap_test.dart test/data/profile_repository_test.dart
```
Atteso: `No named parameter with the name 'getAppleCredential'`, `Target of URI doesn't exist: secure_session_storage.dart`, `Undefined name 'supabaseEnvProvider'`, `The getter 'onboardingOwnerUid' isn't defined`.

- [ ] **Step 3: Implementazione minima**

`pubspec.yaml` → `flutter_secure_storage: ^11.0.0`, poi `flutter pub get` e `cd ios && pod install`.

`lib/data/remote/auth_repository.dart`:

```dart
typedef AppleCredentialGetter = Future<AuthorizationCredentialAppleID> Function({required String nonce});

Future<AuthorizationCredentialAppleID> _nativeAppleCredential({required String nonce}) =>
    SignInWithApple.getAppleIDCredential(
      scopes: const [AppleIDAuthorizationScopes.email, AppleIDAuthorizationScopes.fullName],
      nonce: nonce,
    );

class AuthRepository {
  AuthRepository(SupabaseClient client, {AppleCredentialGetter? getAppleCredential})
    : _auth = _GoTrueAuthClient(client.auth),
      _getAppleCredential = getAppleCredential ?? _nativeAppleCredential;

  @visibleForTesting
  AuthRepository.withAuthClient(this._auth, {AppleCredentialGetter? getAppleCredential})
    : _getAppleCredential = getAppleCredential ?? _nativeAppleCredential;

  final AuthClient _auth;
  final AppleCredentialGetter _getAppleCredential;

  Future<void> signInWithApple() async {
    final String rawNonce = generateRawNonce();
    final String hashedNonce = hashNonce(rawNonce);
    final AuthorizationCredentialAppleID credential = await _getAppleCredential(nonce: hashedNonce);
    final String? idToken = credential.identityToken;
    if (idToken == null) {
      throw const AuthRepositoryException('Apple non ha restituito un identity token.');
    }
    await _auth.signInWithIdToken(provider: OAuthProvider.apple, idToken: idToken, nonce: rawNonce);
  }
  ...
}
```

`lib/data/remote/supabase_env.dart`:

```dart
/// Credenziali Supabase. In produzione arrivano dai `--dart-define`
/// ([fromDefines]); nei test si costruisce un'istanza esplicita e si
/// overrida `supabaseEnvProvider` (N18). Mai la service_role key qui.
class SupabaseEnv {
  const SupabaseEnv({required this.url, required this.anonKey});

  static const SupabaseEnv fromDefines = SupabaseEnv(
    url: String.fromEnvironment('SUPABASE_URL'),
    anonKey: String.fromEnvironment('SUPABASE_ANON_KEY'),
  );

  final String url;
  final String anonKey;

  bool get configured => url.isNotEmpty && anonKey.isNotEmpty;

  /// Chiave con cui supabase_flutter persiste la sessione
  /// (`sb-<primo label dell'host>-auth-token`).
  String get persistSessionKey => 'sb-${Uri.parse(url).host.split('.').first}-auth-token';
}
```

`test/data/supabase_env_test.dart` → asserire `SupabaseEnv.fromDefines.configured` è `false` e che `const SupabaseEnv(url: 'https://x.supabase.co', anonKey: 'k').persistSessionKey == 'sb-x-auth-token'`.

`lib/data/remote/secure_session_storage.dart` (nuovo):

```dart
/// Sessione GoTrue (access + refresh token) nel Keychain invece che in
/// NSUserDefaults (N147). Al primo avvio migra il valore lasciato da
/// `SharedPreferencesLocalStorage` e lo rimuove da lì.
library;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract interface class SecureKeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class KeychainStore implements SecureKeyValueStore {
  const KeychainStore();

  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  @override
  Future<String?> read(String key) => _storage.read(key: key);
  @override
  Future<void> write(String key, String value) => _storage.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

class SecureSessionStorage extends LocalStorage {
  SecureSessionStorage({required this.persistSessionKey, SecureKeyValueStore store = const KeychainStore()})
    : _store = store;

  final String persistSessionKey;
  final SecureKeyValueStore _store;

  @override
  Future<void> initialize() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? legacy = prefs.getString(persistSessionKey);
    if (legacy != null) {
      if (await _store.read(persistSessionKey) == null) {
        await _store.write(persistSessionKey, legacy);
      }
      await prefs.remove(persistSessionKey);
    }
  }

  @override
  Future<bool> hasAccessToken() async => (await _store.read(persistSessionKey)) != null;

  @override
  Future<String?> accessToken() => _store.read(persistSessionKey);

  @override
  Future<void> removePersistedSession() => _store.delete(persistSessionKey);

  @override
  Future<void> persistSession(String persistSessionString) => _store.write(persistSessionKey, persistSessionString);
}
```

(`AndroidOptions(encryptedSharedPreferences: true)` è deprecato ma ancora accettato in 11.x; se l'analyzer lo segnala come `deprecated_member_use`, usare `const AndroidOptions()`.)

`lib/data/remote/supabase_providers.dart`:

```dart
final supabaseEnvProvider = Provider<SupabaseEnv>((ref) => SupabaseEnv.fromDefines);

final supabaseClientProvider = Provider<SupabaseClient?>((ref) {
  final SupabaseEnv env = ref.watch(supabaseEnvProvider);
  return env.configured ? Supabase.instance.client : null;
});
```

`lib/main.dart`:

```dart
  const SupabaseEnv env = SupabaseEnv.fromDefines;
  if (env.configured) {
    await Supabase.initialize(
      url: env.url,
      publishableKey: env.anonKey,
      authOptions: FlutterAuthClientOptions(
        localStorage: SecureSessionStorage(persistSessionKey: env.persistSessionKey),
      ),
    );
  }
```

`lib/data/providers.dart` (`KitePreferences`):

```dart
  static const String _kOnboardingOwner = 'pref_onboarding_owner_uid';

  /// Utente Supabase per cui le prefs di onboarding sono già state spinte
  /// su `profiles` (N146): un secondo account sullo stesso device non le
  /// eredita.
  String? get onboardingOwnerUid => _prefs.getString(_kOnboardingOwner);
  Future<void> setOnboardingOwnerUid(String uid) => _prefs.setString(_kOnboardingOwner, uid);
  Future<void> clearOnboardingOwner() => _prefs.remove(_kOnboardingOwner);
```

`profile_repository.dart` — `profileBootstrapProvider`:

```dart
final profileBootstrapProvider = Provider<void>((ref) {
  ref.listen<AsyncValue<User?>>(authUserProvider, (_, AsyncValue<User?> next) {
    final User? user = next.valueOrNull;
    if (user == null) return;
    final ProfileRepository? repo = ref.read(profileRepositoryProvider);
    if (repo == null) return;
    final KitePreferences prefs = ref.read(preferencesProvider);
    final String? owner = prefs.onboardingOwnerUid;
    if (owner != null && owner != user.id) return; // prefs di un altro account
    unawaited(() async {
      try {
        await repo.pushOnboardingProfileIfNeeded(
          userId: user.id,
          displayName: prefs.displayName,
          level: prefs.level,
          sports: sportsArrayFromPref(prefs.sport),
          homeSpotId: validHomeSpotId(prefs.homeSpot),
        );
        if (owner == null) await prefs.setOnboardingOwnerUid(user.id);
      } catch (e, st) {
        KiteLog.warn('profile', 'push onboarding profile fallita per ${user.id}', error: e, stackTrace: st);
      }
    }());
  });
});
```

- [ ] **Step 4: Esegui e verifica che passi**

```
flutter test test/data/auth_repository_test.dart test/ui/login_sheet_test.dart test/data/secure_session_storage_test.dart test/data/supabase_bootstrap_test.dart test/data/profile_repository_test.dart test/data/supabase_env_test.dart
flutter analyze && flutter test
flutter build ios --no-codesign --dart-define-from-file=.env.app   # verifica che il pod di flutter_secure_storage compili
```

- [ ] **Step 5: Commit**

```
git add pubspec.yaml pubspec.lock ios/Podfile.lock lib/data/remote lib/data/providers.dart lib/data/community/profile_repository.dart lib/main.dart test/
git commit -m "feat(auth): seam per Sign in with Apple, sessione in Keychain, SupabaseEnv iniettabile, owner delle prefs di onboarding

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

---

### Task E1.8: Meteo — fuso dello spot, parsing tollerante, best window rispetto ad "ora", cache viva

**Chiude:** A10, A11, A90, A38, A45, N305
**Files:**
- Modify: `supabase/functions/weather/lib.ts:5-16` (`NormalizedHourly`/`NormalizedPayload`), `:78-88` (`OpenMeteoHourly`/`OpenMeteoResponse`), `:104-117` (`mapOpenMeteoResponse`)
- Modify: `supabase/functions/weather/index.ts:65` (aggiunta `temperature_2m` alla query Open-Meteo)
- Modify: `lib/data/community/weather_providers.dart:20-46` (`WeatherApi`/`SupabaseWeatherApi`), `:66-71` (`_CacheEntry`), `:101-182` (`fetch`/`_map`/`_toForecast`), `:202-210` (`weatherProvider`)
- Modify: `lib/domain/weather_utils.dart:58-91` (`bestWindow` con `nowHour`)
- Modify: `lib/ui/screens/home/home_screen.dart:73-76` (lettura `weatherAsync`), `:103-114` (`RefreshIndicator`), `:322-337` (`windowLabel` dal bucket già filtrato)
- Modify: `lib/ui/screens/spot/spot_screen.dart:152-153` (stato d'errore meteo), `:163-171` (`RefreshIndicator`), `:429` (`bestWindow` con l'ora dello spot)
- Modify: `lib/main.dart:92-94` (`didChangeAppLifecycleState` invalida il meteo)
- Test: `supabase/functions/weather/lib_test.ts` (3 casi nuovi), `test/data/weather_providers_test.dart` (riscritto sul nuovo payload), `test/domain/weather_utils_test.dart` (2 casi nuovi), `test/ui/spot_test.dart:32-40` e `test/ui/home_test.dart:34-40` (le due `_FakeWeatherApi` locali devono restituire `WeatherPayload`; senza questo la suite non compila)
**Interfaces:**
- Consumes: `KiteLog.warn` (E0); `SpotRepository.coordinatesFor(String)` (invariata in questo task, sostituita in E1.9)
- Produces: payload server `{fetchedAt, source, timezone, utcOffsetSeconds, hourly:[{time, localTime, windKn, gustKn, dirDeg, tempC}]}`; `class WeatherPayload { const WeatherPayload({required List<Map<String, dynamic>> hourly, required int utcOffsetSeconds, String? timezone}); }`; `WeatherApi.fetchHourly({required double lat, required double lon}) → Future<WeatherPayload>`; `WeatherRepository.fetch(String spotId) → Future<WeatherSnapshot?>` (firma invariata, cache dei **rows** non dello snapshot); `BestWindowResult? bestWindow(List<HourlyForecast> hours, {int? nowHour})`; `WindNow.tempC` finalmente popolato; `weatherProvider` = `FutureProvider.autoDispose.family<WeatherSnapshot?, String>` che **rilancia** l'errore invece di restituire `null`

**Prerequisito [UTENTE]:** dopo il commit, `supabase login` e `supabase functions deploy weather --project-ref <SUPABASE_PROJECT_REF>` per pubblicare il payload nuovo. Nulla in questo task dipende dal deploy per compilare o per passare i test: il client tratta `localTime`/`utcOffsetSeconds`/`tempC` come opzionali e, se il server è ancora quello vecchio, ricade sull'orario UTC + offset assente (comportamento odierno) senza rompersi.

- [ ] **Step 1: Scrivi il test che fallisce**

`supabase/functions/weather/lib_test.ts` — sostituire il caso `mapOpenMeteoResponse converte orari locali naive in ISO UTC` (righe 91-111) con questo e aggiungere i due successivi:

```ts
Deno.test('mapOpenMeteoResponse: ISO UTC + localTime naive + offset/timezone nel payload', () => {
  // Lo Stagnone (Sicilia), agosto: UTC+2 => offset 7200s.
  const raw = {
    utc_offset_seconds: 7200,
    timezone: 'Europe/Rome',
    hourly: {
      time: ['2026-08-04T14:00', '2026-08-04T15:00'],
      wind_speed_10m: [14.2, 15.0],
      wind_gusts_10m: [19.8, 20.1],
      wind_direction_10m: [305, 310],
      temperature_2m: [28.4, 27.9],
    },
  };
  const result = mapOpenMeteoResponse(raw, '2026-08-04T10:00:00.000Z');
  assertEquals(result, {
    fetchedAt: '2026-08-04T10:00:00.000Z',
    source: 'open-meteo',
    timezone: 'Europe/Rome',
    utcOffsetSeconds: 7200,
    hourly: [
      {
        time: '2026-08-04T12:00:00.000Z',
        localTime: '2026-08-04T14:00',
        windKn: 14.2,
        gustKn: 19.8,
        dirDeg: 305,
        tempC: 28.4,
      },
      {
        time: '2026-08-04T13:00:00.000Z',
        localTime: '2026-08-04T15:00',
        windKn: 15.0,
        gustKn: 20.1,
        dirDeg: 310,
        tempC: 27.9,
      },
    ],
  });
});

Deno.test('mapOpenMeteoResponse scarta le ore con un campo mancante invece di inventarlo', () => {
  const raw = {
    utc_offset_seconds: 0,
    timezone: 'GMT',
    hourly: {
      time: ['2026-08-04T09:00', '2026-08-04T10:00', '2026-08-04T11:00'],
      wind_speed_10m: [10, null, 12],
      wind_gusts_10m: [12, 14, 15],
      wind_direction_10m: [90, 95, 100],
      temperature_2m: [20, 21, 22],
    },
  } as unknown as OpenMeteoResponse;
  const result = mapOpenMeteoResponse(raw, '2026-08-04T10:00:00.000Z');
  assertEquals(result.hourly.length, 2);
  assertEquals(result.hourly.map((h) => h.localTime), ['2026-08-04T09:00', '2026-08-04T11:00']);
});

Deno.test('mapOpenMeteoResponse: temperature_2m assente => tempC null, il resto resta valido', () => {
  const raw = {
    utc_offset_seconds: 0,
    timezone: 'GMT',
    hourly: {
      time: ['2026-08-04T09:00'],
      wind_speed_10m: [10],
      wind_gusts_10m: [12],
      wind_direction_10m: [90],
    },
  } as unknown as OpenMeteoResponse;
  const result = mapOpenMeteoResponse(raw, '2026-08-04T10:00:00.000Z');
  assertEquals(result.hourly[0].tempC, null);
  assertEquals(result.hourly[0].windKn, 10);
});
```

(aggiungere `type OpenMeteoResponse` all'import da `./lib.ts` in cima al file di test.)

`test/domain/weather_utils_test.dart` — aggiungere in fondo al `group('bestWindow (T11 brief)')`:

```dart
    test('nowHour scarta le finestre già chiuse (A45): alle 19 il picco 10-11 non vale più', () {
      final List<HourlyForecast> hours = _hours({
        '09:00': 10,
        '10:00': 28,
        '11:00': 27,
        '12:00': 9,
        '13:00': 9,
      });

      expect(bestWindow(hours), isNotNull, reason: 'senza nowHour il comportamento storico non cambia');
      expect(bestWindow(hours, nowHour: 19), isNull);
    });

    test('nowHour tiene la finestra ancora utile: alle 15 sceglie 17-18', () {
      final List<HourlyForecast> hours = _hours({
        '10:00': 28,
        '11:00': 27,
        '16:00': 14,
        '17:00': 22,
        '18:00': 26,
      });

      final BestWindowResult? result = bestWindow(hours, nowHour: 15);

      expect(result, isNotNull);
      expect(result!.startHourLabel, '17:00');
      expect(result.endHourLabel, '18:00');
    });
```

`test/data/weather_providers_test.dart` — sostituire `FakeWeatherApi` e `_hourAtLocal` (righe 7-53) con le fixture sul fuso dello spot, e aggiungere i quattro test nuovi in fondo al gruppo:

```dart
/// Offset dello spot usato da ogni fixture: UTC-3 (Jericoacoara). Deliberatamente
/// diverso da qualunque fuso plausibile della macchina che esegue i test: se il
/// codice ricadesse su `toLocal()` (A11/A90) le asserzioni sulle etichette
/// fallirebbero ovunque tranne che in Brasile.
const int _kSpotOffsetSeconds = -3 * 3600;

/// Fake [WeatherApi] — nessuna rete, restituisce il payload normalizzato che la
/// Edge Function `weather` produce dopo questo task.
class FakeWeatherApi implements WeatherApi {
  FakeWeatherApi(this.hourly, {this.utcOffsetSeconds = _kSpotOffsetSeconds, this.timezone = 'America/Fortaleza'});

  final List<Map<String, dynamic>> hourly;
  final int utcOffsetSeconds;
  final String? timezone;
  int callCount = 0;

  @override
  Future<WeatherPayload> fetchHourly({required double lat, required double lon}) async {
    callCount++;
    return WeatherPayload(hourly: hourly, utcOffsetSeconds: utcOffsetSeconds, timezone: timezone);
  }
}

class FakeSpotApiForWeather implements SpotApi {
  FakeSpotApiForWeather({this.lat = 37.86, this.lon = 12.46, this.exists = true});

  final double lat;
  final double lon;
  final bool exists;

  @override
  Future<Map<String, dynamic>?> fetchById(String id) async {
    if (!exists) return null;
    return {'id': id, 'name': 'Lo Stagnone', 'lat': lat, 'lon': lon, 'country': 'IT'};
  }

  @override
  Future<List<Map<String, dynamic>>> searchByName(String query, {int limit = 20}) async => const [];
}

/// `atSpot` è l'ora di **orologio dello spot**, costruita come `DateTime.utc(...)`
/// per non trascinarsi dietro il fuso del runner: da lì si derivano sia la
/// stringa naive `localTime` che il vero istante UTC (`utc = locale - offset`).
String _naive(DateTime atSpot) =>
    '${atSpot.year.toString().padLeft(4, '0')}-${atSpot.month.toString().padLeft(2, '0')}-'
    '${atSpot.day.toString().padLeft(2, '0')}T${atSpot.hour.toString().padLeft(2, '0')}:'
    '${atSpot.minute.toString().padLeft(2, '0')}';

DateTime _utcOf(DateTime atSpot) => atSpot.subtract(const Duration(seconds: _kSpotOffsetSeconds));

Map<String, dynamic> _hourAtSpot(
  DateTime atSpot, {
  double? windKn = 15,
  double? gustKn = 20,
  double? dirDeg = 180,
  double? tempC = 26,
}) => {
  'time': _utcOf(atSpot).toIso8601String(),
  'localTime': _naive(atSpot),
  'windKn': windKn,
  'gustKn': gustKn,
  'dirDeg': dirDeg,
  'tempC': tempC,
};
```

e i test (dentro `group('WeatherRepository.fetch')`, tenendo quelli esistenti dopo aver sostituito `_hourAtLocal` con `_hourAtSpot` e `fixedNow` con `_utcOf(...)`):

```dart
    test('etichette e bucket seguono il fuso dello spot, non quello del telefono (A11/A90)', () async {
      final FakeWeatherApi api = FakeWeatherApi([
        _hourAtSpot(DateTime.utc(2026, 8, 4, 14), windKn: 18),
        _hourAtSpot(DateTime.utc(2026, 8, 4, 23), windKn: 11),
        _hourAtSpot(DateTime.utc(2026, 8, 5, 1), windKn: 9),
      ]);
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => _utcOf(DateTime.utc(2026, 8, 4, 14, 20)),
      );

      final WeatherSnapshot? snapshot = await repo.fetch('spot-1');

      expect(snapshot, isNotNull);
      expect(snapshot!.hourly.map((h) => h.hourLabel), ['14:00', '23:00']);
      expect(snapshot.hourlyTue.map((h) => h.hourLabel), ['01:00']);
      expect(snapshot.now.speedKt, 18);
      expect(snapshot.now.tempC, 26);
    });

    test('una riga con un valore null non abbatte le altre 71 (A38)', () async {
      final FakeWeatherApi api = FakeWeatherApi([
        _hourAtSpot(DateTime.utc(2026, 8, 4, 10), windKn: 12),
        _hourAtSpot(DateTime.utc(2026, 8, 4, 11), gustKn: null),
        _hourAtSpot(DateTime.utc(2026, 8, 4, 12), windKn: 16),
      ]);
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => _utcOf(DateTime.utc(2026, 8, 4, 12, 5)),
      );

      final WeatherSnapshot? snapshot = await repo.fetch('spot-1');

      expect(snapshot, isNotNull);
      expect(snapshot!.hourly.map((h) => h.hourLabel), ['10:00', '12:00']);
      expect(snapshot.now.speedKt, 16);
    });

    test('best window di oggi non guarda indietro rispetto all\'ora dello spot (A45)', () async {
      final FakeWeatherApi api = FakeWeatherApi([
        _hourAtSpot(DateTime.utc(2026, 8, 4, 9), windKn: 26),
        _hourAtSpot(DateTime.utc(2026, 8, 4, 10), windKn: 28),
        _hourAtSpot(DateTime.utc(2026, 8, 4, 17), windKn: 20),
        _hourAtSpot(DateTime.utc(2026, 8, 4, 18), windKn: 21),
        _hourAtSpot(DateTime.utc(2026, 8, 5, 9), windKn: 26),
        _hourAtSpot(DateTime.utc(2026, 8, 5, 10), windKn: 28),
      ]);
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => _utcOf(DateTime.utc(2026, 8, 4, 15)),
      );

      final WeatherSnapshot? snapshot = await repo.fetch('spot-1');

      final Set<String> bestToday = {
        for (final h in snapshot!.hourly)
          if (h.isBestWindow) h.hourLabel,
      };
      expect(bestToday, {'17:00', '18:00'}, reason: 'alle 15 la finestra 09-10 è passata');
      final Set<String> bestTomorrow = {
        for (final h in snapshot.hourlyTue)
          if (h.isBestWindow) h.hourLabel,
      };
      expect(bestTomorrow, {'09:00', '10:00'}, reason: 'i giorni futuri non filtrano per ora');
    });

    test('dentro il TTL la cache riusa i rows ma ricalcola Now e i bucket (N305)', () async {
      DateTime clock = _utcOf(DateTime.utc(2026, 8, 4, 23, 55));
      final FakeWeatherApi api = FakeWeatherApi([
        _hourAtSpot(DateTime.utc(2026, 8, 4, 23), windKn: 11),
        _hourAtSpot(DateTime.utc(2026, 8, 5, 0), windKn: 25),
        _hourAtSpot(DateTime.utc(2026, 8, 5, 1), windKn: 27),
      ]);
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => clock,
      );

      final WeatherSnapshot? before = await repo.fetch('spot-1');
      expect(before!.now.speedKt, 11);
      expect(before.hourly.map((h) => h.hourLabel), ['23:00']);

      clock = clock.add(const Duration(minutes: 10)); // 00:05 allo spot, dentro il TTL
      final WeatherSnapshot? after = await repo.fetch('spot-1');

      expect(api.callCount, 1, reason: 'niente rete: il TTL di 15 minuti vale ancora');
      expect(after!.now.speedKt, 25, reason: 'Now ricalcolato sull\'ora corrente, non su quella della fetch');
      expect(after.hourly.map((h) => h.hourLabel), ['00:00', '01:00'], reason: 'il bucket "oggi" è il giorno nuovo');
    });

    test('un errore di rete non viene inghiottito: fetch rilancia', () async {
      final WeatherRepository repo = WeatherRepository(
        _ThrowingWeatherApi(),
        SpotRepository(FakeSpotApiForWeather()),
        now: () => _utcOf(DateTime.utc(2026, 8, 4, 12)),
      );

      await expectLater(repo.fetch('spot-1'), throwsA(isA<StateError>()));
    });
```

con, in fondo al file:

```dart
class _ThrowingWeatherApi implements WeatherApi {
  @override
  Future<WeatherPayload> fetchHourly({required double lat, required double lon}) async =>
      throw StateError('rete assente');
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```
deno test supabase/functions/weather/lib_test.ts
flutter test test/domain/weather_utils_test.dart test/data/weather_providers_test.dart
```
Atteso: Deno fallisce su `values are not equal` (il payload non ha `localTime`/`utcOffsetSeconds`/`timezone`/`tempC`) e su `Property 'temperature_2m' does not exist`; Dart fallisce in compilazione con `The named parameter 'nowHour' isn't defined` (weather_utils), `Undefined class 'WeatherPayload'` e `'FakeWeatherApi.fetchHourly' has return type 'Future<WeatherPayload>' … 'Future<List<Map<String, dynamic>>>'`.

- [ ] **Step 3: Implementazione minima**

`supabase/functions/weather/lib.ts` — sostituire le righe 5-16 e 78-117:

```ts
export interface NormalizedHourly {
  /** Istante assoluto in ISO UTC — usato solo per il confronto con "adesso". */
  time: string;
  /**
   * Ora di orologio **allo spot**, naive e senza offset, esattamente come
   * Open-Meteo la restituisce con `timezone=auto` (es. "2026-08-04T14:00").
   * È questa (non `time` riconvertita nel fuso del telefono) a dare etichette
   * e bucket giornalieri corretti per uno spot fuori dal fuso dell'utente
   * (audit 11/90); essendo per-riga è anche DST-aware.
   */
  localTime: string;
  windKn: number;
  gustKn: number;
  dirDeg: number;
  /** `null` quando l'upstream non fornisce la temperatura per quell'ora. */
  tempC: number | null;
}

export interface NormalizedPayload {
  fetchedAt: string;
  source: 'open-meteo';
  /** IANA, es. "America/Fortaleza" — informativo, il client usa l'offset. */
  timezone: string;
  utcOffsetSeconds: number;
  hourly: NormalizedHourly[];
}
```

```ts
export interface OpenMeteoHourly {
  time: string[];
  wind_speed_10m: number[];
  wind_gusts_10m: number[];
  wind_direction_10m: number[];
  temperature_2m?: number[];
}

export interface OpenMeteoResponse {
  utc_offset_seconds: number;
  timezone: string;
  hourly: OpenMeteoHourly;
}

/**
 * `timezone=auto` in Open-Meteo restituisce orari locali dello spot SENZA
 * offset nell'ISO (es. "2026-08-04T14:00"). Interpretando la stringa naive
 * come se fosse UTC otteniamo lo stesso valore di orologio del locale;
 * sottraendo l'offset (locale = UTC + offset => UTC = locale - offset)
 * arriviamo all'istante UTC corretto. La stringa naive viene comunque
 * propagata come `localTime`: il client ne ha bisogno per etichettare e
 * raggruppare le ore nel fuso dello spot.
 */
function localNaiveToUtcIso(localTime: string, utcOffsetSeconds: number): string {
  const asIfUtc = new Date(`${localTime}:00Z`);
  const utcMs = asIfUtc.getTime() - utcOffsetSeconds * 1000;
  return new Date(utcMs).toISOString();
}

function finiteOrNull(value: unknown): number | null {
  return typeof value === 'number' && Number.isFinite(value) ? value : null;
}

/**
 * Mappa la risposta Open-Meteo nel formato normalizzato del contratto. Le ore
 * con un campo vento mancante/non numerico vengono **scartate**, non riempite
 * con uno zero: una singola lacuna upstream non deve né inventare un dato né
 * far cadere l'intero forecast (audit 38, lato client e lato server).
 */
export function mapOpenMeteoResponse(
  data: OpenMeteoResponse,
  fetchedAt: string = new Date().toISOString(),
): NormalizedPayload {
  const { time, wind_speed_10m, wind_gusts_10m, wind_direction_10m, temperature_2m } = data.hourly;
  const hourly: NormalizedHourly[] = [];
  for (let i = 0; i < time.length; i++) {
    const localTime = time[i];
    const windKn = finiteOrNull(wind_speed_10m?.[i]);
    const gustKn = finiteOrNull(wind_gusts_10m?.[i]);
    const dirDeg = finiteOrNull(wind_direction_10m?.[i]);
    if (typeof localTime !== 'string' || windKn === null || gustKn === null || dirDeg === null) {
      continue;
    }
    hourly.push({
      time: localNaiveToUtcIso(localTime, data.utc_offset_seconds),
      localTime,
      windKn,
      gustKn,
      dirDeg,
      tempC: finiteOrNull(temperature_2m?.[i]),
    });
  }
  return {
    fetchedAt,
    source: 'open-meteo',
    timezone: data.timezone,
    utcOffsetSeconds: data.utc_offset_seconds,
    hourly,
  };
}
```

`supabase/functions/weather/index.ts:65`:

```ts
  forecastUrl.searchParams.set(
    'hourly',
    'wind_speed_10m,wind_gusts_10m,wind_direction_10m,temperature_2m',
  );
```

`lib/data/community/weather_providers.dart` — sostituire `WeatherApi`/`SupabaseWeatherApi` (:20-46):

```dart
/// Payload normalizzato della Edge Function `weather`: le righe orarie più il
/// fuso dello spot. L'offset è il pezzo che mancava (audit 11/90): senza di
/// esso il client non ha modo di sapere che ore sono *allo spot* e ricadeva
/// sul fuso del telefono.
class WeatherPayload {
  const WeatherPayload({required this.hourly, required this.utcOffsetSeconds, this.timezone});

  final List<Map<String, dynamic>> hourly;
  final int utcOffsetSeconds;
  final String? timezone;

  static const WeatherPayload empty = WeatherPayload(hourly: [], utcOffsetSeconds: 0);
}

/// Contratto sottile e agnostico rispetto alla rete per la chiamata alla Edge
/// Function `weather` — restituisce le righe `hourly` così come sono
/// (`time`/`localTime`/`windKn`/`gustKn`/`dirDeg`/`tempC`) più l'offset dello
/// spot.
abstract interface class WeatherApi {
  Future<WeatherPayload> fetchHourly({required double lat, required double lon});
}

class SupabaseWeatherApi implements WeatherApi {
  SupabaseWeatherApi(this._client);

  final SupabaseClient _client;

  @override
  Future<WeatherPayload> fetchHourly({required double lat, required double lon}) async {
    final FunctionResponse response = await _client.functions.invoke(
      'weather',
      method: HttpMethod.get,
      queryParameters: {'lat': '$lat', 'lon': '$lon'},
    );
    final dynamic data = response.data;
    if (data is! Map) return WeatherPayload.empty;
    final dynamic hourly = data['hourly'];
    if (hourly is! List) return WeatherPayload.empty;
    // `utcOffsetSeconds` assente = funzione non ancora ridistribuita: si resta
    // sul comportamento precedente (offset 0 = etichette in UTC) invece di
    // fallire, così l'app vecchia e quella nuova convivono durante il rollout.
    return WeatherPayload(
      hourly: hourly.cast<Map<String, dynamic>>(),
      utcOffsetSeconds: (data['utcOffsetSeconds'] as num?)?.toInt() ?? 0,
      timezone: data['timezone'] as String?,
    );
  }
}
```

`_CacheEntry` (:66-71) e `_LocalHour` (:73-85):

```dart
/// In cache i **rows grezzi**, non lo snapshot: `_map` deriva "Now" e il bucket
/// "oggi" dall'istante di lettura, quindi congelare lo snapshot per 15 minuti
/// serviva il vento dell'ora della fetch e, a cavallo di mezzanotte, il giorno
/// sbagliato (N305). Rimappare 72 righe costa nulla.
class _CacheEntry {
  const _CacheEntry(this.payload, this.fetchedAt);

  final WeatherPayload payload;
  final DateTime fetchedAt;
}

class _SpotHour {
  const _SpotHour({
    required this.utc,
    required this.atSpot,
    required this.windKn,
    required this.gustKn,
    required this.dirDeg,
    required this.tempC,
  });

  /// Istante assoluto — l'unico confronto legittimo con "adesso".
  final DateTime utc;

  /// Ora di orologio allo spot, con flag UTC per non mescolare fusi.
  final DateTime atSpot;

  final double windKn;
  final double gustKn;
  final double dirDeg;
  final double? tempC;
}
```

`fetch`/`_map`/`_toForecast` (:101-182):

```dart
  /// `null` quando lo spot non ha coordinate note o l'upstream non ha righe
  /// orarie utilizzabili — mai uno snapshot inventato. Gli errori (rete,
  /// funzione, RLS) **si propagano**: distinguere "non disponibile" da
  /// "richiesta fallita" è compito del provider e della UI (audit 9/10).
  Future<WeatherSnapshot?> fetch(String spotId) async {
    final DateTime now = _now().toUtc();
    final _CacheEntry? cached = _cache[spotId];
    if (cached != null && now.difference(cached.fetchedAt) < _ttl) {
      return _map(cached.payload, now);
    }
    final SpotCoordinates? coords = await _spotRepo.coordinatesFor(spotId);
    if (coords == null) return null;
    final WeatherPayload payload = await _api.fetchHourly(lat: coords.lat, lon: coords.lon);
    if (payload.hourly.isEmpty) return null;
    _cache[spotId] = _CacheEntry(payload, now);
    return _map(payload, now);
  }

  /// Parse naive → `DateTime` con flag UTC. La stringa di Open-Meteo
  /// (`2026-08-04T14:00`) non porta offset: interpretarla come UTC la tiene
  /// confrontabile con [_nowAtSpot] senza che il fuso del dispositivo entri
  /// mai nel calcolo.
  static DateTime? _parseNaiveAsUtc(String raw) {
    final String trimmed = raw.endsWith('Z') ? raw.substring(0, raw.length - 1) : raw;
    return DateTime.tryParse('${trimmed}Z');
  }

  WeatherSnapshot? _map(WeatherPayload payload, DateTime nowUtc) {
    final Duration offset = Duration(seconds: payload.utcOffsetSeconds);
    final DateTime nowAtSpot = nowUtc.add(offset);

    final List<_SpotHour> hours = [];
    for (final Map<String, dynamic> row in payload.hourly) {
      // Una singola riga con un campo mancante/di tipo sbagliato viene
      // saltata, non fa cadere le altre 71 (audit 38).
      final Object? rawTime = row['time'];
      final Object? wind = row['windKn'];
      final Object? gust = row['gustKn'];
      final Object? dir = row['dirDeg'];
      if (rawTime is! String || wind is! num || gust is! num || dir is! num) continue;
      final DateTime? utc = DateTime.tryParse(rawTime)?.toUtc();
      if (utc == null) continue;
      final Object? rawLocal = row['localTime'];
      final DateTime atSpot =
          (rawLocal is String ? _parseNaiveAsUtc(rawLocal) : null) ?? utc.add(offset);
      final Object? temp = row['tempC'];
      hours.add(
        _SpotHour(
          utc: utc,
          atSpot: atSpot,
          windKn: wind.toDouble(),
          gustKn: gust.toDouble(),
          dirDeg: dir.toDouble(),
          tempC: temp is num ? temp.toDouble() : null,
        ),
      );
    }
    if (hours.isEmpty) return null;
    hours.sort((a, b) => a.utc.compareTo(b.utc));

    // "Now" = l'ultima riga non successiva all'istante corrente, con fallback
    // alla prima se l'intero forecast è ancora nel futuro.
    _SpotHour nowHour = hours.first;
    for (final _SpotHour h in hours) {
      if (!h.utc.isAfter(nowUtc)) {
        nowHour = h;
      } else {
        break;
      }
    }
    final WindNow windNow = WindNow(
      speedKt: nowHour.windKn.round(),
      gustKt: nowHour.gustKn.round(),
      dirLabel: compassLabelFor(nowHour.dirDeg),
      dirDeg: nowHour.dirDeg.round(),
      tempC: nowHour.tempC?.round(),
    );

    final DateTime todayAtSpot = DateTime.utc(nowAtSpot.year, nowAtSpot.month, nowAtSpot.day);
    final List<List<_SpotHour>> buckets = [[], [], []];
    for (final _SpotHour h in hours) {
      final DateTime day = DateTime.utc(h.atSpot.year, h.atSpot.month, h.atSpot.day);
      final int dayOffset = day.difference(todayAtSpot).inDays;
      if (dayOffset >= 0 && dayOffset < buckets.length) buckets[dayOffset].add(h);
    }

    return WeatherSnapshot(
      now: windNow,
      // Solo il bucket di oggi filtra le finestre già chiuse (audit 45): per
      // domani e dopodomani ogni ora è ancora futura.
      hourly: _toForecast(buckets[0], nowHourAtSpot: nowAtSpot.hour),
      hourlyTue: _toForecast(buckets[1]),
      hourlyWed: _toForecast(buckets[2]),
    );
  }

  static List<HourlyForecast> _toForecast(List<_SpotHour> hours, {int? nowHourAtSpot}) {
    final List<HourlyForecast> plain = [
      for (final _SpotHour h in hours)
        HourlyForecast(hourLabel: _hourLabel(h.atSpot), windKt: h.windKn.round(), isBestWindow: false),
    ];
    final BestWindowResult? best = bestWindow(plain, nowHour: nowHourAtSpot);
    if (best == null) return plain;
    return [
      for (final HourlyForecast f in plain)
        (f.hourLabel == best.startHourLabel || f.hourLabel == best.endHourLabel)
            ? HourlyForecast(hourLabel: f.hourLabel, windKt: f.windKt, isBestWindow: true)
            : f,
    ];
  }
```

`weatherProvider` (:198-210):

```dart
/// Meteo di uno spot. `null` = spot senza coordinate o upstream senza dati
/// (onestà: "Meteo non disponibile"); un **errore** resta un errore, così la
/// UI può distinguerlo e offrire "Riprova" (audit 10).
///
/// `autoDispose` con `keepAlive` a tempo allineato al TTL del repository: chi
/// rientra in Home/Spot dopo 15 minuti ottiene una fetch nuova invece del
/// forecast congelato al primo avvio del processo.
final weatherProvider = FutureProvider.autoDispose.family<WeatherSnapshot?, String>((
  ref,
  spotId,
) async {
  final WeatherRepository? repo = ref.watch(weatherRepositoryProvider);
  if (repo == null) return null;
  final KeepAliveLink link = ref.keepAlive();
  final Timer timer = Timer(const Duration(minutes: 15), link.close);
  ref.onDispose(timer.cancel);
  try {
    return await repo.fetch(spotId);
  } catch (e, st) {
    KiteLog.warn('weather', 'fetch meteo fallita per $spotId', error: e, stackTrace: st);
    rethrow;
  }
});
```

(aggiungere `import 'dart:async';` e l'import di `KiteLog` in cima al file.)

`lib/domain/weather_utils.dart:58-91`:

```dart
/// Best 2h-consecutive window (max average [HourlyForecast.windKt]) among
/// the entries whose [HourlyForecast.hourLabel] falls between 08:00 and
/// 20:00 inclusive (T11 contract) — i.e. the last eligible pair is
/// `19:00`–`20:00`. Ties keep the earliest window. `null` when fewer than 2
/// eligible, *consecutive* hours exist — mai una finestra inventata.
///
/// [nowHour] (ora di orologio **allo spot**, non del telefono) scarta le
/// coppie già concluse: senza di esso la hero card annunciava alle 19:00 una
/// "BEST WINDOW 10:00–11:00" del mattino passato (audit 45). Va passato solo
/// per il giorno corrente; per i giorni futuri resta `null`.
BestWindowResult? bestWindow(List<HourlyForecast> hours, {int? nowHour}) {
  final List<HourlyForecast> eligible = [
    for (final h in hours)
      if (_hourOf(h.hourLabel) >= 8 && _hourOf(h.hourLabel) <= 20) h,
  ]..sort((a, b) => _hourOf(a.hourLabel).compareTo(_hourOf(b.hourLabel)));

  BestWindowResult? best;
  double bestAvg = double.negativeInfinity;
  for (int i = 0; i < eligible.length - 1; i++) {
    if (_hourOf(eligible[i + 1].hourLabel) != _hourOf(eligible[i].hourLabel) + 1) {
      continue;
    }
    // La finestra vale finché la sua ora di fine non è passata: alle 17:05 la
    // coppia 17-18 è ancora utile, la 16-17 no.
    if (nowHour != null && _hourOf(eligible[i + 1].hourLabel) <= nowHour) continue;
    final double avg = (eligible[i].windKt + eligible[i + 1].windKt) / 2;
    if (avg > bestAvg) {
      bestAvg = avg;
      best = BestWindowResult(
        startHourLabel: eligible[i].hourLabel,
        endHourLabel: eligible[i + 1].hourLabel,
        avgWindKt: avg,
      );
    }
  }
  return best;
}
```

`lib/main.dart:92-94`:

```dart
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _kickSync();
    // Il forecast invecchia mentre l'app è in background: senza questo, un
    // processo vivo da stamattina mostrava il vento delle 09:00 alle 17:00
    // (audit 10). Invalidare la family sveglia solo le istanze ancora
    // osservate da una schermata montata.
    ref.invalidate(weatherProvider);
  }
```

`lib/ui/screens/spot/spot_screen.dart` — nel ramo `data` (:152-153 e :163):

```dart
        final AsyncValue<WeatherSnapshot?> weatherAsync = ref.watch(weatherProvider(widget.spotId));
        final WeatherSnapshot? weather = weatherAsync.valueOrNull;
        final bool weatherFailed = weatherAsync.hasError;
```

```dart
          body: SafeArea(
            child: RefreshIndicator(
              color: colors.signal,
              onRefresh: () async {
                ref.invalidate(spotInfoRealProvider(widget.spotId));
                ref.invalidate(weatherProvider(widget.spotId));
                ref.invalidate(spotGroupProvider(widget.spotId));
              },
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
```

e passare `weatherFailed` a `_ForecastCard`/`_NowHeroCard` per sostituire la caption: `weatherFailed ? _kWeatherErrorCaption : _kNoWeatherCaption`, con

```dart
const String _kWeatherErrorCaption = 'Meteo non caricato — trascina per riprovare.';
```

`_ForecastCard.build` (:429) — smette di ricalcolare la finestra (lo faceva senza conoscere l'ora dello spot, quindi la pill sotto le barre poteva annunciare una finestra già chiusa mentre le barre evidenziate erano un'altra) e la legge dalle ore già marcate da `WeatherRepository`:

```dart
    // Unica fonte della finestra: il flag `isBestWindow` che
    // `WeatherRepository._toForecast` ha già calcolato conoscendo l'ora
    // *allo spot* (audit 45). Ricalcolarla qui con `bestWindow(forecast)`
    // ignorava "adesso" e faceva divergere pill e barre.
    final String? bestLabel = bestIdx.isEmpty
        ? null
        : 'BEST WINDOW ${forecast[bestIdx.first].hourLabel}–${forecast[bestIdx.last].hourLabel}';
```

e più sotto `bestWindowLabel: bestLabel,` al posto di `bestWindowLabel: best?.label,` (:461). L'import di `bestWindow` in `spot_screen.dart` resta usato solo se altre parti del file lo richiamano: se `flutter analyze` segnala `unused_import`, rimuoverlo.

`lib/ui/screens/home/home_screen.dart` — la label della hero (:322-337) legge già `isBestWindow`, che ora rispetta l'ora: nessun cambiamento oltre al caso "nessuna finestra":

```dart
    final String windowLabel = bestIdx.isEmpty
        ? 'NESSUNA FINESTRA UTILE OGGI'
        : 'BEST WINDOW ${forecast[bestIdx.first].hourLabel}–'
              '${forecast[bestIdx.last].hourLabel}';
```

e il `SingleChildScrollView` (:103-105) va avvolto:

```dart
      body: SafeArea(
        child: RefreshIndicator(
          color: colors.signal,
          onRefresh: () async {
            if (homeSpotId == null) return;
            ref.invalidate(spotInfoRealProvider(homeSpotId));
            ref.invalidate(weatherProvider(homeSpotId));
          },
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
```

con, subito sotto `_HomeSpotHero` (:71-72), la nota d'errore:

```dart
                if (weatherAsync.hasError) ...[
                  const SizedBox(height: KiteSpacing.s2),
                  Text(
                    'Meteo non caricato — trascina per riprovare.',
                    style: KiteText.note(color: colors.textTertiary),
                  ),
                ],
```

`test/ui/spot_test.dart:32-40` e `test/ui/home_test.dart:34-40` — allineare le due fake locali (identiche fra loro):

```dart
class _FakeWeatherApi implements WeatherApi {
  _FakeWeatherApi(this.hourly, {this.utcOffsetSeconds = 7200});

  final List<Map<String, dynamic>> hourly;
  final int utcOffsetSeconds;

  @override
  Future<WeatherPayload> fetchHourly({required double lat, required double lon}) async =>
      WeatherPayload(hourly: hourly, utcOffsetSeconds: utcOffsetSeconds, timezone: 'Europe/Rome');
}
```

Le righe che le due suite costruiscono a mano vanno arricchite con `'localTime'` (stringa naive nel fuso `+02:00` corrispondente al loro `'time'`) e `'tempC'`: senza `localTime` il codice ricade sull'offset del payload, che qui è comunque quello giusto, quindi le asserzioni esistenti sulle etichette restano valide in entrambi i modi.

- [ ] **Step 4: Esegui e verifica che passi**

```
deno test supabase/functions/weather/lib_test.ts
flutter test test/domain/weather_utils_test.dart test/data/weather_providers_test.dart test/ui/home_test.dart test/ui/spot_test.dart
flutter analyze && flutter test
```
Atteso: 16 test Deno + i 3 nuovi verdi; suite Dart verde. Dopo il deploy della funzione (prerequisito utente), smoke manuale:
```
curl -s "$SUPABASE_URL/functions/v1/weather?lat=-2.79&lon=-40.51" -H "Authorization: Bearer $SUPABASE_ANON_KEY" | python3 -m json.tool | head -20
```
deve mostrare `utcOffsetSeconds: -10800` e `localTime` su ogni riga.

- [ ] **Step 5: Commit**

```
git add supabase/functions/weather lib/data/community/weather_providers.dart lib/domain/weather_utils.dart lib/main.dart lib/ui/screens/home/home_screen.dart lib/ui/screens/spot/spot_screen.dart test/data/weather_providers_test.dart test/domain/weather_utils_test.dart test/ui/spot_test.dart test/ui/home_test.dart
git commit -m "fix(weather): ore e bucket nel fuso dello spot, parsing tollerante, best window rispetto ad ora, cache che non congela Now

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E1.9: Spot — provider `autoDispose`, errori veri in UI, una sola lettura della riga

**Chiude:** A9, A89, N265
**Files:**
- Modify: `lib/data/community/spot_repository.dart:88-133` (cache di riga in `SpotRepository`), `:158-167` (`spotInfoRealProvider`), `:174-182` (`spotSearchProvider`), `:305-314` (`spotGroupProvider`)
- Modify: `lib/ui/screens/spot/spot_screen.dart:53-55` (copy), `:141-151` (ramo `error` reale + Riprova), `:544-546` e `:570-576` (`_GroupRow`: `—` finché il conteggio non è noto)
- Modify: `lib/ui/screens/onboarding/step3_home_spot.dart:29-31` (copy), `:88-99` (stato d'errore distinto da "nessun risultato")
- Modify: `lib/ui/screens/home/home_screen.dart` (nota d'errore introdotta in E1.8: la condizione diventa `homeSpotAsync.hasError || weatherAsync.hasError`)
- Test: `test/data/spot_repository_test.dart` (4 casi nuovi), `test/ui/spot_test.dart` (2 casi nuovi), `test/ui/onboarding_test.dart` (1 caso nuovo)
**Interfaces:**
- Consumes: `KiteLog.warn` (E0); `WeatherRepository.fetch` (E1.8) che continua a chiamare `SpotRepository.coordinatesFor`
- Produces: `SpotRepository(SpotApi api, {Duration rowTtl = const Duration(seconds: 60), DateTime Function()? now})`; `SpotRepository.invalidateSpot(String id)`; `spotInfoRealProvider`/`spotSearchProvider`/`spotGroupProvider` come `FutureProvider.autoDispose.family` che **propagano** l'errore; copy UI `'Impossibile caricare lo spot.'`, `'RIPROVA'`, `'Ricerca non riuscita. Riprova.'`

- [ ] **Step 1: Scrivi il test che fallisce**

`test/data/spot_repository_test.dart` — aggiungere un gruppo in fondo a `main()`:

```dart
  group('SpotRepository — cache della riga spot (N265)', () {
    test('fetchById + coordinatesFor sullo stesso id costano una sola query', () async {
      final FakeSpotApi api = FakeSpotApi()..rows.add(_row(id: 'spot-1', name: 'Lo Stagnone'));
      final SpotRepository repo = SpotRepository(api);

      final SpotInfo? info = await repo.fetchById('spot-1');
      final SpotCoordinates? coords = await repo.coordinatesFor('spot-1');

      expect(info!.name, 'Lo Stagnone');
      expect(coords!.lat, 37.86);
      expect(api.callLog, ['fetchById:spot-1']);
    });

    test('id diversi restano indipendenti', () async {
      final FakeSpotApi api = FakeSpotApi()
        ..rows.add(_row(id: 'spot-1', name: 'Lo Stagnone'))
        ..rows.add(_row(id: 'spot-2', name: 'Jericoacoara'));
      final SpotRepository repo = SpotRepository(api);

      await repo.fetchById('spot-1');
      await repo.fetchById('spot-2');

      expect(api.callLog, ['fetchById:spot-1', 'fetchById:spot-2']);
    });

    test('scaduto il TTL la riga viene riletta', () async {
      DateTime clock = DateTime(2026, 9, 5, 10);
      final FakeSpotApi api = FakeSpotApi()..rows.add(_row(id: 'spot-1', name: 'Lo Stagnone'));
      final SpotRepository repo = SpotRepository(api, rowTtl: const Duration(seconds: 60), now: () => clock);

      await repo.fetchById('spot-1');
      clock = clock.add(const Duration(seconds: 30));
      await repo.fetchById('spot-1');
      expect(api.callLog, hasLength(1));

      clock = clock.add(const Duration(seconds: 31));
      await repo.fetchById('spot-1');
      expect(api.callLog, hasLength(2));
    });

    test('un errore non viene mai messo in cache né trasformato in "non trovato" (A9)', () async {
      final _FlakySpotApi api = _FlakySpotApi(_row(id: 'spot-1', name: 'Lo Stagnone'));
      final SpotRepository repo = SpotRepository(api);

      await expectLater(repo.fetchById('spot-1'), throwsA(isA<StateError>()));

      api.failNext = false;
      final SpotInfo? info = await repo.fetchById('spot-1');
      expect(info!.name, 'Lo Stagnone');
    });
  });
```

con, in fondo al file:

```dart
/// Fallisce la prima `fetchById` e poi risponde: replica la rete che torna.
class _FlakySpotApi implements SpotApi {
  _FlakySpotApi(this.row);

  final Map<String, dynamic> row;
  bool failNext = true;

  @override
  Future<Map<String, dynamic>?> fetchById(String id) async {
    if (failNext) throw StateError('rete assente');
    return row['id'] == id ? row : null;
  }

  @override
  Future<List<Map<String, dynamic>>> searchByName(String query, {int limit = 20}) async {
    if (failNext) throw StateError('rete assente');
    return const [];
  }
}
```

`test/ui/spot_test.dart` — aggiungere (accanto ai test di stato esistenti; `_FlakySpotApiForScreen` è locale al file):

```dart
  testWidgets('errore di rete sullo spot: messaggio dedicato + RIPROVA che ricarica (A9)', (tester) async {
    final _FlakySpotApiForScreen api = _FlakySpotApiForScreen({
      'id': _kSpotUuid,
      'name': 'Lo Stagnone',
      'lat': 37.86,
      'lon': 12.46,
      'country': 'IT',
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [spotRepositoryProvider.overrideWithValue(SpotRepository(api))],
        child: MaterialApp(theme: kiteDarkTheme, home: const SpotScreen(spotId: _kSpotUuid)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Impossibile caricare lo spot.'), findsOneWidget);
    expect(find.text('Spot non trovato.'), findsNothing);

    api.failNext = false;
    await tester.tap(find.text('RIPROVA'));
    await tester.pumpAndSettle();

    expect(find.text('Lo Stagnone'), findsWidgets);
  });

  testWidgets('spot inesistente: resta "Spot non trovato." (nessun falso errore di rete)', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [spotRepositoryProvider.overrideWithValue(SpotRepository(_FakeSpotApi(null)))],
        child: MaterialApp(theme: kiteDarkTheme, home: const SpotScreen(spotId: _kSpotUuid)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Spot non trovato.'), findsOneWidget);
  });
```

con:

```dart
class _FlakySpotApiForScreen implements SpotApi {
  _FlakySpotApiForScreen(this.row);

  final Map<String, dynamic> row;
  bool failNext = true;

  @override
  Future<Map<String, dynamic>?> fetchById(String id) async {
    if (failNext) throw StateError('rete assente');
    return row['id'] == id ? row : null;
  }

  @override
  Future<List<Map<String, dynamic>>> searchByName(String query, {int limit = 20}) async => const [];
}
```

`test/ui/onboarding_test.dart` — aggiungere nel `group('Step 3 home spot ...')`:

```dart
    testWidgets('ricerca fallita: messaggio dedicato, non "Nessuno spot trovato." (A9)', (tester) async {
      final _ThrowingSpotApi spotApi = _ThrowingSpotApi();
      await tester.pumpWidget(
        _onboardingHarness(
          extraOverrides: [spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi))],
        ),
      );
      await tester.pumpAndSettle();
      // ... naviga fino allo step 3 come fanno i test vicini ...
      await tester.enterText(find.byType(TextField).last, 'stagnone');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(find.text('Ricerca non riuscita. Riprova.'), findsOneWidget);
      expect(find.text('Nessuno spot trovato.'), findsNothing);
    });
```

con:

```dart
class _ThrowingSpotApi implements SpotApi {
  @override
  Future<List<Map<String, dynamic>>> searchByName(String query, {int limit = 20}) async =>
      throw StateError('rete assente');

  @override
  Future<Map<String, dynamic>?> fetchById(String id) async => throw StateError('rete assente');
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```
flutter test test/data/spot_repository_test.dart test/ui/spot_test.dart test/ui/onboarding_test.dart
```
Atteso: `SpotRepository` non accetta `rowTtl`/`now` (`No named parameter with the name 'rowTtl'`); `expect(api.callLog, ['fetchById:spot-1'])` fallisce con due voci; nei widget test `find.text('Impossibile caricare lo spot.')` e `find.text('Ricerca non riuscita. Riprova.')` trovano 0 widget (oggi il `catch (_)` li fa comparire come "non trovato"/"nessun risultato").

- [ ] **Step 3: Implementazione minima**

`lib/data/community/spot_repository.dart:88-133`:

```dart
class _RowCacheEntry {
  const _RowCacheEntry(this.row, this.readAt);

  final Map<String, dynamic>? row;
  final DateTime readAt;
}

class SpotRepository {
  SpotRepository(this._api, {Duration rowTtl = const Duration(seconds: 60), DateTime Function()? now})
    : _rowTtl = rowTtl,
      _now = now ?? DateTime.now;

  final SpotApi _api;
  final Duration _rowTtl;
  final DateTime Function() _now;

  /// Una riga `spots` viene chiesta 2-3 volte per schermata dai tre
  /// consumatori indipendenti che la vogliono (`spotInfoRealProvider`,
  /// `WeatherRepository.coordinatesFor`, `leaderboardSpotNameProvider`) —
  /// N265. Sono la *stessa* SELECT: qui vengono collassate in una, con un TTL
  /// corto perché una riga spot è di fatto immutabile. In cache finiscono solo
  /// gli esiti (riga o "non esiste"), mai gli errori: un fallimento di rete non
  /// deve diventare uno "Spot non trovato" permanente (audit 9).
  final Map<String, _RowCacheEntry> _rowCache = {};

  Future<Map<String, dynamic>?> _row(String id) async {
    final DateTime now = _now();
    final _RowCacheEntry? cached = _rowCache[id];
    if (cached != null && now.difference(cached.readAt) < _rowTtl) return cached.row;
    final Map<String, dynamic>? row = await _api.fetchById(id);
    _rowCache[id] = _RowCacheEntry(row, now);
    return row;
  }

  /// Forza la rilettura della prossima [fetchById]/[coordinatesFor] per [id] —
  /// usata dai bottoni "Riprova" e dal pull-to-refresh, che invalidano il
  /// provider ma troverebbero comunque la riga in cache.
  void invalidateSpot(String id) => _rowCache.remove(id);

  /// Empty query -> empty list (never "browse everything").
  Future<List<SpotInfo>> searchByName(String query, {String? homeSpotId}) async {
    final String trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final List<Map<String, dynamic>> rows = await _api.searchByName(trimmed);
    return [for (final row in rows) _parse(row, homeSpotId: homeSpotId)];
  }

  /// `null` if [id] doesn't exist server-side. Un errore di rete **si
  /// propaga** (non diventa `null`): il chiamante deve poter distinguere.
  Future<SpotInfo?> fetchById(String id, {String? homeSpotId}) async {
    final Map<String, dynamic>? row = await _row(id);
    if (row == null) return null;
    return _parse(row, homeSpotId: homeSpotId);
  }

  Future<SpotCoordinates?> coordinatesFor(String id) async {
    final Map<String, dynamic>? row = await _row(id);
    if (row == null) return null;
    final Object? lat = row['lat'];
    final Object? lon = row['lon'];
    if (lat is! num || lon is! num) return null;
    return SpotCoordinates(lat: lat.toDouble(), lon: lon.toDouble());
  }
```

(`_parse` resta invariato.)

I tre provider (:158-167, :174-182, :305-314):

```dart
/// Lettura reale di uno spot per id. `null` = l'id non esiste; un errore
/// **resta un errore** (audit 9: prima rete assente e spot inesistente
/// finivano entrambi su "Spot non trovato", per sempre, perché la family non
/// era autoDispose e nulla la invalidava — audit 89).
final spotInfoRealProvider = FutureProvider.autoDispose.family<SpotInfo?, String>((ref, spotId) async {
  final SpotRepository? repo = ref.watch(spotRepositoryProvider);
  if (repo == null) return null;
  final String? homeSpotId = ref.watch(homeSpotIdProvider);
  return repo.fetchById(spotId, homeSpotId: homeSpotId);
});

/// Ricerca per nome (onboarding step 3), debounce 300 ms nel campo.
/// `autoDispose`: la family è keyed sulla query, quindi ogni prefisso digitato
/// creava un'istanza trattenuta per sempre (audit 89).
final spotSearchProvider = FutureProvider.autoDispose.family<List<SpotInfo>, String>((ref, query) async {
  final SpotRepository? repo = ref.watch(spotRepositoryProvider);
  if (repo == null) return const [];
  return repo.searchByName(query);
});
```

```dart
/// `null` = nessun gruppo esiste ancora per questo spot. Un errore si propaga:
/// `_GroupRow` mostra `—` invece di un falso "0 MEMBRI" (audit 9).
final spotGroupProvider = FutureProvider.autoDispose.family<SpotGroupInfo?, String>((ref, spotId) async {
  final SpotGroupRepository? repo = ref.watch(spotGroupRepositoryProvider);
  if (repo == null) return null;
  final String? userId = ref.watch(authUserProvider).valueOrNull?.id;
  return repo.fetch(spotId, userId: userId);
});
```

`lib/ui/screens/spot/spot_screen.dart:53-55` e `:141-151`:

```dart
const String _kOfflineText = 'Serve una connessione per questo spot.';
const String _kNotFoundText = 'Spot non trovato.';
const String _kLoadErrorText = 'Impossibile caricare lo spot.';
const String _kNoWeatherCaption = 'Meteo non disponibile';
const String _kWeatherErrorCaption = 'Meteo non caricato — trascina per riprovare.';
```

```dart
    return spotAsync.when(
      loading: () => Scaffold(
        backgroundColor: colors.bgInk,
        body: SafeArea(child: Center(child: CircularProgressIndicator(color: colors.signal))),
      ),
      error: (Object error, StackTrace stack) => _retryScaffold(colors, _kLoadErrorText),
      data: (SpotInfo? spot) {
        if (spot == null) return _statusScaffold(colors, _kNotFoundText);
```

con, accanto a `_statusScaffold` (:105):

```dart
  /// Stessa impaginazione di [_statusScaffold] più il bottone che rilegge lo
  /// spot: senza di esso un errore transitorio restava a schermo finché
  /// l'utente non killava l'app (audit 9).
  Scaffold _retryScaffold(KiteColors colors, String message) {
    return Scaffold(
      backgroundColor: colors.bgInk,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(KiteSpacing.s5),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(message, textAlign: TextAlign.center, style: KiteText.note(color: colors.textTertiary)),
                const SizedBox(height: KiteSpacing.s4),
                TextButton(
                  onPressed: () {
                    ref.read(spotRepositoryProvider)?.invalidateSpot(widget.spotId);
                    ref.invalidate(spotInfoRealProvider(widget.spotId));
                    ref.invalidate(weatherProvider(widget.spotId));
                  },
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    foregroundColor: colors.textPrimary,
                  ),
                  child: const Text('RIPROVA'),
                ),
                const SizedBox(height: KiteSpacing.s2),
                BackChevron(colors: colors, onTap: () => _goBack(context)),
              ],
            ),
          ),
        ),
      ),
    );
  }
```

Anche il `RefreshIndicator` introdotto in E1.8 deve svuotare la cache prima di invalidare:

```dart
              onRefresh: () async {
                ref.read(spotRepositoryProvider)?.invalidateSpot(widget.spotId);
                ref.invalidate(spotInfoRealProvider(widget.spotId));
                ref.invalidate(weatherProvider(widget.spotId));
                ref.invalidate(spotGroupProvider(widget.spotId));
              },
```

`_GroupRow` (:544-546 e :570-576):

```dart
    final AsyncValue<SpotGroupInfo?> groupAsync = ref.watch(spotGroupProvider(widget.spotId));
    final SpotGroupInfo? group = groupAsync.valueOrNull;
    // `0 MEMBRI` era la stessa cosa per "gruppo vuoto", "sto ancora
    // caricando" e "la richiesta è fallita" (audit 9). Finché il conteggio
    // non è noto si mostra `—` e non si offre l'azione.
    final bool countKnown = groupAsync.hasValue;
    final String memberLabel = countKnown ? '${group?.memberCount ?? 0} MEMBRI' : '— MEMBRI';
    final bool isMember = group?.isMember ?? false;
```

```dart
                Text(
                  memberLabel,
```

e il bottone di join/leave diventa `onPressed: (!countKnown || _busy) ? null : ...`.

`lib/ui/screens/onboarding/step3_home_spot.dart:29-31` e `:88-99`:

```dart
const String _kOfflineMessage = 'Serve una connessione per cercare uno spot.';
const String _kEmptyPromptMessage = 'Cerca uno spot per nome.';
const String _kNoResultsMessage = 'Nessuno spot trovato.';
const String _kSearchErrorMessage = 'Ricerca non riuscita. Riprova.';
```

```dart
    final AsyncValue<List<SpotInfo>> resultsAsync = (_query.isEmpty || offline)
        ? const AsyncValue.data(<SpotInfo>[])
        : ref.watch(spotSearchProvider(_query));
    final List<SpotInfo> results = resultsAsync.valueOrNull ?? const [];

    // Ordine deliberato: l'errore vince su "nessun risultato" — dire "Nessuno
    // spot trovato." quando la query non è mai arrivata al server è una
    // bugia sui dati (audit 9).
    final String statusMessage = offline
        ? _kOfflineMessage
        : _query.isEmpty
        ? _kEmptyPromptMessage
        : resultsAsync.hasError
        ? _kSearchErrorMessage
        : (results.isEmpty && !resultsAsync.isLoading)
        ? _kNoResultsMessage
        : '';
```

`lib/ui/screens/home/home_screen.dart` — la nota introdotta in E1.8 copre ora anche lo spot:

```dart
                if (homeSpotAsync.hasError || weatherAsync.hasError) ...[
                  const SizedBox(height: KiteSpacing.s2),
                  Text(
                    'Dati dello spot non caricati — trascina per riprovare.',
                    style: KiteText.note(color: colors.textTertiary),
                  ),
                ],
```

e l'`onRefresh` della Home svuota anche lì la cache di riga:

```dart
          onRefresh: () async {
            if (homeSpotId == null) return;
            ref.read(spotRepositoryProvider)?.invalidateSpot(homeSpotId);
            ref.invalidate(spotInfoRealProvider(homeSpotId));
            ref.invalidate(weatherProvider(homeSpotId));
          },
```

- [ ] **Step 4: Esegui e verifica che passi**

```
flutter test test/data/spot_repository_test.dart test/ui/spot_test.dart test/ui/onboarding_test.dart test/ui/home_test.dart test/data/leaderboard_providers_test.dart
flutter analyze && flutter test
```

- [ ] **Step 5: Commit**

```
git add lib/data/community/spot_repository.dart lib/ui/screens/spot/spot_screen.dart lib/ui/screens/onboarding/step3_home_spot.dart lib/ui/screens/home/home_screen.dart test/data/spot_repository_test.dart test/ui/spot_test.dart test/ui/onboarding_test.dart
git commit -m "fix(spot): provider autoDispose, errori di rete distinti da 'non trovato', una sola lettura della riga spot

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E1.10: Spot risolto all'ingest, condizioni meteo per sessione, `SessionDao.updateAnnotations`

**Chiude:** A13, N45, N88
**Files:**
- Create: `lib/domain/session_conditions.dart`, `lib/data/session_enricher.dart`, `test/data/session_enricher_test.dart`
- Modify: `lib/data/session_dao.dart:42-51` (`updateAnnotations`)
- Modify: `lib/data/community/spot_repository.dart:37-46` (`SpotApi.nearby`), `:50-75` (`SupabaseSpotApi.nearby`), `:88-133` (`SpotRepository.nearest`)
- Modify: `lib/data/community/weather_providers.dart` (`WeatherRepository._payloadFor` estratto da `fetch` + `conditionsAt`)
- Modify: `lib/data/sync/sync_api.dart:100-129` (`RemoteSession.conditions` + `toJson`), `lib/data/sync/sync_service.dart:276-289` (passaggio del blob)
- Modify: `lib/main.dart:32-45` (cablaggio `SessionRepository.onIngested` → `SessionEnricher`)
- Modify: `lib/ui/screens/session/session_detail_screen.dart:270-278` (via la nota-promessa), `:1354-1398` (`_ConditionsRow` con valori reali), `:1400-1435` (`_ConditionCell` con `value`)
- Test: `test/data/session_dao_test.dart` (2 casi), `test/data/spot_repository_test.dart` (2 casi), `test/data/weather_providers_test.dart` (2 casi), `test/ui/session_detail_test.dart` (1 caso)
**Interfaces:**
- Consumes: `Sessions.conditionsJson` (`String?`, E1.1); `SessionMeta`/`SessionDao.metaById(String)`/`SessionDao.trackJsonById(String)` e `decodeTrack(String)` (E1.2); `SessionRepository.onIngested` (`void Function(String sessionId)?`, E1.3); `SpotRepository` con cache di riga (E1.9); `WeatherRepository` + payload con `localTime`/`utcOffsetSeconds`/`tempC` (E1.8); `KiteLog.warn` (E0)
- Produces: `class SessionConditions { const SessionConditions({required int windKn, required int gustKn, required int dirDeg, int? tempC, required DateTime observedAtUtc, required String source}); factory SessionConditions.fromJson(Map<String, dynamic>); Map<String, dynamic> toJson(); String get dirLabel; }`; `SpotApi.nearby({required double lat, required double lon, double deltaDeg, int limit})`; `class SpotMatch { final SpotInfo info; final double distanceKm; final double lat; final double lon; }` + `SpotRepository.nearest({required double lat, required double lon, double maxKm = 5})`; `SessionDao.updateAnnotations({required String id, Value<String?> spotId, Value<String?> spotName, Value<String?> notes, Value<int?> feeling, Value<String?> conditionsJson, Value<DateTime?> clientUpdatedAt})` (consumato dall'editor di E4.5); `class SessionEnricher` + `sessionEnricherProvider`; `RemoteSession.conditions` (`Map<String, dynamic>?`)

- [ ] **Step 1: Scrivi il test che fallisce**

`test/data/session_dao_test.dart` — aggiungere:

```dart
  test('updateAnnotations scrive spot/note/feeling/condizioni senza toccare metriche e traccia (A13)', () async {
    final SynthSession s = buildKiteSession();
    final analyzed = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(
      summary: s.payload.summary,
      metrics: analyzed.metrics,
      cleanedTrack: analyzed.cleanedTrack,
    );
    final String id = s.payload.summary.id;
    final SessionRow before = (await db.sessionDao.sessionById(id))!;

    await db.sessionDao.updateAnnotations(
      id: id,
      spotId: const Value('550e8400-e29b-41d4-a716-446655440000'),
      spotName: const Value('Lo Stagnone'),
      notes: const Value('gybe pulito'),
      feeling: const Value(4),
      conditionsJson: const Value('{"windKn":18}'),
      clientUpdatedAt: Value(DateTime.utc(2026, 9, 5, 12)),
    );

    final SessionRow after = (await db.sessionDao.sessionById(id))!;
    expect(after.spotId, '550e8400-e29b-41d4-a716-446655440000');
    expect(after.spotName, 'Lo Stagnone');
    expect(after.notes, 'gybe pulito');
    expect(after.feeling, 4);
    expect(after.conditionsJson, '{"windKn":18}');
    expect(after.metricsJson, before.metricsJson);
    expect(after.trackJson, before.trackJson);
  });

  test('updateAnnotations lascia intatto ciò che non passi (Value.absent)', () async {
    final SynthSession s = buildKiteSession();
    final analyzed = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(
      summary: s.payload.summary,
      metrics: analyzed.metrics,
      cleanedTrack: analyzed.cleanedTrack,
      spotName: 'Talamone',
    );
    final String id = s.payload.summary.id;

    await db.sessionDao.updateAnnotations(id: id, notes: const Value('solo note'));

    final SessionRow after = (await db.sessionDao.sessionById(id))!;
    expect(after.notes, 'solo note');
    expect(after.spotName, 'Talamone');
  });
```

`test/data/spot_repository_test.dart` — aggiungere:

```dart
  group('SpotRepository.nearest (A13)', () {
    test('sceglie lo spot più vicino entro il raggio', () async {
      final FakeSpotApi api = FakeSpotApi()
        ..rows.add(_row(id: 'stagnone', name: 'Lo Stagnone', lat: 37.8700, lon: 12.4500))
        ..rows.add(_row(id: 'birgi', name: 'Birgi', lat: 37.9000, lon: 12.4900));
      final SpotRepository repo = SpotRepository(api);

      final SpotMatch? match = await repo.nearest(lat: 37.8710, lon: 12.4510);

      expect(match, isNotNull);
      expect(match!.info.id, 'stagnone');
      expect(match.distanceKm, lessThan(1));
    });

    test('nessuno spot entro il raggio: null, mai il "meno lontano" (data honesty)', () async {
      final FakeSpotApi api = FakeSpotApi()
        ..rows.add(_row(id: 'stagnone', name: 'Lo Stagnone', lat: 37.8700, lon: 12.4500));
      final SpotRepository repo = SpotRepository(api);

      expect(await repo.nearest(lat: 45.4642, lon: 9.1900), isNull);
    });
  });
```

(`FakeSpotApi` acquista `nearby`, che filtra le `rows` sul bounding box come farebbe PostgREST:

```dart
  @override
  Future<List<Map<String, dynamic>>> nearby({
    required double lat,
    required double lon,
    double deltaDeg = 0.25,
    int limit = 20,
  }) async {
    callLog.add('nearby:${lat.toStringAsFixed(3)},${lon.toStringAsFixed(3)}');
    return [
      for (final row in rows)
        if (((row['lat'] as num) - lat).abs() <= deltaDeg && ((row['lon'] as num) - lon).abs() <= deltaDeg) row,
    ].take(limit).toList();
  }
```

lo stesso metodo va aggiunto alle altre fake `SpotApi` della suite — `test/ui/spot_test.dart`, `test/ui/onboarding_test.dart`, `test/data/weather_providers_test.dart` — altrimenti non compilano.)

`test/data/weather_providers_test.dart` — aggiungere:

```dart
    test('conditionsAt restituisce l\'ora più vicina all\'inizio sessione (N45)', () async {
      final FakeWeatherApi api = FakeWeatherApi([
        _hourAtSpot(DateTime.utc(2026, 8, 4, 15), windKn: 17, gustKn: 23, dirDeg: 200, tempC: 29),
        _hourAtSpot(DateTime.utc(2026, 8, 4, 16), windKn: 21, gustKn: 27, dirDeg: 205, tempC: 30),
      ]);
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => _utcOf(DateTime.utc(2026, 8, 4, 18)),
      );

      final SessionConditions? c = await repo.conditionsAt('spot-1', _utcOf(DateTime.utc(2026, 8, 4, 15, 50)));

      expect(c, isNotNull);
      expect(c!.windKn, 21);
      expect(c.gustKn, 27);
      expect(c.dirDeg, 205);
      expect(c.tempC, 30);
      expect(c.dirLabel, 'SSW');
      expect(c.source, 'open-meteo');
    });

    test('conditionsAt: nessuna ora entro 90 minuti => null, mai un valore inventato', () async {
      final FakeWeatherApi api = FakeWeatherApi([
        _hourAtSpot(DateTime.utc(2026, 8, 4, 15), windKn: 17),
      ]);
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => _utcOf(DateTime.utc(2026, 8, 4, 18)),
      );

      expect(await repo.conditionsAt('spot-1', _utcOf(DateTime.utc(2026, 8, 1, 15))), isNull);
    });
```

`test/data/session_enricher_test.dart` (nuovo):

```dart
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/community/spot_repository.dart';
import 'package:kite/data/community/weather_providers.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/session_enricher.dart';
import 'package:kite/domain/session_conditions.dart';
import 'package:kite/metrics/metrics_engine.dart';

import '../fixtures/synth.dart';

class _FailingWeatherRepo implements WeatherRepository {
  @override
  Future<SessionConditions?> conditionsAt(String spotId, DateTime instantUtc) async =>
      throw StateError('rete assente');

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late KiteDb db;
  late String sessionId;
  late DateTime startedAt;

  setUp(() async {
    db = KiteDb(NativeDatabase.memory());
    final SynthSession s = buildKiteSession();
    final analyzed = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(
      summary: s.payload.summary,
      metrics: analyzed.metrics,
      cleanedTrack: analyzed.cleanedTrack,
    );
    sessionId = s.payload.summary.id;
    startedAt = s.payload.summary.startedAt;
  });
  tearDown(() => db.close());

  test('risolve lo spot dal primo fix e salva nome, id e condizioni (A13/N45)', () async {
    final _FakeSpotApiNearby spots = _FakeSpotApiNearby(
      // Il generatore `synth.dart` parte da Lo Stagnone: lo spot noto è a
      // poche decine di metri dal primo TrackPoint.
      id: '550e8400-e29b-41d4-a716-446655440000',
      name: 'Lo Stagnone',
      lat: 37.8700,
      lon: 12.4500,
    );
    final _FakeConditions weather = _FakeConditions(
      SessionConditions(
        windKn: 18,
        gustKn: 24,
        dirDeg: 200,
        tempC: 29,
        observedAtUtc: startedAt.toUtc(),
        source: 'open-meteo',
      ),
    );
    final SessionEnricher enricher = SessionEnricher(
      db: db,
      spots: SpotRepository(spots),
      weather: weather,
    );

    await enricher.enrich(sessionId);

    final SessionRow row = (await db.sessionDao.sessionById(sessionId))!;
    expect(row.spotId, '550e8400-e29b-41d4-a716-446655440000');
    expect(row.spotName, 'Lo Stagnone');
    expect(SessionConditions.fromJson(jsonDecodeMap(row.conditionsJson!)).windKn, 18);
    expect(weather.askedSpotIds, ['550e8400-e29b-41d4-a716-446655440000']);
  });

  test('nessuno spot vicino: nessuna scrittura, nessuna eccezione', () async {
    final SessionEnricher enricher = SessionEnricher(
      db: db,
      spots: SpotRepository(_FakeSpotApiNearby(id: 'x', name: 'Milano', lat: 45.46, lon: 9.19)),
      weather: _FakeConditions(null),
    );

    await enricher.enrich(sessionId);

    final SessionRow row = (await db.sessionDao.sessionById(sessionId))!;
    expect(row.spotId, isNull);
    expect(row.conditionsJson, isNull);
  });

  test('meteo non raggiungibile: lo spot viene comunque salvato', () async {
    final SessionEnricher enricher = SessionEnricher(
      db: db,
      spots: SpotRepository(
        _FakeSpotApiNearby(
          id: '550e8400-e29b-41d4-a716-446655440000',
          name: 'Lo Stagnone',
          lat: 37.8700,
          lon: 12.4500,
        ),
      ),
      weather: _ThrowingConditions(),
    );

    await enricher.enrich(sessionId);

    final SessionRow row = (await db.sessionDao.sessionById(sessionId))!;
    expect(row.spotName, 'Lo Stagnone');
    expect(row.conditionsJson, isNull);
  });

  test('non sovrascrive uno spot già scelto dall\'utente', () async {
    await db.sessionDao.updateAnnotations(
      id: sessionId,
      spotId: const Value('11111111-1111-1111-1111-111111111111'),
      spotName: const Value('Scelto a mano'),
    );
    final SessionEnricher enricher = SessionEnricher(
      db: db,
      spots: SpotRepository(
        _FakeSpotApiNearby(
          id: '550e8400-e29b-41d4-a716-446655440000',
          name: 'Lo Stagnone',
          lat: 37.8700,
          lon: 12.4500,
        ),
      ),
      weather: _FakeConditions(null),
    );

    await enricher.enrich(sessionId);

    final SessionRow row = (await db.sessionDao.sessionById(sessionId))!;
    expect(row.spotName, 'Scelto a mano');
  });
}
```

più le fake locali (`_FakeSpotApiNearby` implementa `SpotApi` restituendo la singola riga da `nearby`/`fetchById`; `_FakeConditions`/`_ThrowingConditions` implementano il seam `SessionConditionsSource` — vedi Step 3 — così il test non dipende da `WeatherRepository` intero) e l'helper `jsonDecodeMap` locale (`(jsonDecode(s) as Map).cast<String, dynamic>()`). La classe `_FailingWeatherRepo` abbozzata sopra va **eliminata**: il seam stretto la rende inutile.

`test/ui/session_detail_test.dart` — aggiungere:

```dart
  testWidgets('quad condizioni: valori reali dal blob, nessuna nota-promessa (N88)', (tester) async {
    await db.sessionDao.updateAnnotations(
      id: sessionId,
      conditionsJson: Value(
        jsonEncode(
          SessionConditions(
            windKn: 18,
            gustKn: 24,
            dirDeg: 200,
            tempC: 29,
            observedAtUtc: DateTime.utc(2026, 8, 4, 15),
            source: 'open-meteo',
          ).toJson(),
        ),
      ),
    );

    await tester.pumpWidget(_app(db, sessionId));
    await tester.pumpAndSettle();

    expect(find.text('18'), findsWidgets);
    expect(find.text('24'), findsWidgets);
    expect(find.text('SSW'), findsOneWidget);
    expect(find.text('29°'), findsOneWidget);
    expect(find.textContaining('Conditions logging arrives'), findsNothing);
  });

  testWidgets('senza blob condizioni il quad resta a — (data honesty)', (tester) async {
    await tester.pumpWidget(_app(db, sessionId));
    await tester.pumpAndSettle();

    expect(find.text('—'), findsWidgets);
    expect(find.textContaining('Conditions logging arrives'), findsNothing);
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```
flutter test test/data/session_dao_test.dart test/data/spot_repository_test.dart test/data/weather_providers_test.dart test/data/session_enricher_test.dart test/ui/session_detail_test.dart
```
Atteso: `The method 'updateAnnotations' isn't defined for the type 'SessionDao'`, `Undefined class 'SpotMatch'`, `The method 'conditionsAt' isn't defined for the type 'WeatherRepository'`, `Target of URI doesn't exist: package:kite/data/session_enricher.dart`, e nel widget test `Conditions logging arrives…` trovato quando ci si aspetta `findsNothing`.

- [ ] **Step 3: Implementazione minima**

`lib/domain/session_conditions.dart` (nuovo):

```dart
/// Snapshot meteo di **una** sessione: il vento che c'era davvero mentre il
/// rider era in acqua, catturato all'ingest (o al primo momento utile) e poi
/// immutabile come la sessione stessa. È l'input che la spec §7 chiede per il
/// Coach e il contenuto del quad WIND/GUST/DIR/AIR in Session Detail (N45/N88).
///
/// Ogni campo è misurato, mai stimato: se l'ora della sessione non è coperta
/// dal forecast, l'intero oggetto resta assente e la UI mostra `—`.
library;

import 'weather_utils.dart';

class SessionConditions {
  const SessionConditions({
    required this.windKn,
    required this.gustKn,
    required this.dirDeg,
    required this.observedAtUtc,
    required this.source,
    this.tempC,
  });

  final int windKn;
  final int gustKn;
  final int dirDeg;

  /// `null` quando l'upstream non dà la temperatura per quell'ora.
  final int? tempC;

  /// Ora del campione usato (non l'ora di inizio sessione): serve a dire, se
  /// mai servisse, quanto è "vicino" il dato.
  final DateTime observedAtUtc;

  /// `'open-meteo'` oggi — l'unico produttore. Presente per non dover
  /// indovinare la provenienza quando ne arriveranno altri.
  final String source;

  String get dirLabel => compassLabelFor(dirDeg.toDouble());

  Map<String, dynamic> toJson() => {
    'v': 1,
    'windKn': windKn,
    'gustKn': gustKn,
    'dirDeg': dirDeg,
    'tempC': tempC,
    'observedAt': observedAtUtc.toUtc().toIso8601String(),
    'source': source,
  };

  /// Tollerante come ogni altro parser di blob in questo codebase: un campo
  /// mancante o di tipo sbagliato fa fallire il parse (il chiamante logga e
  /// mostra `—`), mai un valore di comodo.
  factory SessionConditions.fromJson(Map<String, dynamic> json) => SessionConditions(
    windKn: (json['windKn'] as num).round(),
    gustKn: (json['gustKn'] as num).round(),
    dirDeg: (json['dirDeg'] as num).round(),
    tempC: (json['tempC'] as num?)?.round(),
    observedAtUtc: DateTime.parse(json['observedAt'] as String).toUtc(),
    source: json['source'] as String? ?? 'open-meteo',
  );
}
```

`lib/data/session_dao.dart` — dopo `sessionById` (:46-47):

```dart
  /// Unico writer delle annotazioni di una sessione già registrata: spot
  /// (risolto all'ingest da `SessionEnricher` o scelto a mano dall'editor di
  /// Session Detail), note, feeling e snapshot condizioni. Prima di questo
  /// metodo l'unico writer di `spotId`/`spotName`/`notes` era il seed di
  /// debug, quindi `sessions.spot_id` restava sempre `NULL` e la classifica
  /// per spot era strutturalmente vuota (audit 13).
  ///
  /// Ogni parametro è un `Value<T>`: omesso = colonna intatta, `Value(null)` =
  /// colonna azzerata. Metriche e traccia non sono raggiungibili da qui — una
  /// sessione resta immutabile nei dati misurati (spec §4.2).
  Future<int> updateAnnotations({
    required String id,
    Value<String?> spotId = const Value.absent(),
    Value<String?> spotName = const Value.absent(),
    Value<String?> notes = const Value.absent(),
    Value<int?> feeling = const Value.absent(),
    Value<String?> conditionsJson = const Value.absent(),
    Value<DateTime?> clientUpdatedAt = const Value.absent(),
  }) {
    return (update(sessions)..where((t) => t.id.equals(id))).write(
      SessionsCompanion(
        spotId: spotId,
        spotName: spotName,
        notes: notes,
        feeling: feeling,
        conditionsJson: conditionsJson,
        clientUpdatedAt: clientUpdatedAt,
      ),
    );
  }
```

`lib/data/community/spot_repository.dart` — `SpotApi` (+ impl) e `SpotRepository.nearest`:

```dart
  /// Spot dentro un riquadro di ±[deltaDeg] attorno a (lat, lon). PostgREST
  /// non ha PostGIS abilitato su questo progetto: il riquadro è il filtro più
  /// stretto esprimibile con `gte`/`lte`, la distanza vera si calcola in Dart
  /// su poche righe.
  Future<List<Map<String, dynamic>>> nearby({
    required double lat,
    required double lon,
    double deltaDeg = 0.25,
    int limit = 20,
  });
```

```dart
  @override
  Future<List<Map<String, dynamic>>> nearby({
    required double lat,
    required double lon,
    double deltaDeg = 0.25,
    int limit = 20,
  }) async {
    final List<Map<String, dynamic>> rows = await _client
        .from('spots')
        .select(_kSpotSelect)
        .gte('lat', lat - deltaDeg)
        .lte('lat', lat + deltaDeg)
        .gte('lon', lon - deltaDeg)
        .lte('lon', lon + deltaDeg)
        .limit(limit);
    return rows;
  }
```

```dart
/// Uno spot noto e quanto dista dal punto interrogato.
class SpotMatch {
  const SpotMatch({required this.info, required this.distanceKm, required this.lat, required this.lon});

  final SpotInfo info;
  final double distanceKm;
  final double lat;
  final double lon;
}
```

```dart
  /// Spot noto più vicino a (lat, lon) entro [maxKm] — `null` se nessuno è
  /// abbastanza vicino: meglio nessuno spot che quello sbagliato (data
  /// honesty). 5 km è il raggio scelto perché una sessione di kite/wing sta
  /// dentro pochi km dal punto di partenza, e gli spot in `spots` sono
  /// distanti fra loro molto di più.
  Future<SpotMatch?> nearest({required double lat, required double lon, double maxKm = 5}) async {
    // ~0.05° di latitudine ≈ 5.5 km; il riquadro è volutamente più largo del
    // raggio così il filtro fine in Dart non taglia un candidato di bordo.
    final List<Map<String, dynamic>> rows = await _api.nearby(lat: lat, lon: lon, deltaDeg: 0.1);
    SpotMatch? best;
    for (final Map<String, dynamic> row in rows) {
      final Object? rowLat = row['lat'];
      final Object? rowLon = row['lon'];
      if (rowLat is! num || rowLon is! num) continue;
      final double km = _distanceKm(lat, lon, rowLat.toDouble(), rowLon.toDouble());
      if (km > maxKm) continue;
      if (best == null || km < best.distanceKm) {
        best = SpotMatch(
          info: _parse(row),
          distanceKm: km,
          lat: rowLat.toDouble(),
          lon: rowLon.toDouble(),
        );
      }
    }
    return best;
  }

  /// Haversine, raggio medio terrestre 6371 km — sufficiente a distinguere
  /// spot distanti chilometri, senza tirare dentro una dipendenza geo.
  static double _distanceKm(double lat1, double lon1, double lat2, double lon2) {
    const double r = 6371;
    double rad(double d) => d * math.pi / 180;
    final double dLat = rad(lat2 - lat1);
    final double dLon = rad(lon2 - lon1);
    final double a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.sin(dLon / 2) * math.sin(dLon / 2);
    return 2 * r * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }
```

(`import 'dart:math' as math;` in cima al file.)

`lib/data/community/weather_providers.dart` — estrarre il recupero del payload e aggiungere il seam per le condizioni:

```dart
/// Il minimo che [SessionEnricher] deve poter chiamare: così il suo test non
/// ha bisogno di un `WeatherRepository` intero (né di uno `SpotRepository`
/// dentro di esso).
abstract interface class SessionConditionsSource {
  Future<SessionConditions?> conditionsAt(String spotId, DateTime instantUtc);
}
```

```dart
class WeatherRepository implements SessionConditionsSource {
  ...

  /// Payload grezzo, dalla cache se fresco. Estratto da [fetch] perché anche
  /// [conditionsAt] ne ha bisogno e le due non devono duplicare la rete.
  Future<WeatherPayload?> _payloadFor(String spotId, DateTime nowUtc) async {
    final _CacheEntry? cached = _cache[spotId];
    if (cached != null && nowUtc.difference(cached.fetchedAt) < _ttl) return cached.payload;
    final SpotCoordinates? coords = await _spotRepo.coordinatesFor(spotId);
    if (coords == null) return null;
    final WeatherPayload payload = await _api.fetchHourly(lat: coords.lat, lon: coords.lon);
    if (payload.hourly.isEmpty) return null;
    _cache[spotId] = _CacheEntry(payload, nowUtc);
    return payload;
  }

  Future<WeatherSnapshot?> fetch(String spotId) async {
    final DateTime now = _now().toUtc();
    final WeatherPayload? payload = await _payloadFor(spotId, now);
    return payload == null ? null : _map(payload, now);
  }

  /// Condizioni allo spot nell'istante [instantUtc] — l'ora del forecast più
  /// vicina, purché entro 90 minuti. Fuori da quella finestra (sessione di
  /// giorni fa, forecast che non copre il passato) restituisce `null`: mai
  /// un'estrapolazione (N45).
  @override
  Future<SessionConditions?> conditionsAt(String spotId, DateTime instantUtc) async {
    final DateTime target = instantUtc.toUtc();
    final WeatherPayload? payload = await _payloadFor(spotId, _now().toUtc());
    if (payload == null) return null;
    Map<String, dynamic>? bestRow;
    DateTime? bestAt;
    Duration bestGap = const Duration(minutes: 90);
    for (final Map<String, dynamic> row in payload.hourly) {
      final Object? rawTime = row['time'];
      if (rawTime is! String) continue;
      final DateTime? at = DateTime.tryParse(rawTime)?.toUtc();
      if (at == null) continue;
      final Duration gap = at.difference(target).abs();
      if (gap <= bestGap) {
        bestGap = gap;
        bestRow = row;
        bestAt = at;
      }
    }
    if (bestRow == null || bestAt == null) return null;
    final Object? wind = bestRow['windKn'];
    final Object? gust = bestRow['gustKn'];
    final Object? dir = bestRow['dirDeg'];
    if (wind is! num || gust is! num || dir is! num) return null;
    final Object? temp = bestRow['tempC'];
    return SessionConditions(
      windKn: wind.round(),
      gustKn: gust.round(),
      dirDeg: dir.round(),
      tempC: temp is num ? temp.round() : null,
      observedAtUtc: bestAt,
      source: 'open-meteo',
    );
  }
```

`lib/data/session_enricher.dart` (nuovo):

```dart
/// Dopo ogni ingest dal watch: risolve lo spot dal primo fix GPS e, se lo
/// trova, salva anche uno snapshot delle condizioni all'ora della sessione.
/// È l'unico writer automatico di `sessions.spot_id`/`spot_name`/
/// `conditions_json` (audit 13, N45/N88) — l'utente può sempre sovrascriverli
/// dall'editor di Session Detail (E4.5), e questa classe non tocca mai una
/// sessione che ha già uno spot: la scelta umana vince.
///
/// Best-effort per costruzione: gira dopo l'ingest, fuori dal percorso
/// critico, e ogni fallimento è loggato e ignorato — una sessione senza rete
/// resta comunque salvata e visibile.
library;

import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/session_conditions.dart';
import '../domain/track_point.dart';
import 'community/spot_repository.dart';
import 'community/weather_providers.dart';
import 'db.dart';
import 'providers.dart';
import 'session_dao.dart';
import '../core/kite_log.dart';
import 'track_codec.dart';

class SessionEnricher {
  SessionEnricher({required this.db, this.spots, this.weather});

  final KiteDb db;
  final SpotRepository? spots;
  final SessionConditionsSource? weather;

  Future<void> enrich(String sessionId) async {
    final SpotRepository? spotRepo = spots;
    if (spotRepo == null) return; // offline: niente da risolvere, niente da scrivere.
    try {
      final SessionMeta? meta = await db.sessionDao.metaById(sessionId);
      if (meta == null || meta.spotId != null) return;

      final String? trackJson = await db.sessionDao.trackJsonById(sessionId);
      if (trackJson == null) return;
      final List<TrackPoint> track = decodeTrack(trackJson);
      if (track.isEmpty) return;
      final TrackPoint first = track.first;

      final SpotMatch? match = await spotRepo.nearest(lat: first.lat, lon: first.lon);
      if (match == null) return;

      await db.sessionDao.updateAnnotations(
        id: sessionId,
        spotId: Value(match.info.id),
        // Solo se l'utente non ha già scritto un nome a mano.
        spotName: meta.spotName == null ? Value(match.info.name) : const Value.absent(),
      );

      final SessionConditionsSource? weatherSource = weather;
      if (weatherSource == null) return;
      final SessionConditions? conditions = await weatherSource.conditionsAt(
        match.info.id,
        meta.startedAt.toUtc(),
      );
      if (conditions == null) return;
      await db.sessionDao.updateAnnotations(
        id: sessionId,
        conditionsJson: Value(jsonEncode(conditions.toJson())),
      );
    } catch (e, st) {
      KiteLog.warn('session', 'enrichment fallito per $sessionId', error: e, stackTrace: st);
    }
  }
}

/// `null` quando il backend non è configurato: senza `spots` non c'è nulla da
/// risolvere e la sessione resta locale e completa comunque.
final sessionEnricherProvider = Provider<SessionEnricher?>((ref) {
  final SpotRepository? spots = ref.watch(spotRepositoryProvider);
  if (spots == null) return null;
  return SessionEnricher(
    db: ref.watch(kiteDbProvider),
    spots: spots,
    weather: ref.watch(weatherRepositoryProvider),
  );
});
```

`lib/main.dart` — cablare l'hook prodotto da E1.3, nel post-frame callback accanto agli altri `ref.read`:

```dart
      // Ogni sessione appena arrivata dal watch prova a darsi uno spot e uno
      // snapshot condizioni (audit 13, N45). Fire-and-forget: l'ingest ha già
      // salvato tutto il resto.
      repository.onIngested = (String sessionId) {
        unawaited(ref.read(sessionEnricherProvider)?.enrich(sessionId) ?? Future<void>.value());
      };
```

(`repository` è già in scope come variabile di `main()`; se la registrazione va fatta prima del `runApp`, spostarla dentro `_KiteAppState.initState` leggendo `ref.read(sessionRepositoryProvider)`.)

`lib/data/sync/sync_api.dart` — `RemoteSession` acquista il campo e lo serializza:

```dart
  /// Snapshot condizioni della sessione (`SessionConditions.toJson()`), o
  /// `null` se non è stato possibile catturarlo. Colonna `sessions.conditions
  /// jsonb`, prevista dalla migration core fin dall'inizio e finora mai
  /// popolata (N45).
  final Map<String, dynamic>? conditions;
```

```dart
    'conditions': conditions,
```

`lib/data/sync/sync_service.dart:276-289` — nel `RemoteSession(...)` del `_publish`:

```dart
        conditions: row.conditionsJson == null
            ? null
            : (jsonDecode(row.conditionsJson!) as Map).cast<String, dynamic>(),
```

`lib/ui/screens/session/session_detail_screen.dart` — via la nota-promessa (:272-278, si cancellano le righe del `ToleranceNote.inline` con `'Conditions logging arrives with forecast sync.'`), e il quad legge il blob:

```dart
                _ConditionsRow(
                  colors: colors,
                  gearText: gearText,
                  conditions: detail.conditions,
                ),
```

```dart
class _ConditionsRow extends StatelessWidget {
  const _ConditionsRow({required this.colors, required this.gearText, required this.conditions});

  final KiteColors colors;
  final String gearText;

  /// `null` finché nessuno snapshot è stato catturato per questa sessione —
  /// le quattro celle restano `—` (data honesty), senza più promettere che
  /// "arriverà con il forecast sync".
  final SessionConditions? conditions;

  @override
  Widget build(BuildContext context) {
    final SessionConditions? c = conditions;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              _ConditionCell(colors: colors, label: 'Wind', value: c?.windKn.toString()),
              const SizedBox(width: 18),
              _ConditionCell(colors: colors, label: 'Gust', value: c?.gustKn.toString()),
              const SizedBox(width: 18),
              _ConditionCell(colors: colors, label: 'Dir', value: c?.dirLabel),
              const SizedBox(width: 18),
              _ConditionCell(colors: colors, label: 'Air', value: c?.tempC == null ? null : '${c!.tempC}°'),
            ],
          ),
          Text(
            gearText,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontWeight: FontWeight.w400,
              fontSize: 9,
              height: 1.4,
              color: colors.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

/// Una cella WIND/GUST/DIR/AIR — [value] `null` ⇒ `—`, mai un numero inventato.
class _ConditionCell extends StatelessWidget {
  const _ConditionCell({required this.colors, required this.label, this.value});

  final KiteColors colors;
  final String label;
  final String? value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value ?? '—',
          style: TextStyle(
            fontFamily: 'IBMPlexMono',
            fontWeight: FontWeight.w600,
            fontSize: 13,
            fontFeatures: const [FontFeature.tabularFigures()],
            color: value == null ? colors.textTertiary : colors.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label.toUpperCase(),
          style: TextStyle(
            fontFamily: 'IBMPlexMono',
            fontWeight: FontWeight.w400,
            fontSize: 8,
            color: colors.textTertiary,
          ),
        ),
      ],
    );
  }
}
```

`SessionDetail` (in `lib/data/session_providers.dart`) acquista `final SessionConditions? conditions;`, decodificato da `SessionMeta.conditionsJson` con `catch (e, st) { KiteLog.warn('sessions', 'conditionsJson illeggibile per $id', error: e, stackTrace: st); }` → `null`.

Sul fronte classifica (audit 13, seconda metà): con un writer reale di `spot_id` la riga `spotId: homeSpotId` di `leaderboard_providers.dart:265-269` smette di produrre una classifica strutturalmente vuota e resta **invariata**; il fallback "passa `spotId: null`" suggerito dall'audit non serve più e non va introdotto (nasconderebbe il dato per spot appena diventa reale).

- [ ] **Step 4: Esegui e verifica che passi**

```
flutter test test/data/session_dao_test.dart test/data/spot_repository_test.dart test/data/weather_providers_test.dart test/data/session_enricher_test.dart test/ui/session_detail_test.dart test/data/sync_service_test.dart
flutter analyze && flutter test
```
Poi smoke sul DB reale, dopo aver pubblicato una sessione dal simulatore:
```
tool/db.sh psql -c "select id, spot_id, conditions is not null as has_conditions from sessions order by published_at desc limit 3;"
```

- [ ] **Step 5: Commit**

```
git add lib/domain/session_conditions.dart lib/data/session_enricher.dart lib/data/session_dao.dart lib/data/community/spot_repository.dart lib/data/community/weather_providers.dart lib/data/session_providers.dart lib/data/sync/sync_api.dart lib/data/sync/sync_service.dart lib/main.dart lib/ui/screens/session/session_detail_screen.dart test/
git commit -m "feat(session): spot risolto all'ingest e snapshot condizioni per sessione, quad WIND/GUST/DIR/AIR reale

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E1.11: Feed — refresh non distruttivo, recupero dagli errori, contatori allineati, sessioni private fuori dal feed

**Chiude:** A8, A35, A88, A34, N2, N325, C0
**Files:**
- Modify: `lib/domain/community_models.dart:27-86` (`FeedPost.copyWith`)
- Modify: `lib/data/community/feed_repository.dart:81-90` (`FeedApi.fetchFeedPage` con `currentUserId`), `:184-202` (`SupabaseFeedApi.fetchFeedPage`), `:299-324` (`FeedRepository.fetchFeed`)
- Modify: `lib/data/community/feed_providers.dart:43-48` (`blockedUserIdsProvider` tollerante), `:66-128` (`FeedPostsNotifier`: generazione, refresh non distruttivo, `patchPost`), `:156-180` (`toggleReaction`/`addFeedComment` allineano la card)
- Modify: `lib/ui/screens/feed/feed_screen.dart:62-74` (`_handleSignIn`/`_handleLoadMore`), `:91-93` (`onRefresh` con SnackBar), `:135-141` (`when` con `skipError`)
- Test: `test/data/feed_repository_test.dart` (2 casi), `test/ui/feed_test.dart` (6 casi + flag di errore sulla fake)
**Interfaces:**
- Consumes: `KiteLog.warn` (E0)
- Produces: `FeedPost.copyWith({int? sendItCount, int? commentCount})`; `FeedApi.fetchFeedPage({FeedCursor? before, required int limit, String? currentUserId})`; `FeedRepository.fetchFeed({FeedCursor? before, int limit, Set<String> blockedUserIds, String? currentUserId})`; `Future<Object?> FeedPostsNotifier.refresh()` e `Future<Object?> FeedPostsNotifier.loadMore()` (l'errore torna al chiamante invece di distruggere lo stato); `FeedPostsNotifier.patchPost(String sessionId, {int sendItDelta = 0, int commentDelta = 0})` (usato da E1.12); copy UI `'Aggiornamento non riuscito. Riprova.'`

- [ ] **Step 1: Scrivi il test che fallisce**

`test/data/feed_repository_test.dart` — aggiungere:

```dart
  test('le proprie sessioni non pubbliche non entrano nel feed (C0)', () async {
    final FakeFeedApi api = FakeFeedApi()
      ..sessions.add(_row(id: 'mia-privata', userId: 'me', visibility: 'private', startedAt: _t(3)))
      ..sessions.add(_row(id: 'mia-pubblica', userId: 'me', visibility: 'public', startedAt: _t(2)))
      ..sessions.add(_row(id: 'altrui', userId: 'marco', visibility: 'public', startedAt: _t(1)));
    final FeedRepository repo = FeedRepository(api, now: () => _now);

    final FeedPage page = await repo.fetchFeed(currentUserId: 'me');

    expect(page.posts.map((p) => p.id), ['mia-pubblica', 'altrui']);
  });

  test('signed out: nessun filtro proprietario, la RLS resta l\'unico filtro', () async {
    final FakeFeedApi api = FakeFeedApi()
      ..sessions.add(_row(id: 'altrui', userId: 'marco', visibility: 'public', startedAt: _t(1)));
    final FeedRepository repo = FeedRepository(api, now: () => _now);

    final FeedPage page = await repo.fetchFeed();

    expect(page.posts.map((p) => p.id), ['altrui']);
  });
```

(`FakeFeedApi.fetchFeedPage` acquista `String? currentUserId` e replica il filtro server: `if (currentUserId != null && row['user_id'] == currentUserId && row['visibility'] != 'public') continue;`; `_row` acquista `String visibility = 'public'`.)

`test/ui/feed_test.dart` — la fake acquista i due flag e i test nuovi:

```dart
  /// Errori di rete iniettabili (N2): prima di questo, `_FakeFeedApi` non
  /// poteva fallire su nessuna lettura, quindi nessun test copriva il
  /// recupero da un errore transitorio (audit 8/35/88).
  Object? failNextFetchFeedPage;
  Object? failNextFetchBlocked;

  @override
  Future<List<Map<String, dynamic>>> fetchFeedPage({
    FeedCursor? before,
    required int limit,
    String? currentUserId,
  }) async {
    final Object? failure = failNextFetchFeedPage;
    if (failure != null) {
      failNextFetchFeedPage = null;
      throw failure;
    }
    ...
  }

  @override
  Future<Set<String>> fetchBlockedUserIds(String userId) async {
    final Object? failure = failNextFetchBlocked;
    if (failure != null) {
      failNextFetchBlocked = null;
      throw failure;
    }
    return Set.of(blockedByMe);
  }
```

```dart
  group('FeedScreen — recupero dagli errori (N2)', () {
    testWidgets('blocked_users fallisce al primo build: il feed carica lo stesso (A8)', (tester) async {
      final _FakeFeedApi api = _FakeFeedApi()
        ..failNextFetchBlocked = Exception('network down')
        ..sessions.add(_row(id: 'p1', userId: 'marco-id', startedAt: fixedNow.subtract(const Duration(hours: 1))));

      await tester.pumpWidget(
        _wrap(const FeedScreen(), overrides: [...repoOverride(api), ..._signedInOverrides('me')]),
      );
      await tester.pumpAndSettle();

      expect(find.text('Marco Fadda'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('prima pagina fallita: pull-to-refresh recupera (A8)', (tester) async {
      final _FakeFeedApi api = _FakeFeedApi()
        ..failNextFetchFeedPage = Exception('network down')
        ..sessions.add(_row(id: 'p1', userId: 'marco-id', startedAt: fixedNow.subtract(const Duration(hours: 1))));

      await tester.pumpWidget(_wrap(const FeedScreen(), overrides: repoOverride(api)));
      await tester.pumpAndSettle();
      expect(find.text('Non è stato possibile caricare il feed.'), findsOneWidget);

      await tester.fling(find.byType(SingleChildScrollView), const Offset(0, 300), 1000);
      await tester.pumpAndSettle();

      expect(find.text('Marco Fadda'), findsOneWidget);
      expect(find.text('Non è stato possibile caricare il feed.'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('refresh fallito con lista già a schermo: la lista resta, SnackBar (A35)', (tester) async {
      final _FakeFeedApi api = _FakeFeedApi()
        ..sessions.add(_row(id: 'p1', userId: 'marco-id', startedAt: fixedNow.subtract(const Duration(hours: 1))));

      await tester.pumpWidget(_wrap(const FeedScreen(), overrides: repoOverride(api)));
      await tester.pumpAndSettle();
      expect(find.text('Marco Fadda'), findsOneWidget);

      api.failNextFetchFeedPage = Exception('network down');
      await tester.fling(find.byType(SingleChildScrollView), const Offset(0, 300), 1000);
      await tester.pumpAndSettle();

      expect(find.text('Marco Fadda'), findsOneWidget, reason: 'i post caricati non spariscono');
      expect(find.text('Aggiornamento non riuscito. Riprova.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('loadMore fallito: CARICA ALTRI resta e avvisa', (tester) async {
      final _FakeFeedApi api = _FakeFeedApi();
      for (int i = 0; i < 25; i++) {
        api.sessions.add(
          _row(id: 'p$i', userId: 'marco-id', startedAt: fixedNow.subtract(Duration(minutes: i + 1))),
        );
      }

      await tester.pumpWidget(_wrap(const FeedScreen(), overrides: repoOverride(api)));
      await tester.pumpAndSettle();

      api.failNextFetchFeedPage = Exception('network down');
      await tester.ensureVisible(find.text('Carica altri'));
      await tester.tap(find.text('Carica altri'));
      await tester.pumpAndSettle();

      expect(find.text('Carica altri'), findsOneWidget);
      expect(find.text('Aggiornamento non riuscito. Riprova.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('FeedPostsNotifier — coerenza dello stato', () {
    test('un loadMore in volo non sovrascrive un refresh già concluso (A88)', () async {
      final _SlowFeedApi api = _SlowFeedApi();
      for (int i = 0; i < 25; i++) {
        api.sessions.add(
          _row(id: 'p$i', userId: 'marco-id', startedAt: fixedNow.subtract(Duration(minutes: i + 1))),
        );
      }
      final ProviderContainer container = ProviderContainer(overrides: repoOverride(api));
      addTearDown(container.dispose);

      await container.read(feedPostsProvider.future);
      final FeedPostsNotifier notifier = container.read(feedPostsProvider.notifier);

      api.gate = Completer<void>();
      final Future<Object?> more = notifier.loadMore();
      api.sessions.insert(
        0,
        _row(id: 'nuovo', userId: 'marco-id', startedAt: fixedNow),
      );
      await notifier.refresh();
      api.gate!.complete();
      await more;

      final FeedPostsState state = container.read(feedPostsProvider).requireValue;
      expect(state.posts.first.id, 'nuovo', reason: 'il refresh non deve essere perso');
      expect(state.posts, hasLength(20), reason: 'il loadMore obsoleto non appende nulla');
    });

    test('patchPost allinea i contatori della card senza rifare la pagina (A34)', () async {
      final _FakeFeedApi api = _FakeFeedApi()
        ..sessions.add(
          _row(
            id: 'p1',
            userId: 'marco-id',
            startedAt: fixedNow.subtract(const Duration(hours: 1)),
            reactionCount: 42,
            commentCount: 7,
          ),
        );
      final ProviderContainer container = ProviderContainer(overrides: repoOverride(api));
      addTearDown(container.dispose);

      await container.read(feedPostsProvider.future);
      container.read(feedPostsProvider.notifier).patchPost('p1', sendItDelta: 1, commentDelta: 1);

      final FeedPost post = container.read(feedPostsProvider).requireValue.posts.single;
      expect(post.sendItCount, 43);
      expect(post.commentCount, 8);
    });
  });
```

più `_SlowFeedApi` (estende `_FakeFeedApi` e attende `gate?.future` dentro `fetchFeedPage` prima di rispondere) e, in `_handleSignIn`, il test anti-doppia-fetch:

```dart
    testWidgets('login dal feed vuoto: una sola fetch della prima pagina (N325)', (tester) async {
      final _FakeFeedApi api = _FakeFeedApi();
      await tester.pumpWidget(
        _wrap(const FeedScreen(), overrides: [...repoOverride(api), ..._signedInOverrides('me')]),
      );
      await tester.pumpAndSettle();

      expect(api.feedPageCalls, 1);
    });
```

(`_FakeFeedApi` conta le chiamate in `int feedPageCalls = 0;`.)

- [ ] **Step 2: Esegui e verifica che fallisca**

```
flutter test test/data/feed_repository_test.dart test/ui/feed_test.dart
```
Atteso: `No named parameter with the name 'currentUserId'`, `The method 'patchPost' isn't defined for the type 'FeedPostsNotifier'`, `A value of type 'Future<void>' can't be returned` su `loadMore`, e i widget test in rosso su `find.text('Aggiornamento non riuscito. Riprova.')` (0 widget) e su `find.text('Marco Fadda')` sparito dopo il refresh fallito.

- [ ] **Step 3: Implementazione minima**

`lib/domain/community_models.dart` — dentro `FeedPost`, dopo `foilTimeLabel`:

```dart
  /// Copia con i soli contatori sociali cambiati — l'unica cosa che una
  /// mutazione (SEND IT, nuovo commento) può muovere su un post già in lista.
  /// Serve a `FeedPostsNotifier.patchPost` per allineare la card senza
  /// buttare via le pagine caricate (audit 34).
  FeedPost copyWith({int? sendItCount, int? commentCount}) => FeedPost(
    id: id,
    authorId: authorId,
    authorName: authorName,
    sport: sport,
    spotName: spotName,
    timeAgoLabel: timeAgoLabel,
    isSpotRecord: isSpotRecord,
    sendItCount: sendItCount ?? this.sendItCount,
    commentCount: commentCount ?? this.commentCount,
    heightM: heightM,
    airtimeS: airtimeS,
    foilTimeS: foilTimeS,
    topSpeedKt: topSpeedKt,
    pumpPerMin: pumpPerMin,
    jumpsCount: jumpsCount,
    ridingTimeLabel: ridingTimeLabel,
    captionIt: captionIt,
  );
```

`lib/data/community/feed_repository.dart` — contratto e query:

```dart
  /// One page of the feed, newest session first (`started_at desc, id desc`).
  /// RLS resta il filtro di *visibilità verso gli altri*; [currentUserId], se
  /// passato, aggiunge l'unica cosa che la RLS non può sapere: che le **mie**
  /// sessioni private/followers non appartengono a uno stream sociale
  /// (`sessions_select_own` restituisce ogni riga mia, C0).
  Future<List<Map<String, dynamic>>> fetchFeedPage({
    FeedCursor? before,
    required int limit,
    String? currentUserId,
  });
```

```dart
  @override
  Future<List<Map<String, dynamic>>> fetchFeedPage({
    FeedCursor? before,
    required int limit,
    String? currentUserId,
  }) async {
    var query = _client.from('sessions').select(_kFeedSelect);
    if (currentUserId != null) {
      // "pubblica, oppure di un altro" — le mie righe private/followers
      // restano fuori dal feed; quelle altrui sono già state filtrate dalla
      // RLS prima di arrivare qui.
      query = query.or('visibility.eq.public,user_id.neq.$currentUserId');
    }
    if (before != null) {
      final String ts = before.startedAt.toUtc().toIso8601String();
      final String id = before.id;
      query = query.or('started_at.lt.$ts,and(started_at.eq.$ts,id.lt.$id)');
    }
    final List<Map<String, dynamic>> rows = await query
        .order('started_at', ascending: false)
        .order('id', ascending: false)
        .limit(limit);
    return rows;
  }
```

```dart
  Future<FeedPage> fetchFeed({
    FeedCursor? before,
    int limit = pageSize,
    Set<String> blockedUserIds = const {},
    String? currentUserId,
  }) async {
    final List<Map<String, dynamic>> rows = await _api.fetchFeedPage(
      before: before,
      limit: limit + 1,
      currentUserId: currentUserId,
    );
    final bool hasMore = rows.length > limit;
    final List<Map<String, dynamic>> pageRows = hasMore ? rows.sublist(0, limit) : rows;
    final DateTime now = _now();
    final List<FeedPost> posts = [
      for (final Map<String, dynamic> row in pageRows)
        if (!blockedUserIds.contains(row['user_id'] as String) && !_isOwnNonPublic(row, currentUserId))
          _parsePost(row, now),
    ];
    ...
  }

  /// Cintura lato client sul filtro di [SupabaseFeedApi.fetchFeedPage]: se un
  /// giorno la `or(...)` venisse persa in un refactor, una sessione privata
  /// non ricomparirebbe comunque nel feed (C0).
  static bool _isOwnNonPublic(Map<String, dynamic> row, String? currentUserId) {
    if (currentUserId == null) return false;
    return row['user_id'] == currentUserId && row['visibility'] != 'public';
  }
```

`lib/data/community/feed_providers.dart:43-48`:

```dart
/// Blocked-user ids del signed-in user, in cache fra le pagine. Un errore qui
/// **non** deve rendere irrecuperabile il feed (audit 8): senza la lista si
/// mostrano tutti i post (la RLS lato server filtra comunque i bloccati) e si
/// logga, invece di far fallire il `build` del notifier che la attende.
final blockedUserIdsProvider = FutureProvider<Set<String>>((ref) async {
  final FeedRepository? repo = ref.watch(feedRepositoryProvider);
  final String? userId = ref.watch(authUserProvider).valueOrNull?.id;
  if (repo == null || userId == null) return const {};
  try {
    return await repo.fetchBlockedUserIds(userId);
  } catch (e, st) {
    KiteLog.warn('feed', 'lista bloccati non caricata', error: e, stackTrace: st);
    return const {};
  }
});
```

`FeedPostsNotifier` (:66-128) per intero:

```dart
class FeedPostsNotifier extends AsyncNotifier<FeedPostsState> {
  FeedCursor? _cursor;

  /// Re-entrancy guard per [loadMore].
  bool _loadingMore = false;

  /// Incrementata da ogni [build] e da ogni [refresh]: un [loadMore] partito
  /// prima e atterrato dopo confronta la generazione catturata e si arrende
  /// invece di riscrivere la pagina 1 vecchia sopra il refresh appena
  /// concluso (audit 88).
  int _generation = 0;

  @override
  Future<FeedPostsState> build() async {
    _generation++;
    // Re-run su sign-in/out e quando la lista bloccati cambia.
    final String? userId = ref.watch(authUserProvider).valueOrNull?.id;
    final FeedRepository? repo = ref.watch(feedRepositoryProvider);
    if (repo == null) {
      _cursor = null;
      return FeedPostsState.empty;
    }
    final Set<String> blocked = await ref.watch(blockedUserIdsProvider.future);
    final FeedPage page = await repo.fetchFeed(
      limit: _kFeedPageSize,
      blockedUserIds: blocked,
      currentUserId: userId,
    );
    _cursor = page.nextCursor;
    return FeedPostsState(posts: page.posts, hasMore: page.hasMore);
  }

  /// Pull-to-refresh. Non distrugge nulla: durante la richiesta lo stato resta
  /// `AsyncLoading` **con** il valore precedente, e se fallisce si torna al
  /// valore precedente restituendo l'errore al chiamante, che lo mostra come
  /// SnackBar (audit 35). Ritorna `null` quando è andata bene.
  Future<Object?> refresh() async {
    _generation++;
    final int generation = _generation;
    final FeedPostsState? previous = state.valueOrNull;
    state = const AsyncValue<FeedPostsState>.loading().copyWithPrevious(state);
    // La lista bloccati è in cache e non si invalida da sola: senza questo un
    // suo errore restava valido per sempre e ogni refresh riproponeva lo
    // stesso stato rotto (audit 8).
    ref.invalidate(blockedUserIdsProvider);
    try {
      final FeedRepository? repo = ref.read(feedRepositoryProvider);
      if (repo == null) {
        state = const AsyncValue.data(FeedPostsState.empty);
        return null;
      }
      final String? userId = ref.read(authUserProvider).valueOrNull?.id;
      final Set<String> blocked = await ref.read(blockedUserIdsProvider.future);
      final FeedPage page = await repo.fetchFeed(
        limit: _kFeedPageSize,
        blockedUserIds: blocked,
        currentUserId: userId,
      );
      if (generation != _generation) return null;
      // Il cursore si sposta solo a refresh riuscito.
      _cursor = page.nextCursor;
      state = AsyncData<FeedPostsState>(FeedPostsState(posts: page.posts, hasMore: page.hasMore));
      return null;
    } catch (e, st) {
      KiteLog.warn('feed', 'refresh fallito', error: e, stackTrace: st);
      if (generation == _generation) {
        state = previous == null
            ? AsyncValue<FeedPostsState>.error(e, st)
            : AsyncData<FeedPostsState>(previous);
      }
      return e;
    }
  }

  /// Appende la pagina successiva. `null` quando è andata bene o quando non
  /// c'era nulla da fare.
  Future<Object?> loadMore() async {
    final FeedPostsState? current = state.valueOrNull;
    if (_loadingMore || current == null || !current.hasMore) return null;
    final FeedRepository? repo = ref.read(feedRepositoryProvider);
    if (repo == null) return null;
    final int generation = _generation;
    _loadingMore = true;
    try {
      final String? userId = ref.read(authUserProvider).valueOrNull?.id;
      final Set<String> blocked = await ref.read(blockedUserIdsProvider.future);
      final FeedPage page = await repo.fetchFeed(
        before: _cursor,
        limit: _kFeedPageSize,
        blockedUserIds: blocked,
        currentUserId: userId,
      );
      // Un refresh (o un rebuild) concluso nel frattempo ha già riscritto lo
      // stato e il cursore: questa pagina è di un'altra epoca, si scarta.
      if (generation != _generation) return null;
      _cursor = page.nextCursor ?? _cursor;
      final FeedPostsState now = state.valueOrNull ?? current;
      state = AsyncData<FeedPostsState>(
        FeedPostsState(posts: [...now.posts, ...page.posts], hasMore: page.hasMore),
      );
      return null;
    } catch (e, st) {
      KiteLog.warn('feed', 'loadMore fallito', error: e, stackTrace: st);
      return e;
    } finally {
      _loadingMore = false;
    }
  }

  /// Allinea i contatori di **una** card senza rifare alcuna richiesta e senza
  /// perdere le pagine caricate: `ref.invalidate(feedPostsProvider)` le
  /// butterebbe via. No-op se il post non è (più) in lista (audit 34).
  void patchPost(String sessionId, {int sendItDelta = 0, int commentDelta = 0}) {
    final FeedPostsState? current = state.valueOrNull;
    if (current == null || (sendItDelta == 0 && commentDelta == 0)) return;
    var found = false;
    final List<FeedPost> posts = [
      for (final FeedPost p in current.posts)
        if (p.id != sessionId)
          p
        else ...[
          () {
            found = true;
            return p.copyWith(
              sendItCount: (p.sendItCount + sendItDelta).clamp(0, 1 << 30),
              commentCount: (p.commentCount + commentDelta).clamp(0, 1 << 30),
            );
          }(),
        ],
    ];
    if (!found) return;
    state = AsyncData<FeedPostsState>(FeedPostsState(posts: posts, hasMore: current.hasMore));
  }
}
```

`toggleReaction`/`addFeedComment` (:156-180) allineano anche la card della lista:

```dart
  await repo.toggleReaction(sessionId: sessionId, userId: userId, currentlyReacted: currentlyReacted);
  ref.read(feedPostsProvider.notifier).patchPost(sessionId, sendItDelta: currentlyReacted ? -1 : 1);
  ref.invalidate(feedPostProvider(sessionId));
```

```dart
  await repo.addComment(sessionId: sessionId, userId: userId, rawBody: body);
  ref.read(feedPostsProvider.notifier).patchPost(sessionId, commentDelta: 1);
  ref.invalidate(postCommentsProvider(sessionId));
  ref.invalidate(feedPostProvider(sessionId));
```

`lib/ui/screens/feed/feed_screen.dart`:

```dart
const String _kRefreshErrorText = 'Aggiornamento non riuscito. Riprova.';
```

```dart
  Future<void> _handleSignIn() async {
    // Nessuna `refresh()` esplicita: `FeedPostsNotifier.build` osserva già
    // `authUserProvider` e riparte da sola al login. Chiamarle entrambe
    // faceva due fetch concorrenti della prima pagina (N325).
    await ensureSignedIn(context, ref);
  }

  Future<void> _handleRefresh() async {
    final Object? error = await ref.read(feedPostsProvider.notifier).refresh();
    if (error != null && mounted) _showToast(_kRefreshErrorText);
  }

  Future<void> _handleLoadMore() async {
    setState(() => _loadingMoreTap = true);
    try {
      final Object? error = await ref.read(feedPostsProvider.notifier).loadMore();
      if (error != null && mounted) _showToast(_kRefreshErrorText);
    } finally {
      if (mounted) setState(() => _loadingMoreTap = false);
    }
  }

  void _showToast(String text) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(text, style: KiteText.note(color: context.kiteColors.textPrimary)),
          backgroundColor: context.kiteColors.bgRaised,
        ),
      );
  }
```

```dart
          onRefresh: _handleRefresh,
```

```dart
                  feedAsync.when(
                    // Con `copyWithPrevious` in `refresh()` questi due tengono
                    // i post a schermo mentre la richiesta è in volo e anche
                    // se fallisce: l'errore lo racconta la SnackBar, non uno
                    // schermo svuotato (audit 35).
                    skipLoadingOnRefresh: true,
                    skipError: feedAsync.hasValue,
                    loading: () => Padding(
```

- [ ] **Step 4: Esegui e verifica che passi**

```
flutter test test/data/feed_repository_test.dart test/ui/feed_test.dart
flutter analyze && flutter test
```
Smoke sul DB reale (deve restituire 0 righe proprie non pubbliche una volta loggati nell'app):
```
tool/db.sh psql -c "select visibility, count(*) from sessions group by visibility;"
```

- [ ] **Step 5: Commit**

```
git add lib/domain/community_models.dart lib/data/community/feed_repository.dart lib/data/community/feed_providers.dart lib/ui/screens/feed/feed_screen.dart test/data/feed_repository_test.dart test/ui/feed_test.dart
git commit -m "fix(feed): refresh non distruttivo con recupero dagli errori, loadMore senza corsa, contatori allineati, sessioni private fuori dal feed

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E1.12: Post aperto — realtime testabile e in-place, `invalidate` sicure, blocco coerente

**Chiude:** A33, N11, N297, N258, N121
**Files:**
- Create: `lib/data/community/post_realtime.dart`, `test/data/post_realtime_test.dart`
- Modify: `lib/data/community/feed_providers.dart:134-149` (`feedPostProvider` come notifier + `postCommentsProvider`), `:151-180` (`toggleReaction`/`addFeedComment` su `ProviderContainer`), `:200-204` (`blockUserAndRefreshFeed`), `:206-254` (`subscribePostRealtime` riscritta sul seam)
- Modify: `lib/data/community/feed_repository.dart:70-75` (`PostDetail.copyWith`)
- Modify: `lib/data/community/profile_repository.dart:210-218` (`follow` mappa 42501), `:120-135` (doc del contratto)
- Modify: `lib/ui/screens/feed/post_detail_screen.dart:68-124` (container catturato una volta, `catch` generico sul commento), `:255-268` (invalidate via container)
- Modify: `lib/ui/foundation/widgets/mini_profile_sheet.dart:100-116` (messaggio dedicato per il blocco), `:204-230` (FOLLOW disabilitato per un utente bloccato)
- Test: `test/ui/feed_test.dart` (4 casi), `test/data/profile_repository_test.dart` (1 caso)
**Interfaces:**
- Consumes: `FeedPostsNotifier.patchPost(String, {int sendItDelta, int commentDelta})` (E1.11); `blockedUserIdsProvider` tollerante (E1.11); `KiteLog.warn` (E0)
- Produces: `enum PostRealtimeTable { comments, reactions }`; `enum PostRealtimeChange { insert, update, delete }`; `class PostRealtimeEvent { const PostRealtimeEvent({required PostRealtimeTable table, required PostRealtimeChange change, String? userId}); }`; `abstract interface class PostRealtimeApi { VoidCallback subscribe({required String sessionId, required void Function(PostRealtimeEvent event) onEvent}); }` + `SupabasePostRealtimeApi` + `postRealtimeApiProvider`; `PostDetail.copyWith({FeedPost? post, bool? reacted})`; `feedPostProvider` = `AsyncNotifierProvider.family<PostDetailNotifier, PostDetail?, String>` con `patch({int sendItDelta = 0, int commentDelta = 0, bool? reacted})` e `Future<void> reload()`; `Future<void> toggleReaction(ProviderContainer container, String sessionId, {required bool currentlyReacted})`; `Future<void> addFeedComment(ProviderContainer container, String sessionId, String body)`; `VoidCallback subscribePostRealtime(ProviderContainer container, String sessionId, {String? currentUserId, Duration commentDebounce = const Duration(milliseconds: 500)})`; `class ProfileBlockedException implements Exception`

- [ ] **Step 1: Scrivi il test che fallisce**

`test/data/post_realtime_test.dart` (nuovo):

```dart
import 'dart:async';

import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/community/feed_providers.dart';
import 'package:kite/data/community/feed_repository.dart';
import 'package:kite/data/community/post_realtime.dart';

import '../fixtures/fake_feed_api.dart';

/// Fake seam realtime: memorizza la callback e la lascia invocare a mano.
class _FakeRealtimeApi implements PostRealtimeApi {
  void Function(PostRealtimeEvent)? emit;
  int subscribeCount = 0;
  int unsubscribeCount = 0;

  @override
  VoidCallback subscribe({
    required String sessionId,
    required void Function(PostRealtimeEvent event) onEvent,
  }) {
    subscribeCount++;
    emit = onEvent;
    return () => unsubscribeCount++;
  }
}

void main() {
  late FakeFeedApi api;
  late _FakeRealtimeApi realtime;
  late ProviderContainer container;

  setUp(() async {
    api = FakeFeedApi()..sessions.add(fakeFeedRow(id: 'p1', userId: 'marco', reactionCount: 42, commentCount: 7));
    realtime = _FakeRealtimeApi();
    container = ProviderContainer(
      overrides: [
        feedRepositoryProvider.overrideWithValue(FeedRepository(api)),
        postRealtimeApiProvider.overrideWithValue(realtime),
      ],
    );
    addTearDown(container.dispose);
    await container.read(feedPostProvider('p1').future);
  });

  test('INSERT su reactions da un altro rider incrementa il conteggio senza rete (N258)', () async {
    final VoidCallback stop = subscribePostRealtime(container, 'p1', currentUserId: 'me');
    addTearDown(stop);
    final int callsBefore = api.fetchSessionCalls;

    realtime.emit!(
      const PostRealtimeEvent(
        table: PostRealtimeTable.reactions,
        change: PostRealtimeChange.insert,
        userId: 'sofia',
      ),
    );

    expect(container.read(feedPostProvider('p1')).requireValue!.post.sendItCount, 43);
    expect(api.fetchSessionCalls, callsBefore, reason: 'nessun rifetch del post');
  });

  test('l\'eco della mia stessa reazione non viene contata due volte', () async {
    final VoidCallback stop = subscribePostRealtime(container, 'p1', currentUserId: 'me');
    addTearDown(stop);

    realtime.emit!(
      const PostRealtimeEvent(
        table: PostRealtimeTable.reactions,
        change: PostRealtimeChange.insert,
        userId: 'me',
      ),
    );

    expect(container.read(feedPostProvider('p1')).requireValue!.post.sendItCount, 42);
  });

  test('raffica di commenti: una sola rilettura della lista dopo il debounce (N258)', () async {
    final VoidCallback stop = subscribePostRealtime(
      container,
      'p1',
      currentUserId: 'me',
      commentDebounce: const Duration(milliseconds: 50),
    );
    addTearDown(stop);
    await container.read(postCommentsProvider('p1').future);
    final int before = api.fetchCommentsCalls;

    for (int i = 0; i < 10; i++) {
      realtime.emit!(
        const PostRealtimeEvent(
          table: PostRealtimeTable.comments,
          change: PostRealtimeChange.insert,
          userId: 'sofia',
        ),
      );
    }
    await Future<void>.delayed(const Duration(milliseconds: 120));
    await container.read(postCommentsProvider('p1').future);

    expect(api.fetchCommentsCalls - before, 1);
    expect(container.read(feedPostProvider('p1')).requireValue!.post.commentCount, 17);
  });

  test('un evento dopo l\'unsubscribe non tocca più nulla e non lancia (A33)', () async {
    final VoidCallback stop = subscribePostRealtime(container, 'p1', currentUserId: 'me');
    stop();
    expect(realtime.unsubscribeCount, 1);

    realtime.emit!(
      const PostRealtimeEvent(
        table: PostRealtimeTable.reactions,
        change: PostRealtimeChange.insert,
        userId: 'sofia',
      ),
    );

    expect(container.read(feedPostProvider('p1')).requireValue!.post.sendItCount, 42);
  });
}
```

(Questo test richiede una fixture condivisa `test/fixtures/fake_feed_api.dart` con `FakeFeedApi`/`fakeFeedRow`: estrarla dalla `_FakeFeedApi` privata di `test/ui/feed_test.dart` — con i contatori `fetchSessionCalls`/`fetchCommentsCalls`/`feedPageCalls` e i flag `failNext*` introdotti in E1.11 — e far importare la fixture a entrambi i file, come già fa `test/fixtures/fake_sync_api.dart` di E1.4.)

`test/ui/feed_test.dart` — aggiungere:

```dart
    testWidgets('uscire dal post durante un SEND IT lento non lascia eccezioni (N297)', (tester) async {
      final _SlowFeedApi api = _SlowFeedApi()
        ..sessions.add(_row(id: 'p1', userId: 'marco-id', startedAt: fixedNow, reactionCount: 42));

      await tester.pumpWidget(
        _wrapWithRouter(
          home: const PostDetailScreen(postId: 'p1'),
          overrides: [...repoOverride(api), ..._signedInOverrides('me')],
        ),
      );
      await tester.pumpAndSettle();

      api.gate = Completer<void>();
      await tester.tap(find.textContaining('send it'));
      await tester.pump();
      // Il rider torna indietro mentre la scrittura è ancora in volo.
      await tester.pumpWidget(_wrap(const SizedBox.shrink()));
      await tester.pump();
      api.gate!.complete();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    testWidgets('commento fallito per rete: toast, nessuna eccezione non gestita (N297)', (tester) async {
      final _FakeFeedApi api = _FakeFeedApi()
        ..sessions.add(_row(id: 'p1', userId: 'marco-id', startedAt: fixedNow))
        ..throwOnComment = true;

      await tester.pumpWidget(
        _wrapWithRouter(
          home: const PostDetailScreen(postId: 'p1'),
          overrides: [...repoOverride(api), ..._signedInOverrides('me')],
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).last, 'bella sessione');
      await tester.tap(find.text('SEND'));
      await tester.pumpAndSettle();

      expect(find.text('Commento non inviato. Riprova.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('bloccare dal mini profilo aggiorna il bottone e ne impedisce il ri-follow (N121)', (tester) async {
      final _FakeProfileApi profileApi = _FakeProfileApi()
        ..profiles['marco-id'] = {
          'id': 'marco-id',
          'username': 'marco',
          'display_name': 'Marco Fadda',
          'avatar_url': null,
        };
      final _FakeFeedApi feedApi = _FakeFeedApi();
      profileApi.onBlockRecorded = (_, String blockedId) => feedApi.blockedByMe.add(blockedId);

      await tester.pumpWidget(
        _wrapWithRouter(
          home: const _MiniProfileHarness(userId: 'marco-id'),
          overrides: [
            ...repoOverride(feedApi),
            ..._signedInOverrides('me'),
            profileRepositoryProvider.overrideWithValue(ProfileRepository(profileApi)),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('apri'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Altro'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Blocca'));
      await tester.pumpAndSettle();

      expect(find.text('FOLLOW'), findsNothing);
      expect(find.text('UTENTE BLOCCATO'), findsOneWidget);
    });
```

(`_MiniProfileHarness` è un `ConsumerWidget` minimo con un bottone `apri` che chiama `showMiniProfileSheet`; `_FakeFeedApi.throwOnComment` fa lanciare `addComment` con un `Exception` generico, distinto dal caso moderazione già coperto.)

`test/data/profile_repository_test.dart` — aggiungere:

```dart
  test('follow verso un utente bloccato: 42501 diventa ProfileBlockedException (N121)', () async {
    final _RlsDenyingProfileApi api = _RlsDenyingProfileApi();
    final ProfileRepository repo = ProfileRepository(api);

    await expectLater(
      repo.follow(followerId: 'me', followeeId: 'marco'),
      throwsA(isA<ProfileBlockedException>()),
    );
  });
```

con una fake che lancia `PostgrestException(message: 'new row violates row-level security policy', code: '42501')`.

- [ ] **Step 2: Esegui e verifica che fallisca**

```
flutter test test/data/post_realtime_test.dart test/ui/feed_test.dart test/data/profile_repository_test.dart
```
Atteso: `Target of URI doesn't exist: package:kite/data/community/post_realtime.dart`; `The argument type 'ProviderContainer' can't be assigned to the parameter type 'WidgetRef'`; `The property 'notifier' can't be accessed on 'FutureProvider<PostDetail?>'`; `Undefined name 'ProfileBlockedException'`.

- [ ] **Step 3: Implementazione minima**

`lib/data/community/post_realtime.dart` (nuovo):

```dart
/// Seam realtime del post aperto. Prima di questo file la sottoscrizione
/// viveva dentro `feed_providers.dart` con un `SupabaseClient` letto
/// direttamente: in tutta la suite quel client è `null`, quindi il canale, i
/// filtri e la callback non venivano mai eseguiti da un test (N11) e il bug
/// del `WidgetRef` disposto (audit 33) non aveva copertura.
///
/// L'evento porta con sé il minimo che serve a decidere in loco — tabella,
/// tipo di cambiamento e, quando Postgres lo espone, l'autore — così un
/// INSERT su `reactions` costa zero richieste invece di due (N258).
library;

import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../remote/supabase_providers.dart';

enum PostRealtimeTable { comments, reactions }

enum PostRealtimeChange { insert, update, delete }

class PostRealtimeEvent {
  const PostRealtimeEvent({required this.table, required this.change, this.userId});

  final PostRealtimeTable table;
  final PostRealtimeChange change;

  /// `null` sui DELETE: senza `REPLICA IDENTITY FULL` Postgres manda solo la
  /// chiave primaria. Chi consuma non deve mai *dipendere* da questo campo,
  /// solo usarlo per riconoscere la propria eco.
  final String? userId;
}

abstract interface class PostRealtimeApi {
  /// Sottoscrive `comments` e `reactions` filtrate su [sessionId]; il
  /// callback restituito chiude il canale.
  VoidCallback subscribe({
    required String sessionId,
    required void Function(PostRealtimeEvent event) onEvent,
  });
}

class SupabasePostRealtimeApi implements PostRealtimeApi {
  SupabasePostRealtimeApi(this._client);

  final SupabaseClient _client;

  @override
  VoidCallback subscribe({
    required String sessionId,
    required void Function(PostRealtimeEvent event) onEvent,
  }) {
    void forward(PostRealtimeTable table, PostgresChangePayload payload) {
      final Map<String, dynamic> record = payload.eventType == PostgresChangeEvent.delete
          ? payload.oldRecord
          : payload.newRecord;
      onEvent(
        PostRealtimeEvent(
          table: table,
          change: switch (payload.eventType) {
            PostgresChangeEvent.insert => PostRealtimeChange.insert,
            PostgresChangeEvent.delete => PostRealtimeChange.delete,
            _ => PostRealtimeChange.update,
          },
          userId: record['user_id'] as String?,
        ),
      );
    }

    PostgresChangeFilter filter() => PostgresChangeFilter(
      type: PostgresChangeFilterType.eq,
      column: 'session_id',
      value: sessionId,
    );

    final RealtimeChannel channel = _client
        .channel('post-$sessionId')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'comments',
          filter: filter(),
          callback: (payload) => forward(PostRealtimeTable.comments, payload),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'reactions',
          filter: filter(),
          callback: (payload) => forward(PostRealtimeTable.reactions, payload),
        )
        .subscribe();

    return () {
      _client.removeChannel(channel).ignore();
    };
  }
}

/// `null` quando il backend non è configurato (offline, e ogni widget test che
/// non lo overrida): chi sottoscrive riceve un no-op, senza dover sapere se il
/// realtime sia possibile.
final postRealtimeApiProvider = Provider<PostRealtimeApi?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  return client == null ? null : SupabasePostRealtimeApi(client);
});
```

`lib/data/community/feed_repository.dart:70-75`:

```dart
class PostDetail {
  const PostDetail({required this.post, required this.reacted});

  final FeedPost post;
  final bool reacted;

  PostDetail copyWith({FeedPost? post, bool? reacted}) =>
      PostDetail(post: post ?? this.post, reacted: reacted ?? this.reacted);
}
```

`lib/data/community/feed_providers.dart:134-149` — il post aperto diventa un notifier, così lo stato si può correggere in loco invece di rifetcharlo:

```dart
/// Post singolo (5.2) + se il signed-in user ha già reagito. `null` = assente o
/// nascosto dalla RLS. Notifier (non più `FutureProvider`) perché il realtime e
/// le mutazioni locali devono poter **correggere** il conteggio senza rileggere
/// la riga con i suoi 5 embed a ogni evento (N258).
class PostDetailNotifier extends FamilyAsyncNotifier<PostDetail?, String> {
  @override
  Future<PostDetail?> build(String sessionId) async {
    final FeedRepository? repo = ref.watch(feedRepositoryProvider);
    if (repo == null) return null;
    final String? userId = ref.watch(authUserProvider).valueOrNull?.id;
    return repo.fetchPost(sessionId, currentUserId: userId);
  }

  /// Rilettura completa — usata solo quando davvero serve (ricomparsa dopo un
  /// errore, cambio di visibilità).
  Future<void> reload() async {
    state = await AsyncValue.guard(() => build(arg));
  }

  /// Correzione in loco. No-op finché il post non è caricato: non si inventa
  /// un `PostDetail` a partire da un delta.
  void patch({int sendItDelta = 0, int commentDelta = 0, bool? reacted}) {
    final PostDetail? current = state.valueOrNull;
    if (current == null) return;
    if (sendItDelta == 0 && commentDelta == 0 && reacted == null) return;
    state = AsyncData<PostDetail?>(
      current.copyWith(
        post: current.post.copyWith(
          sendItCount: (current.post.sendItCount + sendItDelta).clamp(0, 1 << 30),
          commentCount: (current.post.commentCount + commentDelta).clamp(0, 1 << 30),
        ),
        reacted: reacted,
      ),
    );
  }
}

final feedPostProvider = AsyncNotifierProvider.family<PostDetailNotifier, PostDetail?, String>(
  PostDetailNotifier.new,
);
```

`toggleReaction`/`addFeedComment` (:151-180) — `ProviderContainer`, non `WidgetRef`:

```dart
/// Alterna la reazione e allinea **entrambe** le viste (post aperto e card in
/// lista) senza rileggere nulla.
///
/// Prende un [ProviderContainer], non un `WidgetRef`: `WidgetRef.invalidate`
/// dopo un `await` lancia `StateError` se nel frattempo il widget è stato
/// smontato — inghiottito nel caso reazione (che quindi restava non
/// aggiornata) e non gestito nel caso commento (N297). Il container vive
/// quanto la `ProviderScope`, non quanto lo schermo.
Future<void> toggleReaction(
  ProviderContainer container,
  String sessionId, {
  required bool currentlyReacted,
}) async {
  final FeedRepository? repo = container.read(feedRepositoryProvider);
  final String? userId = container.read(authRepositoryProvider)?.currentUser?.id;
  if (repo == null || userId == null) return;
  await repo.toggleReaction(sessionId: sessionId, userId: userId, currentlyReacted: currentlyReacted);
  final int delta = currentlyReacted ? -1 : 1;
  container.read(feedPostProvider(sessionId).notifier).patch(sendItDelta: delta, reacted: !currentlyReacted);
  container.read(feedPostsProvider.notifier).patchPost(sessionId, sendItDelta: delta);
}

Future<void> addFeedComment(ProviderContainer container, String sessionId, String body) async {
  final FeedRepository? repo = container.read(feedRepositoryProvider);
  final String? userId = container.read(authRepositoryProvider)?.currentUser?.id;
  if (repo == null || userId == null) return;
  await repo.addComment(sessionId: sessionId, userId: userId, rawBody: body);
  container.read(feedPostProvider(sessionId).notifier).patch(commentDelta: 1);
  container.read(feedPostsProvider.notifier).patchPost(sessionId, commentDelta: 1);
  container.invalidate(postCommentsProvider(sessionId));
}
```

`blockUserAndRefreshFeed` (:200-204) — il trigger di `integrity_hardening.sql` recide le follow in entrambe le direzioni, quindi anche il mini profilo e i contatori sono stantii (N121):

```dart
Future<void> blockUserAndRefreshFeed(WidgetRef ref, String targetUserId) async {
  await blockAction(ref, targetUserId);
  ref.invalidate(blockedUserIdsProvider);
  ref.invalidate(feedPostsProvider);
  // Il blocco cancella le follow nei due sensi (trigger
  // `integrity_hardening.sql`): senza queste, il mini profilo restava su
  // FOLLOWING e i contatori sui numeri di prima.
  ref.invalidate(miniProfileProvider(targetUserId));
  ref.invalidate(profileCountsProvider(targetUserId));
  final String? me = ref.read(authRepositoryProvider)?.currentUser?.id;
  if (me != null) {
    ref.invalidate(miniProfileProvider(me));
    ref.invalidate(profileCountsProvider(me));
  }
}
```

(l'import di `profile_repository.dart` passa da `show blockAction` a `show blockAction, miniProfileProvider, profileCountsProvider`.)

`subscribePostRealtime` (:206-254) riscritta:

```dart
/// Realtime del solo post aperto. Da chiamare una volta in `initState`,
/// invocando il callback restituito da `dispose`.
///
/// Tre cose che prima non faceva:
/// - non usa più il `WidgetRef` dello `State`: un evento in arrivo mentre il
///   `phx_leave` è ancora in volo invocava `ref.invalidate` su un ref
///   disposto e lanciava `StateError` dentro l'handler del websocket
///   (audit 33). Ora c'è un flag `disposed` **e** un `ProviderContainer`;
/// - usa il payload: un INSERT/DELETE su `reactions` muove il contatore in
///   loco, zero richieste, invece di rileggere post + lista commenti (N258);
/// - i commenti coalescono: una raffica produce una sola rilettura della
///   lista dopo [commentDebounce].
VoidCallback subscribePostRealtime(
  ProviderContainer container,
  String sessionId, {
  String? currentUserId,
  Duration commentDebounce = const Duration(milliseconds: 500),
}) {
  final PostRealtimeApi? api = container.read(postRealtimeApiProvider);
  if (api == null) return () {};

  var disposed = false;
  Timer? commentTimer;

  void onEvent(PostRealtimeEvent event) {
    if (disposed) return;
    // La mia stessa mutazione ha già aggiornato lo stato localmente
    // (`toggleReaction`/`addFeedComment`): contarla di nuovo raddoppierebbe.
    if (event.userId != null && event.userId == currentUserId) return;
    switch (event.table) {
      case PostRealtimeTable.reactions:
        final int delta = switch (event.change) {
          PostRealtimeChange.insert => 1,
          PostRealtimeChange.delete => -1,
          PostRealtimeChange.update => 0,
        };
        if (delta == 0) return;
        container.read(feedPostProvider(sessionId).notifier).patch(sendItDelta: delta);
        container.read(feedPostsProvider.notifier).patchPost(sessionId, sendItDelta: delta);
      case PostRealtimeTable.comments:
        final int delta = switch (event.change) {
          PostRealtimeChange.insert => 1,
          PostRealtimeChange.delete => -1,
          PostRealtimeChange.update => 0,
        };
        if (delta != 0) {
          container.read(feedPostProvider(sessionId).notifier).patch(commentDelta: delta);
          container.read(feedPostsProvider.notifier).patchPost(sessionId, commentDelta: delta);
        }
        // Il testo del commento nuovo (e il suo autore) richiedono comunque
        // una lettura: una sola, dopo il debounce.
        commentTimer?.cancel();
        commentTimer = Timer(commentDebounce, () {
          if (disposed) return;
          container.invalidate(postCommentsProvider(sessionId));
        });
    }
  }

  final VoidCallback unsubscribe = api.subscribe(sessionId: sessionId, onEvent: onEvent);

  return () {
    disposed = true;
    commentTimer?.cancel();
    unsubscribe();
  };
}
```

`lib/ui/screens/feed/post_detail_screen.dart:68-124`:

```dart
class _PostDetailScreenState extends ConsumerState<PostDetailScreen> {
  final TextEditingController _composerController = TextEditingController();
  late final ProviderContainer _container;
  VoidCallback? _unsubscribeRealtime;
  bool _sending = false;
  bool _reacting = false;

  @override
  void initState() {
    super.initState();
    // Catturato una volta sola: sopravvive allo smontaggio di questo widget,
    // quindi le `invalidate`/`patch` che atterrano dopo un `await` non
    // lanciano più (audit 33, N297). `listen: false` è obbligatorio in
    // initState.
    _container = ProviderScope.containerOf(context, listen: false);
    _unsubscribeRealtime = subscribePostRealtime(
      _container,
      widget.postId,
      currentUserId: _container.read(authRepositoryProvider)?.currentUser?.id,
    );
  }

  @override
  void dispose() {
    _unsubscribeRealtime?.call();
    _composerController.dispose();
    super.dispose();
  }

  Future<void> _handleSendIt(bool currentlyReacted) async {
    if (_reacting) return;
    final bool signedIn = await ensureSignedIn(context, ref);
    if (!signedIn || !mounted) return;
    setState(() => _reacting = true);
    try {
      await toggleReaction(_container, widget.postId, currentlyReacted: currentlyReacted);
    } catch (e, st) {
      KiteLog.warn('feed', 'toggle reazione fallito su ${widget.postId}', error: e, stackTrace: st);
      if (mounted) _showToast(context, 'Non è stato possibile aggiornare la reazione. Riprova.');
    } finally {
      if (mounted) setState(() => _reacting = false);
    }
  }

  Future<void> _handleSend() async {
    final String text = _composerController.text.trim();
    if (text.isEmpty || _sending) return;
    final bool signedIn = await ensureSignedIn(context, ref);
    if (!signedIn || !mounted) return;
    setState(() => _sending = true);
    try {
      await addFeedComment(_container, widget.postId, text);
      _composerController.clear();
      if (mounted) FocusScope.of(context).unfocus();
    } on FeedValidationException catch (e) {
      if (mounted) _showToast(context, e.message);
    } catch (e, st) {
      // Prima esisteva solo il ramo di validazione: una rete caduta lasciava
      // un'eccezione async non gestita e nessun segnale all'utente (N297).
      KiteLog.warn('feed', 'invio commento fallito su ${widget.postId}', error: e, stackTrace: st);
      if (mounted) _showToast(context, 'Commento non inviato. Riprova.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }
```

e alla riga :265 `ref.invalidate(postCommentsProvider(widget.postId));` diventa `_container.invalidate(postCommentsProvider(widget.postId));`.

`lib/data/community/profile_repository.dart:210-218`:

```dart
/// La RLS rifiuta un follow verso un utente bloccato (policy `follows_own`
/// di `integrity_hardening.sql`): è un no permanente, non un errore da
/// "riprova" (N121).
class ProfileBlockedException implements Exception {
  const ProfileBlockedException();

  @override
  String toString() => 'ProfileBlockedException';
}
```

```dart
  @override
  Future<void> follow({required String followerId, required String followeeId}) async {
    try {
      await _client.from('follows').insert({'follower_id': followerId, 'followee_id': followeeId});
    } on PostgrestException catch (e) {
      if (e.code == '23505') return; // già seguito: no-op idempotente
      if (e.code == '42501') throw const ProfileBlockedException();
      rethrow;
    }
  }
```

`lib/ui/foundation/widgets/mini_profile_sheet.dart` — messaggio dedicato e bottone coerente:

```dart
    try {
      await toggleFollowAction(ref, widget.userId, currentlyFollowing: widget.data.isFollowing);
    } on ProfileBlockedException {
      _toast('Hai bloccato questo rider: sbloccalo per seguirlo di nuovo.');
    } catch (e, st) {
      KiteLog.warn('profile', 'toggle follow fallito su ${widget.userId}', error: e, stackTrace: st);
      _toast('Aggiornamento non riuscito. Riprova.');
    } finally {
      if (mounted) setState(() => _toggling = false);
    }
```

```dart
        if (!isSelf) ...[
          const SizedBox(height: KiteSpacing.s4),
          // Un utente bloccato non è seguibile (la RLS lo rifiuta): il bottone
          // sparisce invece di offrire un'azione che non può riuscire (N121).
          if (ref.watch(blockedUserIdsProvider).valueOrNull?.contains(widget.userId) ?? false)
            SizedBox(
              width: double.infinity,
              height: 48,
              child: Center(
                child: MonoLabel('Utente bloccato', color: colors.textTertiary),
              ),
            )
          else
            SizedBox(
              width: double.infinity,
              height: 48,
              child: OutlinedButton(
                onPressed: _toggling ? null : _handleFollowTap,
                // ... resto invariato ...
              ),
            ),
        ],
```

- [ ] **Step 4: Esegui e verifica che passi**

```
flutter test test/data/post_realtime_test.dart test/ui/feed_test.dart test/data/profile_repository_test.dart
flutter analyze && flutter test
```
Verifica manuale del realtime (due dispositivi/simulatori sullo stesso post, uno tocca SEND IT): il contatore dell'altro sale entro un secondo e nel log non compare alcuna richiesta a `sessions?select=` per quell'evento.

- [ ] **Step 5: Commit**

```
git add lib/data/community/post_realtime.dart lib/data/community/feed_providers.dart lib/data/community/feed_repository.dart lib/data/community/profile_repository.dart lib/ui/screens/feed/post_detail_screen.dart lib/ui/foundation/widgets/mini_profile_sheet.dart test/data/post_realtime_test.dart test/fixtures/fake_feed_api.dart test/ui/feed_test.dart test/data/profile_repository_test.dart
git commit -m "fix(feed): realtime del post dietro un seam testabile e in-place, invalidate su ProviderContainer, blocco che aggiorna il mini profilo

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

---

### Task E1.13: Profilo — errori onesti, contatore FOLLOWING del follower, round trip paralleli, family autoDispose

**Chiude:** N310, A37, N264, N260
**Files:**
- Modify: `lib/data/community/profile_repository.dart:393-397` (`counts` in parallelo), `:493-502` (`myProfileProvider` senza `catch (_)`), `:506-514` (`profileCountsProvider` autoDispose senza fallback 0/0), `:527-538` (`miniProfileProvider` autoDispose + `Future.wait`), `:574-585` (`toggleFollowAction`: invalida anche le entry del follower)
- Modify: `lib/data/community/feed_providers.dart:138-149` (`feedPostProvider`/`postCommentsProvider` → `.autoDispose.family`)
- Modify: `lib/data/community/leaderboard_providers.dart:152-192` (`LeaderboardRepository.fetch`: `fetchLeaderboard` e `fetchMyRank` in parallelo)
- Modify: `lib/data/community/spot_repository.dart:274-281` (`SpotGroupRepository.fetch`: `countMembers` e `isMember` in parallelo)
- Modify: `lib/ui/screens/profile/profile_screen.dart:363-449` (`_RealIdentitySection`: stato errore con RIPROVA, contatori `—` invece di 0)
- Test: `test/data/profile_repository_test.dart` (in coda), `test/ui/profile_paywall_test.dart:474-500` (aggiunta di due test nello stesso gruppo)
**Interfaces:**
- Consumes: `KiteLog.warn(String tag, String message, {Object? error, StackTrace? stackTrace})` (E0); `FakeProfileApi` già presente in `test/data/profile_repository_test.dart:8-98`; `AuthRepository.withAuthClient(AuthClient)` (E1.7).
- Produces: `myProfileProvider` come `FutureProvider.autoDispose<Profile?>` che **propaga** l'errore (niente `catch`); `profileCountsProvider` come `FutureProvider.autoDispose.family<ProfileCounts, String>` che propaga l'errore; `miniProfileProvider` come `FutureProvider.autoDispose.family<MiniProfileData?, String>`; `feedPostProvider`/`postCommentsProvider` come `FutureProvider.autoDispose.family`; chiavi widget `ValueKey('profile-identity-error')` e `ValueKey('profile-identity-retry')`; copy `'Profilo non disponibile'` / `'RIPROVA'`.

- [ ] **Step 1: Scrivi il test che fallisce**

In coda a `test/data/profile_repository_test.dart`, dentro `main()`, aggiungi un nuovo gruppo (serve `import 'package:flutter_riverpod/flutter_riverpod.dart';` e `import 'package:kite/data/remote/supabase_providers.dart';` in testa al file):

```dart
  group('provider del profilo — errori e round trip (E1.13)', () {
    test('profileCountsProvider propaga l\'errore invece di cacheare 0/0 (N310)', () async {
      final _ThrowingProfileApi api = _ThrowingProfileApi();
      final ProviderContainer container = ProviderContainer(
        overrides: [profileRepositoryProvider.overrideWithValue(ProfileRepository(api))],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(profileCountsProvider('me').future),
        throwsA(isA<SocketExceptionStub>()),
      );
      // E resta un errore anche alla seconda lettura: nessun 0/0 in cache.
      await expectLater(
        container.read(profileCountsProvider('me').future),
        throwsA(isA<SocketExceptionStub>()),
      );
    });

    test('ProfileRepository.counts lancia followers e following in parallelo (N264)', () async {
      final _SlowProfileApi api = _SlowProfileApi();
      final ProfileRepository repo = ProfileRepository(api);

      final ProfileCounts counts = await repo.counts('u1');

      expect(counts.followers, 3);
      expect(counts.following, 5);
      // Entrambe le chiamate sono partite prima che la prima si completasse.
      expect(api.maxConcurrent, 2);
    });
  });
```

e in fondo al file (fuori da `main()`) le due fake:

```dart
/// Ogni lettura fallisce — usata per verificare che i provider non
/// trasformino un errore transitorio in un valore finto cacheato.
class _ThrowingProfileApi extends FakeProfileApi {
  @override
  Future<Map<String, dynamic>?> fetchProfile(String userId) async {
    callLog.add('fetchProfile:$userId');
    throw const SocketExceptionStub();
  }

  @override
  Future<int> countFollowers(String userId) async => throw const SocketExceptionStub();

  @override
  Future<int> countFollowing(String userId) async => throw const SocketExceptionStub();
}

/// `FakeProfileApi` (riga 8) implementa `ProfileApi` con metodi concreti:
/// `extends` funziona senza modifiche al file esistente.

class SocketExceptionStub implements Exception {
  const SocketExceptionStub();
  @override
  String toString() => 'rete non disponibile';
}

/// Conta quante chiamate sono contemporaneamente in volo: `maxConcurrent == 2`
/// prova che `counts` non le esegue in serie.
class _SlowProfileApi extends FakeProfileApi {
  int inFlight = 0;
  int maxConcurrent = 0;

  Future<int> _delayed(int value) async {
    inFlight++;
    if (inFlight > maxConcurrent) maxConcurrent = inFlight;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    inFlight--;
    return value;
  }

  @override
  Future<int> countFollowers(String userId) => _delayed(3);

  @override
  Future<int> countFollowing(String userId) => _delayed(5);
}
```

(`FakeProfileApi` è già una classe concreta non-sealed: le due sottoclassi la estendono senza toccare la definizione esistente.)

In `test/ui/profile_paywall_test.dart`, nello stesso gruppo del test `identity section (T12)…` (riga 474, subito dopo `realProfileOverrides`), aggiungi:

```dart
    testWidgets(
      'identity section: una fetch fallita mostra "Profilo non disponibile" + RIPROVA, mai 0 follower (N310)',
      (tester) async {
        _useTallSurface(tester);
        final KitePreferences prefs = await _prefsWith({});
        final _FailingProfileApi api = _FailingProfileApi();

        await tester.pumpWidget(
          _profileApp(prefs, db, extraOverrides: realProfileOverrides('u1', api)),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('profile-identity-error')), findsOneWidget);
        expect(find.text('Profilo non disponibile'), findsOneWidget);
        expect(find.text('RIPROVA'), findsOneWidget);
        // Data honesty: mai contatori inventati né "Scegli uno username" su errore.
        expect(find.textContaining('0 follower'), findsNothing);
        expect(find.text('Scegli uno username'), findsNothing);

        // Il retry rifà davvero entrambe le fetch.
        api.failing = false;
        await tester.tap(find.byKey(const ValueKey('profile-identity-retry')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('profile-identity-error')), findsNothing);
        expect(find.text('@riderone'), findsOneWidget);

        await _settle(tester);
      },
    );

    testWidgets(
      'toggleFollowAction invalida anche i contatori del follower (A37)',
      (tester) async {
        _useTallSurface(tester);
        final KitePreferences prefs = await _prefsWith({});
        final _FakeProfileApi api = _FakeProfileApi()
          ..profiles['u1'] = {'id': 'u1', 'username': 'riderone'}
          ..profiles['other'] = {'id': 'other', 'username': 'sofia'};

        late WidgetRef capturedRef;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              preferencesProvider.overrideWithValue(prefs),
              kiteDbProvider.overrideWithValue(db),
              ...realProfileOverrides('u1', api),
            ],
            child: MaterialApp(
              theme: kiteDarkTheme,
              home: Consumer(
                builder: (BuildContext context, WidgetRef ref, Widget? child) {
                  capturedRef = ref;
                  final ProfileCounts? counts = ref.watch(profileCountsProvider('u1')).valueOrNull;
                  return Scaffold(
                    body: Text(counts == null ? '—' : 'following:${counts.following}'),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('following:0'), findsOneWidget);

        await toggleFollowAction(capturedRef, 'other', currentlyFollowing: false);
        await tester.pumpAndSettle();

        expect(find.text('following:1'), findsOneWidget);
      },
    );
```

con, in fondo al file di test:

```dart
/// Fallisce finché [failing] è `true` — per lo stato d'errore onesto della
/// identity row (N310).
class _FailingProfileApi extends _FakeProfileApi {
  bool failing = true;

  @override
  Future<Map<String, dynamic>?> fetchProfile(String userId) async {
    if (failing) throw Exception('rete non disponibile');
    return {'id': userId, 'username': 'riderone'};
  }

  @override
  Future<int> countFollowers(String userId) async {
    if (failing) throw Exception('rete non disponibile');
    return 0;
  }

  @override
  Future<int> countFollowing(String userId) async {
    if (failing) throw Exception('rete non disponibile');
    return 0;
  }
}
```

(`_FakeProfileApi` a riga 32 tiene già `profiles` e `follows` come campi pubblici e `countFollowing` che conta le coppie: `follow()` incrementa il valore letto da `profileCountsProvider('u1')`. Se `follows` non c'è, aggiungilo con la stessa forma di `test/data/profile_repository_test.dart:15`.)

- [ ] **Step 2: Esegui e verifica che fallisca**

```
flutter test test/data/profile_repository_test.dart test/ui/profile_paywall_test.dart
```

Atteso: `Expected: exactly one matching candidate / Actual: _KeyFinder:<zero widgets with key [<'profile-identity-error'>]>` e, sul test dei round trip, `Expected: <2> Actual: <1>` (`maxConcurrent` resta 1 perché `counts` è sequenziale).

- [ ] **Step 3: Implementazione minima**

`lib/data/community/profile_repository.dart` — sostituisci `counts` (righe 393-397):

```dart
  /// I due `count` sono indipendenti: `Future.wait` li paga una volta sola
  /// invece di due RTT in serie (N264 — su rete mobile a 300 ms il mini
  /// profilo passava da ~1,2 s a ~0,6 s).
  Future<ProfileCounts> counts(String userId) async {
    final List<int> both = await Future.wait<int>([
      _api.countFollowers(userId),
      _api.countFollowing(userId),
    ]);
    return ProfileCounts(followers: both[0], following: both[1]);
  }
```

e i tre provider (righe 493-538):

```dart
/// Il profilo dell'utente autenticato. `null` **solo** quando è davvero
/// assente (sloggato, offline, riga inesistente): un errore di rete resta un
/// `AsyncError` e la UI mostra "Profilo non disponibile · RIPROVA" (N310).
/// Prima un `catch (_)` lo trasformava in `null` e, essendo il provider non
/// autoDispose, quel `null` restava in cache fino al riavvio: il Profilo
/// mostrava "Scegli uno username" a chi lo username ce l'aveva.
/// `autoDispose`: uscendo dalla tab Profilo la entry si libera e al rientro
/// si rifà la fetch (N260).
final myProfileProvider = FutureProvider.autoDispose<Profile?>((ref) async {
  final ProfileRepository? repo = ref.watch(profileRepositoryProvider);
  final String? userId = ref.watch(authUserProvider).valueOrNull?.id;
  if (repo == null || userId == null) return null;
  return repo.fetchProfile(userId);
});

/// Contatori follower/following reali di [userId]. Nessun fallback `0/0` su
/// errore (N310: erano numeri inventati) — l'errore arriva alla UI, che
/// mostra `—`. `autoDispose` per la stessa ragione di [myProfileProvider].
final profileCountsProvider = FutureProvider.autoDispose.family<ProfileCounts, String>((
  ref,
  userId,
) async {
  final ProfileRepository? repo = ref.watch(profileRepositoryProvider);
  if (repo == null) return const ProfileCounts(followers: 0, following: 0);
  return repo.counts(userId);
});

/// Bundle the mini-profile sheet needs in one round trip of provider reads —
/// profile + counts + whether the signed-in user already follows [userId].
class MiniProfileData {
  const MiniProfileData({required this.profile, required this.counts, required this.isFollowing});

  final Profile profile;
  final ProfileCounts counts;
  final bool isFollowing;
}

/// `null` — offline o l'utente non esiste. `autoDispose` (N260): riaprendo la
/// sheet di un rider i contatori vengono rifatti invece di restare quelli
/// della prima apertura. `fetchProfile` deve precedere le altre due (serve a
/// sapere se il profilo esiste), ma `counts` e `isFollowing` sono
/// indipendenti fra loro e partono insieme (N264).
final miniProfileProvider = FutureProvider.autoDispose.family<MiniProfileData?, String>((
  ref,
  userId,
) async {
  final ProfileRepository? repo = ref.watch(profileRepositoryProvider);
  if (repo == null) return null;
  final Profile? profile = await repo.fetchProfile(userId);
  if (profile == null) return null;
  final String? me = ref.watch(authUserProvider).valueOrNull?.id;
  final (ProfileCounts counts, bool following) = await (
    repo.counts(userId),
    (me == null || me == userId)
        ? Future<bool>.value(false)
        : repo.isFollowing(followerId: me, followeeId: userId),
  ).wait;
  return MiniProfileData(profile: profile, counts: counts, isFollowing: following);
});
```

e `toggleFollowAction` (righe 574-585):

```dart
Future<void> toggleFollowAction(WidgetRef ref, String targetUserId, {required bool currentlyFollowing}) async {
  final ProfileRepository? repo = ref.read(profileRepositoryProvider);
  final String? userId = ref.read(authRepositoryProvider)?.currentUser?.id;
  if (repo == null || userId == null || userId == targetUserId) return;
  if (currentlyFollowing) {
    await repo.unfollow(followerId: userId, followeeId: targetUserId);
  } else {
    await repo.follow(followerId: userId, followeeId: targetUserId);
  }
  ref.invalidate(miniProfileProvider(targetUserId));
  ref.invalidate(profileCountsProvider(targetUserId));
  // A37: un follow cambia anche il FOLLOWING *del follower*. Senza queste due
  // righe la tab Profilo restava ferma al valore precedente fino al riavvio.
  ref.invalidate(miniProfileProvider(userId));
  ref.invalidate(profileCountsProvider(userId));
}
```

`lib/data/community/feed_providers.dart` — righe 138-149:

```dart
/// `autoDispose` (N260): il pop di `PostDetailScreen` libera post e lista
/// commenti, e la riapertura rifetcha invece di mostrare contatori/commenti
/// fermi alla prima apertura.
final feedPostProvider = FutureProvider.autoDispose.family<PostDetail?, String>((ref, sessionId) async {
  final FeedRepository? repo = ref.watch(feedRepositoryProvider);
  if (repo == null) return null;
  final String? userId = ref.watch(authUserProvider).valueOrNull?.id;
  return repo.fetchPost(sessionId, currentUserId: userId);
});

final postCommentsProvider = FutureProvider.autoDispose.family<List<Comment>, String>((
  ref,
  sessionId,
) async {
  final FeedRepository? repo = ref.watch(feedRepositoryProvider);
  if (repo == null) return const [];
  return repo.fetchComments(sessionId);
});
```

`lib/data/community/leaderboard_providers.dart` — corpo di `fetch` (righe 160-191): sostituisci le due `await` in serie con

```dart
    final (List<Map<String, dynamic>> rows, Map<String, dynamic>? myRow) = await (
      _api.fetchLeaderboard(
        period: period.wire,
        sport: sport.name,
        metric: metric.wire,
        spotId: spotId,
        limit: limit,
      ),
      currentUserId == null
          ? Future<Map<String, dynamic>?>.value()
          : _api.fetchMyRank(
              period: period.wire,
              sport: sport.name,
              metric: metric.wire,
              spotId: spotId,
            ),
    ).wait;

    final List<LeaderboardEntry> entries = [
      for (final Map<String, dynamic> row in rows)
        if (currentUserId == null || row['user_id'] != currentUserId) _parseEntry(row, sport),
    ]..sort((a, b) => a.rank.compareTo(b.rank));

    LeaderboardEntry? you;
    if (myRow != null) {
      you = LeaderboardEntry(
        rank: (myRow['rank'] as num).toInt(),
        name: 'You',
        sport: sport,
        jumpsCount: null,
        valueM: (myRow['value'] as num).toDouble(),
        isYou: true,
      );
    }
    return LeaderboardPage(entries: entries, you: you);
```

(il contratto "signed out → nessuna chiamata a `get_my_rank`" resta: con `currentUserId == null` il secondo future è un valore già risolto, l'API non viene toccata — il test esistente `test/ui/leaderboard_test.dart:168` che asserisce `callLog` senza `fetchMyRank` continua a passare.)

`lib/data/community/spot_repository.dart` — corpo di `SpotGroupRepository.fetch` (righe 274-281):

```dart
  Future<SpotGroupInfo?> fetch(String spotId, {String? userId}) async {
    final Map<String, dynamic>? row = await _api.fetchGroupBySpot(spotId);
    if (row == null) return null;
    final String groupId = row['id'] as String;
    // `groupId` serve a entrambe, ma fra loro sono indipendenti (N264).
    final (int memberCount, bool member) = await (
      _api.countMembers(groupId),
      userId == null
          ? Future<bool>.value(false)
          : _api.isMember(groupId: groupId, userId: userId),
    ).wait;
    return SpotGroupInfo(groupId: groupId, memberCount: memberCount, isMember: member);
  }
```

`lib/ui/screens/profile/profile_screen.dart` — sostituisci il corpo di `_RealIdentitySection.build` (righe 371-449) con:

```dart
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(profileRepositoryProvider) == null) return const SizedBox.shrink();

    final AsyncValue<Profile?> profileAsync = ref.watch(myProfileProvider);
    final AsyncValue<ProfileCounts> countsAsync = ref.watch(profileCountsProvider(userId));

    // N310 — data honesty: un errore di rete non diventa "Scegli uno
    // username" né "0 follower". Riga d'errore con RIPROVA che rifà davvero
    // entrambe le fetch.
    if (profileAsync.hasError || countsAsync.hasError) {
      return Container(
        key: const ValueKey('profile-identity-error'),
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          border: Border.all(color: colors.hairlineSubtle),
          borderRadius: BorderRadius.circular(KiteRadii.r2),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Profilo non disponibile',
                style: KiteText.note(color: colors.textTertiary),
              ),
            ),
            Semantics(
              button: true,
              child: InkWell(
                key: const ValueKey('profile-identity-retry'),
                onTap: () {
                  ref.invalidate(myProfileProvider);
                  ref.invalidate(profileCountsProvider(userId));
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                  child: Text(
                    'RIPROVA',
                    style: TextStyle(
                      fontFamily: 'IBMPlexMono',
                      fontWeight: FontWeight.w500,
                      fontSize: 10,
                      color: colors.signal,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final Profile? profile = profileAsync.valueOrNull;
    final ProfileCounts? counts = countsAsync.valueOrNull;
    final String usernameLabel = profile?.username != null ? '@${profile!.username}' : 'Scegli uno username';
    // Durante il caricamento i contatori sono `—`, mai 0 (data honesty).
    final String countsLabel = counts == null
        ? '— follower · — following'
        : '${counts.followers} follower · ${counts.following} following';

    return Semantics(
      button: true,
      label: 'Modifica profilo',
      child: InkWell(
        key: const ValueKey('profile-identity-row'),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
        onTap: () => showModalBottomSheet<void>(
          context: context,
          backgroundColor: colors.bgRaised,
          isScrollControlled: true,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
          ),
          builder: (BuildContext sheetContext) =>
              _EditProfileSheet(userId: userId, profile: profile),
        ),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            border: Border.all(color: colors.hairlineSubtle),
            borderRadius: BorderRadius.circular(KiteRadii.r2),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _AvatarCircle(colors: colors, avatarUrl: profile?.avatarUrl, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      usernameLabel,
                      style: TextStyle(
                        fontFamily: 'Archivo',
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      countsLabel,
                      style: TextStyle(
                        fontFamily: 'IBMPlexMono',
                        fontWeight: FontWeight.w400,
                        fontSize: 9.5,
                        color: colors.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                'Modifica ›',
                style: TextStyle(
                  fontFamily: 'IBMPlexMono',
                  fontWeight: FontWeight.w400,
                  fontSize: 10,
                  color: colors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
```

Il test esistente `test/ui/profile_paywall_test.dart:488` che si aspetta `'0 follower · 0 following'` continua a passare (la `FakeProfileApi` risponde 0/0 senza errore); se in quel test i contatori arrivano dopo un frame, sostituisci l'attesa con `await tester.pumpAndSettle()` già presente.

Infine, `lib/ui/foundation/widgets/mini_profile_sheet.dart:107` ha un `catch (_)` muto nel toggle follow: sostituiscilo (regola globale E0) con

```dart
    } catch (e, st) {
      KiteLog.warn('profile', 'toggleFollow fallito su ${widget.userId}', error: e, stackTrace: st);
      _toast('Aggiornamento non riuscito. Riprova.');
    } finally {
```

(aggiungendo `import '../../../core/kite_log.dart';`).

- [ ] **Step 4: Esegui e verifica che passi**

```
flutter test test/data/profile_repository_test.dart test/data/spot_repository_test.dart test/data/leaderboard_providers_test.dart test/ui/profile_paywall_test.dart test/ui/feed_test.dart test/ui/leaderboard_test.dart
flutter analyze && flutter test
```

Atteso: tutte verdi, `flutter analyze` 0 issue.

- [ ] **Step 5: Commit**

```
git add lib/data/community/profile_repository.dart lib/data/community/feed_providers.dart \
        lib/data/community/leaderboard_providers.dart lib/data/community/spot_repository.dart \
        lib/ui/screens/profile/profile_screen.dart lib/ui/foundation/widgets/mini_profile_sheet.dart \
        test/data/profile_repository_test.dart test/ui/profile_paywall_test.dart
git commit -m "fix(profile): errori del profilo non più cacheati come 0 follower, FOLLOWING del follower aggiornato, family autoDispose, round trip paralleli

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E1.14: Leaderboard — selettore sport reale, scope spot cablato, invalidazione

**Chiude:** A36, N259
**Files:**
- Modify: `lib/data/providers.dart:36-44` (nuova chiave), `:53-54` (subito dopo `sport`, nuovo getter/setter)
- Modify: `lib/data/community/leaderboard_providers.dart:224-238` (`LeaderboardQuery` con `sport` e `spotId`), `:240-250` (`leaderboardSportProvider` → notifier scrivibile), `:252-272` (`leaderboardProvider` → `autoDispose.family`, niente più `watch` di sport/home spot), `:274-284` (`leaderboardSpotNameProvider` → `autoDispose.family<String, String?>`)
- Modify: `lib/ui/screens/leaderboard/leaderboard_screen.dart:1-30` (doc comment: non è più "senza selettore sport"), `:75-158` (segmented sport, `RefreshIndicator`, invalidazione su `resumed`), `:161-207` (`_SpotSelectorRow` cablata)
- Test: `test/ui/leaderboard_test.dart` (in coda al gruppo "real data"), `test/data/leaderboard_providers_test.dart` (in coda)
**Interfaces:**
- Consumes: `LeaderboardRepository.fetch({period, metric, sport, spotId, currentUserId, limit})` parallelizzata in E1.13; `homeSpotIdProvider` (`lib/data/community/spot_repository.dart:151`); `KiteSegmentedControl(colors:, labels:, selectedIndex:, onChanged:)`.
- Produces: `LeaderboardQuery({required LeaderboardPeriod period, required LeaderboardMetric metric, required Sport sport, required String? spotId})`; `leaderboardSportProvider` = `NotifierProvider<LeaderboardSportNotifier, Sport>` con `LeaderboardSportNotifier.select(Sport)`; `leaderboardSpotScopeProvider` = `NotifierProvider<LeaderboardSpotScopeNotifier, bool>` (`true` = solo home spot) con `.toggle()`; `KitePreferences.leaderboardSport` / `setLeaderboardSport(String)`; chiavi widget `ValueKey('leaderboard-sport-segmented')`, `ValueKey('leaderboard-spot-scope')`.

- [ ] **Step 1: Scrivi il test che fallisce**

In `test/ui/leaderboard_test.dart`, nel gruppo `LeaderboardScreen (ui-spec §3 6.1) — real data`, aggiungi:

```dart
    testWidgets('c\'è un selettore KITE/WING e il tap ri-interroga il server con l\'altro sport (A36)', (tester) async {
      final _FakeLeaderboardApi api = _FakeLeaderboardApi()
        ..rows.add(_row(rank: 1, userId: 'u1', displayName: 'Andrea Bianco', value: 14.80));
      // Onboarding "Both": prima si apriva sempre su wing, senza modo di cambiare.
      final KitePreferences prefs = await _freshPrefs(sport: 'both');

      await tester.pumpWidget(wrapOnline(prefs, api));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('leaderboard-sport-segmented')), findsOneWidget);
      expect(api.callLog.where((c) => c.contains(':wing:')), isNotEmpty);

      await tester.tap(find.text('KITE'));
      await tester.pumpAndSettle();

      expect(api.callLog.where((c) => c.contains(':kite:')), isNotEmpty);
      // La scelta è persistita per la prossima apertura.
      expect(prefs.leaderboardSport, 'kite');
    });

    testWidgets('lo scope spot si può cambiare: "TUTTI GLI SPOT" rifà la query con p_spot null (A36)', (tester) async {
      final _FakeLeaderboardApi api = _FakeLeaderboardApi()
        ..rows.add(_row(rank: 1, userId: 'u1', displayName: 'Andrea Bianco', value: 14.80));
      const String homeSpotId = '11111111-2222-3333-4444-555555555555';
      final KitePreferences prefs = await _freshPrefs();
      await prefs.setHomeSpot(homeSpotId);

      await tester.pumpWidget(wrapOnline(prefs, api));
      await tester.pumpAndSettle();

      expect(api.spotIdLog.last, homeSpotId);

      await tester.tap(find.byKey(const ValueKey('leaderboard-spot-scope')));
      await tester.pumpAndSettle();

      expect(api.spotIdLog.last, isNull);
      expect(find.text('Tutti gli spot'), findsOneWidget);
    });

    testWidgets('pull-to-refresh rifà la fetch (N259)', (tester) async {
      final _FakeLeaderboardApi api = _FakeLeaderboardApi()
        ..rows.add(_row(rank: 1, userId: 'u1', displayName: 'Andrea Bianco', value: 14.80));
      final KitePreferences prefs = await _freshPrefs();

      await tester.pumpWidget(wrapOnline(prefs, api));
      await tester.pumpAndSettle();
      final int before = api.callLog.where((c) => c.startsWith('fetchLeaderboard')).length;

      await tester.fling(find.byType(RefreshIndicator), const Offset(0, 300), 1000);
      await tester.pumpAndSettle();

      expect(api.callLog.where((c) => c.startsWith('fetchLeaderboard')).length, greaterThan(before));
    });
```

e nella `_FakeLeaderboardApi` (riga 16) aggiungi il log dello spot:

```dart
  final List<String?> spotIdLog = [];
```

registrandolo in `fetchLeaderboard` subito dopo `callLog.add(...)`:

```dart
    spotIdLog.add(spotId);
```

In coda a `test/data/leaderboard_providers_test.dart`:

```dart
  test('leaderboardSportProvider: "both" apre su wing ma resta scrivibile e persistente (A36)', () async {
    SharedPreferences.setMockInitialValues({'pref_sport': 'both'});
    final KitePreferences prefs = KitePreferences(await SharedPreferences.getInstance());
    final ProviderContainer container = ProviderContainer(
      overrides: [preferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    expect(container.read(leaderboardSportProvider), Sport.wing);

    await container.read(leaderboardSportProvider.notifier).select(Sport.kite);
    expect(container.read(leaderboardSportProvider), Sport.kite);
    expect(prefs.leaderboardSport, 'kite');

    // Un nuovo container legge la scelta persistita, non più il default.
    final ProviderContainer reopened = ProviderContainer(
      overrides: [preferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(reopened.dispose);
    expect(reopened.read(leaderboardSportProvider), Sport.kite);
  });
```

(servono `import 'package:shared_preferences/shared_preferences.dart';`, `import 'package:kite/data/providers.dart';` e `import 'package:kite/domain/sport.dart';` se non già presenti.)

- [ ] **Step 2: Esegui e verifica che fallisca**

```
flutter test test/ui/leaderboard_test.dart test/data/leaderboard_providers_test.dart
```

Atteso: `The getter 'leaderboardSport' isn't defined for the type 'KitePreferences'`, `The getter 'notifier' isn't defined for the type 'Provider<Sport>'`, e `_KeyFinder:<zero widgets with key [<'leaderboard-sport-segmented'>]>`.

- [ ] **Step 3: Implementazione minima**

`lib/data/providers.dart` — aggiungi la chiave dopo `_kSport` (riga 37):

```dart
  static const String _kLeaderboardSport = 'pref_leaderboard_sport';
```

e il getter/setter dopo `setSport` (riga 54):

```dart
  /// Sport scelto *nella schermata Leaderboard* (`'kite'` / `'wing'`). È
  /// distinto da [sport] (dichiarazione di onboarding, che ammette `'both'`,
  /// valore che le RPC `get_leaderboard`/`get_my_rank` non accettano):
  /// serve una scelta esplicita e persistente, altrimenti chi dichiara
  /// "Both" resta bloccato su wing (A36).
  String? get leaderboardSport => _prefs.getString(_kLeaderboardSport);
  Future<void> setLeaderboardSport(String value) =>
      _prefs.setString(_kLeaderboardSport, value);
```

`lib/data/community/leaderboard_providers.dart` — sostituisci le righe 224-284 con:

```dart
/// [leaderboardProvider]'s family key. Contiene *tutti* i parametri della
/// query (A36/N259): prima sport e spot venivano letti dentro il provider,
/// quindi due sport diversi condividevano la stessa entry di cache e lo
/// sport non era selezionabile affatto.
class LeaderboardQuery {
  const LeaderboardQuery({
    required this.period,
    required this.metric,
    required this.sport,
    required this.spotId,
  });

  final LeaderboardPeriod period;
  final LeaderboardMetric metric;
  final Sport sport;

  /// `null` = classifica globale (`p_spot: null`).
  final String? spotId;

  @override
  bool operator ==(Object other) =>
      other is LeaderboardQuery &&
      other.period == period &&
      other.metric == metric &&
      other.sport == sport &&
      other.spotId == spotId;

  @override
  int get hashCode => Object.hash(period, metric, sport, spotId);
}

/// Sport della classifica — scrivibile dal segmented KITE/WING dello schermo
/// e persistito in `KitePreferences.leaderboardSport`.
///
/// `get_leaderboard`/`get_my_rank` accettano un solo `'kite'|'wing'` (il
/// CHECK di `sessions.sport` non ha `'both'`), quindi il default per chi ha
/// dichiarato `'both'` (o niente) resta `wing` come l'onboarding — ma ora è
/// solo un default, non una gabbia (A36). Il default non viene derivato
/// dalle sessioni locali perché questo provider vive anche dove
/// `kiteDbProvider` non è sovrascritto (widget test della sola leaderboard):
/// una scelta esplicita e ricordata è più onesta di un'euristica.
class LeaderboardSportNotifier extends Notifier<Sport> {
  @override
  Sport build() {
    final KitePreferences prefs = ref.watch(preferencesProvider);
    final String? chosen = prefs.leaderboardSport;
    if (chosen == 'kite') return Sport.kite;
    if (chosen == 'wing') return Sport.wing;
    return prefs.sport == 'kite' ? Sport.kite : Sport.wing;
  }

  Future<void> select(Sport sport) async {
    await ref.read(preferencesProvider).setLeaderboardSport(sport.name);
    state = sport;
  }
}

final leaderboardSportProvider = NotifierProvider<LeaderboardSportNotifier, Sport>(
  LeaderboardSportNotifier.new,
);

/// `true` = classifica ristretta all'home spot; `false` = tutti gli spot.
/// Default `true` quando un home spot esiste. Sostituisce il testo morto
/// `CHANGE ›` con un controllo che fa davvero qualcosa (A36).
class LeaderboardSpotScopeNotifier extends Notifier<bool> {
  @override
  bool build() => ref.watch(homeSpotIdProvider) != null;

  void toggle() => state = !state;
}

final leaderboardSpotScopeProvider = NotifierProvider<LeaderboardSpotScopeNotifier, bool>(
  LeaderboardSpotScopeNotifier.new,
);

/// Lo spot effettivamente in vigore: `null` = tutti gli spot.
final leaderboardSpotIdProvider = Provider<String?>((ref) {
  final String? homeSpotId = ref.watch(homeSpotIdProvider);
  if (homeSpotId == null) return null;
  return ref.watch(leaderboardSpotScopeProvider) ? homeSpotId : null;
});

/// `null` — offline/not configured — resolves to an empty page (never an
/// error state); [LeaderboardScreen] tells "offline" apart from "genuinely
/// empty" the same way `feed_providers.dart` documents (check
/// [supabaseClientProvider] directly).
///
/// `autoDispose` (N259): la matview lato server viene rinfrescata ogni ora
/// (`cron.schedule('refresh-leaderboard', '17 * * * *')`,
/// `20260804115519_leaderboard.sql:111`) e lo schermo dichiara "aggiornata
/// ogni ora"; senza autoDispose ogni combinazione già visitata restava
/// congelata al primo fetch per tutta la vita del processo.
final leaderboardProvider = FutureProvider.autoDispose.family<LeaderboardPage, LeaderboardQuery>((
  ref,
  query,
) async {
  final LeaderboardRepository? repo = ref.watch(leaderboardRepositoryProvider);
  if (repo == null) return const LeaderboardPage(entries: [], you: null);
  final String? userId = ref.watch(authUserProvider).valueOrNull?.id;
  return repo.fetch(
    period: query.period,
    metric: query.metric,
    sport: query.sport,
    spotId: query.spotId,
    currentUserId: userId,
  );
});

/// Nome dello spot in vigore per la riga di scope — `'Tutti gli spot'` con
/// [spotId] `null` (classifica globale).
final leaderboardSpotNameProvider = FutureProvider.autoDispose.family<String, String?>((
  ref,
  spotId,
) async {
  if (spotId == null) return 'Tutti gli spot';
  final SpotRepository? repo = ref.watch(spotRepositoryProvider);
  if (repo == null) return 'Tutti gli spot';
  final SpotInfo? spot = await repo.fetchById(spotId);
  return spot?.name ?? 'Tutti gli spot';
});
```

`lib/ui/screens/leaderboard/leaderboard_screen.dart` — sostituisci le righe 15-19 del doc comment con:

```dart
/// Selettore sport KITE/WING (E1.14): `get_leaderboard`/`get_my_rank`
/// accettano un solo `'kite'|'wing'`, quindi lo schermo espone la scelta
/// invece di forzarla sullo sport dichiarato — chi ha dichiarato "Both"
/// prima vedeva solo wing, senza alcun controllo (A36).
```

e `_LeaderboardScreenState` (righe 75-158) con:

```dart
class _LeaderboardScreenState extends ConsumerState<LeaderboardScreen>
    with WidgetsBindingObserver {
  /// 0 = HEIGHT, matching the mockup's filled chip.
  int _metricIndex = 0;

  /// 1 = MONTH, matching the mockup's active segment.
  int _periodIndex = 1;

  LeaderboardQuery? _lastQuery;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// La classifica vive dietro una matview rinfrescata ogni ora: tornando
  /// dall'app in background va rifatta, altrimenti resta quella del mattino
  /// (N259).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final LeaderboardQuery? query = _lastQuery;
    if (query != null) ref.invalidate(leaderboardProvider(query));
  }

  Future<void> _refresh() async {
    final LeaderboardQuery? query = _lastQuery;
    if (query == null) return;
    ref.invalidate(leaderboardProvider(query));
    await ref.read(leaderboardProvider(query).future);
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    final LeaderboardMetric metric = LeaderboardMetric.values[_metricIndex];
    final LeaderboardPeriod period = LeaderboardPeriod.values[_periodIndex];
    final Sport sport = ref.watch(leaderboardSportProvider);
    final String? spotId = ref.watch(leaderboardSpotIdProvider);
    final LeaderboardQuery query = LeaderboardQuery(
      period: period,
      metric: metric,
      sport: sport,
      spotId: spotId,
    );
    _lastQuery = query;

    final bool offline = ref.watch(leaderboardRepositoryProvider) == null;
    final bool signedIn = ref.watch(isSignedInProvider);
    final AsyncValue<LeaderboardPage> pageAsync = ref.watch(leaderboardProvider(query));
    final LeaderboardPage page =
        pageAsync.valueOrNull ?? const LeaderboardPage(entries: [], you: null);
    final AsyncValue<String> spotNameAsync = ref.watch(leaderboardSpotNameProvider(spotId));
    final bool canChangeScope = ref.watch(homeSpotIdProvider) != null;

    final List<LeaderboardEntry> topThree = page.entries.where((e) => e.rank <= 3).toList()
      ..sort((a, b) => a.rank.compareTo(b.rank));
    final List<LeaderboardEntry> rest = page.entries.where((e) => e.rank > 3).toList()
      ..sort((a, b) => a.rank.compareTo(b.rank));

    return Scaffold(
      backgroundColor: colors.bgInk,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              KiteSpacing.s5,
              KiteSpacing.s3,
              KiteSpacing.s5,
              KiteSpacing.s8,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    BackChevron(colors: colors, onTap: () => _goBack(context)),
                    const SizedBox(width: 12),
                    Text('Leaderboards', style: KiteText.titleLg(color: colors.textPrimary)),
                  ],
                ),
                const SizedBox(height: 20),
                _SpotSelectorRow(
                  colors: colors,
                  spotName: spotNameAsync.valueOrNull ?? '—',
                  onTap: canChangeScope
                      ? () => ref.read(leaderboardSpotScopeProvider.notifier).toggle()
                      : null,
                ),
                const SizedBox(height: 12),
                KiteSegmentedControl(
                  key: const ValueKey('leaderboard-sport-segmented'),
                  colors: colors,
                  labels: const ['KITE', 'WING'],
                  selectedIndex: sport == Sport.kite ? 0 : 1,
                  onChanged: (int i) => ref
                      .read(leaderboardSportProvider.notifier)
                      .select(i == 0 ? Sport.kite : Sport.wing),
                ),
                const SizedBox(height: 12),
                KiteFilterRow(
                  colors: colors,
                  labels: [for (final m in LeaderboardMetric.values) m.label],
                  selectedIndex: _metricIndex,
                  onChanged: (int i) => setState(() => _metricIndex = i),
                ),
                const SizedBox(height: 12),
                KiteSegmentedControl(
                  colors: colors,
                  labels: [for (final p in LeaderboardPeriod.values) p.label],
                  selectedIndex: _periodIndex,
                  onChanged: (int i) => setState(() => _periodIndex = i),
                ),
                const SizedBox(height: 20),
                if (offline)
                  _OfflineCard(colors: colors)
                else if (!signedIn)
                  _SignInCard(colors: colors)
                else if (page.you != null)
                  _YouCard(colors: colors, entry: page.you!, unitLabel: metric.unitLabel),
                const SizedBox(height: 16),
                _RankedList(colors: colors, topThree: topThree, rest: rest),
                const SizedBox(height: 16),
                ToleranceNote(colors: colors, headline: null, body: _kFootnote),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
```

e `_SpotSelectorRow` (righe 161-207):

```dart
// ── Spot scope row — home spot ⇄ tutti gli spot ────────────────────────────
//
// Prima era un `Container` con la scritta `CHANGE ›` e nessun `onTap`: un
// affordance morto (A36). Ora è un bottone reale che alterna i due scope che
// il server sa davvero servire (`p_spot = <home spot>` / `p_spot = null`); se
// nessun home spot è impostato non c'è niente da alternare e l'affordance
// sparisce invece di mentire.

class _SpotSelectorRow extends StatelessWidget {
  const _SpotSelectorRow({required this.colors, required this.spotName, required this.onTap});

  final KiteColors colors;
  final String spotName;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Widget row = Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Row(
        children: [
          KiteIcon.spot(color: colors.textTertiary, size: 17),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              spotName,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Archivo',
                fontWeight: FontWeight.w600,
                fontSize: 13,
                color: colors.textPrimary,
              ),
            ),
          ),
          if (onTap != null)
            Text(
              'CAMBIA ›',
              style: TextStyle(
                fontFamily: 'IBMPlexMono',
                fontWeight: FontWeight.w400,
                fontSize: 10,
                color: colors.textTertiary,
              ),
            ),
        ],
      ),
    );

    if (onTap == null) return row;
    return Semantics(
      button: true,
      label: 'Cambia lo scope della classifica',
      child: InkWell(
        key: const ValueKey('leaderboard-spot-scope'),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
        onTap: onTap,
        child: row,
      ),
    );
  }
}
```

Aggiungi in testa allo schermo `import '../../../data/providers.dart';` (per `preferencesProvider` non serve, ma `homeSpotIdProvider` arriva da `spot_repository.dart`): `import '../../../data/community/spot_repository.dart' show homeSpotIdProvider;`.

Nel file di test esistente, gli usi di `LeaderboardQuery(period:…, metric:…)` (se presenti) vanno aggiornati con `sport:` e `spotId:`.

- [ ] **Step 4: Esegui e verifica che passi**

```
flutter test test/ui/leaderboard_test.dart test/data/leaderboard_providers_test.dart
flutter analyze && flutter test
```

Atteso: tutte verdi. Verifica a mano che il test esistente "signed out: shows the sign-in CTA" continui a non chiamare `fetchMyRank`.

- [ ] **Step 5: Commit**

```
git add lib/data/providers.dart lib/data/community/leaderboard_providers.dart \
        lib/ui/screens/leaderboard/leaderboard_screen.dart \
        test/ui/leaderboard_test.dart test/data/leaderboard_providers_test.dart
git commit -m "feat(leaderboard): selettore KITE/WING, scope spot cablato e classifica non più congelata al primo fetch

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E1.15: Commenti paginati e avatar reali in feed, post, commenti e classifica

**Chiude:** N257, N67, N270
**Files:**
- Create: `lib/ui/foundation/widgets/kite_avatar.dart`
- Modify: `lib/domain/community_models.dart:27-46` (`FeedPost.avatarUrl`), `:89-97` (`Comment.avatarUrl`), `:247-256` (`LeaderboardEntry.avatarUrl`)
- Modify: `lib/data/community/feed_repository.dart:20-46` (nuovo `CommentCursor` accanto a `FeedCursor`), `:96-101` (contratto `fetchComments`), `:215-222` (`SupabaseFeedApi.fetchComments`: `avatar_url`, keyset, `.limit`), `:344-348` (`FeedRepository.fetchComments` → `CommentPage`), `:390-421` (`_parsePost`: legge `avatar_url`), `:424-435` (`_parseComment`: legge `avatar_url`)
- Modify: `lib/data/community/feed_providers.dart:145-149` (`postCommentsProvider` → notifier paginato), `:173-180` (`addFeedComment`)
- Modify: `lib/data/community/leaderboard_providers.dart:194-209` (`_parseEntry`: `avatar_url`)
- Modify: `lib/ui/screens/feed/feed_screen.dart:367-384` (avatar reale nella card)
- Modify: `lib/ui/screens/feed/post_detail_screen.dart:180-270` (contatore dal post, "commenti precedenti"), `:314-331` (avatar header), `:707-725` (avatar commento)
- Modify: `lib/ui/screens/leaderboard/leaderboard_screen.dart:293-301` (avatar You card), `:467-471` (avatar riga)
- Modify: `lib/ui/screens/profile/profile_screen.dart:451-476` (`_AvatarCircle` → `KiteAvatar`), `lib/ui/foundation/widgets/mini_profile_sheet.dart:235-258` (`_Avatar` → `KiteAvatar`)
- Test: `test/ui/kite_avatar_test.dart` (nuovo), `test/data/feed_repository_test.dart` (in coda), `test/ui/feed_test.dart` (in coda), `test/ui/leaderboard_test.dart` (in coda)
**Interfaces:**
- Consumes: `postCommentsProvider` / `feedPostProvider` resi `autoDispose` in E1.13; `subscribePostRealtime(WidgetRef, String)` (E1.12); `FakeFeedApi` in `test/data/feed_repository_test.dart`.
- Produces: `KiteAvatar({required KiteColors colors, required String? avatarUrl, required String name, double size = 32, Color? borderColor})`; `FeedPost.avatarUrl` / `Comment.avatarUrl` / `LeaderboardEntry.avatarUrl` (tutti `String?`, opzionali nel costruttore); `class CommentCursor { DateTime createdAt; String id; }`; `class CommentPage { List<Comment> comments; bool hasOlder; CommentCursor? olderCursor; }`; `FeedRepository.commentPageSize = 50`; `postCommentsProvider` = `AsyncNotifierProvider.autoDispose.family<PostCommentsNotifier, CommentsState, String>` con `CommentsState({required List<Comment> comments, required bool hasOlder})` e `PostCommentsNotifier.loadOlder()`.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/ui/kite_avatar_test.dart` (nuovo):

```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/foundation/tokens.dart';
import 'package:kite/ui/foundation/widgets/kite_avatar.dart';
import 'package:kite/ui/foundation/widgets/kite_context.dart';

Widget _wrap(Widget child) => MaterialApp(
  theme: kiteDarkTheme,
  home: Scaffold(body: Center(child: Builder(builder: (context) => child))),
);

void main() {
  testWidgets('senza url mostra l\'iniziale del nome, mai un cerchio vuoto', (tester) async {
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (BuildContext context) =>
              KiteAvatar(colors: context.kiteColors, avatarUrl: null, name: 'Sofia Marino'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('S'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('con url monta una Image.network dimensionata per il cerchio', (tester) async {
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (BuildContext context) => KiteAvatar(
            colors: context.kiteColors,
            avatarUrl: 'https://storage.test/avatars/u1/avatar.jpg?v=1',
            name: 'Sofia Marino',
            size: 40,
          ),
        ),
      ),
    );
    await tester.pump();

    final Image image = tester.widget<Image>(find.byType(Image));
    final ResizeImage provider = image.image as ResizeImage;
    // N270: il JPEG 512px non viene decodificato a 512×512 per un cerchio da 40.
    expect(provider.width, lessThanOrEqualTo(160));

    // In flutter_test ogni richiesta di rete risponde 400: cade nell'errorBuilder
    // e mostra comunque l'iniziale invece di un cerchio vuoto.
    await tester.pumpAndSettle();
    expect(find.text('S'), findsOneWidget);
  });
}
```

In coda a `test/data/feed_repository_test.dart` (dentro `main()`):

```dart
  group('avatar e paginazione commenti (E1.15)', () {
    test('_parsePost popola avatarUrl dal profilo embeddato (N67)', () async {
      final FakeFeedApi api = FakeFeedApi()
        ..feedRows.add(_sessionRow(id: 's1', userId: 'u1', avatarUrl: 'https://cdn/u1.jpg'));
      final FeedRepository repo = FeedRepository(api, now: () => DateTime.utc(2026, 9, 5, 12));

      final FeedPage page = await repo.fetchFeed();

      expect(page.posts.single.avatarUrl, 'https://cdn/u1.jpg');
    });

    test('fetchComments chiede al massimo commentPageSize righe e segnala hasOlder (N257)', () async {
      final FakeFeedApi api = FakeFeedApi();
      for (int i = 0; i < 60; i++) {
        api.commentRows.add(_commentRow(id: 'c$i', minutesAgo: 60 - i));
      }
      final FeedRepository repo = FeedRepository(api, now: () => DateTime.utc(2026, 9, 5, 12));

      final CommentPage page = await repo.fetchComments('s1');

      expect(api.lastCommentLimit, FeedRepository.commentPageSize + 1);
      expect(page.comments, hasLength(FeedRepository.commentPageSize));
      expect(page.hasOlder, isTrue);
      // Ordine di lettura: dal più vecchio della pagina al più recente.
      expect(
        page.comments.first.id,
        isNot(page.comments.last.id),
      );
      expect(page.olderCursor, isNotNull);
    });
  });
```

con, nella `FakeFeedApi` del file, i campi/metodi che i test usano:

```dart
  final List<Map<String, dynamic>> commentRows = [];
  int? lastCommentLimit;
  CommentCursor? lastCommentCursor;

  @override
  Future<List<Map<String, dynamic>>> fetchComments(
    String sessionId, {
    CommentCursor? before,
    required int limit,
  }) async {
    lastCommentLimit = limit;
    lastCommentCursor = before;
    final List<Map<String, dynamic>> sorted = List.of(commentRows)
      ..sort((a, b) => (b['created_at'] as String).compareTo(a['created_at'] as String));
    final Iterable<Map<String, dynamic>> after = before == null
        ? sorted
        : sorted.where((r) => DateTime.parse(r['created_at'] as String).isBefore(before.createdAt));
    return after.take(limit).toList();
  }
```

e due helper di riga in fondo al file:

```dart
Map<String, dynamic> _sessionRow({
  required String id,
  required String userId,
  String? avatarUrl,
}) => {
  'id': id,
  'user_id': userId,
  'sport': 'wing',
  'started_at': DateTime.utc(2026, 9, 5, 10).toIso8601String(),
  'duration_s': 3600,
  'notes': null,
  'profiles': {'username': 'sofia', 'display_name': 'Sofia Marino', 'avatar_url': avatarUrl},
  'session_metrics': null,
  'spots': null,
  'reactions': {'count': 0},
  'comments': {'count': 0},
};

Map<String, dynamic> _commentRow({required String id, required int minutesAgo}) => {
  'id': id,
  'user_id': 'u$id',
  'body': 'commento $id',
  'created_at': DateTime.utc(2026, 9, 5, 12).subtract(Duration(minutes: minutesAgo)).toIso8601String(),
  'profiles': {'username': 'r$id', 'display_name': null, 'avatar_url': 'https://cdn/$id.jpg'},
  'sessions': {'user_id': 'author'},
};
```

In `test/ui/feed_test.dart`, prima aggiungi il parametro all'helper `_row` (righe 216-246) — `String? avatarUrl,` fra i named e `'avatar_url': avatarUrl` al posto di `'avatar_url': null` (riga 236) — poi, in coda al gruppo `FeedScreen (ui-spec §3 5.1)`:

```dart
    testWidgets('la card del feed monta l\'avatar del rider, non un cerchio vuoto (N67)', (tester) async {
      final _FakeFeedApi api = _FakeFeedApi()
        ..sessions.add(
          _row(
            id: 's1',
            userId: 'u1',
            startedAt: DateTime.utc(2026, 8, 4, 10),
            authorName: 'Sofia Marino',
            avatarUrl: 'https://cdn.test/u1.jpg',
          ),
        );

      await tester.pumpWidget(_wrap(const FeedScreen(), overrides: repoOverride(api)));
      await tester.pumpAndSettle();

      expect(find.byType(KiteAvatar), findsOneWidget);
      final KiteAvatar avatar = tester.widget<KiteAvatar>(find.byType(KiteAvatar));
      expect(avatar.avatarUrl, 'https://cdn.test/u1.jpg');
      // In flutter_test ogni richiesta di rete risponde 400: si vede
      // l'iniziale reale, non un cerchio muto.
      expect(find.text('S'), findsOneWidget);
    });
```

(serve `import 'package:kite/ui/foundation/widgets/kite_avatar.dart';` in testa al file.)

In coda al gruppo `LeaderboardScreen (…) — real data` di `test/ui/leaderboard_test.dart` (con `import 'package:kite/ui/foundation/widgets/kite_avatar.dart';` in testa; la riga qui è costruita inline, l'helper `_row` di riga 47 resta invariato):

```dart
    testWidgets('la classifica mostra l\'avatar restituito da get_leaderboard (N67)', (tester) async {
      final _FakeLeaderboardApi api = _FakeLeaderboardApi()
        ..rows.add({
          'rank': 1,
          'user_id': 'u1',
          'username': null,
          'display_name': 'Andrea Bianco',
          'avatar_url': 'https://cdn/u1.jpg',
          'value': 14.80,
        });
      final KitePreferences prefs = await _freshPrefs();

      await tester.pumpWidget(wrapOnline(prefs, api));
      await tester.pumpAndSettle();

      expect(find.byType(KiteAvatar), findsWidgets);
      expect(find.text('A'), findsWidgets);
    });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```
flutter test test/ui/kite_avatar_test.dart test/data/feed_repository_test.dart test/ui/feed_test.dart test/ui/leaderboard_test.dart
```

Atteso: `Error: Couldn't resolve the package 'kite' … kite_avatar.dart` (file inesistente), `The getter 'avatarUrl' isn't defined for the class 'FeedPost'`, `The method 'fetchComments' … 1 positional argument expected, but 2 found`.

- [ ] **Step 3: Implementazione minima**

`lib/ui/foundation/widgets/kite_avatar.dart` (nuovo):

```dart
/// Cerchio avatar condiviso da feed, post detail, commenti, classifica,
/// profilo e mini profilo (N67/N270). Prima ogni schermata disegnava un
/// `Container` circolare vuoto e l'avatar caricato dall'utente si vedeva
/// solo nel proprio profilo, pur essendo già selezionato da `_kFeedSelect`
/// e restituito da `get_leaderboard` — egress pagato e mai mostrato.
///
/// Due regole di questo widget:
/// - **mai un cerchio muto**: senza url (o se l'immagine non carica) mostra
///   l'iniziale del nome, che è un dato reale, non un placeholder finto;
/// - **mai decodificare più del necessario**: `ResizeImage` limita la
///   decodifica a `size * devicePixelRatio` invece dei 512×512 (~1 MB RGBA)
///   del JPEG caricato dall'utente.
library;

import 'package:flutter/material.dart';

import '../tokens.dart';

class KiteAvatar extends StatelessWidget {
  const KiteAvatar({
    super.key,
    required this.colors,
    required this.avatarUrl,
    required this.name,
    this.size = 32,
    this.borderColor,
  });

  final KiteColors colors;
  final String? avatarUrl;

  /// Nome mostrato altrove nella riga — da qui esce l'iniziale del fallback.
  final String name;
  final double size;
  final Color? borderColor;

  String get _initial {
    final String trimmed = name.trim();
    if (trimmed.isEmpty) return '?';
    return trimmed.characters.first.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final Color? border = borderColor;
    final Widget fallback = Center(
      child: Text(
        _initial,
        style: TextStyle(
          fontFamily: 'Archivo',
          fontWeight: FontWeight.w600,
          fontSize: size * 0.42,
          color: colors.textTertiary,
        ),
      ),
    );

    final String? url = avatarUrl;
    final double dpr = MediaQuery.devicePixelRatioOf(context);
    final int cacheSize = (size * dpr).round();

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: colors.bgRaised,
        border: border == null ? null : Border.all(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      child: url == null || url.isEmpty
          ? fallback
          : Image(
              image: ResizeImage(
                NetworkImage(url),
                width: cacheSize,
                height: cacheSize,
                policy: ResizeImagePolicy.fit,
              ),
              fit: BoxFit.cover,
              width: size,
              height: size,
              errorBuilder: (BuildContext context, Object error, StackTrace? stack) => fallback,
              frameBuilder: (BuildContext context, Widget child, int? frame, bool sync) =>
                  frame == null && !sync ? fallback : child,
            ),
    );
  }
}
```

(serve `import 'package:flutter/widgets.dart'` implicito da material; `characters` arriva da `package:characters`, già transitivo di Flutter — se l'analyzer lo segnala aggiungi `import 'package:characters/characters.dart';`.)

`lib/domain/community_models.dart` — tre campi opzionali:

```dart
// in FeedPost: dopo `this.captionIt,` nel costruttore
    this.avatarUrl,
// e fra i campi, dopo `final String authorName;`
  /// `profiles.avatar_url` dell'autore — già selezionato da `_kFeedSelect`
  /// (`feed_repository.dart:173`) ma prima mai letto (N270). `null` = nessun
  /// avatar caricato: la UI mostra l'iniziale, mai un cerchio muto.
  final String? avatarUrl;

// in Comment: dopo `required this.bodyText,`
    this.avatarUrl,
// e fra i campi
  final String? avatarUrl;

// in LeaderboardEntry: dopo `this.weekDeltaLabel,`
    this.avatarUrl,
// e fra i campi
  /// `avatar_url` restituito da `get_leaderboard`
  /// (`20260804115519_leaderboard.sql:120`).
  final String? avatarUrl;
```

`lib/data/community/feed_repository.dart`:

```dart
/// Cursore keyset dei commenti — stessa forma di [FeedCursor] ma
/// sull'ordine `created_at desc, id desc` usato per caricare i commenti
/// *precedenti* (N257: prima `fetchComments` non aveva né `limit` né
/// `range`, quindi PostgREST tagliava silenziosamente a `max_rows = 1000`
/// — `supabase/config.toml:18` — e ogni evento realtime riscaricava tutto).
class CommentCursor {
  const CommentCursor({required this.createdAt, required this.id});

  final DateTime createdAt;
  final String id;

  @override
  bool operator ==(Object other) =>
      other is CommentCursor && other.createdAt.isAtSameMomentAs(createdAt) && other.id == id;

  @override
  int get hashCode => Object.hash(createdAt, id);
}

/// Una pagina di commenti, già ordinata dal più vecchio al più recente
/// *dentro la pagina* (è l'ordine di lettura); [hasOlder] dice se esistono
/// commenti ancora più vecchi da caricare con [olderCursor].
class CommentPage {
  const CommentPage({required this.comments, required this.hasOlder, required this.olderCursor});

  final List<Comment> comments;
  final bool hasOlder;
  final CommentCursor? olderCursor;

  static const CommentPage empty = CommentPage(comments: [], hasOlder: false, olderCursor: null);
}
```

contratto in `FeedApi` (righe 96-101):

```dart
  /// Commenti di una sessione, **dal più recente**, al massimo [limit]
  /// righe. [before] è un cursore keyset esclusivo su `(created_at, id)`
  /// per caricare la pagina precedente (più vecchia). Ogni riga porta il
  /// profilo dell'autore (username, display name, avatar) più lo `user_id`
  /// della sessione padre, così [FeedRepository] calcola il badge `AUTHOR`
  /// senza un secondo round trip.
  Future<List<Map<String, dynamic>>> fetchComments(
    String sessionId, {
    CommentCursor? before,
    required int limit,
  });
```

implementazione (righe 215-222):

```dart
  @override
  Future<List<Map<String, dynamic>>> fetchComments(
    String sessionId, {
    CommentCursor? before,
    required int limit,
  }) async {
    var query = _client
        .from('comments')
        .select(
          'id,user_id,body,created_at,'
          'profiles!inner(username,display_name,avatar_url),sessions(user_id)',
        )
        .eq('session_id', sessionId);
    if (before != null) {
      final String ts = before.createdAt.toUtc().toIso8601String();
      query = query.or('created_at.lt.$ts,and(created_at.eq.$ts,id.lt.${before.id})');
    }
    final List<Map<String, dynamic>> rows = await query
        .order('created_at', ascending: false)
        .order('id', ascending: false)
        .limit(limit);
    return rows;
  }
```

`FeedRepository` — costante e metodo (righe 297 e 344-348):

```dart
  static const int pageSize = 20;

  /// Commenti per pagina. 50 è il compromesso fra "una schermata di lettura
  /// intera" e "niente 1000 righe in un frame" — con questo tetto la lista
  /// resta una `Column` senza bisogno di diventare lazy.
  static const int commentPageSize = 50;

  Future<CommentPage> fetchComments(String sessionId, {CommentCursor? before, int? limit}) async {
    final int size = limit ?? commentPageSize;
    final List<Map<String, dynamic>> rows = await _api.fetchComments(
      sessionId,
      before: before,
      limit: size + 1,
    );
    final bool hasOlder = rows.length > size;
    final List<Map<String, dynamic>> pageRows = hasOlder ? rows.sublist(0, size) : rows;
    final DateTime now = _now();
    // Le righe arrivano dal più recente: la pagina si legge al contrario.
    final List<Comment> comments = [
      for (final Map<String, dynamic> row in pageRows.reversed) _parseComment(row, now),
    ];
    final CommentCursor? olderCursor = pageRows.isEmpty
        ? before
        : CommentCursor(
            createdAt: DateTime.parse(pageRows.last['created_at'] as String).toUtc(),
            id: pageRows.last['id'] as String,
          );
    return CommentPage(comments: comments, hasOlder: hasOlder, olderCursor: olderCursor);
  }
```

parser (righe 390-435): aggiungi `avatarUrl: profile?['avatar_url'] as String?,` in `_parsePost` (dopo `authorName:`) e in `_parseComment` (dopo `authorName:`).

`lib/data/community/leaderboard_providers.dart` — `_parseEntry` (righe 194-209): aggiungi `avatarUrl: row['avatar_url'] as String?,` dopo `name: name,`.

`lib/data/community/feed_providers.dart` — sostituisci `postCommentsProvider` (righe 145-149):

```dart
/// Stato della lista commenti di un post: la pagina più recente più le
/// eventuali pagine più vecchie già caricate.
class CommentsState {
  const CommentsState({required this.comments, required this.hasOlder});

  final List<Comment> comments;
  final bool hasOlder;

  static const CommentsState empty = CommentsState(comments: [], hasOlder: false);
}

class PostCommentsNotifier extends AutoDisposeFamilyAsyncNotifier<CommentsState, String> {
  CommentCursor? _olderCursor;
  bool _loadingOlder = false;

  @override
  Future<CommentsState> build(String sessionId) async {
    final FeedRepository? repo = ref.watch(feedRepositoryProvider);
    if (repo == null) {
      _olderCursor = null;
      return CommentsState.empty;
    }
    final CommentPage page = await repo.fetchComments(sessionId);
    _olderCursor = page.olderCursor;
    return CommentsState(comments: page.comments, hasOlder: page.hasOlder);
  }

  /// Antepone la pagina di commenti più vecchia. No-op se non ce n'è.
  Future<void> loadOlder() async {
    final CommentsState? current = state.valueOrNull;
    if (_loadingOlder || current == null || !current.hasOlder) return;
    final FeedRepository? repo = ref.read(feedRepositoryProvider);
    if (repo == null) return;
    _loadingOlder = true;
    try {
      final CommentPage page = await repo.fetchComments(arg, before: _olderCursor);
      _olderCursor = page.olderCursor ?? _olderCursor;
      state = AsyncData<CommentsState>(
        CommentsState(
          comments: [...page.comments, ...current.comments],
          hasOlder: page.hasOlder,
        ),
      );
    } finally {
      _loadingOlder = false;
    }
  }
}

final postCommentsProvider =
    AsyncNotifierProvider.autoDispose.family<PostCommentsNotifier, CommentsState, String>(
      PostCommentsNotifier.new,
    );
```

(`addFeedComment` alle righe 173-180 resta invariata: `ref.invalidate(postCommentsProvider(sessionId))` ricarica la pagina più recente, che è dove il nuovo commento compare.)

`lib/ui/screens/feed/post_detail_screen.dart` — nel `data:` (righe 180-270):

```dart
        final CommentsState comments =
            ref.watch(postCommentsProvider(widget.postId)).valueOrNull ?? CommentsState.empty;
        final FeedPost post = detail.post;
```

il contatore (righe 239 e 243) usa il conteggio *del server*, non la lunghezza della pagina caricata (N257: con 1.500 commenti mostrava "1000 comments"):

```dart
                  _ReactionBar(
                    colors: colors,
                    sendItCount: post.sendItCount,
                    commentCount: post.commentCount,
                    onSendIt: _reacting ? null : () => _handleSendIt(detail.reacted),
                  ),
                  const SizedBox(height: 22),
                  MonoLabel('${post.commentCount} comments', color: colors.textTertiary),
                  const SizedBox(height: 14),
                  if (comments.hasOlder) ...[
                    Semantics(
                      button: true,
                      child: InkWell(
                        key: const ValueKey('post-load-older-comments'),
                        onTap: () =>
                            ref.read(postCommentsProvider(widget.postId).notifier).loadOlder(),
                        child: Container(
                          alignment: Alignment.center,
                          constraints: const BoxConstraints(minHeight: 48),
                          child: Text(
                            'COMMENTI PRECEDENTI',
                            style: TextStyle(
                              fontFamily: 'IBMPlexMono',
                              fontWeight: FontWeight.w500,
                              fontSize: 10,
                              color: colors.textTertiary,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  for (int i = 0; i < comments.comments.length; i++) ...[
                    if (i > 0) const SizedBox(height: 14),
                    _CommentRow(
                      colors: colors,
                      comment: comments.comments[i],
                      onMore: () => showReportOrBlockSheet(
                        context,
                        ref,
                        targetKind: 'comment',
                        targetId: comments.comments[i].id,
                        targetUserId: comments.comments[i].authorId,
                        onBlock: () async {
                          await blockUserAndRefreshFeed(ref, comments.comments[i].authorId);
                          ref.invalidate(postCommentsProvider(widget.postId));
                        },
                      ),
                    ),
                  ],
```

avatar dell'header (righe 314-331) e del commento (righe 719-725):

```dart
                  child: KiteAvatar(
                    colors: colors,
                    avatarUrl: post.avatarUrl,
                    name: post.authorName,
                    size: 30,
                    borderColor: colors.hairline,
                  ),
```

```dart
        KiteAvatar(
          colors: colors,
          avatarUrl: comment.avatarUrl,
          name: comment.authorName,
          size: 30,
        ),
```

`lib/ui/screens/feed/feed_screen.dart` (righe 374-382): sostituisci il `Container` circolare con

```dart
              child: KiteAvatar(
                colors: colors,
                avatarUrl: post.avatarUrl,
                name: post.authorName,
                size: 32,
                borderColor: colors.hairline,
              ),
```

`lib/ui/screens/leaderboard/leaderboard_screen.dart`:

```dart
// _YouCard, righe 293-301 — l'avatar della riga "You" viene dal proprio
// profilo (get_my_rank restituisce solo rank e value): il widget diventa
// ConsumerWidget e legge myProfileProvider.
          KiteAvatar(
            colors: colors,
            avatarUrl: ref.watch(myProfileProvider).valueOrNull?.avatarUrl,
            name: entry.name,
            size: 34,
            borderColor: colors.signal.withValues(alpha: 0.5),
          ),

// _RankedRow, righe 467-471
          KiteAvatar(
            colors: colors,
            avatarUrl: entry.avatarUrl,
            name: entry.name,
            size: 32,
          ),
```

(`_YouCard` passa da `StatelessWidget` a `ConsumerWidget` con `build(BuildContext context, WidgetRef ref)`; aggiungi `import '../../../data/community/profile_repository.dart' show myProfileProvider;`.)

`lib/ui/screens/profile/profile_screen.dart` (righe 451-476): elimina `_AvatarCircle` e sostituisci i due usi con `KiteAvatar(colors: colors, avatarUrl: profile?.avatarUrl, name: profile?.displayLabel ?? 'Rider', size: 40)` (identity row) e `size: 56` (sheet di modifica, riga 585). Stessa cosa in `lib/ui/foundation/widgets/mini_profile_sheet.dart`: elimina `_Avatar` (righe 235-258) e usa `KiteAvatar(colors: colors, avatarUrl: profile.avatarUrl, name: profile.displayLabel, size: 56)`.

- [ ] **Step 4: Esegui e verifica che passi**

```
flutter test test/ui/kite_avatar_test.dart test/data/feed_repository_test.dart test/ui/feed_test.dart test/ui/leaderboard_test.dart test/ui/profile_paywall_test.dart
flutter analyze && flutter test
```

Atteso: tutte verdi. Controlla anche che `grep -rn "shape: BoxShape.circle" lib/ui/screens` non trovi più cerchi avatar vuoti (restano solo indicatori non-avatar).

- [ ] **Step 5: Commit**

```
git add lib/ui/foundation/widgets/kite_avatar.dart lib/domain/community_models.dart \
        lib/data/community/feed_repository.dart lib/data/community/feed_providers.dart \
        lib/data/community/leaderboard_providers.dart lib/ui/screens/feed lib/ui/screens/leaderboard \
        lib/ui/screens/profile/profile_screen.dart lib/ui/foundation/widgets/mini_profile_sheet.dart \
        test/ui/kite_avatar_test.dart test/data/feed_repository_test.dart test/ui/feed_test.dart \
        test/ui/leaderboard_test.dart
git commit -m "feat(community): avatar reali in feed/post/commenti/classifica e commenti paginati a 50

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E1.16: Pull own sessions — lo storico si ripopola dopo reinstall

**Chiude:** N141
**Files:**
- Create: `supabase/migrations/20260905130000_pull_own_sessions.sql`, `tool/sql/smoke_pull_own_sessions.sql`, `test/data/sync_pull_test.dart`
- Modify: `lib/data/sync/sync_api.dart:21-63` (tre metodi di lettura + `RemoteOwnSession`)
- Modify: `lib/data/sync/supabase_sync_api.dart:13-98` (implementazione rpc + Storage download)
- Modify: `lib/data/session_dao.dart:20-51` (`insertPulledSession`, `upsertPulledGear`, `linkPulledGear`)
- Modify: `lib/data/sync/sync_service.dart:88-110` (nuovo `pullOwnSessions`)
- Modify: `lib/data/remote/supabase_providers.dart:87-99` (`syncResumeProvider` innesca anche il pull)
- Modify: `test/fixtures/fake_sync_api.dart` (E1.4) — estensione con `ownSessions`, `ownGear`, `storedTracks`
**Prerequisito [UTENTE]:** nessuno per compilare e testare; il `tool/db.sh push` di questa migration richiede le credenziali del progetto Supabase già configurate in locale (le stesse usate da E0.2/E1.4).
**Interfaces:**
- Consumes: `FakeSyncApi` (`test/fixtures/fake_sync_api.dart`, E1.4); `SessionMeta` / `SessionDao.metaById(String)` (E1.2); `SessionMetrics.fromJson(json, {int version})` + `SessionMetrics.currentVersion` (E1.2); colonne v3 `Sessions.conditionsJson` / `Sessions.publishedByUserId` (E1.1); `KiteLog.warn` (E0); `RemoteGear` (`sync_api.dart:190`).
- Produces: `SyncApi.fetchOwnSessions({DateTime? beforeStartedAt, String? beforeId, int limit})` → `Future<List<RemoteOwnSession>>`; `SyncApi.fetchOwnGear()` → `Future<List<RemoteGear>>`; `SyncApi.downloadTrack(String trackRef)` → `Future<List<int>>`; `class RemoteOwnSession` (con `RemoteOwnSession.fromJson(Map<String, dynamic>)`); `SessionDao.insertPulledSession({…})`, `SessionDao.upsertPulledGear(List<RemoteGear>)`, `SessionDao.linkPulledGear(String sessionId, List<String> gearIds)`; `SyncService.pullOwnSessions()` → `Future<int>` (numero di sessioni inserite) e `kPullPageSize = 50`; RPC server `public.get_own_sessions(timestamptz, text, int)`.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/data/sync_pull_test.dart` (nuovo):

```dart
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/sync/sync_api.dart';
import 'package:kite/data/sync/sync_service.dart';
import 'package:kite/domain/sport.dart';

import '../fixtures/fake_sync_api.dart';

Map<String, dynamic> _metricsBlob() => {
  'v': 1,
  'speed': {'distanceM': 12000.0, 'maxSpeedMs': 14.2, 'avgMovingSpeedMs': 8.1},
  'jumps': <Map<String, dynamic>>[],
};

RemoteOwnSession _ownSession({
  required String id,
  required DateTime startedAt,
  String? trackRef,
  List<String> gearIds = const [],
}) => RemoteOwnSession(
  id: id,
  sport: 'wing',
  spotId: null,
  startedAt: startedAt,
  durationS: 3600,
  visibility: 'public',
  notes: 'nota dal server',
  feeling: 4,
  conditions: null,
  publishedAt: startedAt.add(const Duration(hours: 2)),
  clientUpdatedAt: startedAt.add(const Duration(hours: 2)),
  metrics: _metricsBlob(),
  metricsVersion: 1,
  trackRef: trackRef,
  trackVersion: 1,
  gearIds: gearIds,
);

void main() {
  late KiteDb db;
  setUp(() => db = KiteDb(NativeDatabase.memory()));
  tearDown(() => db.close());

  SyncService service(FakeSyncApi api) => SyncService(
    db: db,
    api: api,
    autoDrain: false,
    currentUserId: () => 'me',
    now: () => DateTime.utc(2026, 9, 5, 12),
  );

  test('pullOwnSessions ripopola sessioni, traccia e gear su un DB vuoto (N141)', () async {
    final List<int> gz = gzip.encode(
      utf8.encode(jsonEncode([
        {'tMs': 0, 'lat': 37.86, 'lon': 12.46, 'speedMs': 7.0},
      ])),
    );
    final FakeSyncApi api = FakeSyncApi()
      ..ownGear.add(
        const RemoteGear(id: 'gear-1', userId: 'me', kind: 'wing', name: 'Duotone', sizeLabel: '6.0'),
      )
      ..storedTracks['me/s1.json.gz'] = gz
      ..ownSessions.add(
        _ownSession(
          id: 's1',
          startedAt: DateTime.utc(2026, 8, 20, 10),
          trackRef: 'me/s1.json.gz',
          gearIds: const ['gear-1'],
        ),
      );

    final int inserted = await service(api).pullOwnSessions();

    expect(inserted, 1);
    final List<SessionRow> rows = await db.sessionDao.allSessions();
    expect(rows, hasLength(1));
    expect(rows.single.id, 's1');
    expect(rows.single.sport, Sport.wing);
    expect(rows.single.visibility, 'public');
    expect(rows.single.syncStatus, 'synced');
    expect(rows.single.notes, 'nota dal server');
    expect(rows.single.publishedAt, isNotNull);
    // La traccia è stata scaricata e scompattata, non lasciata vuota.
    expect((jsonDecode(rows.single.trackJson) as List), hasLength(1));
    // Gear e link ripristinati.
    expect(await db.select(db.gearItems).get(), hasLength(1));
    expect(await db.select(db.sessionGear).get(), hasLength(1));
  });

  test('pullOwnSessions non sovrascrive mai una sessione già presente in locale (N141)', () async {
    await db.into(db.sessions).insert(
      SessionsCompanion.insert(
        id: 's1',
        sport: Sport.wing,
        startedAt: DateTime.utc(2026, 8, 20, 10),
        durationS: 3600,
        notes: const Value('nota locale'),
        metricsJson: jsonEncode(_metricsBlob()),
        trackJson: '[]',
      ),
    );

    final FakeSyncApi api = FakeSyncApi()
      ..ownSessions.add(_ownSession(id: 's1', startedAt: DateTime.utc(2026, 8, 20, 10)));

    final int inserted = await service(api).pullOwnSessions();

    expect(inserted, 0);
    final SessionRow row = (await db.sessionDao.allSessions()).single;
    expect(row.notes, 'nota locale');
    // Nessun download inutile per una sessione che c'è già.
    expect(api.downloadedTrackRefs, isEmpty);
  });

  test('pullOwnSessions pagina finché il server restituisce righe piene (N141)', () async {
    final FakeSyncApi api = FakeSyncApi();
    for (int i = 0; i < kPullPageSize + 7; i++) {
      api.ownSessions.add(
        _ownSession(id: 's$i', startedAt: DateTime.utc(2026, 8, 20, 10).subtract(Duration(days: i))),
      );
    }

    final int inserted = await service(api).pullOwnSessions();

    expect(inserted, kPullPageSize + 7);
    expect(api.fetchOwnSessionsCalls, 2);
  });

  test('sloggato: pullOwnSessions è un no-op senza toccare la rete', () async {
    final FakeSyncApi api = FakeSyncApi()
      ..ownSessions.add(_ownSession(id: 's1', startedAt: DateTime.utc(2026, 8, 20, 10)));
    final SyncService svc = SyncService(db: db, api: api, autoDrain: false, currentUserId: () => null);

    expect(await svc.pullOwnSessions(), 0);
    expect(api.fetchOwnSessionsCalls, 0);
  });
}
```

e in `test/fixtures/fake_sync_api.dart` (prodotta da E1.4) aggiungi:

```dart
  final List<RemoteOwnSession> ownSessions = [];
  final List<RemoteGear> ownGear = [];
  final Map<String, List<int>> storedTracks = {};
  final List<String> downloadedTrackRefs = [];
  int fetchOwnSessionsCalls = 0;

  @override
  Future<List<RemoteOwnSession>> fetchOwnSessions({
    DateTime? beforeStartedAt,
    String? beforeId,
    int limit = kPullPageSize,
  }) async {
    fetchOwnSessionsCalls++;
    _maybeThrow('fetchOwnSessions');
    final List<RemoteOwnSession> sorted = List.of(ownSessions)
      ..sort((a, b) {
        final int byDate = b.startedAt.compareTo(a.startedAt);
        return byDate != 0 ? byDate : b.id.compareTo(a.id);
      });
    final Iterable<RemoteOwnSession> after = beforeStartedAt == null
        ? sorted
        : sorted.where(
            (s) =>
                s.startedAt.isBefore(beforeStartedAt) ||
                (s.startedAt.isAtSameMomentAs(beforeStartedAt) && s.id.compareTo(beforeId ?? '') < 0),
          );
    return after.take(limit).toList();
  }

  @override
  Future<List<RemoteGear>> fetchOwnGear() async {
    _maybeThrow('fetchOwnGear');
    return List.of(ownGear);
  }

  @override
  Future<List<int>> downloadTrack(String trackRef) async {
    downloadedTrackRefs.add(trackRef);
    _maybeThrow('downloadTrack');
    final List<int>? bytes = storedTracks[trackRef];
    if (bytes == null) throw const SyncPermanentException('404', 'track assente');
    return bytes;
  }
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```
flutter test test/data/sync_pull_test.dart
```

Atteso: `Error: The method 'pullOwnSessions' isn't defined for the class 'SyncService'`, `Undefined name 'kPullPageSize'`, `Couldn't find constructor 'RemoteOwnSession'`.

- [ ] **Step 3: Implementazione minima**

`supabase/migrations/20260905130000_pull_own_sessions.sql`:

```sql
-- "Pull own sessions" (audit N141): dopo un reinstall o un cambio iPhone
-- senza ripristino da backup, il DB Drift locale è vuoto mentre sessions/
-- session_metrics/tracks esistono sul server. Finora nessun metodo di
-- lettura esisteva nel client (sync_api.dart aveva solo scritture), quindi
-- storico, PB, statistiche 30 giorni e gear restavano vuoti per sempre:
-- la promessa "zero perdita dati" (spec §8) non era soddisfatta.
--
-- Una sola RPC keyset-paginata invece di N richieste REST: sessione +
-- metriche + id del gear collegato in una riga. `security invoker`: le RLS
-- (`sessions_own`, `metrics_visible`, `session_gear_visible`) restano in
-- vigore, il filtro `user_id = auth.uid()` è ridondante ma esplicito.
create index if not exists sessions_user_started_id_idx
  on public.sessions (user_id, started_at desc, id desc);

create or replace function public.get_own_sessions(
  p_before_started_at timestamptz default null,
  p_before_id text default null,
  p_limit int default 50
) returns table (
  id text,
  sport text,
  spot_id uuid,
  started_at timestamptz,
  duration_s integer,
  visibility text,
  notes text,
  feeling smallint,
  conditions jsonb,
  published_at timestamptz,
  client_updated_at timestamptz,
  metrics jsonb,
  metrics_version integer,
  track_ref text,
  track_version integer,
  gear_ids text[]
) language sql stable security invoker set search_path = public as $$
  select s.id, s.sport, s.spot_id, s.started_at, s.duration_s, s.visibility, s.notes,
         s.feeling, s.conditions, s.published_at, s.client_updated_at,
         m.metrics, m.metrics_version, m.track_ref, m.track_version,
         coalesce(
           array(select sg.gear_id from public.session_gear sg where sg.session_id = s.id),
           '{}'::text[]
         ) as gear_ids
    from public.sessions s
    left join public.session_metrics m on m.session_id = s.id
   where s.user_id = auth.uid()
     and (
       p_before_started_at is null
       or s.started_at < p_before_started_at
       or (s.started_at = p_before_started_at and s.id < coalesce(p_before_id, ''))
     )
   order by s.started_at desc, s.id desc
   limit least(coalesce(p_limit, 50), 200);
$$;

revoke execute on function public.get_own_sessions(timestamptz, text, int) from public, anon;
grant execute on function public.get_own_sessions(timestamptz, text, int) to authenticated;
```

`tool/sql/smoke_pull_own_sessions.sql`:

```sql
-- Smoke post-push: la funzione esiste, NON è security definer (le RLS devono
-- restare in vigore) e anon non può eseguirla.
select proname, prosecdef from pg_proc where proname = 'get_own_sessions';
select has_function_privilege('anon', 'public.get_own_sessions(timestamptz,text,int)', 'execute') as anon_can_exec;
select has_function_privilege('authenticated', 'public.get_own_sessions(timestamptz,text,int)', 'execute') as auth_can_exec;
select indexname from pg_indexes where tablename = 'sessions' and indexname = 'sessions_user_started_id_idx';
```
Atteso: una riga con `prosecdef = f`, `anon_can_exec = f`, `auth_can_exec = t`, e l'indice presente.

`lib/data/sync/sync_api.dart` — dimensione di pagina e tre metodi nell'interfaccia (dopo `updateSessionMeta`, riga 62):

```dart
/// Righe per pagina di [SyncApi.fetchOwnSessions] — allineato al `p_limit`
/// di `get_own_sessions` (che clampa comunque a 200 lato server).
const int kPullPageSize = 50;
```

```dart
  /// RPC `get_own_sessions` — una pagina di sessioni **proprie**, dalla più
  /// recente, con metriche e id del gear collegato. Cursore keyset esclusivo
  /// su `(started_at, id)`: `null` per la prima pagina. Serve al ripristino
  /// dello storico dopo un reinstall (N141); non tocca mai le sessioni di
  /// altri utenti (RLS `sessions_own`, la funzione è `security invoker`).
  Future<List<RemoteOwnSession>> fetchOwnSessions({
    DateTime? beforeStartedAt,
    String? beforeId,
    int limit,
  });

  /// Tutto il gear dell'utente (`gear` RLS `gear_own`) — il catalogo locale
  /// va ripopolato prima di ricollegarlo alle sessioni scaricate.
  Future<List<RemoteGear>> fetchOwnGear();

  /// Scarica dal bucket privato `tracks` l'oggetto a [trackRef] (il valore
  /// di `session_metrics.track_ref`, scritto da [uploadTrack] e finora mai
  /// riletto). Restituisce i byte gzip *non* scompattati: la decompressione
  /// avviene fuori dall'isolate UI.
  Future<List<int>> downloadTrack(String trackRef);
```

e la classe di trasporto in fondo al file:

```dart
/// Una riga di `get_own_sessions`: la sessione, il suo blob metriche
/// versionato, il riferimento alla traccia e gli id del gear collegato.
class RemoteOwnSession {
  const RemoteOwnSession({
    required this.id,
    required this.sport,
    required this.spotId,
    required this.startedAt,
    required this.durationS,
    required this.visibility,
    required this.notes,
    required this.feeling,
    required this.conditions,
    required this.publishedAt,
    required this.clientUpdatedAt,
    required this.metrics,
    required this.metricsVersion,
    required this.trackRef,
    required this.trackVersion,
    required this.gearIds,
  });

  factory RemoteOwnSession.fromJson(Map<String, dynamic> row) => RemoteOwnSession(
    id: row['id'] as String,
    sport: row['sport'] as String,
    spotId: row['spot_id'] as String?,
    startedAt: DateTime.parse(row['started_at'] as String).toUtc(),
    durationS: (row['duration_s'] as num).toInt(),
    visibility: row['visibility'] as String,
    notes: row['notes'] as String?,
    feeling: (row['feeling'] as num?)?.toInt(),
    conditions: (row['conditions'] as Map?)?.cast<String, dynamic>(),
    publishedAt: row['published_at'] == null
        ? null
        : DateTime.parse(row['published_at'] as String).toUtc(),
    clientUpdatedAt: row['client_updated_at'] == null
        ? null
        : DateTime.parse(row['client_updated_at'] as String).toUtc(),
    metrics: (row['metrics'] as Map?)?.cast<String, dynamic>(),
    metricsVersion: (row['metrics_version'] as num?)?.toInt() ?? 1,
    trackRef: row['track_ref'] as String?,
    trackVersion: (row['track_version'] as num?)?.toInt() ?? 1,
    gearIds: (row['gear_ids'] as List<dynamic>?)?.cast<String>() ?? const [],
  );

  final String id;
  final String sport;
  final String? spotId;
  final DateTime startedAt;
  final int durationS;
  final String visibility;
  final String? notes;
  final int? feeling;
  final Map<String, dynamic>? conditions;
  final DateTime? publishedAt;
  final DateTime? clientUpdatedAt;

  /// `null` se `session_metrics` non ha (ancora) una riga per la sessione —
  /// una pubblicazione interrotta prima della RPC atomica di E1.4. La
  /// sessione viene saltata invece di essere inserita con metriche finte.
  final Map<String, dynamic>? metrics;
  final int metricsVersion;
  final String? trackRef;
  final int trackVersion;
  final List<String> gearIds;
}
```

`lib/data/sync/supabase_sync_api.dart` — tre implementazioni (dopo `updateSessionMeta`, riga 98):

```dart
  @override
  Future<List<RemoteOwnSession>> fetchOwnSessions({
    DateTime? beforeStartedAt,
    String? beforeId,
    int limit = kPullPageSize,
  }) => _guarded(() async {
    final dynamic result = await _client.rpc(
      'get_own_sessions',
      params: {
        'p_before_started_at': beforeStartedAt?.toUtc().toIso8601String(),
        'p_before_id': beforeId,
        'p_limit': limit,
      },
    );
    return [
      for (final Map<String, dynamic> row in (result as List).cast<Map<String, dynamic>>())
        RemoteOwnSession.fromJson(row),
    ];
  });

  @override
  Future<List<RemoteGear>> fetchOwnGear() => _guarded(() async {
    final List<Map<String, dynamic>> rows = await _client
        .from('gear')
        .select('id,user_id,kind,name,size_label');
    return [
      for (final Map<String, dynamic> row in rows)
        RemoteGear(
          id: row['id'] as String,
          userId: row['user_id'] as String,
          kind: row['kind'] as String,
          name: row['name'] as String,
          sizeLabel: (row['size_label'] as String?) ?? '',
        ),
    ];
  });

  @override
  Future<List<int>> downloadTrack(String trackRef) => _guarded(() async {
    final Uint8List bytes = await _client.storage.from('tracks').download(trackRef);
    return bytes;
  });
```

`lib/data/session_dao.dart` — tre metodi (dopo `insertFullSessionEncoded`, E1.3):

```dart
  /// Inserimento di una sessione **scaricata dal server** (N141). Come
  /// [insertFullSessionEncoded] è `insertOrIgnore` (first-write-wins: una
  /// riga locale con le sue annotazioni non viene mai sovrascritta), ma
  /// scrive anche le colonne di pubblicazione, che l'ingest dal watch non
  /// conosce: `visibility`, `publishedAt`, `clientUpdatedAt`,
  /// `syncStatus = 'synced'`, `publishedByUserId`, `conditionsJson`.
  Future<void> insertPulledSession({
    required String id,
    required Sport sport,
    required DateTime startedAt,
    required int durationS,
    required String metricsJson,
    required String trackJson,
    required int metricsVersion,
    required int trackVersion,
    required String visibility,
    required String ownerUserId,
    String? spotId,
    String? notes,
    int? feeling,
    String? conditionsJson,
    DateTime? publishedAt,
    DateTime? clientUpdatedAt,
  }) {
    return into(sessions).insert(
      SessionsCompanion.insert(
        id: id,
        sport: sport,
        startedAt: startedAt,
        durationS: durationS,
        metricsJson: metricsJson,
        trackJson: trackJson,
        metricsVersion: Value(metricsVersion),
        trackVersion: Value(trackVersion),
        visibility: Value(visibility),
        publishedAt: Value(publishedAt),
        clientUpdatedAt: Value(clientUpdatedAt),
        syncStatus: const Value('synced'),
        publishedByUserId: Value(ownerUserId),
        spotId: Value(spotId),
        notes: Value(notes),
        feeling: Value(feeling),
        conditionsJson: Value(conditionsJson),
      ),
      mode: InsertMode.insertOrIgnore,
    );
  }

  Future<void> upsertPulledGear(List<RemoteGear> items) async {
    for (final RemoteGear g in items) {
      await into(gearItems).insert(
        GearItemsCompanion.insert(id: g.id, kind: g.kind, name: g.name, sizeLabel: g.sizeLabel),
        mode: InsertMode.insertOrIgnore,
      );
    }
  }

  Future<void> linkPulledGear(String sessionId, List<String> gearIds) async {
    for (final String gearId in gearIds) {
      await into(attachedDb.sessionGear).insert(
        SessionGearCompanion.insert(sessionId: sessionId, gearId: gearId),
        mode: InsertMode.insertOrIgnore,
      );
    }
  }
```

(`SessionGear` va aggiunta a `@DriftAccessor(tables: [Sessions, GearItems, SessionGear])` — c'è già, riga 12 — quindi `sessionGear` è direttamente accessibile e `attachedDb.` non serve: usa `into(sessionGear)`. `import 'sync/sync_api.dart' show RemoteGear;` in testa al DAO.)

`lib/data/sync/sync_service.dart` — nuovo metodo pubblico (dopo `resumeAfterAuth`, riga 90):

```dart
  bool _pulling = false;

  /// Ripopola il DB locale dalle sessioni già pubblicate sul server
  /// (N141 — reinstall o nuovo iPhone senza ripristino da backup: il watch
  /// cancella il payload dopo l'ack, `TransferOutbox.swift:59-65`, quindi il
  /// server è l'unica copia rimasta). Restituisce quante sessioni ha
  /// inserito.
  ///
  /// Regole: mai sovrascrivere una riga locale (le annotazioni locali
  /// vincono sempre — stessa first-write-wins di `insertFullSession`); una
  /// sessione senza blob metriche, o con un blob che il parser versionato
  /// rifiuta, viene saltata e loggata invece di essere inserita con numeri
  /// inventati; una traccia mancante o non scaricabile non impedisce il
  /// recupero della sessione (traccia vuota = "nessun tracciato", non un
  /// tracciato finto).
  Future<int> pullOwnSessions() async {
    final String? userId = _currentUserId();
    if (userId == null || _authPaused || _pulling) return 0;
    _pulling = true;
    var inserted = 0;
    try {
      await db.sessionDao.upsertPulledGear(await api.fetchOwnGear());

      DateTime? beforeStartedAt;
      String? beforeId;
      while (true) {
        final List<RemoteOwnSession> rows = await api.fetchOwnSessions(
          beforeStartedAt: beforeStartedAt,
          beforeId: beforeId,
          limit: kPullPageSize,
        );
        if (rows.isEmpty) break;
        for (final RemoteOwnSession row in rows) {
          if (await _insertPulled(row, userId)) inserted++;
        }
        beforeStartedAt = rows.last.startedAt;
        beforeId = rows.last.id;
        if (rows.length < kPullPageSize) break;
      }
    } on SyncAuthException catch (e, st) {
      _authPaused = true;
      KiteLog.warn('sync', 'pullOwnSessions: sessione non valida', error: e, stackTrace: st);
    } catch (e, st) {
      // Best-effort: un pull fallito non deve impedire l'uso dell'app né
      // bloccare il worker di scrittura; riparte al prossimo sign-in.
      KiteLog.warn('sync', 'pullOwnSessions fallito', error: e, stackTrace: st);
    } finally {
      _pulling = false;
    }
    return inserted;
  }

  /// `true` se la riga è stata davvero inserita.
  Future<bool> _insertPulled(RemoteOwnSession row, String userId) async {
    if (await db.sessionDao.metaById(row.id) != null) return false;

    final Map<String, dynamic>? blob = row.metrics;
    if (blob == null) {
      KiteLog.warn('sync', 'pull: sessione ${row.id} senza session_metrics, saltata');
      return false;
    }
    final Map<String, dynamic> metricsJson = Map<String, dynamic>.of(blob)..remove('v');
    try {
      // Solo validazione: se il blob non è leggibile con la sua versione,
      // meglio nessuna sessione che una con metriche inventate.
      SessionMetrics.fromJson(metricsJson, version: row.metricsVersion);
    } catch (e, st) {
      KiteLog.warn('sync', 'pull: metriche illeggibili per ${row.id}', error: e, stackTrace: st);
      return false;
    }

    String trackJson = '[]';
    final String? trackRef = row.trackRef;
    if (trackRef != null) {
      try {
        final List<int> gz = await api.downloadTrack(trackRef);
        trackJson = await Isolate.run(() => utf8.decode(gzip.decode(gz)));
      } catch (e, st) {
        KiteLog.warn('sync', 'pull: traccia $trackRef non scaricata', error: e, stackTrace: st);
      }
    }

    await db.sessionDao.insertPulledSession(
      id: row.id,
      sport: Sport.fromName(row.sport),
      startedAt: row.startedAt,
      durationS: row.durationS,
      metricsJson: jsonEncode(metricsJson),
      trackJson: trackJson,
      metricsVersion: row.metricsVersion,
      trackVersion: row.trackVersion,
      visibility: row.visibility,
      ownerUserId: userId,
      spotId: row.spotId,
      notes: row.notes,
      feeling: row.feeling,
      conditionsJson: row.conditions == null ? null : jsonEncode(row.conditions),
      publishedAt: row.publishedAt,
      clientUpdatedAt: row.clientUpdatedAt,
    );
    await db.sessionDao.linkPulledGear(row.id, row.gearIds);
    return true;
  }
```

(aggiungi in testa `import 'dart:isolate';`, `import '../../core/kite_log.dart';` e `import '../../domain/sport.dart';`.)

`lib/data/remote/supabase_providers.dart` — nel listener di `syncResumeProvider` (righe 88-98), dopo `unawaited(sync.drainOnce());`:

```dart
    // N141: il primo evento auth dopo l'avvio è anche quello del ripristino
    // di sessione, quindi questa è l'unica sede necessaria — a DB pieno il
    // pull inserisce 0 righe e costa una RPC.
    unawaited(sync.pullOwnSessions());
```

- [ ] **Step 4: Esegui e verifica che passi**

```
tool/db.sh psql -v ON_ERROR_STOP=1 -c begin -f supabase/migrations/20260905130000_pull_own_sessions.sql -c rollback
tool/db.sh push
tool/db.sh psql -f tool/sql/smoke_pull_own_sessions.sql
flutter test test/data/sync_pull_test.dart test/data/sync_service_test.dart test/data/sync_resume_provider_test.dart
flutter analyze && flutter test
```

Atteso: la migration passa in dry-run e in push, lo smoke stampa `prosecdef = f` / `anon_can_exec = f` / `auth_can_exec = t` e l'indice, tutti i test verdi.

- [ ] **Step 5: Commit**

```
git add supabase/migrations/20260905130000_pull_own_sessions.sql tool/sql/smoke_pull_own_sessions.sql \
        lib/data/sync/sync_api.dart lib/data/sync/supabase_sync_api.dart lib/data/sync/sync_service.dart \
        lib/data/session_dao.dart lib/data/remote/supabase_providers.dart \
        test/fixtures/fake_sync_api.dart test/data/sync_pull_test.dart
git commit -m "feat(sync): pull delle proprie sessioni dal server, storico e gear ripopolati dopo un reinstall

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E1.17: Contract test delle Supabase*Api — le stringhe PostgREST finalmente verificate

**Chiude:** N0
**Files:**
- Create: `test/fixtures/mock_supabase.dart`, `test/data/supabase_contract_test.dart`
- Modify: nessun file di `lib/` (test-only; se un'asserzione fallisce si corregge la query, non il test)
- Test: `test/data/supabase_contract_test.dart`
**Interfaces:**
- Consumes: `SupabaseFeedApi(SupabaseClient)`, `SupabaseProfileApi`, `SupabaseSpotApi`, `SupabaseSpotGroupApi`, `SupabaseLeaderboardApi`, `SupabaseWeatherApi`; `CommentCursor` / `FeedRepository.commentPageSize` (E1.15); `FeedCursor` (esistente); `SupabaseSyncApi.fetchOwnSessions` (E1.16). `package:http` è già dipendenza diretta (`pubspec.yaml:47`), quindi `package:http/testing.dart` (`MockClient`) è disponibile senza aggiungere nulla.
- Produces: `class CapturedRequest { String method; Uri url; Map<String,String> headers; String body; String? param(String); Map<String,dynamic> get json; }`; `class MockSupabase { MockSupabase(http.Response Function(CapturedRequest) respond); SupabaseClient client; List<CapturedRequest> requests; CapturedRequest get single; Future<void> dispose(); }`; helper `jsonRows(List<Map<String,dynamic>>)`, `jsonObject(Map<String,dynamic>)`, `headCount(int)`.

Perché serve: il commit `18a573a` («feed ambiguo (300)») documenta che l'embed `profiles!inner` ambiguo (PGRST201, HTTP 300) è stato scoperto **solo in produzione**, con 360 test verdi. Ogni `Supabase*Api` reale è oggi coperta unicamente da una `Fake*Api`, quindi nessun test tocca mai la stringa `select`/`or`/`order`/`rpc` che finisce davvero sul filo. Questi contract test costruiscono un `SupabaseClient` con un `MockClient` di `package:http` e asseriscono su URL, query params e header — nessuna rete, nessun Docker.

Il complemento "integration contro `supabase start`" resta fuori (Docker non è avviato su questa macchina, brief §Stato verificato): la regressione da prevenire è la stringa sbagliata, e quella è interamente verificabile qui.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/fixtures/mock_supabase.dart` (nuovo):

```dart
/// Un `SupabaseClient` vero con un `MockClient` di `package:http` al posto
/// del socket: le query PostgREST/RPC/Functions vengono costruite dal
/// pacchetto reale (stessi encoder, stessi header) e catturate qui, così un
/// test può asserire sulla stringa che finirebbe davvero sul filo (N0).
library;

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class CapturedRequest {
  const CapturedRequest({
    required this.method,
    required this.url,
    required this.headers,
    required this.body,
  });

  final String method;
  final Uri url;
  final Map<String, String> headers;
  final String body;

  /// Primo valore del query param [name] (`null` se assente).
  String? param(String name) => url.queryParameters[name];

  /// Tutti i valori del query param [name] (PostgREST ne appende più d'uno
  /// per `eq`/`or` sulla stessa colonna).
  List<String> params(String name) => url.queryParametersAll[name] ?? const [];

  Map<String, dynamic> get json => (jsonDecode(body) as Map).cast<String, dynamic>();

  @override
  String toString() => '$method ${url.path}?${url.query}';
}

class MockSupabase {
  MockSupabase(this._respond) {
    client = SupabaseClient(
      baseUrl,
      'test-anon-key',
      httpClient: MockClient(_handle),
      // Niente timer di auto-refresh né retry: il test deve fare esattamente
      // una richiesta e finire senza timer pendenti.
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      postgrestOptions: const PostgrestClientOptions(retryEnabled: false),
    );
  }

  static const String baseUrl = 'https://contract.test';

  final http.Response Function(CapturedRequest request) _respond;
  final List<CapturedRequest> requests = [];
  late final SupabaseClient client;

  CapturedRequest get single => requests.single;

  Future<http.Response> _handle(http.Request request) async {
    final CapturedRequest captured = CapturedRequest(
      method: request.method,
      url: request.url,
      headers: Map<String, String>.of(request.headers),
      body: request.body,
    );
    requests.add(captured);
    final http.Response response = _respond(captured);
    // `postgrest` legge `response.request!.method` per distinguere HEAD:
    // la Response va ricostruita con la request originale allegata.
    return http.Response.bytes(
      response.bodyBytes,
      response.statusCode,
      request: request,
      headers: response.headers,
    );
  }

  Future<void> dispose() => client.dispose();
}

http.Response jsonRows(List<Map<String, dynamic>> rows) =>
    http.Response(jsonEncode(rows), 200, headers: const {'content-type': 'application/json'});

http.Response jsonObject(Map<String, dynamic> row) =>
    http.Response(jsonEncode(row), 200, headers: const {'content-type': 'application/json'});

/// Risposta di un `.count(CountOption.exact)` — HEAD, corpo vuoto, il numero
/// sta nell'header `content-range` (chiave minuscola: è così che `postgrest`
/// la cerca).
http.Response headCount(int count) =>
    http.Response('', 200, headers: {'content-range': '0-0/$count'});
```

`test/data/supabase_contract_test.dart` (nuovo):

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/community/feed_repository.dart';
import 'package:kite/data/community/leaderboard_providers.dart';
import 'package:kite/data/community/profile_repository.dart';
import 'package:kite/data/community/spot_repository.dart';
import 'package:kite/data/community/weather_providers.dart';
import 'package:kite/data/sync/supabase_sync_api.dart';

import '../fixtures/mock_supabase.dart';

void main() {
  group('SupabaseFeedApi', () {
    test('fetchFeedPage: embed disambiguato, keyset composito, ordine e limit', () async {
      final MockSupabase mock = MockSupabase((_) => jsonRows(const []));
      addTearDown(mock.dispose);

      await SupabaseFeedApi(mock.client).fetchFeedPage(
        before: FeedCursor(startedAt: DateTime.utc(2026, 9, 1, 8, 30), id: 'sess-9'),
        limit: 21,
      );

      final CapturedRequest req = mock.single;
      expect(req.method, 'GET');
      expect(req.url.path, '/rest/v1/sessions');
      // PGRST201 (HTTP 300) in produzione: `profiles!inner` da solo è ambiguo
      // da quando anche `reactions` ha una FK verso `profiles`. L'hint sul
      // nome del vincolo è l'unica forma che il server accetta.
      expect(req.param('select'), contains('profiles!sessions_user_id_fkey!inner(username,display_name,avatar_url)'));
      expect(req.param('select'), contains('session_metrics(max_jump_m,max_speed_kn,jump_count,foil_time_s)'));
      expect(req.param('select'), contains('reactions(count)'));
      expect(req.param('select'), isNot(contains('session_metrics(*)')));
      expect(
        req.params('or').single,
        '(started_at.lt.2026-09-01T08:30:00.000Z,and(started_at.eq.2026-09-01T08:30:00.000Z,id.lt.sess-9))',
      );
      expect(req.param('order'), 'started_at.desc.nullslast,id.desc.nullslast');
      expect(req.param('limit'), '21');
    });

    test('fetchComments: keyset, limit e avatar nel profilo embeddato', () async {
      final MockSupabase mock = MockSupabase((_) => jsonRows(const []));
      addTearDown(mock.dispose);

      await SupabaseFeedApi(mock.client).fetchComments(
        'sess-1',
        before: CommentCursor(createdAt: DateTime.utc(2026, 9, 1, 9), id: 'c-9'),
        limit: FeedRepository.commentPageSize + 1,
      );

      final CapturedRequest req = mock.single;
      expect(req.url.path, '/rest/v1/comments');
      expect(req.param('select'), contains('profiles!inner(username,display_name,avatar_url)'));
      expect(req.param('select'), contains('sessions(user_id)'));
      expect(req.params('session_id').single, 'eq.sess-1');
      expect(req.params('or').single, contains('created_at.lt.2026-09-01T09:00:00.000Z'));
      expect(req.param('order'), 'created_at.desc.nullslast,id.desc.nullslast');
      expect(req.param('limit'), '51');
    });

    test('addReaction: insert sulla tabella reactions con le due colonne della PK', () async {
      final MockSupabase mock = MockSupabase((_) => jsonRows(const []));
      addTearDown(mock.dispose);

      await SupabaseFeedApi(mock.client).addReaction(sessionId: 'sess-1', userId: 'u1');

      final CapturedRequest req = mock.single;
      expect(req.method, 'POST');
      expect(req.url.path, '/rest/v1/reactions');
      expect(req.json, {'session_id': 'sess-1', 'user_id': 'u1'});
    });
  });

  group('SupabaseProfileApi', () {
    test('fetchProfile: colonne esatte e maybeSingle', () async {
      final MockSupabase mock = MockSupabase((_) => jsonRows([
        {'id': 'u1', 'username': 'sofia'},
      ]));
      addTearDown(mock.dispose);

      final Map<String, dynamic>? row = await SupabaseProfileApi(mock.client).fetchProfile('u1');

      expect(row!['username'], 'sofia');
      final CapturedRequest req = mock.single;
      expect(req.url.path, '/rest/v1/profiles');
      expect(req.param('select'), 'id,username,display_name,avatar_url,home_spot_id,level,sports');
      expect(req.params('id').single, 'eq.u1');
    });

    test('countFollowers/countFollowing: HEAD con Prefer count=exact sulle colonne giuste', () async {
      final MockSupabase mock = MockSupabase((_) => headCount(7));
      addTearDown(mock.dispose);

      final int followers = await SupabaseProfileApi(mock.client).countFollowers('u1');
      final int following = await SupabaseProfileApi(mock.client).countFollowing('u1');

      expect(followers, 7);
      expect(following, 7);
      expect(mock.requests, hasLength(2));
      expect(mock.requests.first.method, 'HEAD');
      expect(mock.requests.first.headers['Prefer'], 'count=exact');
      expect(mock.requests.first.params('followee_id').single, 'eq.u1');
      expect(mock.requests.last.params('follower_id').single, 'eq.u1');
    });
  });

  group('SupabaseSpotApi / SupabaseSpotGroupApi', () {
    test('searchByName: ilike con i wildcard, order e limit', () async {
      final MockSupabase mock = MockSupabase((_) => jsonRows(const []));
      addTearDown(mock.dispose);

      await SupabaseSpotApi(mock.client).searchByName('stagno', limit: 20);

      final CapturedRequest req = mock.single;
      expect(req.url.path, '/rest/v1/spots');
      expect(req.param('select'), 'id,name,lat,lon,country');
      expect(req.params('name').single, 'ilike.%stagno%');
      // NB: `spot_repository.dart:57` chiama `.order('name')` e in postgrest
      // il default è `ascending: false` — l'ordine reale è quindi Z→A. Il
      // test fotografa la stringa che il server riceve oggi; se si decide di
      // ordinare A→Z va cambiata la query (`ascending: true`) e poi questa
      // riga, mai solo questa riga.
      expect(req.param('order'), 'name.desc.nullslast');
      expect(req.param('limit'), '20');
    });

    test('joinGroup: rpc join_spot_group con il parametro nominato dal server', () async {
      final MockSupabase mock = MockSupabase((_) => jsonObject(const {'value': 'group-1'}));
      addTearDown(mock.dispose);

      try {
        await SupabaseSpotGroupApi(mock.client).joinGroup('spot-1');
      } on TypeError {
        // `join_spot_group` restituisce un `text` scalare: il cast del corpo
        // finto non è ciò che questo test verifica.
      }

      final CapturedRequest req = mock.single;
      expect(req.method, 'POST');
      expect(req.url.path, '/rest/v1/rpc/join_spot_group');
      expect(req.json, {'p_spot_id': 'spot-1'});
    });
  });

  group('SupabaseLeaderboardApi', () {
    test('get_leaderboard/get_my_rank: nomi e forma dei parametri della RPC', () async {
      final MockSupabase mock = MockSupabase((_) => jsonRows(const []));
      addTearDown(mock.dispose);

      await SupabaseLeaderboardApi(mock.client).fetchLeaderboard(
        period: 'month',
        sport: 'kite',
        metric: 'max_jump_m',
        spotId: null,
        limit: 50,
      );
      await SupabaseLeaderboardApi(mock.client).fetchMyRank(
        period: 'month',
        sport: 'kite',
        metric: 'max_jump_m',
        spotId: 'spot-1',
      );

      expect(mock.requests.first.url.path, '/rest/v1/rpc/get_leaderboard');
      expect(mock.requests.first.json, {
        'p_period': 'month',
        'p_sport': 'kite',
        'p_metric': 'max_jump_m',
        // `null` esplicito = classifica globale: non deve sparire dal body.
        'p_spot': null,
        'p_limit': 50,
      });
      expect(mock.requests.last.url.path, '/rest/v1/rpc/get_my_rank');
      expect(mock.requests.last.json, {
        'p_period': 'month',
        'p_sport': 'kite',
        'p_metric': 'max_jump_m',
        'p_spot': 'spot-1',
      });
    });
  });

  group('SupabaseWeatherApi', () {
    test('invoke weather: GET su /functions/v1/weather con lat/lon in query', () async {
      final MockSupabase mock = MockSupabase(
        (_) => jsonObject(const {
          'hourly': [
            {'time': '2026-09-05T12:00:00Z', 'windKn': 18, 'gustKn': 24, 'dirDeg': 160},
          ],
        }),
      );
      addTearDown(mock.dispose);

      final List<Map<String, dynamic>> hourly =
          await SupabaseWeatherApi(mock.client).fetchHourly(lat: 37.86, lon: 12.46);

      expect(hourly.single['windKn'], 18);
      final CapturedRequest req = mock.single;
      expect(req.method, 'GET');
      expect(req.url.path, '/functions/v1/weather');
      expect(req.param('lat'), '37.86');
      expect(req.param('lon'), '12.46');
    });
  });

  group('SupabaseSyncApi', () {
    test('get_own_sessions: cursore keyset serializzato in UTC ISO-8601', () async {
      final MockSupabase mock = MockSupabase((_) => jsonRows(const []));
      addTearDown(mock.dispose);

      await SupabaseSyncApi(mock.client).fetchOwnSessions(
        beforeStartedAt: DateTime.utc(2026, 8, 20, 10),
        beforeId: 's9',
        limit: 50,
      );

      final CapturedRequest req = mock.single;
      expect(req.url.path, '/rest/v1/rpc/get_own_sessions');
      expect(req.json, {
        'p_before_started_at': '2026-08-20T10:00:00.000Z',
        'p_before_id': 's9',
        'p_limit': 50,
      });
    });
  });
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```
flutter test test/data/supabase_contract_test.dart
```

Atteso, prima di aver creato `test/fixtures/mock_supabase.dart`: `Error: Error when reading '../fixtures/mock_supabase.dart': No such file or directory`. Con il fixture presente ma un'asserzione sbagliata (es. `order` senza `.nullslast`): `Expected: 'started_at.desc' Actual: 'started_at.desc.nullslast'` — è il segnale che il test sta leggendo la stringa vera, non una riscritta a mano.

- [ ] **Step 3: Implementazione minima**

Nessuna modifica a `lib/`: le query attuali sono già corrette e il task le blinda. L'unico aggiustamento previsto è nelle asserzioni, da allineare *una volta sola* alla stringa reale osservata al primo run — e da quel momento ogni cambio di `select`/`or`/`order`/`rpc` fa fallire il test invece di rompere la produzione.

Se un'asserzione fallisce perché la query è davvero sbagliata (per esempio `select` senza l'hint di FK, o `p_spot` che sparisce dal body quando è `null`), si corregge la **query**, non il test.

- [ ] **Step 4: Esegui e verifica che passi**

```
flutter test test/data/supabase_contract_test.dart
flutter analyze && flutter test
```

Atteso: 12 test verdi, nessun timer pendente (`autoRefreshToken: false` + `mock.dispose()` in `addTearDown`), zero richieste di rete reali.

- [ ] **Step 5: Commit**

```
git add test/fixtures/mock_supabase.dart test/data/supabase_contract_test.dart
git commit -m "test(supabase): contract test su select/or/order/rpc di feed, profilo, spot, gruppo, classifica, meteo e pull

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```
