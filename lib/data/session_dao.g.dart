// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'session_dao.dart';

// ignore_for_file: type=lint
mixin _$SessionDaoMixin on DatabaseAccessor<KiteDb> {
  $SessionsTable get sessions => attachedDatabase.sessions;
  $GearItemsTable get gearItems => attachedDatabase.gearItems;
  $SessionGearTable get sessionGear => attachedDatabase.sessionGear;
  SessionDaoManager get managers => SessionDaoManager(this);
}

class SessionDaoManager {
  final _$SessionDaoMixin _db;
  SessionDaoManager(this._db);
  $$SessionsTableTableManager get sessions =>
      $$SessionsTableTableManager(_db.attachedDatabase, _db.sessions);
  $$GearItemsTableTableManager get gearItems =>
      $$GearItemsTableTableManager(_db.attachedDatabase, _db.gearItems);
  $$SessionGearTableTableManager get sessionGear =>
      $$SessionGearTableTableManager(_db.attachedDatabase, _db.sessionGear);
}
