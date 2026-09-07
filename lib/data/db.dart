import 'package:drift/drift.dart';

import '../domain/sport.dart';
import 'gear_dao.dart';
import 'session_dao.dart';

part 'db.g.dart';

@DataClassName('SessionRow')
class Sessions extends Table {
  TextColumn get id => text()();
  TextColumn get sport => textEnum<Sport>()();
  DateTimeColumn get startedAt => dateTime()();
  IntColumn get durationS => integer()();
  TextColumn get spotName => text().nullable()();
  TextColumn get notes => text().nullable()();
  TextColumn get metricsJson => text()();
  TextColumn get trackJson => text()();

  /// Id dello spot remoto (Supabase) collegato alla sessione. `null` finché
  /// la sessione resta locale o non è associata a uno spot noto.
  TextColumn get spotId => text().nullable()();

  /// Visibilità della sessione una volta pubblicata: `private` (default,
  /// mai vista da altri), `followers` o `public`.
  TextColumn get visibility =>
      text().withDefault(const Constant('private'))();

  /// Timestamp della prima pubblicazione; `null` finché la sessione non è
  /// mai stata pubblicata. Dopo la pubblicazione la sessione è immutabile
  /// salvo i metadati (spec §4.2) — metriche e traccia non vengono mai
  /// riscritte.
  DateTimeColumn get publishedAt => dateTime().nullable()();

  /// Timestamp lato client dell'ultima modifica ai metadati, usato per il
  /// last-write-wins della RPC di sync metadati (spec §4.2).
  DateTimeColumn get clientUpdatedAt => dateTime().nullable()();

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

  /// Feeling soggettivo post-sessione, opzionale.
  IntColumn get feeling => integer().nullable()();

  /// Versione dello schema del blob [metricsJson], per far evolvere il
  /// formato delle metriche senza rompere le sessioni già salvate (backlog
  /// fase1b-vincoli-da-review, punto 5).
  IntColumn get metricsVersion => integer().withDefault(const Constant(1))();

  /// Versione dello schema del blob [trackJson], analogo a [metricsVersion].
  IntColumn get trackVersion => integer().withDefault(const Constant(1))();

  /// JSON del `WatchPayload` originale (track grezza, finestre IMU, salti
  /// on-device). Serve al crop post-sessione (spec §8): senza le finestre
  /// IMU un ricalcolo su un intervallo non potrebbe rifare `refineJumps`.
  /// `null` per le sessioni importate prima dello schema v4 e per quelle
  /// scaricate dal server (per loro il crop non è disponibile, mai stimato).
  TextColumn get rawPayloadJson => text().nullable()();

  /// Finestra [from, to] in ms (relativa al raw) dell'ultimo crop applicato;
  /// `null` = sessione intera. Solo per pre-popolare l'editor.
  IntColumn get cropFromMs => integer().nullable()();
  IntColumn get cropToMs => integer().nullable()();

  /// Modello del Watch che ha registrato la sessione (E5.8); `null` per
  /// righe precedenti alla v5 o payload senza il campo.
  TextColumn get deviceModel => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('GearRow')
class GearItems extends Table {
  TextColumn get id => text()();
  TextColumn get kind => text()(); // 'kite' | 'wing' | 'board'
  TextColumn get name => text()();
  TextColumn get sizeLabel => text()();

  @override
  Set<Column> get primaryKey => {id};
}

class SessionGear extends Table {
  TextColumn get sessionId => text().references(Sessions, #id)();
  TextColumn get gearId => text().references(GearItems, #id)();

  @override
  Set<Column> get primaryKey => {sessionId, gearId};
}

/// Coda di operazioni di sync in attesa di essere spedite a Supabase
/// (publish di una sessione, aggiornamento dei suoi metadati). Un worker
/// (fuori scope di questo task) la drena con retry/backoff usando
/// [nextRetryAt] e [attempts].
class SyncOutbox extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// `publish_session` | `update_session_meta`.
  TextColumn get kind => text()();

  /// Id della riga a cui l'operazione si riferisce (es. id sessione).
  TextColumn get refId => text()();

  /// Utente per cui l'entry è stata accodata (stesso valore di
  /// `Sessions.publishedByUserId`); `null` solo per entry create prima di v3.
  TextColumn get userId => text().nullable()();

  IntColumn get attempts => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();
  DateTimeColumn get nextRetryAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();
}

@DriftDatabase(
  tables: [Sessions, GearItems, SessionGear, SyncOutbox],
  daos: [SessionDao, GearDao],
)
class KiteDb extends _$KiteDb {
  KiteDb(super.e);

