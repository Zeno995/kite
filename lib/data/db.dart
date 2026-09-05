import 'package:drift/drift.dart';

import '../domain/sport.dart';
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
  /// `queued` (in coda in [SyncOutbox]) o `synced`.
  TextColumn get syncStatus => text().withDefault(const Constant('local'))();

  /// Feeling soggettivo post-sessione, opzionale.
  IntColumn get feeling => integer().nullable()();

  /// Versione dello schema del blob [metricsJson], per far evolvere il
  /// formato delle metriche senza rompere le sessioni già salvate (backlog
  /// fase1b-vincoli-da-review, punto 5).
  IntColumn get metricsVersion => integer().withDefault(const Constant(1))();

  /// Versione dello schema del blob [trackJson], analogo a [metricsVersion].
  IntColumn get trackVersion => integer().withDefault(const Constant(1))();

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
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();
  DateTimeColumn get nextRetryAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();
}

@DriftDatabase(
  tables: [Sessions, GearItems, SessionGear, SyncOutbox],
  daos: [SessionDao],
)
class KiteDb extends _$KiteDb {
  KiteDb(super.e);

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (Migrator m, int from, int to) async {
      if (from < 2) {
        // v1 -> v2: sport passa da index intero a testo (backlog
        // fase1b-vincoli-da-review, punto 6) + colonne sync/metadati +
        // nuova tabella SyncOutbox. Mappatura CASE sull'ordine storico
        // dell'enum Sport in lib/domain/sport.dart (kite=0, wing=1): un
        // valore fuori da questo range fa fallire la migrazione invece di
        // scrivere un default silenzioso.
        //
        // I due passi stanno in una sola transazione: drift NON avvolge
        // onUpgrade e scrive `user_version` solo dopo che beforeOpen è
        // ritornato, quindi senza questa transazione un errore fra
        // l'alterTable (che committa la propria) e la scrittura della
        // versione lascerebbe `sessions` già in v2 con user_version = 1.
        await m.database.transaction(() async {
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
        });
      }
    },
    beforeOpen: (details) async {
      // Le FK dichiarate (SessionGear -> Sessions/GearItems) non sono
      // enforced da sqlite senza questo pragma (backlog
      // fase1b-vincoli-da-review, punto 4).
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}
