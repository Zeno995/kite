import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/units.dart';

void main() {
  test('metric keeps m / kt / km', () {
    const UnitFormat u = UnitFormat(UnitSystem.metric);
    expect(u.height(8.42), '8.42');
    expect(u.heightUnit, 'M');
    expect(u.speedMs(10), '19.4'); // 10 m/s = 19.44 kt
    expect(u.speedUnit, 'KT');
    expect(u.distanceM(12345), '12.3');
    expect(u.distanceUnit, 'KM');
  });

  test('imperial converts to ft / mph / mi', () {
    const UnitFormat u = UnitFormat(UnitSystem.imperial);
    expect(u.height(8.42), '27.62'); // 8.42 * 3.2808
    expect(u.heightUnit, 'FT');
    expect(u.speedMs(10), '22.4'); // 10 m/s = 22.37 mph
    expect(u.speedUnit, 'MPH');
    expect(u.distanceM(1609.344), '1.0');
    expect(u.distanceUnit, 'MI');
  });

  test('fromPref maps the stored string, unknown -> metric', () {
    expect(UnitSystem.fromPref('imperial'), UnitSystem.imperial);
    expect(UnitSystem.fromPref('metric'), UnitSystem.metric);
    expect(UnitSystem.fromPref('garbage'), UnitSystem.metric);
  });
}
