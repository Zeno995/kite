import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/imu_window.dart';
import 'package:kite/domain/jump.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/metrics/jump_refiner.dart';
import 'package:kite/metrics/thresholds.dart';
import '../fixtures/imu_producibility.dart';
import '../fixtures/synth.dart';

/// Finestra di crociera: nessun picco, quota a terra.
ImuWindow _cruise(int tMs) => ImuWindow(
    tMs: tMs, vertPeakG: 1.1, vertRmsG: 0.2, baroAltM: 0.0, baroMinAltM: 0.0, baroMaxAltM: 0.0);

/// Traccia in planata attorno all'istante [tMs]: velocità ampiamente sopra
/// la soglia di stacco, così il sanity check GPS non ha nulla da ridire.
List<TrackPoint> _planing(int tMs) => <TrackPoint>[
      for (var i = -3; i <= 3; i++)
        TrackPoint(
            tMs: tMs + i * 1000, lat: 43.0 + i * 0.0001, lon: 10.0, speedMs: 11, accuracyM: 5),
    ];

void main() {
  // N315 + N219 — baseline dal minimo pre-stacco, apice dal massimo in volo
  test('altezza fusa da min/max delle finestre e stima on-device', () {
    final SynthSession s = buildKiteSession(jumpCount: 1);
    final Jump r =
        refineJumps(onDevice: s.payload.jumpsOnDevice, imu: s.payload.imu, track: s.payload.track)
            .single;
    // baseline 0.0 (minimo del secondo di stacco), apice 3.0 (massimo dello
    // stesso secondo), stima on-device 2.6; il risultato è quella stima
    // barometrica fusa a sua volta con la balistica dell'airtime (E2.5).
    const double baro = kJumpWindowBaroWeight * 3.0 + (1 - kJumpWindowBaroWeight) * 2.6;
    expect(
        r.heightM,
        closeTo(
            kJumpBallisticWeight * ballisticHeightM(1600) + (1 - kJumpBallisticWeight) * baro,
            0.01));
  });

  test('stacco fuori dal confine di secondo: stessa altezza, nessun crollo', () {
    final SynthSession base = buildKiteSession(jumpCount: 1);
    final Jump aligned = refineJumps(
            onDevice: base.payload.jumpsOnDevice, imu: base.payload.imu, track: base.payload.track)
        .single;
    final SynthSession offset = buildKiteSession(jumpCount: 1, clockOffsetMs: 300);
    final Jump shifted = refineJumps(
            onDevice: offset.payload.jumpsOnDevice,
            imu: offset.payload.imu,
            track: offset.payload.track)
        .single;
    expect(shifted.heightM, closeTo(aligned.heightM, 0.01),
        reason: '300 ms di sfasamento del clock GPS non possono cambiare l\'altezza del salto');
    expect(shifted.heightM, greaterThan(2.0));
  });

  test('scarta candidati con airtime sotto soglia (falsi positivi chop)', () {
    const Jump fake = Jump(tTakeoffMs: 0, airtimeMs: 100, heightM: 0.5, landingPeakG: 2.0);
    expect(refineJumps(onDevice: const [fake], imu: const [], track: const <TrackPoint>[]), isEmpty);
  });

  test('scarta candidati oltre l\'airtime massimo (payload da una build watch precedente)', () {
    const Jump absurd = Jump(tTakeoffMs: 0, airtimeMs: 12000, heightM: 9.0, landingPeakG: 3.0);
    expect(refineJumps(onDevice: const [absurd], imu: const [], track: const <TrackPoint>[]), isEmpty);
  });

  test('senza IMU la stima on-device resta la base, ma fusione e tetto si applicano', () {
    const Jump j = Jump(tTakeoffMs: 0, airtimeMs: 800, heightM: 2.0, landingPeakG: 3.0);
    final Jump r =
        refineJumps(onDevice: const [j], imu: const [], track: const <TrackPoint>[]).single;
    // Senza finestre la stima barometrica è quella on-device (2.0), ma la
    // balistica non dipende dalle finestre: entra nella fusione lo stesso.
    expect(
        r.heightM,
        closeTo(
            kJumpBallisticWeight * ballisticHeightM(800) + (1 - kJumpBallisticWeight) * 2.0,
            0.01));
    expect(r.landingPeakG, 3.0);
    expect(r.airtimeMs, 800);
  });

  // Il ramo senza IMU è quello in cui il barometro è meno controllabile
  // (aggregazione fallita, build watch precedente): il tetto deve valere anche
  // lì, o la deriva passa intatta proprio dove nessuna finestra la contesta.
  test('senza IMU il tetto di plausibilità ferma comunque la deriva', () {
    const Jump j = Jump(tTakeoffMs: 10000, airtimeMs: 800, heightM: 5.0, landingPeakG: 3.0);
    final Jump r =
        refineJumps(onDevice: const [j], imu: const [], track: _planing(10000)).single;
    expect(r.heightM,
        closeTo(kJumpMaxBallisticRatio * ballisticHeightM(800 + kJumpFreefallLatencyMaxMs), 0.01),
        reason: 'nessuna finestra IMU non è una licenza a mostrare 5 m su 800 ms di volo');
  });

  test('landingPeakG aggiornato dal picco IMU nella finestra di atterraggio', () {
    final SynthSession s = buildKiteSession(jumpCount: 1, hardLanding: true);
    expect(
        refineJumps(
                onDevice: s.payload.jumpsOnDevice, imu: s.payload.imu, track: s.payload.track)
            .single
            .landingPeakG,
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
    final Jump r =
        refineJumps(onDevice: const [j], imu: imu, track: const <TrackPoint>[]).single;
    expect(r.landingPeakG, 5.0, reason: 'l\'impatto è dentro la finestra 11000, non dopo');
    const double baro = kJumpWindowBaroWeight * 2.4 + (1 - kJumpWindowBaroWeight) * 2.0;
    expect(
        r.heightM,
        closeTo(
            kJumpBallisticWeight * ballisticHeightM(1900) + (1 - kJumpBallisticWeight) * baro,
            0.01));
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
    final Jump r =
        refineJumps(onDevice: const [j], imu: imu, track: const <TrackPoint>[]).single;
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
    // `track` in planata: così è il barometro assente — e non il gate GPS —
    // a decidere, e il test resta la controprova che la balistica non riempie
    // il buco.
    final Jump r = refineJumps(onDevice: const [j], imu: imu, track: _planing(1000)).single;
    expect(r.heightM, 0.0);
    expect(r.landingPeakG, 3.6);
  });

  test('stima balistica: h = g·t²/8 sul tempo di volo', () {
    expect(ballisticHeightM(1600), closeTo(3.138, 0.005));
    expect(ballisticHeightM(800), closeTo(0.785, 0.005));
    expect(ballisticHeightM(0), 0);
  });

  test('la balistica entra nella fusione come secondo termine indipendente', () {
    final SynthSession s = buildKiteSession(jumpCount: 1);
    final Jump r = refineJumps(
            onDevice: s.payload.jumpsOnDevice, imu: s.payload.imu, track: s.payload.track)
        .single;
    // baro fuso 2.72 (E2.4), balistica su 1600 ms = 3.138
    expect(
        r.heightM,
        closeTo(
            kJumpBallisticWeight * ballisticHeightM(1600) + (1 - kJumpBallisticWeight) * 2.72,
            0.02));
  });

  test('deriva barometrica: l\'altezza non supera il tetto di plausibilità', () {
    const Jump j = Jump(tTakeoffMs: 10000, airtimeMs: 800, heightM: 5.0, landingPeakG: 3.0);
    final List<ImuWindow> imu = <ImuWindow>[
      _cruise(9000),
      const ImuWindow(
          tMs: 10000, vertPeakG: 4.5, vertRmsG: 0.1, baroAltM: 1.0, baroMinAltM: 0.0, baroMaxAltM: 5.2),
      _cruise(11000),
      _cruise(12000),
    ];
    final Jump r =
        refineJumps(onDevice: const [j], imu: imu, track: _planing(10000)).single;
    expect(r.heightM,
        closeTo(kJumpMaxBallisticRatio * ballisticHeightM(800 + kJumpFreefallLatencyMaxMs), 0.01),
        reason: '800 ms di caduta libera non valgono 5 m nemmeno con la latenza massima, '
            'qualunque cosa dica il barometro');
  });

  test('salto plausibile: il tetto non interviene', () {
    final SynthSession s = buildKiteSession(jumpCount: 1);
    final Jump r = refineJumps(
            onDevice: s.payload.jumpsOnDevice, imu: s.payload.imu, track: s.payload.track)
        .single;
    expect(r.heightM,
        lessThan(kJumpMaxBallisticRatio * ballisticHeightM(1600 + kJumpFreefallLatencyMaxMs)));
    expect(r.heightM, greaterThan(2.5));
  });

  // La latenza spike→freefall (0…kJumpFreefallLatencyMaxMs) sta fuori
  // dall'airtime misurato: il volo vero è più lungo e l'altezza cresce col
  // quadrato del tempo. Un tetto costruito sul solo airtime troncherebbe
  // proprio i salti corti veri — l'errore di onestà speculare alla deriva.
  test('salto corto genuino: il tetto non tronca il volo che la latenza nasconde', () {
    // 300 ms di caduta libera misurati + 300 ms di latenza = 600 ms di volo
    // vero, cioè 0,44 m: il barometro li misura, il tetto non deve negarli.
    final Jump shortJump = Jump(
        tTakeoffMs: 10000,
        airtimeMs: kJumpMinAirtimeMs,
        heightM: ballisticHeightM(kJumpMinAirtimeMs + 300),
        landingPeakG: 3.0);
    final Jump rShort =
        refineJumps(onDevice: <Jump>[shortJump], imu: const [], track: _planing(10000)).single;
    expect(
        rShort.heightM,
        closeTo(
            kJumpBallisticWeight * ballisticHeightM(kJumpMinAirtimeMs) +
                (1 - kJumpBallisticWeight) * ballisticHeightM(kJumpMinAirtimeMs + 300),
            0.005));
    expect(rShort.heightM, greaterThan(2 * ballisticHeightM(kJumpMinAirtimeMs)),
        reason: 'un tetto sul solo airtime avrebbe tagliato qui, a 0,22 m');

    // Stesso conto sul caso peggiore: 800 ms misurati e 500 ms di latenza.
    final Jump longer = Jump(
        tTakeoffMs: 20000,
        airtimeMs: 800,
        heightM: ballisticHeightM(800 + kJumpFreefallLatencyMaxMs),
        landingPeakG: 3.0);
    final Jump rLonger =
        refineJumps(onDevice: <Jump>[longer], imu: const [], track: _planing(20000)).single;
    expect(
        rLonger.heightM,
        closeTo(
            kJumpBallisticWeight * ballisticHeightM(800) +
                (1 - kJumpBallisticWeight) * ballisticHeightM(800 + kJumpFreefallLatencyMaxMs),
            0.005));
    expect(rLonger.heightM, greaterThan(2 * ballisticHeightM(800)));
  });

  test('sanity check GPS: da fermo non esistono salti', () {
    const Jump j = Jump(tTakeoffMs: 3000, airtimeMs: 900, heightM: 1.2, landingPeakG: 3.0);
    final List<TrackPoint> still = <TrackPoint>[
      for (var s = 0; s < 8; s++)
        TrackPoint(tMs: s * 1000, lat: 43.0, lon: 10.0, speedMs: 0.4, accuracyM: 5),
    ];
    expect(refineJumps(onDevice: const [j], imu: const [], track: still), isEmpty,
        reason: 'watch sbatacchiato in spiaggia, non un salto');
  });

  test('sanity check GPS: in planata il salto resta', () {
    const Jump j = Jump(tTakeoffMs: 3000, airtimeMs: 900, heightM: 1.2, landingPeakG: 3.0);
    expect(refineJumps(onDevice: const [j], imu: const [], track: _planing(3000)), hasLength(1));
  });

  test('nessun fix vicino allo stacco: il salto non viene scartato', () {
    const Jump j = Jump(tTakeoffMs: 60000, airtimeMs: 900, heightM: 1.2, landingPeakG: 3.0);
    final List<TrackPoint> far = <TrackPoint>[
      for (var s = 0; s < 5; s++)
        TrackPoint(tMs: s * 1000, lat: 43.0, lon: 10.0, speedMs: 0.4, accuracyM: 5),
    ];
    expect(refineJumps(onDevice: const [j], imu: const [], track: far), hasLength(1),
        reason: 'senza fix attorno allo stacco non si conclude niente');
  });
}
