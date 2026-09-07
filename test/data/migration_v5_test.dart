// Migrazione v4 -> v5 (E5.8): colonna nullable `device_model` su Sessions.
// Copre anche la catena v1 -> v5 in un solo `onUpgrade(1, 5)`: il blocco
// `from < 2` ricrea `sessions` con lo schema CORRENTE (drift TableMigration),
// quindi deve già dichiarare `deviceModel` fra le newColumns, altrimenti
// drift tenta di copiare `device_model` da una tabella che non ce l'ha.
//
// Nota sul nome: il task del piano lo chiamava `migration_v3_test.dart`
// perché il piano è stato scritto quando lo schema corrente era v2. Sul
// tronco attuale la v3 (sync_error, published_by_user_id, conditions_json,
// sync_outbox.user_id) e la v4 (raw_payload_json, crop_from_ms, crop_to_ms)
// esistono già, quindi `device_model` è la v5 — stessa struttura di test.
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/domain/sport.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite3;

const _v1Sessions = '''
CREATE TABLE sessions (
  id TEXT NOT NULL, sport INTEGER NOT NULL, started_at INTEGER NOT NULL,
  duration_s INTEGER NOT NULL, spot_name TEXT, notes TEXT,
  metrics_json TEXT NOT NULL, track_json TEXT NOT NULL, PRIMARY KEY (id));
CREATE TABLE gear_items (id TEXT NOT NULL, kind TEXT NOT NULL, name TEXT NOT NULL,
  size_label TEXT NOT NULL, PRIMARY KEY (id));
CREATE TABLE session_gear (session_id TEXT NOT NULL REFERENCES sessions (id),
  gear_id TEXT NOT NULL REFERENCES gear_items (id), PRIMARY KEY (session_id, gear_id));
''';

const _v4Sessions = '''
CREATE TABLE sessions (
  id TEXT NOT NULL, sport TEXT NOT NULL, started_at INTEGER NOT NULL,
  duration_s INTEGER NOT NULL, spot_name TEXT, notes TEXT,
  metrics_json TEXT NOT NULL, track_json TEXT NOT NULL,
  spot_id TEXT, visibility TEXT NOT NULL DEFAULT 'private',
  published_at INTEGER, client_updated_at INTEGER,
  sync_status TEXT NOT NULL DEFAULT 'local', sync_error TEXT,
  published_by_user_id TEXT, conditions_json TEXT, feeling INTEGER,
  metrics_version INTEGER NOT NULL DEFAULT 1, track_version INTEGER NOT NULL DEFAULT 1,
  raw_payload_json TEXT, crop_from_ms INTEGER, crop_to_ms INTEGER,
  PRIMARY KEY (id));
CREATE TABLE gear_items (id TEXT NOT NULL, kind TEXT NOT NULL, name TEXT NOT NULL,
  size_label TEXT NOT NULL, PRIMARY KEY (id));
CREATE TABLE session_gear (session_id TEXT NOT NULL REFERENCES sessions (id),
  gear_id TEXT NOT NULL REFERENCES gear_items (id), PRIMARY KEY (session_id, gear_id));
CREATE TABLE sync_outbox (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, kind TEXT NOT NULL,
  ref_id TEXT NOT NULL, user_id TEXT, attempts INTEGER NOT NULL DEFAULT 0, last_error TEXT,
  next_retry_at INTEGER, created_at INTEGER NOT NULL);
''';

sqlite3.Database _open(String ddl, int userVersion, Object sport) {
  final raw = sqlite3.sqlite3.openInMemory();
  raw.execute(ddl);
  raw.execute(
    'INSERT INTO sessions (id, sport, started_at, duration_s, spot_name, notes, metrics_json, track_json) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
    ['s-1', sport, 1767000000, 1800, 'Talamone', null, '{}', '[]'],
  );
  raw.execute('PRAGMA user_version = $userVersion;');
  return raw;
}

void main() {
  test('v4 -> v5: device_model aggiunta, nullable, dati intatti', () async {
    final db = KiteDb(NativeDatabase.opened(_open(_v4Sessions, 4, 'kite')));
    addTearDown(db.close);

    final row = await db.sessionDao.sessionById('s-1');
    expect(row, isNotNull);
    expect(row!.sport, Sport.kite);
    expect(row.deviceModel, isNull);
    expect(row.visibility, 'private');
    expect(row.durationS, 1800);
    expect(row.spotName, 'Talamone');

    final version = (await db.customSelect('PRAGMA user_version').getSingle())
        .read<int>('user_version');
    expect(version, 5);
  });

  test('v1 -> v5 in un colpo solo: sport testuale + device_model presente', () async {
    final db = KiteDb(NativeDatabase.opened(_open(_v1Sessions, 1, 0)));
    addTearDown(db.close);

    final row = await db.sessionDao.sessionById('s-1');
    expect(row!.sport, Sport.kite);
    expect(row.deviceModel, isNull);
    expect(row.syncStatus, 'local');
  });

  test('v4 -> v5 interrotta: colonna già presente, user_version indietro → riapertura ok (N116)',
      () async {
    final raw = _open(_v4Sessions, 4, 'kite');
    raw.execute('ALTER TABLE sessions ADD COLUMN device_model TEXT');

    final db = KiteDb(NativeDatabase.opened(raw));
    addTearDown(db.close);
    expect((await db.sessionDao.sessionById('s-1'))!.durationS, 1800);
    final version = (await db.customSelect('PRAGMA user_version').getSingle())
        .read<int>('user_version');
    expect(version, 5);
  });
}
