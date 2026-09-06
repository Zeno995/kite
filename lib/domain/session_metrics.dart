import '../metrics/error_detector.dart';
import '../metrics/foil_metrics.dart';
import '../metrics/speed_stats.dart';
import 'jump.dart';
import 'maneuver.dart';

/// Lanciata quando un blob dichiara una versione più recente di quella che
/// questa build sa leggere (app downgrade, o riga sincronizzata da una
/// versione futura via pull).
class UnsupportedMetricsVersion implements Exception {
  const UnsupportedMetricsVersion(this.found);

  final int found;

  @override
  String toString() =>
      'UnsupportedMetricsVersion: $found > ${SessionMetrics.currentVersion}';
}

class SessionMetrics {
  /// Versione del formato di [toJson]. Alzarla a ogni modifica del blob e
  /// gestire il vecchio formato in [fromJson] (lettura lazy, mai migrazione
  /// di massa delle righe locali).
  ///
  /// v2: `maneuvers[].success` / `entrySpeedMs` / `exitSpeedMs` possono
  /// essere assenti (manovra non giudicabile, A52) e `foil` porta i
  /// contatori di copertura IMU (A50). Entrambi i parser restano tolleranti
  /// verso i blob v1 già in DB: nessuna migrazione di massa.
  static const int currentVersion = 2;

  final SpeedStats speed;
  final List<Jump> jumps;
  final List<Maneuver> maneuvers;
  final FoilMetrics? foil;
  final List<RidingIssue> issues;

  const SessionMetrics({
    required this.speed,
    required this.jumps,
    required this.maneuvers,
    required this.foil,
    required this.issues,
  });

  Map<String, dynamic> toJson() => {
        'speed': speed.toJson(),
        'jumps': jumps.map((j) => j.toJson()).toList(),
        'maneuvers': maneuvers.map((m) => m.toJson()).toList(),
        'foil': foil?.toJson(),
        'issues': issues.map((i) => i.toJson()).toList(),
      };

  /// [version] è `Sessions.metricsVersion` (o `metrics.v` lato server). I
  /// campi lista assenti valgono `[]`, `foil` assente vale `null`: un blob
  /// v1 scritto da una build precedente non può mai rendere illeggibile lo
  /// storico (C4). Solo `speed` resta obbligatorio: senza velocità il blob è
  /// corrotto, non "vecchio".
  factory SessionMetrics.fromJson(
    Map<String, dynamic> j, {
    int version = currentVersion,
  }) {
    if (version > currentVersion) throw UnsupportedMetricsVersion(version);
    final Object? speed = j['speed'];
    if (speed is! Map) {
      throw FormatException('metrics blob senza speed (version $version)');
    }
    return SessionMetrics(
      speed: SpeedStats.fromJson(speed.cast<String, dynamic>()),
      jumps: _list(j['jumps'], Jump.fromJson),
      maneuvers: _list(j['maneuvers'], Maneuver.fromJson),
      foil: j['foil'] is Map
          ? FoilMetrics.fromJson((j['foil'] as Map).cast<String, dynamic>())
          : null,
      issues: _list(j['issues'], RidingIssue.fromJson),
    );
  }

  static List<T> _list<T>(Object? raw, T Function(Map<String, dynamic>) parse) {
    if (raw is! List) return const [];
    return [
      for (final Object? e in raw)
        if (e is Map) parse(e.cast<String, dynamic>()),
    ];
  }
}
