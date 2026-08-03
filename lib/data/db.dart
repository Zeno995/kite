import 'package:drift/drift.dart';

import '../domain/sport.dart';
import 'session_dao.dart';

part 'db.g.dart';

@DataClassName('SessionRow')
class Sessions extends Table {
  TextColumn get id => text()();
  IntColumn get sport => intEnum<Sport>()();
  DateTimeColumn get startedAt => dateTime()();
  IntColumn get durationS => integer()();
  TextColumn get spotName => text().nullable()();
  TextColumn get notes => text().nullable()();
  TextColumn get metricsJson => text()();
  TextColumn get trackJson => text()();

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

@DriftDatabase(tables: [Sessions, GearItems, SessionGear], daos: [SessionDao])
class KiteDb extends _$KiteDb {
  KiteDb(super.e);

  @override
  int get schemaVersion => 1;
}
