import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/metrics/clean_track.dart';

TrackPoint _p(int tMs, double speedMs, {double? accuracyM}) => TrackPoint(
    tMs: tMs, lat: 43.0, lon: 10.0, speedMs: speedMs, accuracyM: accuracyM);

void main() {
  test('scarta punti con accuratezza GPS oltre soglia', () {
    final out = cleanTrack([_p(0, 5, accuracyM: 50), _p(1000, 5, accuracyM: 5)]);
    expect(out, hasLength(1));
    expect(out.single.tMs, 1000);
  });

  test('scarta velocità impossibili (>40 m/s) e negative', () {
    final out = cleanTrack([_p(0, 99), _p(1000, -1), _p(2000, 10)]);
    expect(out, hasLength(1));
    expect(out.single.speedMs, 10);
  });

  test('filtro mediano appiattisce spike isolato di velocità', () {
    final out = cleanTrack([_p(0, 10), _p(1000, 30), _p(2000, 10)]);
    expect(out[1].speedMs, 10); // mediana di [10, 30, 10]
  });

  test('traccia corta (<3 punti) passa invariata dopo i filtri', () {
    final out = cleanTrack([_p(0, 5), _p(1000, 6)]);
    expect(out.map((p) => p.speedMs), [5, 6]);
  });

  test('accuratezza null è accettata (il watch può ometterla)', () {
    expect(cleanTrack([_p(0, 5), _p(1000, 5), _p(2000, 5)]), hasLength(3));
  });
}
