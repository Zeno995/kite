// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'gear_dao.dart';

// ignore_for_file: type=lint
mixin _$GearDaoMixin on DatabaseAccessor<KiteDb> {
  $GearItemsTable get gearItems => attachedDatabase.gearItems;
  $SessionsTable get sessions => attachedDatabase.sessions;
  $SessionGearTable get sessionGear => attachedDatabase.sessionGear;
  GearDaoManager get managers => GearDaoManager(this);
}

class GearDaoManager {
  final _$GearDaoMixin _db;
  GearDaoManager(this._db);
  $$GearItemsTableTableManager get gearItems =>
      $$GearItemsTableTableManager(_db.attachedDatabase, _db.gearItems);
  $$SessionsTableTableManager get sessions =>
      $$SessionsTableTableManager(_db.attachedDatabase, _db.sessions);
  $$SessionGearTableTableManager get sessionGear =>
      $$SessionGearTableTableManager(_db.attachedDatabase, _db.sessionGear);
}
