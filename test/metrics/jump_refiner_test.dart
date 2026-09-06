import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/jump.dart';
import 'package:kite/metrics/jump_refiner.dart';
import '../fixtures/synth.dart';

void main() {
  test('fonde altezza baro (3.0) e stima on-device (2.6) con peso 0.7/0.3', () {
    final s = buildKiteSession(jumpCount: 1);
    final refined = refineJumps(onDevice: s.payload.jumpsOnDevice, imu: s.payload.imu);
    expect(refined, hasLength(1));
    // baseline baro = finestra a takeoff-1s (0.0), picco = 3.0
    expect(refined.single.heightM, closeTo(0.7 * 3.0 + 0.3 * 2.6, 0.01));
  });

  test('scarta candidati con airtime sotto soglia (falsi positivi chop)', () {
    const fake = Jump(tTakeoffMs: 0, airtimeMs: 100, heightM: 0.5, landingPeakG: 2.0);
    expect(refineJumps(onDevice: const [fake], imu: const []), isEmpty);
  });

  test('senza IMU restituisce le stime on-device (airtime valido)', () {
    const j = Jump(tTakeoffMs: 0, airtimeMs: 800, heightM: 2.0, landingPeakG: 3.0);
    final out = refineJumps(onDevice: const [j], imu: const []);
    expect(out.single.heightM, 2.0);
  });

  test('landingPeakG aggiornato dal picco IMU nella finestra del salto', () {
    final s = buildKiteSession(jumpCount: 1, hardLanding: true);
    final refined = refineJumps(onDevice: s.payload.jumpsOnDevice, imu: s.payload.imu);
    expect(refined.single.landingPeakG, 5.5);
  });

  test('scarta candidati oltre l\'airtime massimo (payload da una build watch precedente)', () {
    const Jump absurd = Jump(tTakeoffMs: 0, airtimeMs: 12000, heightM: 9.0, landingPeakG: 3.0);
    expect(refineJumps(onDevice: const [absurd], imu: const []), isEmpty,
        reason: 'kJumpMaxAirtimeMs è il gemello Dart di WatchThresholds.jumpMaxAirtimeMs');
  });
}
