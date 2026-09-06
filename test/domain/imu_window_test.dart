import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/imu_window.dart';

void main() {
  test('min/max espliciti vincono sul sample-and-hold', () {
    const ImuWindow w = ImuWindow(
      tMs: 1000,
      vertPeakG: 4.5,
      vertRmsG: 0.1,
      baroAltM: 1.5,
      baroMinAltM: 0.0,
      baroMaxAltM: 3.0,
    );
    expect(w.minAltM, 0.0);
    expect(w.maxAltM, 3.0);
  });

  test('payload senza min/max (build watch precedente): fallback sull\'unica quota nota', () {
    const ImuWindow w =
        ImuWindow(tMs: 1000, vertPeakG: 1.1, vertRmsG: 0.2, baroAltM: 0.8);
    expect(w.minAltM, 0.8);
    expect(w.maxAltM, 0.8);
  });

  test('nessuna quota misurata: min e max restano null, mai 0.0', () {
    const ImuWindow w =
        ImuWindow(tMs: 1000, vertPeakG: 1.1, vertRmsG: 0.2, baroAltM: null);
    expect(w.minAltM, isNull);
    expect(w.maxAltM, isNull);
  });

  test('round-trip JSON con e senza min/max', () {
    const ImuWindow full = ImuWindow(
        tMs: 2000, vertPeakG: 3.0, vertRmsG: 0.3, baroAltM: 1.0, baroMinAltM: 0.2, baroMaxAltM: 2.4);
    expect(ImuWindow.fromJson(full.toJson()).toJson(), full.toJson());

    final ImuWindow legacy = ImuWindow.fromJson(const <String, dynamic>{
      'tMs': 3000,
      'vertPeakG': 1.2,
      'vertRmsG': 0.2,
      'baroAltM': 0.5,
    });
    expect(legacy.baroMinAltM, isNull);
    expect(legacy.maxAltM, 0.5);
  });
}
