// Verifica la migrazione dello schema Drift v3 -> v4 (E4.9): le tre colonne
// del payload grezzo e della finestra di crop vengono aggiunte a `sessions`
// senza toccare le righe già presenti.
//
// Stessa tecnica di `migration_v2_test.dart`: DB in-memory costruito col DDL
// v3 scritto a mano, `PRAGMA user_version = 3`, poi apertura con `KiteDb`
// che fa scattare `onUpgrade(3, schemaVersion corrente)` — da qui l'attesa
// su `user_version` allineata alla versione corrente (5 con la v5 di E5.8),
// non a 4: i passi successivi girano nella stessa apertura.
//
// Nota sul nome: il task del piano lo chiamava `migration_v3_test.dart`
// perché il piano è stato scritto quando lo schema corrente era v2. Sul
// tronco attuale la v3 esiste già (sync_error, published_by_user_id,
// conditions_json, sync_outbox.user_id), quindi queste colonne sono la v4.
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite3;

const _v3Ddl = '''
CREATE TABLE IF NOT EXISTS sessions (
  id TEXT NOT NULL, sport TEXT NOT NULL, started_at INTEGER NOT NULL,
  duration_s INTEGER NOT NULL, spot_name TEXT, notes TEXT,
  metrics_json TEXT NOT NULL, track_json TEXT NOT NULL, spot_id TEXT,
  visibility TEXT NOT NULL DEFAULT 'private', published_at INTEGER,
  client_updated_at INTEGER, sync_status TEXT NOT NULL DEFAULT 'local',
  sync_error TEXT, published_by_user_id TEXT, conditions_json TEXT,
  feeling INTEGER, metrics_version INTEGER NOT NULL DEFAULT 1,
  track_version INTEGER NOT NULL DEFAULT 1, PRIMARY KEY (id)
);
CREATE TABLE IF NOT EXISTS gear_items (id TEXT NOT NULL, kind TEXT NOT NULL, name TEXT NOT NULL, size_label TEXT NOT NULL, PRIMARY KEY (id));
CREATE TABLE IF NOT EXISTS session_gear (session_id TEXT NOT NULL REFERENCES sessions (id), gear_id TEXT NOT NULL REFERENCES gear_items (id), PRIMARY KEY (session_id, gear_id));
CREATE TABLE IF NOT EXISTS sync_outbox (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, kind TEXT NOT NULL, ref_id TEXT NOT NULL, user_id TEXT, attempts INTEGER NOT NULL DEFAULT 0, last_error TEXT, next_retry_at INTEGER, created_at INTEGER NOT NULL);
''';

sqlite3.Database _openV3Database() {
  final sqlite3.Database raw = sqlite3.sqlite3.openInMemory();
  raw.execute(_v3Ddl);
  raw.execute(
    "INSERT INTO sessions (id, sport, started_at, duration_s, spot_name, notes, metrics_json, track_json) "
    "VALUES ('s1', 'kite', 1700000000, 600, 'Talamone', 'buona', '{}', '[]')",
  );
  raw.execute('PRAGMA user_version = 3;');
  return raw;
}

void main() {
  test('v3 -> v4 aggiunge raw_payload_json/crop_from_ms/crop_to_ms senza toccare i dati', () async {
    final KiteDb db = KiteDb(NativeDatabase.opened(_openV3Database()));
    addTearDown(db.close);

    final SessionRow row = (await db.sessionDao.sessionById('s1'))!;
    // Le righe già in DB non hanno un payload grezzo: per loro il crop non è
    // disponibile, mai stimato.
    expect(row.rawPayloadJson, isNull);
    expect(row.cropFromMs, isNull);
    expect(row.cropToMs, isNull);
    // I dati preesistenti restano intatti.
    expect(row.durationS, 600);
    expect(row.spotName, 'Talamone');
    expect(row.notes, 'buona');
    expect(row.metricsJson, '{}');

    final int version =
        (await db.customSelect('PRAGMA user_version').getSingle()).read<int>('user_version');
    expect(version, 5);
  });

  test('v3 -> v4 interrotta: colonne già presenti, user_version indietro → riapertura ok (N116)', () async {
    final sqlite3.Database raw = _openV3Database();
    raw.execute('ALTER TABLE sessions ADD COLUMN raw_payload_json TEXT');
    raw.execute('ALTER TABLE sessions ADD COLUMN crop_from_ms INTEGER');
    raw.execute('ALTER TABLE sessions ADD COLUMN crop_to_ms INTEGER');

    final KiteDb db = KiteDb(NativeDatabase.opened(raw));
    addTearDown(db.close);
    expect((await db.sessionDao.sessionById('s1'))!.durationS, 600);
    final int version =
        (await db.customSelect('PRAGMA user_version').getSingle()).read<int>('user_version');
    expect(version, 5);
  });
}
