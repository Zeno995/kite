import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/imu_window.dart';
import 'package:kite/domain/jump.dart';
import 'package:kite/metrics/jump_refiner.dart';
import 'package:kite/metrics/thresholds.dart';
import '../fixtures/imu_producibility.dart';
import '../fixtures/synth.dart';

/// Finestra di crociera: nessun picco, quota a terra.
ImuWindow _cruise(int tMs) => ImuWindow(
    tMs: tMs, vertPeakG: 1.1, vertRmsG: 0.2, baroAltM: 0.0, baroMinAltM: 0.0, baroMaxAltM: 0.0);

void main() {
  // N315 + N219 — baseline dal minimo pre-stacco, apice dal massimo in volo
  test('altezza fusa da min/max delle finestre e stima on-device', () {
    final SynthSession s = buildKiteSession(jumpCount: 1);
    final Jump r =
        refineJumps(onDevice: s.payload.jumpsOnDevice, imu: s.payload.imu).single;
    // baseline 0.0 (minimo del secondo di stacco), apice 3.0 (massimo dello
    // stesso secondo), stima on-device 2.6
    expect(r.heightM, closeTo(kJumpWindowBaroWeight * 3.0 + (1 - kJumpWindowBaroWeight) * 2.6, 0.01));
  });

  test('stacco fuori dal confine di secondo: stessa altezza, nessun crollo', () {
    final Jump aligned =
        refineJumps(onDevice: buildKiteSession(jumpCount: 1).payload.jumpsOnDevice,
                    imu: buildKiteSession(jumpCount: 1).payload.imu).single;
    final SynthSession offset = buildKiteSession(jumpCount: 1, clockOffsetMs: 300);
    final Jump shifted =
        refineJumps(onDevice: offset.payload.jumpsOnDevice, imu: offset.payload.imu).single;
    expect(shifted.heightM, closeTo(aligned.heightM, 0.01),
        reason: '300 ms di sfasamento del clock GPS non possono cambiare l\'altezza del salto');
    expect(shifted.heightM, greaterThan(2.0));
  });

  test('scarta candidati con airtime sotto soglia (falsi positivi chop)', () {
    const Jump fake = Jump(tTakeoffMs: 0, airtimeMs: 100, heightM: 0.5, landingPeakG: 2.0);
    expect(refineJumps(onDevice: const [fake], imu: const []), isEmpty);
  });

  test('scarta candidati oltre l\'airtime massimo (payload da una build watch precedente)', () {
    const Jump absurd = Jump(tTakeoffMs: 0, airtimeMs: 12000, heightM: 9.0, landingPeakG: 3.0);
    expect(refineJumps(onDevice: const [absurd], imu: const []), isEmpty);
  });

  test('senza IMU restituisce le stime on-device (airtime valido)', () {
    const Jump j = Jump(tTakeoffMs: 0, airtimeMs: 800, heightM: 2.0, landingPeakG: 3.0);
    expect(refineJumps(onDevice: const [j], imu: const []).single.heightM, 2.0);
  });

  test('landingPeakG aggiornato dal picco IMU nella finestra di atterraggio', () {
    final SynthSession s = buildKiteSession(jumpCount: 1, hardLanding: true);
    expect(
        refineJumps(onDevice: s.payload.jumpsOnDevice, imu: s.payload.imu).single.landingPeakG,
        5.5);
  });

  // N218 — l'atterraggio cade nella seconda metà del secondo
  test('atterraggio a 11.9 s: la finestra che contiene l\'impatto non viene esclusa', () {
    const Jump j = Jump(tTakeoffMs: 10000, airtimeMs: 1900, heightM: 2.0, landingPeakG: 2.1);
    final List<ImuWindow> imu = <ImuWindow>[
      _cruise(9000),
      // Secondo dello stacco: due letture, 0.0 a terra prima del pop e 2.4 in
      // volo. L'ultima delle due è anche il sample-and-hold di fine secondo.
      const ImuWindow(
          tMs: 10000, vertPeakG: 4.6, vertRmsG: 0.1, baroAltM: 2.4, baroMinAltM: 0.0, baroMaxAltM: 2.4),
      // Secondo dell'atterraggio: 2.0 ancora in aria, poi 0.0 a terra — qui è
      // la lettura bassa a chiudere il secondo.
      const ImuWindow(
          tMs: 11000, vertPeakG: 5.0, vertRmsG: 0.3, baroAltM: 0.0, baroMinAltM: 0.0, baroMaxAltM: 2.0),
      _cruise(12000),
      _cruise(13000),
    ];
    // Le finestre scritte a mano rispettano la stessa invariante dei
    // builder: al più due letture per secondo (vedi imu_producibility.dart).
    expectProducibleAt1Hz(imu);
    final Jump r = refineJumps(onDevice: const [j], imu: imu).single;
    expect(r.landingPeakG, 5.0, reason: 'l\'impatto è dentro la finestra 11000, non dopo');
    expect(r.heightM,
        closeTo(kJumpWindowBaroWeight * 2.4 + (1 - kJumpWindowBaroWeight) * 2.0, 0.01));
  });

  // A51 — salto corto: lo stacco non può diventare l'atterraggio
  test('salto da 350 ms nello stesso secondo dello stacco: nessun falso atterraggio duro', () {
    const Jump j = Jump(tTakeoffMs: 30100, airtimeMs: 350, heightM: 0.6, landingPeakG: 2.2);
    final List<ImuWindow> imu = <ImuWindow>[
      _cruise(29000),
      // Stacco e atterraggio dentro questo secondo: 0.0 a terra prima del pop
      // e 0.7 all'apice. Nessuna terza lettura arriva prima delle 31 s, quindi
      // il sample-and-hold di fine secondo resta 0.7.
      const ImuWindow(
          tMs: 30000, vertPeakG: 4.5, vertRmsG: 0.1, baroAltM: 0.7, baroMinAltM: 0.0, baroMaxAltM: 0.7),
      _cruise(31000),
      _cruise(32000),
    ];
    // Le finestre scritte a mano rispettano la stessa invariante dei
    // builder: al più due letture per secondo (vedi imu_producibility.dart).
    expectProducibleAt1Hz(imu);
    final Jump r = refineJumps(onDevice: const [j], imu: imu).single;
    expect(r.landingPeakG, 2.2,
        reason: 'vale la misura on-device a 50 Hz, non il 4.5 g dello stacco');
    expect(r.landingPeakG, lessThan(kHardLandingG));
  });

  // Nessuna quota misurata (barometro negato, N317/E3.9)
  test('finestre senza quota: nessuna altezza inventata, resta la stima on-device', () {
    const Jump j = Jump(tTakeoffMs: 1000, airtimeMs: 1500, heightM: 0.0, landingPeakG: 3.0);
    final List<ImuWindow> imu = <ImuWindow>[
      const ImuWindow(tMs: 0, vertPeakG: 1.0, vertRmsG: 0.2, baroAltM: null),
      const ImuWindow(tMs: 1000, vertPeakG: 4.4, vertRmsG: 0.1, baroAltM: null),
      const ImuWindow(tMs: 2000, vertPeakG: 3.6, vertRmsG: 0.3, baroAltM: null),
      const ImuWindow(tMs: 3000, vertPeakG: 1.0, vertRmsG: 0.2, baroAltM: null),
    ];
    // Le finestre scritte a mano rispettano la stessa invariante dei
    // builder: al più due letture per secondo (vedi imu_producibility.dart).
    expectProducibleAt1Hz(imu);
    final Jump r = refineJumps(onDevice: const [j], imu: imu).single;
    expect(r.heightM, 0.0);
    expect(r.landingPeakG, 3.6);
  });
}
