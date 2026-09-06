import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/sport.dart';
import 'synth.dart';

void main() {
  test('sessione kite: campioni a 1Hz, monotoni, sport corretto', () {
    final s = buildKiteSession();
    expect(s.payload.summary.sport, Sport.kite);
    expect(s.payload.track.length, greaterThan(100));
    for (var i = 1; i < s.payload.track.length; i++) {
      expect(s.payload.track[i].tMs - s.payload.track[i - 1].tMs, 1000);
    }
    expect(s.payload.imu.length, s.payload.track.length);
    expect(s.expectedJumps, hasLength(2));
    expect(s.payload.jumpsOnDevice, hasLength(2));
    expect(s.expectedManeuvers, greaterThan(0));
  });

  test('sessione kite: i salti hanno finestra IMU con picco e bump barometrico', () {
    final s = buildKiteSession(jumpCount: 1);
    final j = s.expectedJumps.single;
    expect(j.airtimeMs, 1600); // apice dentro le finestre di volo, altezza fisicamente coerente
    final windows = s.payload.imu
        .where((w) => w.tMs >= j.tTakeoffMs && w.tMs <= j.tTakeoffMs + j.airtimeMs + 1000);
    expect(windows.any((w) => w.vertPeakG > 2.5), isTrue);
    expect(windows.any((w) => w.baroAltM > 2.0), isTrue);
  });

  test('clockOffsetMs sposta i campioni traccia fuori dal confine di secondo', () {
    final s = buildKiteSession(jumpCount: 1, clockOffsetMs: 300);
    expect(s.payload.track.first.tMs % 1000, 300);
    expect(s.expectedJumps.single.tTakeoffMs % 1000, 300);
    // le finestre IMU restano allineate al secondo, come le produce il watch
    for (final w in s.payload.imu) {
      expect(w.tMs % 1000, 0);
    }
  });

  test('traccia stazionaria con jitter: nessun punto sopra la soglia di movimento', () {
    final s = buildStationaryJitterSession(seconds: 300);
    expect(s.payload.track, hasLength(300));
    expect(s.payload.track.every((p) => p.speedMs < 1.5), isTrue);
    expect(s.expectedManeuvers, 0);
    expect(s.expectedDistanceM, 0);
  });

  test('virata lenta: rotazione graduale sotto la soglia di stabilità per punto', () {
    final s = buildSlowTurnSession(degPerSecond: 8);
    expect(s.expectedManeuvers, 1);
    expect(s.payload.track.length, greaterThan(60));
  });

  test('jitter di heading su bordi dritti: nessuna bolina reale', () {
    final s = buildHeadingJitterSession(jitterDeg: 20);
    expect(s.expectedUpwind, isFalse);
    expect(s.expectedManeuvers, 1); // solo la virata fra i due bordi
  });

  test('buco GPS: la traccia salta di gapS secondi in un colpo', () {
    final s = buildGpsGapSession(gapS: 600);
    final gaps = <int>[];
    for (var i = 1; i < s.payload.track.length; i++) {
      gaps.add(s.payload.track[i].tMs - s.payload.track[i - 1].tMs);
    }
    expect(gaps.where((g) => g > 5000), hasLength(1));
    expect(gaps.firstWhere((g) => g > 5000), 600000);
  });

  test('dropout IMU: una finestra su N manca del tutto', () {
    final s = buildWingSession(imuDropEveryN: 4);
    final Set<int> seconds = s.payload.imu.map((w) => w.tMs ~/ 1000).toSet();
    final int lastSecond = s.payload.track.last.tMs ~/ 1000;
    expect(seconds.length, lessThan(lastSecond));
    expect(seconds.contains(3), isFalse); // secondo 3, 7, 11… assenti
    expect(seconds.contains(2), isTrue);
  });

  test('sessione wing: foil time e pump attesi > 0', () {
    final s = buildWingSession();
    expect(s.payload.summary.sport, Sport.wing);
    expect(s.expectedFoilTimeS, greaterThan(30));
    expect(s.expectedPumpCount, 2);
  });
}
