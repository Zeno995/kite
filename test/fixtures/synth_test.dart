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
    final windows = s.payload.imu
        .where((w) => w.tMs >= j.tTakeoffMs && w.tMs <= j.tTakeoffMs + j.airtimeMs + 1000);
    expect(windows.any((w) => w.vertPeakG > 2.5), isTrue);
    expect(windows.any((w) => w.baroAltM > 2.0), isTrue);
  });

  test('sessione wing: foil time e pump attesi > 0', () {
    final s = buildWingSession();
    expect(s.payload.summary.sport, Sport.wing);
    expect(s.expectedFoilTimeS, greaterThan(30));
    expect(s.expectedPumpCount, 2);
  });
}
