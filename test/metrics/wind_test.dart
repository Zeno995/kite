import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/session_wind.dart';
import 'package:kite/metrics/wind.dart';

import '../fixtures/synth.dart';

void main() {
  // La sessione kite sintetica naviga su bordi 90°/270°: asse 90°, quindi i
  // due candidati perpendicolari sono 180° (da sud) e 0° (da nord).
  test('sceglie il lato dell asse più vicino al forecast (N222)', () {
    final SynthSession s = buildKiteSession();

    final SessionWind? south = resolveSessionWind(
      track: s.payload.track,
      forecastFromDeg: 195,
    );
    expect(south, isNotNull);
    expect(south!.fromDeg, closeTo(180, 12));
    expect(south.source, WindSource.forecastAxis);

    final SessionWind? north = resolveSessionWind(
      track: s.payload.track,
      forecastFromDeg: 10,
    );
    expect(north, isNotNull);
    expect(north!.fromDeg, closeTo(0, 12));
    expect(north.source, WindSource.forecastAxis);
  });

  test('senza forecast non c è vento: null, mai asse+90 per convenzione', () {
    final SynthSession s = buildKiteSession();
    expect(
      resolveSessionWind(track: s.payload.track, forecastFromDeg: null),
      isNull,
    );
  });

  test('asse parallelo al vento: candidati equidistanti → si usa il forecast', () {
    final SynthSession s = buildKiteSession();
    // forecast da est (90°): entrambi i candidati (0° e 180°) distano 90°
    final SessionWind? w = resolveSessionWind(
      track: s.payload.track,
      forecastFromDeg: 90,
    );
    expect(w, isNotNull);
    expect(w!.fromDeg, 90);
    expect(w.source, WindSource.forecast);
  });

  test('traccia ferma o troppo corta: forecast puro, nessun asse inventato', () {
    final SynthSession still = buildStationaryJitterSession(seconds: 120, jitterM: 5);
    final SessionWind? w =
        resolveSessionWind(track: still.payload.track, forecastFromDeg: 200);
    expect(w, isNotNull);
    expect(w!.fromDeg, 200);
    expect(w.source, WindSource.forecast);
  });

  test('round-trip JSON', () {
    const SessionWind w =
        SessionWind(fromDeg: 187.5, source: WindSource.forecastAxis);
    expect(SessionWind.fromJson(w.toJson()).toJson(), w.toJson());
  });
}
