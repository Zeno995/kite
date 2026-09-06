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

  test('asse obliquo che contraddice il forecast: forecast puro (N222)', () {
    final SynthSession s = buildKiteSession();
    // Forecast 195°, asse 175°: i candidati sono 265° e 85°, distanti 70° e
    // 110° dal forecast. Il più vicino resta a 70° dall'unica misura reale
    // di vento — oltre il tetto — e su quella base tack/gybe si
    // invertirebbero in blocco. Vince il forecast.
    final SessionWind? w = resolveSessionWind(
      track: s.payload.track,
      forecastFromDeg: 195,
      travelAxisDeg: 175,
    );
    expect(w, isNotNull);
    expect(w!.fromDeg, 195);
    expect(w.source, WindSource.forecast);
  });

  test('asse obliquo entro il tetto: affina ancora il forecast', () {
    final SynthSession s = buildKiteSession();
    // Asse 130° → candidati 220° e 40°; il forecast 195° dista 25° da 220°:
    // l'asse conferma il forecast, lo affina, e resta forecastAxis.
    final SessionWind? w = resolveSessionWind(
      track: s.payload.track,
      forecastFromDeg: 195,
      travelAxisDeg: 130,
    );
    expect(w, isNotNull);
    expect(w!.fromDeg, 220);
    expect(w.source, WindSource.forecastAxis);
  });

  test('round-trip JSON', () {
    const SessionWind w =
        SessionWind(fromDeg: 187.5, source: WindSource.forecastAxis);
    expect(SessionWind.fromJson(w.toJson()).toJson(), w.toJson());
  });
}
