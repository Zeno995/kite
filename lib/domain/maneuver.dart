enum ManeuverKind {
  tack,
  gybe;

  static ManeuverKind fromName(String name) => ManeuverKind.values.byName(name);
}

class Maneuver {
  final int tStartMs;
  final int tEndMs;
  final ManeuverKind kind;
  final bool success;
  final double entrySpeedMs;
  final double exitSpeedMs;

  const Maneuver({
    required this.tStartMs,
    required this.tEndMs,
    required this.kind,
    required this.success,
    required this.entrySpeedMs,
    required this.exitSpeedMs,
  });

  Map<String, dynamic> toJson() => {
        'tStartMs': tStartMs,
        'tEndMs': tEndMs,
        'kind': kind.name,
        'success': success,
        'entrySpeedMs': entrySpeedMs,
        'exitSpeedMs': exitSpeedMs,
      };

  factory Maneuver.fromJson(Map<String, dynamic> j) => Maneuver(
        tStartMs: j['tStartMs'] as int,
        tEndMs: j['tEndMs'] as int,
        kind: ManeuverKind.fromName(j['kind'] as String),
        success: j['success'] as bool,
        entrySpeedMs: (j['entrySpeedMs'] as num).toDouble(),
        exitSpeedMs: (j['exitSpeedMs'] as num).toDouble(),
      );
}