  @override
  int get schemaVersion => 5;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (Migrator m, int from, int to) async {
      // alterTable spegne `foreign_keys` da sé SOLO se non è già dentro una
      // transazione: dentro la nostra il PRAGMA sarebbe un no-op e con FK
      // attive il DROP TABLE della ricostruzione fallirebbe (N115). Lo
      // spegniamo prima, riaccendiamo dopo, come documenta drift stesso.
      await customStatement('PRAGMA foreign_keys = OFF');
      try {
        // I passi stanno in una sola transazione: drift NON avvolge onUpgrade
        // e scrive `user_version` solo dopo che beforeOpen è ritornato, quindi
        // senza questa transazione un errore fra l'alterTable (che committa la
        // propria) e la scrittura della versione lascerebbe `sessions` già
        // migrata con user_version indietro.
        await m.database.transaction(() async {
          if (from < 2) {
            // v1 -> v2: sport passa da index intero a testo (backlog
            // fase1b-vincoli-da-review, punto 6) + colonne sync/metadati +
            // nuova tabella SyncOutbox. Mappatura CASE sull'ordine storico
            // dell'enum Sport in lib/domain/sport.dart (kite=0, wing=1): un
            // valore fuori da questo range fa fallire la migrazione invece di
            // scrivere un default silenzioso.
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
                  // Anche le colonne v3/v4/v5: alterTable ricostruisce `sessions`
                  // sullo schema corrente, quindi ogni colonna assente dalla
                  // v1 va dichiarata qui o la copia le cercherebbe nella
                  // tabella vecchia. I passi `from < 3` / `from < 4` /
                  // `from < 5` sotto le trovano già presenti e non fanno nulla.
                  sessions.syncError,
                  sessions.publishedByUserId,
                  sessions.conditionsJson,
                  sessions.rawPayloadJson,
                  sessions.cropFromMs,
                  sessions.cropToMs,
                  sessions.deviceModel,
                ],
                columnTransformer: {
                  // Idempotente: su una `sessions` già convertita (sport TEXT)
                  // il valore passa invariato, invece di produrre NULL su una
                  // colonna NOT NULL e rendere il DB inapribile per sempre.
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
          if (from < 4) {
            // v4 (E4.9): payload grezzo conservato + finestra dell'ultimo
            // crop. Idempotente come il passo precedente e per lo stesso
            // motivo (N116).
            await _addColumnIfMissing(m, sessions, sessions.rawPayloadJson);
            await _addColumnIfMissing(m, sessions, sessions.cropFromMs);
            await _addColumnIfMissing(m, sessions, sessions.cropToMs);
          }
          if (from < 5) {
            // v5 (E5.8): modello del watch che ha registrato la sessione.
            // Solo una colonna nullable, nessuna ricreazione; idempotente
            // come i passi precedenti e per lo stesso motivo (N116).
            await _addColumnIfMissing(m, sessions, sessions.deviceModel);
          }
        });
      } finally {
        await customStatement('PRAGMA foreign_keys = ON');
      }
    },
    beforeOpen: (details) async {
      // Le FK dichiarate (SessionGear -> Sessions/GearItems) non sono
      // enforced da sqlite senza questo pragma (backlog
      // fase1b-vincoli-da-review, punto 4).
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
    final bool exists = info.any(
      (QueryRow r) => r.read<String>('name') == column.name,
    );
    if (!exists) await m.addColumn(table, column);
  }
}
