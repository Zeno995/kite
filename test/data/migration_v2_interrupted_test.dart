// Verifica che una migrazione v1 -> v2 interrotta a metà sia recuperabile.
//
// drift non avvolge `onUpgrade` in una transazione e scrive `user_version`
// solo dopo che `beforeOpen` è ritornato, mentre `Migrator.alterTable` apre
// e committa una transazione propria. Senza la transazione esplicita in
// `KiteDb.migration` esiste quindi una finestra reale — un'eccezione sul
// `createTable(syncOutbox)` (disco pieno), un kill del processo — in cui
// `sessions` è già in formato v2 ma `user_version` è ancora 1.
//
// All'avvio successivo drift riesegue `onUpgrade(1, 2)` su una tabella già
// convertita: con un transformer `CASE sport WHEN 0 ...` il confronto fra
// TEXT e interi non matcha nessun ramo, non c'è ELSE e il risultato è NULL
// su una colonna NOT NULL — il DB non si riapre più a nessun avvio
// successivo e lo storico locale è perso. Questo test riproduce quello
// stato e pretende che l'apertura riesca.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/domain/sport.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite3;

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

final _kiteStartedAt = DateTime.utc(2026, 1, 10, 8, 0);
final _wingStartedAt = DateTime.utc(2026, 2, 3, 14, 30);

int _epochSeconds(DateTime dt) => dt.millisecondsSinceEpoch ~/ 1000;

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
  raw.execute('PRAGMA user_version = 1;');
  return raw;
}

/// Apre KiteDb sulla connessione condivisa senza chiuderla al `close()`,
/// così lo stesso file sqlite può essere riaperto una seconda volta come
/// farebbe l'app al riavvio.
KiteDb _openKiteDb(sqlite3.Database raw) =>
    KiteDb(NativeDatabase.opened(raw, closeUnderlyingOnClose: false));

void main() {
  late sqlite3.Database raw;

  // Riaprire lo stesso file sqlite con una seconda KiteDb è il punto di questi
  // test (simula il riavvio dell'app): senza questo flag drift stampa un
  // warning di race condition a ogni riapertura e sporca l'output.
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  tearDownAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = false);

  setUp(() => raw = _openV1Database());
  tearDown(() => raw.close());

  test(
    'migrazione interrotta dopo alterTable: la riapertura riesce e i dati restano',
    () async {
      // 1. Prima apertura: la migrazione va a buon fine.
      final first = _openKiteDb(raw);
      expect(await first.sessionDao.allSessions(), hasLength(2));
      await first.close();

      // 2. Simula l'interruzione: `sessions` resta in formato v2, ma
      //    sync_outbox non è stata creata e user_version è ancora 1 —
      //    esattamente lo stato lasciato da un errore fra i due passi.
      raw.execute('DROP TABLE sync_outbox;');
      raw.execute('PRAGMA user_version = 1;');

      // 3. Riavvio dell'app: onUpgrade(1, 2) riparte su una tabella già
      //    convertita. Deve completarsi, non fallire.
      final second = _openKiteDb(raw);
      final rows = {for (final r in await second.sessionDao.allSessions()) r.id: r};

      expect(rows.keys, containsAll(['session-kite', 'session-wing']));
      expect(rows['session-kite']!.sport, Sport.kite);
      expect(rows['session-kite']!.spotName, 'Talamone');
      expect(rows['session-kite']!.notes, 'buona sessione');
      expect(rows['session-kite']!.metricsJson, '{"topSpeedKt":22.5}');
      expect(rows['session-wing']!.sport, Sport.wing);
      expect(rows['session-wing']!.durationS, 900);

      // La tabella mancante viene ricreata e la versione sale a quella
      // corrente, quindi l'avvio successivo non rientra più nella migrazione.
      expect(await second.select(second.syncOutbox).get(), isEmpty);
      expect(raw.select('PRAGMA user_version;').single.values.single, 5);

      await second.close();
    },
  );

  test(
    'migrazione completata: sport diventa TEXT e sync_outbox esiste',
    () async {
      // Fissa lo stato atteso a valle di onUpgrade, che è la precondizione
      // dello scenario di interruzione verificato sopra.
      final db = _openKiteDb(raw);
      await db.sessionDao.allSessions(); // forza la migrazione
      await db.close();

      // Dopo una migrazione completata: sport è TEXT e sync_outbox esiste.
      final sportType = raw
          .select("SELECT typeof(sport) AS t FROM sessions WHERE id = 'session-kite';")
          .single
          .values
          .single;
      expect(sportType, 'text');
      expect(
        raw
            .select("SELECT name FROM sqlite_master WHERE type='table' AND name='sync_outbox';")
            .length,
        1,
      );
    },
  );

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
      expect(raw.select('PRAGMA user_version;').single.values.single, 5);
      // Il pragma viene riacceso dopo la migrazione.
      expect(raw.select('PRAGMA foreign_keys;').single.values.single, 1);
      await db.close();
    },
  );

  test(
    'finestra residua reale: sync_outbox già creata, colonne v3/v4/v5 già presenti, '
    'user_version ancora 1 → la riapertura riesce (N116)',
    () async {
      final first = _openKiteDb(raw);
      await first.sessionDao.allSessions();
      await first.close();

      // Crash fra il commit della transazione di onUpgrade e la scrittura di
      // user_version: lo schema è già quello corrente (la prima apertura lo
      // ha migrato fino in fondo), la versione dice ancora 1.
      raw.execute('PRAGMA user_version = 1;');

      final second = _openKiteDb(raw);
      final rows = {for (final r in await second.sessionDao.allSessions()) r.id: r};
      expect(rows['session-kite']!.sport, Sport.kite);
      expect(rows['session-kite']!.syncError, isNull);
      expect(raw.select('PRAGMA user_version;').single.values.single, 5);
      await second.close();
    },
  );
}
