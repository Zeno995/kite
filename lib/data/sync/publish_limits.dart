/// Sanificazione delle metriche denormalizzate prima della pubblicazione
/// (N100/N114): stessi limiti dei CHECK server. I salti oltre
/// [kMaxPlausibleJumpM] vengono scartati dal conteggio/airtime; i restanti
/// valori vengono clampati. Il blob `metrics` jsonb resta quello locale
/// (non ha CHECK), così il dato grezzo non va perso.
library;

import 'dart:math' as math;

import '../../domain/jump.dart';
import '../../domain/session_metrics.dart';
import '../../metrics/thresholds.dart';

const double _kMsToKt = 1.9438444924;

class PublishMetrics {
  const PublishMetrics({
    required this.distanceM,
    required this.maxSpeedKn,
    required this.avgSpeedKn,
    required this.jumpCount,
    required this.maxJumpM,
    required this.totalAirtimeS,
    required this.foilTimeS,
    required this.droppedJumps,
  });

  final double distanceM;
  final double maxSpeedKn;
  final double avgSpeedKn;
  final int jumpCount;
  final double? maxJumpM;
  final double totalAirtimeS;
  final double? foilTimeS;

  /// Quanti salti sono stati esclusi perché implausibili (per il log).
  final int droppedJumps;
}

double _clamp(double v, double max) => v.isNaN ? 0 : math.min(math.max(v, 0), max);

PublishMetrics sanitizeForPublish(SessionMetrics m) {
  final List<Jump> plausible = [
    for (final Jump j in m.jumps)
      if (!j.heightM.isNaN && j.heightM >= 0 && j.heightM <= kMaxPlausibleJumpM) j,
  ];
  double? maxJumpM;
  var airtimeMs = 0;
  for (final Jump j in plausible) {
    if (maxJumpM == null || j.heightM > maxJumpM) maxJumpM = j.heightM;
    airtimeMs += j.airtimeMs;
  }
  final double maxKn = _clamp(m.speed.maxSpeedMs * _kMsToKt, kMaxPlausibleSpeedKn);
  final double avgKn = math.min(_clamp(m.speed.avgMovingSpeedMs * _kMsToKt, kMaxPlausibleSpeedKn), maxKn);
  return PublishMetrics(
    distanceM: _clamp(m.speed.distanceM, kMaxPlausibleDistanceM),
    maxSpeedKn: maxKn,
    avgSpeedKn: avgKn,
    jumpCount: plausible.length,
    maxJumpM: maxJumpM,
    totalAirtimeS: _clamp(airtimeMs / 1000, kMaxPlausibleAirtimeS),
    foilTimeS: m.foil == null ? null : _clamp(m.foil!.foilTimeS.toDouble(), kMaxPlausibleFoilTimeS),
    droppedJumps: m.jumps.length - plausible.length,
  );
}
