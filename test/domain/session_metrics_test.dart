import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/maneuver.dart';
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

  // Ogni blob v1/v2 già in DB porta `kind` sempre valorizzato dalla vecchia
  // convenzione `asse+90°` e nessun blocco `wind`: leggerlo alla lettera
  // avrebbe fatto contare "gybes" proprio sulle sessioni per cui la
  // schermata dichiara di non conoscere il vento (N222, fix round 1).
  const Map<String, dynamic> speedJson = <String, dynamic>{
    'maxSpeedMs': 12.0,
    'avgMovingSpeedMs': 9.4,
    'distanceM': 2300.0,
    'movingTimeS': 240,
  };
  const List<Map<String, dynamic>> maneuversJson = <Map<String, dynamic>>[
    {
      'tStartMs': 1000,
      'tEndMs': 4000,
      'kind': 'gybe',
      'success': true,
      'entrySpeedMs': 8.0,
      'exitSpeedMs': 7.5,
    },
    {
      'tStartMs': 20000,
      'tEndMs': 23000,
      'kind': 'tack',
      'success': null,
      'entrySpeedMs': 8.0,
      'exitSpeedMs': null,
    },
  ];

  test('blob v2: kind scartato perché non c è wind, il resto resta (N222)', () {
    final SessionMetrics m = SessionMetrics.fromJson(
      <String, dynamic>{'speed': speedJson, 'maneuvers': maneuversJson},
      version: 2,
    );
    expect(m.wind, isNull);
    expect(m.maneuvers, hasLength(2));
    expect(m.maneuvers.every((Maneuver x) => x.kind == null), isTrue);
    // solo l'etichetta cade: tempi, esito e velocità sono misurati
    expect(m.maneuvers.first.tStartMs, 1000);
    expect(m.maneuvers.first.tEndMs, 4000);
    expect(m.maneuvers.first.success, isTrue);
    expect(m.maneuvers.first.exitSpeedMs, 7.5);
    expect(m.maneuvers.last.success, isNull);
  });

  test('blob v3 con wind: le etichette sono fondate e restano', () {
    final SessionMetrics m = SessionMetrics.fromJson(
      <String, dynamic>{
        'speed': speedJson,
        'maneuvers': maneuversJson,
        'wind': <String, dynamic>{'fromDeg': 195.0, 'source': 'forecast'},
      },
      version: 3,
    );
    expect(m.wind, isNotNull);
    expect(m.wind!.fromDeg, 195.0);
    expect(m.maneuvers.map((Maneuver x) => x.kind).toList(),
        <ManeuverKind>[ManeuverKind.gybe, ManeuverKind.tack]);
  });

  test('una versione futura viene rifiutata esplicitamente', () {
    expect(
      () => SessionMetrics.fromJson(const {}, version: SessionMetrics.currentVersion + 1),
      throwsA(isA<UnsupportedMetricsVersion>()),
    );
  });
}
