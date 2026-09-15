import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/metrics/clean_track.dart';
import 'package:kite/metrics/speed_stats.dart';
import 'package:kite/metrics/thresholds.dart';
import 'package:kite/metrics/track_distance.dart';

/// Percorsi relativi alla root del repo: `flutter test` gira da lì.
const String kFixturePath = 'test/fixtures/cross/gps_dropout_track.json';
const String kWatchThresholdsPath =
    'ios/KiteWatchCore/Sources/KiteWatchCore/WatchThresholds.swift';

/// ~8 m di passo verso nord (0.00007193° di latitudine).
const double kStepLat = 0.00007193;

TrackPoint _p(int tMs, double lat, {double speedMs = 8, double? accuracyM = 4}) =>
    TrackPoint(tMs: tMs, lat: lat, lon: 10.0, speedMs: speedMs, accuracyM: accuracyM);

Map<String, dynamic> _fixture() {
  final File f = File(kFixturePath);
  expect(f.existsSync(), isTrue,
      reason: 'fixture condivisa mancante: $kFixturePath (la legge anche swift test)');
  return jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
}

void main() {
  test('gap oltre kMaxSampleGapMs: il segmento non conta', () {
    final List<TrackPoint> track = <TrackPoint>[
      _p(0, 43.0),
      _p(kMaxSampleGapMs + 1000, 43.0 + 100 * kStepLat), // ~800 m dopo un buco
    ];
    expect(trackDistanceM(track), 0,
        reason: 'un buco piu lungo della soglia non e una distanza percorsa');
  });

  test('gap esattamente alla soglia: il segmento conta', () {
    final List<TrackPoint> track = <TrackPoint>[
      _p(0, 43.0),
      _p(kMaxSampleGapMs, 43.0 + kStepLat),
    ];
    expect(trackDistanceM(track), closeTo(7.998, 0.01));
  });

  test('fix inaccurato ignorato, la catena non si spezza', () {
    final List<TrackPoint> track = <TrackPoint>[
      _p(0, 43.0),
      _p(1000, 43.0 + 12 * kStepLat, accuracyM: kMaxGpsAccuracyM + 25), // spurio
      _p(2000, 43.0 + 2 * kStepLat),
    ];
    expect(trackDistanceM(track), closeTo(15.996, 0.02),
        reason: 'la distanza e quella fra i due fix buoni, non zero e non il salto');
  });

  test('velocita impossibile: il fix e ignorato come da cleanTrack', () {
    final List<TrackPoint> track = <TrackPoint>[
      _p(0, 43.0),
      _p(1000, 43.0 + 12 * kStepLat, speedMs: kMaxPlausibleSpeedMs + 10),
      _p(2000, 43.0 + 2 * kStepLat),
    ];
    expect(trackDistanceM(track), closeTo(15.996, 0.02));
  });

  test('fix con tempo non crescente: nessun contributo negativo o doppio', () {
    final List<TrackPoint> track = <TrackPoint>[
      _p(1000, 43.0 + kStepLat),
      _p(1000, 43.0 + 2 * kStepLat), // stesso istante
      _p(0, 43.0), // arretrato
    ];
    expect(trackDistanceM(track), 0);
  });

  test('accuratezza sconosciuta: fix scartato, come fa cleanTrack', () {
    // `accuracyM == null` non e "il watch non l'ha detto": e il valore con cui
    // il producer codifica `horizontalAccuracy < 0`, cioe una coordinata non
    // valida (LocationProvider.swift, cfr. il gate di `cleanTrack`).
    final List<TrackPoint> track = <TrackPoint>[
      _p(0, 43.0, accuracyM: null),
      _p(1000, 43.0 + kStepLat, accuracyM: null),
    ];
    expect(trackDistanceM(track), 0);
  });

  test('da fermo il jitter non e distanza (A54)', () {
    final List<TrackPoint> track = <TrackPoint>[
      _p(0, 43.0, speedMs: 0.4),
      _p(1000, 43.0 + kStepLat, speedMs: 0.4),
      _p(2000, 43.0 + 2 * kStepLat, speedMs: 8),
    ];
    expect(trackDistanceM(track), closeTo(7.998, 0.01),
        reason: 'conta solo il segmento che arriva a velocita di movimento');
  });

  test('fixture con dropout: il motore Dart produce expectedDistanceM', () {
    final Map<String, dynamic> fx = _fixture();
    final List<TrackPoint> raw = (fx['track'] as List<dynamic>)
        .map((dynamic e) => TrackPoint.fromJson(e as Map<String, dynamic>))
        .toList();
    final double expected = (fx['expectedDistanceM'] as num).toDouble();
    final double tol = (fx['toleranceM'] as num).toDouble();

    // Il percorso reale dell'app: cleanTrack + computeSpeedStats.
    expect(computeSpeedStats(cleanTrack(raw)).distanceM, closeTo(expected, tol));
    // E la funzione pura, sulla traccia grezza: stessa cifra.
    expect(trackDistanceM(raw), closeTo(expected, tol));

    // Documenta il difetto: la vecchia formula del watch (somma speed*dt su
    // tutti i fix) valeva quasi sei volte tanto sulla stessa traccia.
    double naive = 0;
    for (int i = 1; i < raw.length; i++) {
      naive += raw[i].speedMs * (raw[i].tMs - raw[i - 1].tMs) / 1000.0;
    }
    expect(naive, closeTo((fx['naiveSpeedTimesDtM'] as num).toDouble(), 0.01));
    expect(naive - expected, greaterThan(700),
        reason: 'e questa la differenza che N165 elimina');
  });

  test('le soglie del watch sono le stesse dichiarate qui', () {
    final File f = File(kWatchThresholdsPath);
    expect(f.existsSync(), isTrue, reason: 'file soglie watch mancante: $kWatchThresholdsPath');
    final String src = f.readAsStringSync();

    double swiftValue(String name) {
      final RegExpMatch? m =
          RegExp('static let $name = ([0-9_.]+)').firstMatch(src);
      expect(m, isNotNull, reason: 'WatchThresholds.$name non dichiarata');
      return double.parse(m!.group(1)!.replaceAll('_', ''));
    }

    // Le quattro soglie che entrano nella regola condivisa della distanza:
    // se una diverge, watch e iPhone dicono due numeri per la stessa sessione.
    expect(swiftValue('maxSampleGapMs'), kMaxSampleGapMs.toDouble());
    expect(swiftValue('maxGpsAccuracyM'), kMaxGpsAccuracyM);
    expect(swiftValue('maxPlausibleSpeedMs'), kMaxPlausibleSpeedMs);
    expect(swiftValue('idleSpeedMs'), kMovingSpeedMs);
  });
}
