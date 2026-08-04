// Verifica la migrazione dello schema Drift v1 -> v2 (T2 fase 2):
// - sport passa da index intero a testo per OGNI valore dell'enum;
// - i dati preesistenti (sessioni, gear, link session_gear) restano intatti;
// - le nuove colonne su Sessions ricevono i default previsti;
// - le FK dichiarate vengono davvero enforced dopo l'apertura (PRAGMA
//   foreign_keys = ON in beforeOpen).
//
// Non usa gli helper generati di drift_dev schema-verification: costruisce
// a mano un DB in-memory con il DDL v1 (ricavato da `git show
// 16614c6:lib/data/db.g.dart`), inserisce righe campione via SQL raw, poi
// apre KiteDb sopra quella stessa connessione sqlite3 — l'apertura
// attraverso KiteDb.schemaVersion (2) fa scattare `onUpgrade(1, 2)`.
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/domain/sport.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite3;

/// DDL dello schema v1 (Sessions.sport INTEGER, nessuna colonna sync,
/// nessuna SyncOutbox). Nomi tabella/colonna snake_case come generati da
/// drift per le classi Table di `lib/data/db.dart` prima di questo task.
const _v1Ddl = '''
CREATE TABLE IF NOT EXISTS sessions (
  id TEXT NOT NULL,
  sport INTEGER NOT NULL,
  started_at INTEGER NOT NULL,
  duration_s INTEGER NOT NULL,
  spot_name TEXT,
  notes TEXT,
  metrics_json TEXT NOT NULL,
  track_json TEXT NOT NULL,
  PRIMARY KEY (id)
);

CREATE TABLE IF NOT EXISTS gear_items (
  id TEXT NOT NULL,
  kind TEXT NOT NULL,
  name TEXT NOT NULL,
  size_label TEXT NOT NULL,
  PRIMARY KEY (id)
);

CREATE TABLE IF NOT EXISTS session_gear (
  session_id TEXT NOT NULL REFERENCES sessions (id),
  gear_id TEXT NOT NULL REFERENCES gear_items (id),
  PRIMARY KEY (session_id, gear_id)
);
''';

// Timestamp a precisione di secondo: drift (senza storeDateTimeAsText)
// salva i DateTime come unix seconds, quindi valori con millisecondi
// azzerati vanno e vengono senza arrotondamenti da verificare a parte.
final _kiteStartedAt = DateTime.utc(2026, 1, 10, 8, 0);
final _wingStartedAt = DateTime.utc(2026, 2, 3, 14, 30);

int _epochSeconds(DateTime dt) => dt.millisecondsSinceEpoch ~/ 1000;

/// Crea una connessione sqlite3 in-memory con lo schema v1 popolato a
/// mano: una sessione per OGNI valore dell'enum Sport (index 0 = kite,
/// index 1 = wing — ordine reale di `lib/domain/sport.dart`), un gear
/// item e un link session_gear valido. Imposta anche `user_version = 1`
/// così drift, aprendo con `schemaVersion => 2`, esegue `onUpgrade(1, 2)`
/// invece di trattarlo come DB nuovo.
sqlite3.Database _openV1Database() {
  final raw = sqlite3.sqlite3.openInMemory();
  raw.execute(_v1Ddl);

  raw.execute(
    'INSERT INTO sessions '
    '(id, sport, started_at, duration_s, spot_name, notes, metrics_json, track_json) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
    [
      'session-kite',
      0, // Sport.kite.index
      _epochSeconds(_kiteStartedAt),
      1800,
      'Talamone',
      'buona sessione',
      '{"topSpeedKt":22.5}',
      '[]',
    ],
  );
  raw.execute(
    'INSERT INTO sessions '
    '(id, sport, started_at, duration_s, spot_name, notes, metrics_json, track_json) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
    [
      'session-wing',
      1, // Sport.wing.index
      _epochSeconds(_wingStartedAt),
      900,
      null,
      null,
      '{}',
      '[]',
    ],
  );

  raw.execute(
    'INSERT INTO gear_items (id, kind, name, size_label) VALUES (?, ?, ?, ?)',
    ['gear-1', 'kite', 'Rebel', '9m'],
  );
  raw.execute(
    'INSERT INTO session_gear (session_id, gear_id) VALUES (?, ?)',
    ['session-kite', 'gear-1'],
  );

  raw.execute('PRAGMA user_version = 1;');
  return raw;
}

