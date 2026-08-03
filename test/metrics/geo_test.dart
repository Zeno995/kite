import 'package:flutter_test/flutter_test.dart';
import 'package:kite/metrics/geo.dart';

void main() {
  test('haversine: 0.001° di latitudine ≈ 111.2 m', () {
    expect(haversineM(43.0, 10.0, 43.001, 10.0), closeTo(111.2, 1.0));
  });

  test('haversine: distanza nulla', () {
    expect(haversineM(43.0, 10.0, 43.0, 10.0), 0);
  });

  test('bearing: verso nord = 0, verso est = 90', () {
    expect(bearingDeg(43.0, 10.0, 43.001, 10.0), closeTo(0, 0.5));
    expect(bearingDeg(43.0, 10.0, 43.0, 10.001), closeTo(90, 0.5));
  });

  test('angleDiffDeg gestisce il wrap a 360', () {
    expect(angleDiffDeg(350, 10), closeTo(20, 0.001));
    expect(angleDiffDeg(10, 350), closeTo(20, 0.001));
    expect(angleDiffDeg(0, 180), closeTo(180, 0.001));
    expect(angleDiffDeg(90, 90), closeTo(0, 0.001));
  });
}
