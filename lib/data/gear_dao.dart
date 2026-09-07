import 'package:drift/drift.dart';

import 'db.dart';

part 'gear_dao.g.dart';

/// `GearItems.kind` ammessi (db.dart documenta kite|wing|board; `foil` è
/// stato aggiunto da dev_seed/gear_screen senza schema change).
const List<String> kGearKinds = ['wing', 'kite', 'board', 'foil'];

@DriftAccessor(tables: [GearItems, SessionGear])
class GearDao extends DatabaseAccessor<KiteDb> with _$GearDaoMixin {
  GearDao(super.db);

  Future<void> insertGear({
    required String id,
    required String kind,
    required String name,
    required String sizeLabel,
  }) => into(gearItems).insert(
    GearItemsCompanion.insert(
      id: id,
      kind: kind,
      name: name,
      sizeLabel: sizeLabel,
    ),
  );

  Future<void> updateGear({
    required String id,
    required String kind,
    required String name,
    required String sizeLabel,
  }) => (update(gearItems)..where((t) => t.id.equals(id))).write(
    GearItemsCompanion(
      kind: Value(kind),
      name: Value(name),
      sizeLabel: Value(sizeLabel),
    ),
  );

  /// I link `SessionGear` vanno tolti prima: `PRAGMA foreign_keys = ON`
  /// (db.dart beforeOpen) rifiuterebbe la delete altrimenti. Le sessioni
  /// restano intatte, perdono solo l'annotazione gear.
  Future<void> deleteGear(String id) => transaction(() async {
    await (delete(sessionGear)..where((t) => t.gearId.equals(id))).go();
    await (delete(gearItems)..where((t) => t.id.equals(id))).go();
  });
}