void main() {
  late sqlite3.Database raw;
  late KiteDb db;

  setUp(() {
    raw = _openV1Database();
    db = KiteDb(NativeDatabase.opened(raw));
  });

  tearDown(() => db.close());

  test('migrazione v1 -> v2: dati intatti + sport testuale per ogni enum', () async {
    final rows = {for (final r in await db.sessionDao.allSessions()) r.id: r};

    expect(rows.keys, containsAll(['session-kite', 'session-wing']));

    final kite = rows['session-kite']!;
    expect(kite.sport, Sport.kite);
    // drift legge i DateTime dagli unix seconds come ora locale (nessun
    // isUtc): normalizziamo con toUtc() per confrontare lo stesso istante
    // indipendentemente dal fuso della macchina che esegue il test.
    expect(kite.startedAt.toUtc(), _kiteStartedAt);
    expect(kite.durationS, 1800);
    expect(kite.spotName, 'Talamone');
    expect(kite.notes, 'buona sessione');
    expect(kite.metricsJson, '{"topSpeedKt":22.5}');
    expect(kite.trackJson, '[]');

    final wing = rows['session-wing']!;
    expect(wing.sport, Sport.wing);
    expect(wing.startedAt.toUtc(), _wingStartedAt);
    expect(wing.durationS, 900);
    expect(wing.spotName, isNull);
    expect(wing.notes, isNull);
  });

  test('migrazione v1 -> v2: default sulle nuove colonne Sessions', () async {
    final rows = {for (final r in await db.sessionDao.allSessions()) r.id: r};
    for (final row in rows.values) {
      expect(row.spotId, isNull);
      expect(row.visibility, 'private');
      expect(row.publishedAt, isNull);
      expect(row.clientUpdatedAt, isNull);
      expect(row.syncStatus, 'local');
      expect(row.feeling, isNull);
      expect(row.metricsVersion, 1);
      expect(row.trackVersion, 1);
    }
  });

  test('migrazione v1 -> v2: gear item e link session_gear intatti', () async {
    final gear = await db.select(db.gearItems).get();
    expect(gear, hasLength(1));
    expect(gear.single.id, 'gear-1');
    expect(gear.single.kind, 'kite');
    expect(gear.single.name, 'Rebel');
    expect(gear.single.sizeLabel, '9m');

    final links = await db.select(db.sessionGear).get();
    expect(links, hasLength(1));
    expect(links.single.sessionId, 'session-kite');
    expect(links.single.gearId, 'gear-1');
  });

  test('migrazione v1 -> v2: nuova tabella SyncOutbox vuota e utilizzabile', () async {
    expect(await db.select(db.syncOutbox).get(), isEmpty);

    await db.into(db.syncOutbox).insert(
          SyncOutboxCompanion.insert(
            kind: 'publish_session',
            refId: 'session-kite',
            createdAt: DateTime.utc(2026, 3, 1),
          ),
        );
    final rows = await db.select(db.syncOutbox).get();
    expect(rows, hasLength(1));
    expect(rows.single.attempts, 0);
    expect(rows.single.lastError, isNull);
  });

  test('PRAGMA foreign_keys = ON: insert orfano in session_gear fallisce', () async {
    // Forza l'apertura (migrazione + beforeOpen) prima dell'insert orfano.
    await db.sessionDao.allSessions();

    await expectLater(
      () => db.into(db.sessionGear).insert(
            const SessionGearCompanion(
              sessionId: Value('does-not-exist'),
              gearId: Value('gear-1'),
            ),
          ),
      throwsA(isA<sqlite3.SqliteException>()),
    );
  });
}
