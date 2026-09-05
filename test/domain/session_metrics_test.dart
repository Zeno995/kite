import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/session_metrics.dart';

void main() {
  test('un blob v1 congelato si decodifica ancora (C4)', () {
    final Map<String, dynamic> json =
        (jsonDecode(File('test/fixtures/metrics_v1.json').readAsStringSync()) as Map)
            .cast<String, dynamic>();
    final SessionMetrics m = SessionMetrics.fromJson(json, version: 1);
    expect(m.jumps, hasLength(2));
    expect(m.speed.maxSpeedMs, closeTo(12.0, 0.001));
  });

  test('campi lista assenti valgono [] e foil assente vale null', () {
    final SessionMetrics m = SessionMetrics.fromJson({
      'speed': {'maxSpeedMs': 1.0, 'avgMovingSpeedMs': 1.0, 'distanceM': 10.0, 'movingTimeS': 5},
    }, version: 1);
    expect(m.jumps, isEmpty);
    expect(m.maneuvers, isEmpty);
    expect(m.issues, isEmpty);
    expect(m.foil, isNull);
  });

  test('una versione futura viene rifiutata esplicitamente', () {
    expect(
      () => SessionMetrics.fromJson(const {}, version: SessionMetrics.currentVersion + 1),
      throwsA(isA<UnsupportedMetricsVersion>()),
    );
  });
}
