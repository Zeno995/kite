## E2 — Motore metriche: correttezza e onestà delle misure

Ogni numero che l'app mostra su una sessione è misurato o assente: traccia ripulita (accuratezza sconosciuta, spike ai bordi, salti geometrici, buchi temporali), manovre che esistono solo dove il rider si muove davvero, salti con baseline barometrica corretta e altezza limitata dalla fisica, foil che non conta il tempo che non ha misurato, vento reale come sorgente di tack/gybe e VMG, VMG/angolo al vento come metrica persistita e mostrata, e una nota di tolleranza che dice la verità sulle frequenze di campionamento e sull'assenza di calibrazione.

**Ordine e dipendenze:** E2.1 → E2.2 → E2.3 → E2.4 → E2.5 → E2.6 → E2.7 → E2.8 → E2.9 → E2.10 → E2.11.

Dipendenze da altri epic:
- **Tutto E2 dopo E0** (`KiteLog.warn/error`, analyzer stretto: tipi espliciti e `unawaited` obbligatori nei blocchi nuovi) **e dopo E1** — servono `SessionMeta`/`SessionDao.metaById(String)`/`SessionDao.trackJsonById(String)`/`decodeTrack(String)` (E1.2), `SessionMetrics.fromJson(json, {int version})` + `SessionMetrics.currentVersion` (E1.2), `SessionConditions` + `SessionEnricher` + `sessionEnricherProvider` (E1.10), colonna `Sessions.conditionsJson` e `metricsVersion` (E1.1).
- **E2.5 ed E2.6 dopo E3.9**: E3.9 rende opzionale la quota (`MotionSample.altM: Double?`, `ImuWindow.baroAltM: Double?` lato Swift, `JumpDetector.add(vertG:altM:tMs:)` con `altM: Double?`) e introduce `SessionSummary.baroAvailable` + `SessionMetrics.jumpsWithoutHeight`. E2.5 aggiunge min/max baro alla stessa struct e E2.6 li usa: eseguirli prima di E3.9 significherebbe riscrivere due volte `ImuAggregator.swift` e `Payload.swift`. Se il ledger arriva a E2.5 con E3 incompleto, completare prima E3.1→E3.9.
- **[Ratifica del 2026-09-06 — E3.9 prima di mostrare altezze in una build di release]** La riga qui sopra usa la numerazione dell'epic prima del consolidamento: con quella del ledger i task che dipendono da E3.9 sono **E2.4 ed E2.5**. E2.4 è stato eseguito **prima** di E3.9 e ha reso opzionale tutta la catena Dart più `ImuWindow` lato Swift, ma non `MotionSample`: `SessionRecorder.swift:19` tiene `public let altM: Double` (passata non-opzionale a `jumpDetector.add` e `imuAggregator.add`, righe 203 e 210) e `ios/KiteWatch/Sensors/MotionProvider.swift` parte da `lastAltM = 0`. Senza barometro (altimetro assente o permesso «Movimento e fitness» negato) ogni finestra porta quindi `baroMinAltM == baroMaxAltM == 0,0` **misurato**, il refiner fonde uno zero vero e la UI mostra `0,0 m` invece di `—`: «barometro assente» resta indistinguibile da «salto raso terra». **Decisione di piano:** nessuna build di release, TestFlight o Ad Hoc che mostri altezze di salto prima che E3.9 sia dentro; fino ad allora il difetto è noto e dichiarato, non chiuso. Dettaglio nella sezione «Note di coordinamento fra epic» di `docs/superpowers/plans/2026-09-04-kite-release-readiness.md`.
- E2.7 produce `SessionDao.replaceMetrics` su cui **E4.9** (`replaceTrackAndMetrics`, `SessionRepository.reanalyze`) si appoggia per la regola "metriche riscritte ⇒ `metricsVersion + 1`".
- **E5.7** riscrive `jump_replay_screen.dart:453-460`: deve usare `kJumpArcNote` prodotto in E2.10, mai reintrodurre `±0.2` (E2.10 lascia un test che fallisce se succede). **E5.9** rimuove il seed di debug dalla release: il seed resta compilato e i valori usati qui (8,42 m / 2940 ms) restano fisicamente plausibili anche col clamp balistico di E2.6.
- **E7** localizza le stringhe introdotte in E2.7/E2.8/E2.10 (fino ad allora restano EN come il resto della UI).

**Difetti coperti**

- E2.1 — N233 nessun golden dataset reale né fixture condivise Dart/Swift; `synth.dart` copre solo 1 Hz allineato al secondo, heading 90/270, virate 22,5°/s.
- E2.2 — A48 `cleanTrack` accetta `accuracyM == null`; A49 il filtro mediano salta primo e ultimo punto; A53 `movingTimeS` accredita l'intero gap temporale; A54 `distanceM` somma l'haversine anche da fermo e non valida la geometria.
- E2.3 — A14 `detectManeuvers` senza gate di velocità; A52 manovra fino all'ultimo punto con `exitSpeedMs 0` e `success` sempre `false`; N224 virate lente → manovre di durata zero e duplicate.
- E2.4 — A50 una finestra IMU mancante azzera il pumping e diluisce il foil ratio; N319 sessione wing senza IMU → foil a zero invece che assente.
- E2.5 — N227 airtime include la latenza spike→freefall; N228 atterraggi morbidi non chiudono mai il salto; N229 `jumpMaxAirtimeMs = 5000` scarta in silenzio i salti migliori; N219 `ImuWindow.baroAltM` è sample-and-hold di fine secondo.
- E2.6 — N315 `refineJumps` sottostima l'altezza (baseline dal secondo di stacco, picco da quote di fine secondo); A51 con airtime < 500 ms la finestra di atterraggio ingloba lo stacco; N218 finestra di atterraggio esclusa quando l'atterraggio cade nella seconda metà del secondo; N220 altezza salto = solo barometro, nessuna fusione IMU né clamp di plausibilità.
- E2.7 — N222 nessuna sorgente di vento reale: tack/gybe e VMG su `asse + 90°`, correzione manuale promessa e mai esistita.
- E2.8 — N223 VMG/angolo al vento (Must spec §3) non è una metrica: calcolata solo per un flag, mai persistita né mostrata.
- E2.9 — N225 `lowUpwindVmg` falso positivo strutturale; N226 `touchdownInTurn` valutato anche sulle sessioni kite.
- E2.10 — N221 copy tolleranza falso (100 Hz, ±0,2 m, "validated against WOO 3.0 over 240 jumps") in cinque punti della UI.
- E2.11 — N266 passate ridondanti e scansioni O(M×N) nel motore metriche.

---

### Task E2.1: Fixture difficili e golden dataset condiviso Dart/Swift

**Chiude:** N233
**Files:**
- Modify: `test/fixtures/synth.dart:1-180` (file riscritto: walker con offset di clock, cadenza e dropout; nuovi builder)
- Modify: `test/fixtures/synth_test.dart:19-26` (il salto dura ora 1600 ms)
- Create: `test/fixtures/golden.dart`, `test/fixtures/golden_test.dart`, `test/fixtures/golden/README.md`, `test/fixtures/golden/.gitkeep`
- Create: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/GoldenFixtures.swift`, `ios/KiteWatchCore/Tests/KiteWatchCoreTests/GoldenFixtureTests.swift`
- Test: `test/fixtures/synth_test.dart`, `test/fixtures/golden_test.dart`, `ios/KiteWatchCore/Tests/KiteWatchCoreTests/GoldenFixtureTests.swift`
**Interfaces:**
- Consumes: `WatchPayload.fromJson/toJson` (`lib/domain/watch_payload.dart:30-55`), `SessionSummary`, `TrackPoint`, `ImuWindow`, `Jump`; lato Swift `WatchPayload`/`Jump`/`JumpDetector` di `KiteWatchCore` (`Payload.swift:60-81`, `JumpDetector.swift:16`).
- Produces: `class SynthSession` con i campi aggiuntivi `expectedDistanceM`, `expectedMovingTimeS`, `expectedUpwind` (`bool`); `buildKiteSession({int jumpCount, bool hardLanding, int jumpAirtimeMs = 1600, double jumpHeightM = 3.0, int clockOffsetMs = 0})`; `buildWingSession({int foilSegments, int pumpBursts, bool touchdownInTurn, int imuDropEveryN = 0})`; `buildStationaryJitterSession({int seconds, double jitterM})`; `buildSlowTurnSession({double degPerSecond})`; `buildHeadingJitterSession({double jitterDeg})`; `buildGpsGapSession({int gapS})`; `class GoldenSession { final String name; final WatchPayload payload; final Map<String, dynamic> truth; final List<GoldenImuSample> rawImu; }`, `List<GoldenSession> loadGoldenSessions()`; lato Swift `enum GoldenFixtures { static func sessions() throws -> [GoldenSession] }`.

**Prerequisito [UTENTE]:** i file `test/fixtures/golden/*.json` sono registrazioni reali di Watch Ultra e nascono solo dal field test (E13). Questo task consegna il formato, i due loader e i test che li consumano; finché la cartella contiene solo `README.md` e `.gitkeep`, i due test golden si dichiarano `skipped` con il motivo, non verdi per finta.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/fixtures/golden_test.dart` (nuovo):

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/metrics/metrics_engine.dart';

import 'golden.dart';

/// Contratto del golden dataset (spec §6/§10): ogni file in
/// `test/fixtures/golden/` è una sessione reale registrata dal Watch, con la
/// verità misurata a mano accanto. Finché il field test (E13) non ne produce
/// nessuno il test si dichiara `skipped`: mai verde per assenza di dati.
void main() {
  test('golden dataset: il motore riproduce la verità misurata', () {
    final List<GoldenSession> sessions = loadGoldenSessions();
    if (sessions.isEmpty) {
      markTestSkipped(
        'nessun golden in test/fixtures/golden/ — registrarli col protocollo '
        'in test/fixtures/golden/README.md (field test E13)',
      );
      return;
    }
    for (final GoldenSession g in sessions) {
      final r = analyzeSession(g.payload);
      final Map<String, dynamic> truth = g.truth;

      if (truth['jumpCount'] != null) {
        expect(r.metrics.jumps, hasLength(truth['jumpCount'] as int),
            reason: '${g.name}: numero di salti');
      }
      if (truth['bestHeightM'] != null) {
        final double best = r.metrics.jumps.isEmpty
            ? 0
            : r.metrics.jumps.map((j) => j.heightM).reduce((a, b) => a > b ? a : b);
        expect(best, closeTo((truth['bestHeightM'] as num).toDouble(), 0.5),
            reason: '${g.name}: altezza migliore');
      }
      if (truth['distanceM'] != null) {
        expect(r.metrics.speed.distanceM,
            closeTo((truth['distanceM'] as num).toDouble(), (truth['distanceM'] as num) * 0.05),
            reason: '${g.name}: distanza entro il 5%');
      }
      if (truth['maneuverCount'] != null) {
        expect(r.metrics.maneuvers, hasLength(truth['maneuverCount'] as int),
            reason: '${g.name}: numero di manovre');
      }
    }
  });

  test('golden dataset: ogni file dichiara nome, payload e verità', () {
    for (final GoldenSession g in loadGoldenSessions()) {
      expect(g.name, isNotEmpty);
      expect(g.payload.track, isNotEmpty, reason: '${g.name}: traccia vuota');
      expect(g.truth, isNotEmpty, reason: '${g.name}: nessuna verità dichiarata');
    }
  });
}
```

`test/fixtures/synth_test.dart` — sostituire il test alle righe 19-26 e aggiungere i casi nuovi:

```dart
  test('sessione kite: i salti hanno finestra IMU con picco e bump barometrico', () {
    final s = buildKiteSession(jumpCount: 1);
    final j = s.expectedJumps.single;
    expect(j.airtimeMs, 1600); // apice dentro le finestre di volo, altezza fisicamente coerente
    final windows = s.payload.imu
        .where((w) => w.tMs >= j.tTakeoffMs && w.tMs <= j.tTakeoffMs + j.airtimeMs + 1000);
    expect(windows.any((w) => w.vertPeakG > 2.5), isTrue);
    expect(windows.any((w) => w.baroAltM > 2.0), isTrue);
  });

  test('clockOffsetMs sposta i campioni traccia fuori dal confine di secondo', () {
    final s = buildKiteSession(jumpCount: 1, clockOffsetMs: 300);
    expect(s.payload.track.first.tMs % 1000, 300);
    expect(s.expectedJumps.single.tTakeoffMs % 1000, 300);
    // le finestre IMU restano allineate al secondo, come le produce il watch
    for (final w in s.payload.imu) {
      expect(w.tMs % 1000, 0);
    }
  });

  test('traccia stazionaria con jitter: nessun punto sopra la soglia di movimento', () {
    final s = buildStationaryJitterSession(seconds: 300);
    expect(s.payload.track, hasLength(300));
    expect(s.payload.track.every((p) => p.speedMs < 1.5), isTrue);
    expect(s.expectedManeuvers, 0);
    expect(s.expectedDistanceM, 0);
  });

  test('virata lenta: rotazione graduale sotto la soglia di stabilità per punto', () {
    final s = buildSlowTurnSession(degPerSecond: 8);
    expect(s.expectedManeuvers, 1);
    expect(s.payload.track.length, greaterThan(60));
  });

  test('jitter di heading su bordi dritti: nessuna bolina reale', () {
    final s = buildHeadingJitterSession(jitterDeg: 20);
    expect(s.expectedUpwind, isFalse);
    expect(s.expectedManeuvers, 1); // solo la virata fra i due bordi
  });

  test('buco GPS: la traccia salta di gapS secondi in un colpo', () {
    final s = buildGpsGapSession(gapS: 600);
    final gaps = <int>[];
    for (var i = 1; i < s.payload.track.length; i++) {
      gaps.add(s.payload.track[i].tMs - s.payload.track[i - 1].tMs);
    }
    expect(gaps.where((g) => g > 5000), hasLength(1));
    expect(gaps.firstWhere((g) => g > 5000), 600000);
  });

  test('dropout IMU: una finestra su N manca del tutto', () {
    final s = buildWingSession(imuDropEveryN: 4);
    final Set<int> seconds = s.payload.imu.map((w) => w.tMs ~/ 1000).toSet();
    final int lastSecond = s.payload.track.last.tMs ~/ 1000;
    expect(seconds.length, lessThan(lastSecond));
    expect(seconds.contains(3), isFalse); // secondo 3, 7, 11… assenti
    expect(seconds.contains(2), isTrue);
  });
```

`ios/KiteWatchCore/Tests/KiteWatchCoreTests/GoldenFixtureTests.swift` (nuovo):

```swift
import XCTest
@testable import KiteWatchCore

/// Le stesse fixture che `flutter test` legge da `test/fixtures/golden/`
/// (spec §10: "algoritmo salti Swift con stesse fixture condivise"): qui si
/// verifica che il payload prodotto dal watch sia decodificabile dal tipo
/// Swift e che, dove esiste lo stream 50 Hz grezzo, `JumpDetector` riproduca
/// esattamente i salti della verità misurata.
final class GoldenFixtureTests: XCTestCase {

  func testGoldenPayloadsDecodeWithTheSwiftSchema() throws {
    let sessions = try GoldenFixtures.sessions()
    try XCTSkipIf(sessions.isEmpty,
                  "nessun golden in test/fixtures/golden/ — vedi il README (field test E13)")
    for s in sessions {
      XCTAssertFalse(s.payload.track.isEmpty, "\(s.name): traccia vuota")
      XCTAssertEqual(s.payload.schemaVersion, WatchPayload.supportedSchemaVersion, s.name)
      if let expected = s.truth["jumpCount"] as? Int {
        XCTAssertEqual(s.payload.jumpsOnDevice.count, expected, "\(s.name): salti nel payload")
      }
    }
  }

  func testJumpDetectorReplaysTheRawStream() throws {
    let sessions = try GoldenFixtures.sessions().filter { !$0.rawImu.isEmpty }
    try XCTSkipIf(sessions.isEmpty, "nessun golden con stream IMU 50 Hz grezzo")
    for s in sessions {
      var detector = JumpDetector()
      var jumps: [Jump] = []
      for sample in s.rawImu {
        if let j = detector.add(vertG: sample.vertG, altM: sample.altM, tMs: sample.tMs) {
          jumps.append(j)
        }
      }
      if let expected = s.truth["jumpCount"] as? Int {
        XCTAssertEqual(jumps.count, expected, "\(s.name): salti ricostruiti dallo stream grezzo")
      }
    }
  }
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/fixtures/` → `Error: Couldn't resolve the package 'golden.dart'` / `Target of URI doesn't exist: 'golden.dart'`, poi `The function 'buildStationaryJitterSession' isn't defined`, `No named parameter with the name 'clockOffsetMs'`, `No named parameter with the name 'imuDropEveryN'`, `The getter 'expectedDistanceM' isn't defined for the class 'SynthSession'`.

`cd ios/KiteWatchCore && swift test` → `error: cannot find 'GoldenFixtures' in scope`.

- [ ] **Step 3: Implementazione minima**

`test/fixtures/synth.dart` — file riscritto per intero:

```dart
import 'dart:math';

import 'package:kite/domain/imu_window.dart';
import 'package:kite/domain/jump.dart';
import 'package:kite/domain/session_summary.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/domain/watch_payload.dart';

/// Sessione sintetica con ground truth nota per costruzione.
/// Deterministica: il solo rumore è un [Random] con seme fisso, così i test
/// sono ripetibili byte per byte.
class SynthSession {
  final WatchPayload payload;
  final List<Jump> expectedJumps;
  final int expectedManeuvers;
  final double travelAxisDeg;
  final int expectedFoilTimeS;
  final int expectedPumpCount;

  /// Distanza percorsa in movimento (m), nota per costruzione: 0 per le
  /// tracce stazionarie, che servono proprio a verificare che il motore non
  /// la inventi.
  final double expectedDistanceM;

  /// Secondi con velocità ≥ soglia di movimento e senza buchi temporali.
  final int expectedMovingTimeS;

  /// `true` solo se la sessione contiene bordi di bolina veri (nessuno dei
  /// builder attuali li produce: servono a documentare l'assenza).
  final bool expectedUpwind;

  const SynthSession({
    required this.payload,
    required this.expectedJumps,
    required this.expectedManeuvers,
    required this.travelAxisDeg,
    this.expectedFoilTimeS = 0,
    this.expectedPumpCount = 0,
    this.expectedDistanceM = 0,
    this.expectedMovingTimeS = 0,
    this.expectedUpwind = false,
  });
}

class _Walker {
  _Walker({this.clockOffsetMs = 0, this.imuDropEveryN = 0});

  /// Sfasamento costante fra l'orologio della traccia e il confine di
  /// secondo: modella la realtà (i fix GPS arrivano quando arrivano, le
  /// finestre IMU sono sempre allineate al secondo — `ImuAggregator.swift:42`).
  final int clockOffsetMs;

  /// Se > 0, una finestra IMU ogni [imuDropEveryN] secondi non viene emessa
  /// (consegna CoreMotion interrotta a intermittenza).
  final int imuDropEveryN;

  double lat = 43.0;
  double lon = 10.0;
  int tMs = 0;
  var _windowIndex = 0;
  final track = <TrackPoint>[];
  final imu = <ImuWindow>[];

  int get clockMs => tMs + clockOffsetMs;

  /// Avanza di [dtMs] alla velocità/heading dati, aggiungendo un punto
  /// traccia e (salvo dropout) la finestra IMU del secondo corrispondente.
  void step({
    required double speedMs,
    required double headingDeg,
    double vertPeakG = 1.0,
    double vertRmsG = 0.3,
    double baroAltM = 0.0,
    double accuracyM = 5,
    int dtMs = 1000,
    bool emitTrack = true,
  }) {
    final double h = headingDeg * pi / 180;
    final double d = speedMs * dtMs / 1000;
    // Approssimazione locale: 1° lat ≈ 111111 m; 1° lon ≈ 111111*cos(lat) m.
    lat += d * cos(h) / 111111;
    lon += d * sin(h) / (111111 * cos(lat * pi / 180));
    if (emitTrack) {
      track.add(TrackPoint(
          tMs: clockMs,
          lat: lat,
          lon: lon,
          speedMs: speedMs,
          accuracyM: accuracyM,
          baroAltM: baroAltM));
    }
    final bool drop = imuDropEveryN > 0 && _windowIndex % imuDropEveryN == 3;
    if (!drop) {
      imu.add(ImuWindow(
          tMs: (clockMs ~/ 1000) * 1000,
          vertPeakG: vertPeakG,
          vertRmsG: vertRmsG,
          baroAltM: baroAltM));
    }
    _windowIndex++;
    tMs += dtMs;
  }

  /// Salta [ms] senza emettere nulla: buco GPS/IMU (accuratezza degradata,
  /// orologio che avanza comunque).
  void skip(int ms) {
    tMs += ms;
  }
}

/// Kite: bordi alternati est/ovest (heading 90/270) a 12 m/s, virate di 8 s,
/// [jumpCount] salti distribuiti sui bordi.
///
/// [jumpAirtimeMs] 1600 ms con [jumpHeightM] 3,0 m è una coppia fisicamente
/// coerente (parabola: h ≈ g·t²/8 = 3,1 m) e copre almeno due finestre IMU,
/// così la baseline pre-stacco e l'apice cadono in finestre distinte —
/// l'accoppiata 800 ms / 3,0 m usata prima era impossibile e nascondeva il
/// difetto di baseline del refiner (N315).
SynthSession buildKiteSession({
  int jumpCount = 2,
  bool hardLanding = false,
  int jumpAirtimeMs = 1600,
  double jumpHeightM = 3.0,
  int clockOffsetMs = 0,
}) {
  final w = _Walker(clockOffsetMs: clockOffsetMs);
  final jumps = <Jump>[];
  const legSeconds = 60;
  const legs = 4;
  for (var leg = 0; leg < legs; leg++) {
    final heading = leg.isEven ? 90.0 : 270.0;
    for (var s = 0; s < legSeconds; s++) {
      final wantJump = jumps.length < jumpCount && leg < jumpCount && s == 30;
      if (wantJump) {
        final takeoffMs = w.clockMs;
        // secondo di stacco: picco G e inizio salita baro
        w.step(speedMs: 12, headingDeg: heading, vertPeakG: 4.5, vertRmsG: 0.1, baroAltM: 1.5);
        // apice
        w.step(
            speedMs: 11,
            headingDeg: heading,
            vertPeakG: 1.2,
            vertRmsG: 0.05,
            baroAltM: jumpHeightM);
        // atterraggio
        w.step(
            speedMs: 10,
            headingDeg: heading,
            vertPeakG: hardLanding ? 5.5 : 3.0,
            vertRmsG: 0.2,
            baroAltM: 0.0);
        jumps.add(Jump(
            tTakeoffMs: takeoffMs,
            airtimeMs: jumpAirtimeMs,
            heightM: jumpHeightM - 0.4, // stima on-device volutamente più bassa del baro
            landingPeakG: hardLanding ? 5.5 : 3.0));
      } else {
        w.step(speedMs: 12, headingDeg: heading);
      }
    }
    if (leg < legs - 1) {
      final from = leg.isEven ? 90.0 : 270.0;
      final to = leg.isEven ? 270.0 : 90.0;
      for (var s = 0; s < 8; s++) {
        final frac = (s + 1) / 8;
        final heading = (from + (to - from) * frac + 360) % 360;
        w.step(speedMs: 6, headingDeg: heading, vertRmsG: 0.2);
      }
    }
  }
  return SynthSession(
    payload: _payload(w, id: 'synth-kite-1', sport: Sport.kite, jumps: jumps),
    expectedJumps: jumps,
    expectedManeuvers: legs - 1,
    travelAxisDeg: 90,
    expectedMovingTimeS: w.track.length - 1,
  );
}

/// Wing: segmenti alternati on-foil (5 m/s, rms 0.05, 40 s) e off-foil
/// (2 m/s, rms 0.2, 20 s), con [pumpBursts] burst di pumping (3.5 m/s,
/// rms 0.3, 5 s); le virate (4 m/s, rms 0.1) restano on-foil.
/// [imuDropEveryN] > 0 buca una finestra IMU ogni N secondi.
SynthSession buildWingSession({
  int foilSegments = 2,
  int pumpBursts = 2,
  bool touchdownInTurn = false,
  int imuDropEveryN = 0,
}) {
  final w = _Walker(imuDropEveryN: imuDropEveryN);
  const foilSeconds = 40;
  var pumpDone = 0;
  for (var seg = 0; seg < foilSegments; seg++) {
    final heading = seg.isEven ? 90.0 : 270.0;
    for (var s = 0; s < 20; s++) {
      w.step(speedMs: 2.0, headingDeg: heading, vertRmsG: 0.2);
    }
    if (pumpDone < pumpBursts) {
      for (var s = 0; s < 5; s++) {
        w.step(speedMs: 3.5, headingDeg: heading, vertRmsG: 0.3);
      }
      pumpDone++;
    }
    for (var s = 0; s < foilSeconds; s++) {
      w.step(speedMs: 5.0, headingDeg: heading, vertRmsG: 0.05, baroAltM: 0.6);
    }
    if (seg < foilSegments - 1) {
      final from = seg.isEven ? 90.0 : 270.0;
      final to = seg.isEven ? 270.0 : 90.0;
      for (var s = 0; s < 8; s++) {
        final frac = (s + 1) / 8;
        final heading = (from + (to - from) * frac + 360) % 360;
        final baro = touchdownInTurn && s >= 3 && s <= 5 ? 0.0 : 0.6;
        w.step(speedMs: 4.0, headingDeg: heading, vertRmsG: 0.1, baroAltM: baro);
      }
    }
  }
  return SynthSession(
    payload: _payload(w, id: 'synth-wing-1', sport: Sport.wing, jumps: const []),
    expectedJumps: const [],
    expectedManeuvers: foilSegments - 1,
    travelAxisDeg: 90,
    expectedFoilTimeS: foilSegments * foilSeconds + (foilSegments - 1) * 8,
    expectedPumpCount: pumpBursts,
    expectedMovingTimeS: w.track.length - 1,
  );
}

/// Rider fermo in spiaggia col watch acceso: solo jitter GPS. La verità è
/// "nessuna manovra, nessuna distanza, nessun tempo in movimento".
SynthSession buildStationaryJitterSession({int seconds = 300, double jitterM = 3}) {
  final rnd = Random(1789);
  final track = <TrackPoint>[];
  final imu = <ImuWindow>[];
  for (var s = 0; s < seconds; s++) {
    final dLat = (rnd.nextDouble() - 0.5) * 2 * jitterM / 111111;
    final dLon = (rnd.nextDouble() - 0.5) * 2 * jitterM / (111111 * cos(43 * pi / 180));
    track.add(TrackPoint(
        tMs: s * 1000,
        lat: 43.0 + dLat,
        lon: 10.0 + dLon,
        speedMs: rnd.nextDouble() * 0.5,
        accuracyM: 6,
        baroAltM: 0));
    imu.add(ImuWindow(tMs: s * 1000, vertPeakG: 1.05, vertRmsG: 0.05, baroAltM: 0));
  }
  return SynthSession(
    payload: WatchPayload(
      summary: SessionSummary(
          id: 'synth-idle-1',
          sport: Sport.kite,
          startedAt: DateTime.utc(2026, 8, 3, 9),
          durationS: seconds),
      track: track,
      imu: imu,
      jumpsOnDevice: const [],
    ),
    expectedJumps: const [],
    expectedManeuvers: 0,
    travelAxisDeg: 0,
  );
}

/// Wing foiler che strambata larga: rotazione a [degPerSecond] gradi al
/// secondo (tipico su foil), sotto la soglia di stabilità punto-punto.
SynthSession buildSlowTurnSession({double degPerSecond = 8}) {
  final w = _Walker();
  for (var s = 0; s < 40; s++) {
    w.step(speedMs: 8, headingDeg: 90);
  }
  final int turnSteps = (180 / degPerSecond).round();
  for (var s = 1; s <= turnSteps; s++) {
    w.step(speedMs: 7, headingDeg: (90 + degPerSecond * s) % 360, vertRmsG: 0.1);
  }
  for (var s = 0; s < 40; s++) {
    w.step(speedMs: 8, headingDeg: 270);
  }
  return SynthSession(
    payload: _payload(w, id: 'synth-slowturn-1', sport: Sport.wing, jumps: const []),
    expectedJumps: const [],
    expectedManeuvers: 1,
    travelAxisDeg: 90,
    expectedMovingTimeS: w.track.length - 1,
  );
}

/// Due bordi dritti con rumore di heading realistico (fix GPS a 1 Hz su un
/// bordo a 10 m/s): nessuna bolina, ma abbastanza jitter da far entrare
/// punti nel cono di bolina se il vento è stimato come asse+90°.
SynthSession buildHeadingJitterSession({double jitterDeg = 20}) {
  final rnd = Random(4242);
  final w = _Walker();
  double jitter() => (rnd.nextDouble() - 0.5) * 2 * jitterDeg;
  for (var s = 0; s < 60; s++) {
    w.step(speedMs: 10, headingDeg: (90 + jitter() + 360) % 360);
  }
  for (var s = 1; s <= 8; s++) {
    w.step(speedMs: 6, headingDeg: (90 + 22.5 * s) % 360, vertRmsG: 0.2);
  }
  for (var s = 0; s < 60; s++) {
    w.step(speedMs: 10, headingDeg: (270 + jitter() + 360) % 360);
  }
  return SynthSession(
    payload: _payload(w, id: 'synth-jitter-1', sport: Sport.kite, jumps: const []),
    expectedJumps: const [],
    expectedManeuvers: 1,
    travelAxisDeg: 90,
    expectedMovingTimeS: w.track.length - 1,
  );
}

/// Sessione con un buco GPS di [gapS] secondi (accuratezza degradata, punti
/// scartati a monte): prima e dopo il buco il rider è in movimento.
SynthSession buildGpsGapSession({int gapS = 600}) {
  final w = _Walker();
  for (var s = 0; s < 900; s++) {
    w.step(speedMs: 10, headingDeg: 90);
  }
  w.skip(gapS * 1000);
  for (var s = 0; s < 900; s++) {
    w.step(speedMs: 10, headingDeg: 90);
  }
  return SynthSession(
    payload: _payload(w, id: 'synth-gap-1', sport: Sport.wing, jumps: const []),
    expectedJumps: const [],
    expectedManeuvers: 0,
    travelAxisDeg: 90,
    // 1798 intervalli da 1 s: il buco non conta come tempo in movimento
    expectedMovingTimeS: 1798,
  );
}

WatchPayload _payload(
  _Walker w, {
  required String id,
  required Sport sport,
  required List<Jump> jumps,
}) =>
    WatchPayload(
      summary: SessionSummary(
          id: id,
          sport: sport,
          startedAt: DateTime.utc(2026, 8, 1, 10, 30),
          durationS: w.clockMs ~/ 1000),
      track: w.track,
      imu: w.imu,
      jumpsOnDevice: jumps,
    );
```

`test/fixtures/golden.dart` (nuovo):

```dart
/// Loader del golden dataset condiviso Dart/Swift (spec §6/§10).
///
/// Un golden è un file `test/fixtures/golden/<nome>.json`:
/// ```json
/// { "payload": { …WatchPayload.toJson()… },
///   "truth": { "jumpCount": 7, "bestHeightM": 4.2, "distanceM": 18400, "maneuverCount": 26 } }
/// ```
/// Facoltativo, accanto: `<nome>.imu.jsonl`, una riga per campione IMU 50 Hz
/// (`{"tMs":0,"vertG":1.01,"altM":0.0}`) — è lo stream che il `JumpDetector`
/// Swift rigioca in `GoldenFixtureTests`, così i due algoritmi vedono
/// esattamente gli stessi dati.
library;

import 'dart:convert';
import 'dart:io';

import 'package:kite/domain/watch_payload.dart';

class GoldenImuSample {
  const GoldenImuSample({required this.tMs, required this.vertG, this.altM});

  final int tMs;
  final double vertG;
  final double? altM;
}

class GoldenSession {
  const GoldenSession({
    required this.name,
    required this.payload,
    required this.truth,
    required this.rawImu,
  });

  final String name;
  final WatchPayload payload;
  final Map<String, dynamic> truth;
  final List<GoldenImuSample> rawImu;
}

/// Cartella dei golden, relativa alla root del package (che è la cwd di
/// `flutter test`).
Directory goldenDirectory() => Directory('test/fixtures/golden');

List<GoldenSession> loadGoldenSessions() {
  final Directory dir = goldenDirectory();
  if (!dir.existsSync()) return const [];
  final List<File> files = dir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.json'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  return files.map((File f) {
    final Map<String, dynamic> json =
        (jsonDecode(f.readAsStringSync()) as Map).cast<String, dynamic>();
    final String name = f.uri.pathSegments.last.replaceAll('.json', '');
    final File rawFile = File(f.path.replaceAll('.json', '.imu.jsonl'));
    final List<GoldenImuSample> raw = rawFile.existsSync()
        ? rawFile
            .readAsLinesSync()
            .where((l) => l.trim().isNotEmpty)
            .map((l) {
              final Map<String, dynamic> m =
                  (jsonDecode(l) as Map).cast<String, dynamic>();
              return GoldenImuSample(
                tMs: (m['tMs'] as num).round(),
                vertG: (m['vertG'] as num).toDouble(),
                altM: (m['altM'] as num?)?.toDouble(),
              );
            })
            .toList()
        : const <GoldenImuSample>[];
    return GoldenSession(
      name: name,
      payload: WatchPayload.fromJson(
          (json['payload'] as Map).cast<String, dynamic>()),
      truth: (json['truth'] as Map).cast<String, dynamic>(),
      rawImu: raw,
    );
  }).toList();
}
```

`test/fixtures/golden/README.md` (nuovo):

```markdown
# Golden dataset — sessioni reali registrate col Watch Ultra

Questa cartella è la sola fonte di verità misurata del motore metriche (spec §6, §10).
Finché è vuota, `test/fixtures/golden_test.dart` e `GoldenFixtureTests.swift` si
dichiarano **skipped**: nessuna soglia di `lib/metrics/thresholds.dart` o di
`WatchThresholds.swift` può dirsi tarata.

## Come registrarne uno (protocollo, field test E13)

1. Sessione reale col Watch Ultra, minimo 20 minuti, condizioni annotate a mano
   (spot, vento reale in nodi e direzione, tavola/ala).
2. Durante la sessione contare a voce e annotare subito dopo: numero di salti,
   numero di virate e strambate, salto migliore stimato.
3. A sessione chiusa, con l'app in debug: `flutter run` con `--dart-define=KITE_DUMP_PAYLOAD=1`
   scrive il payload grezzo ricevuto dal watch in `Documents/kite-payload-<id>.json`
   (E4.9 persiste già lo stesso blob in `sessions.raw_payload_json`: in alternativa
   estrarlo da lì con `tool/db.sh`).
4. Copiare il file qui come `<data>-<spot>-<sport>.json` **avvolgendolo** nella forma:
   `{"payload": <contenuto del dump>, "truth": { … }}`.
5. Compilare `truth` solo con ciò che è stato **misurato**, mai stimato dal codice:
   `jumpCount`, `maneuverCount`, `bestHeightM` (se c'è un riferimento esterno),
   `distanceM` (se c'è una traccia di confronto), `windDeg` e `windKn` osservati.
   Le chiavi assenti non vengono verificate.
6. Facoltativo ma prezioso: `<stesso nome>.imu.jsonl` con lo stream 50 Hz grezzo
   (una riga JSON per campione: `tMs`, `vertG`, `altM`). È l'unico modo di far
   girare l'algoritmo salti Swift sugli stessi dati del Dart.

## Privacy

I golden contengono coordinate reali. Registrarne solo di spot pubblici e non
committare sessioni che partono da casa: tagliare i primi/ultimi minuti prima
di salvare.
```

`test/fixtures/golden/.gitkeep` (file vuoto, così la cartella esiste in git).

`ios/KiteWatchCore/Tests/KiteWatchCoreTests/GoldenFixtures.swift` (nuovo):

```swift
import Foundation

/// Legge gli stessi file di `test/fixtures/golden/` che usa `flutter test`.
/// Il percorso è risolto da `#filePath` risalendo alla root del repo, così non
/// serve dichiarare risorse in `Package.swift` né duplicare i JSON: la fixture
/// è letteralmente lo stesso byte per byte sui due lati (spec §10).
enum GoldenFixtures {

  struct ImuSample {
    let tMs: Int
    let vertG: Double
    let altM: Double?
  }

  struct GoldenSession {
    let name: String
    let payload: WatchPayload
    let truth: [String: Any]
    let rawImu: [ImuSample]
  }

  /// `<repo>/ios/KiteWatchCore/Tests/KiteWatchCoreTests/GoldenFixtures.swift`
  /// → quattro livelli sopra c'è `<repo>`.
  static var directory: URL {
    URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()   // KiteWatchCoreTests
      .deletingLastPathComponent()   // Tests
      .deletingLastPathComponent()   // KiteWatchCore
      .deletingLastPathComponent()   // ios
      .deletingLastPathComponent()   // <repo>
      .appendingPathComponent("test/fixtures/golden")
  }

  static func sessions() throws -> [GoldenSession] {
    let fm = FileManager.default
    guard let entries = try? fm.contentsOfDirectory(at: directory,
                                                    includingPropertiesForKeys: nil)
    else { return [] }
    let jsons = entries
      .filter { $0.pathExtension == "json" && !$0.lastPathComponent.hasSuffix(".imu.jsonl") }
      .sorted { $0.lastPathComponent < $1.lastPathComponent }

    return try jsons.map { url in
      let data = try Data(contentsOf: url)
      guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let payloadObj = root["payload"]
      else { throw NSError(domain: "GoldenFixtures", code: 1,
                           userInfo: [NSLocalizedDescriptionKey:
                                        "\(url.lastPathComponent): manca la chiave 'payload'"]) }
      let payloadData = try JSONSerialization.data(withJSONObject: payloadObj)
      let payload = try JSONDecoder().decode(WatchPayload.self, from: payloadData)
      let name = url.deletingPathExtension().lastPathComponent
      let rawURL = directory.appendingPathComponent("\(name).imu.jsonl")
      var raw: [ImuSample] = []
      if let text = try? String(contentsOf: rawURL, encoding: .utf8) {
        for line in text.split(separator: "\n") where !line.isEmpty {
          guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                let tMs = obj["tMs"] as? Int, let vertG = obj["vertG"] as? Double
          else { continue }
          raw.append(ImuSample(tMs: tMs, vertG: vertG, altM: obj["altM"] as? Double))
        }
      }
      return GoldenSession(name: name,
                           payload: payload,
                           truth: (root["truth"] as? [String: Any]) ?? [:],
                           rawImu: raw)
    }
  }
}
```

(`WatchPayload` non ha un `init(from:)` custom: la sintesi `Codable` di `Payload.swift:60-81` decodifica `schemaVersion` come `let` normale, quindi il decode funziona senza toccare il sorgente del package.)

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/fixtures/` → verde, con `golden dataset: il motore riproduce la verità misurata` marcato **skipped** (`+2 ~1`).
`cd ios/KiteWatchCore && swift test` → verde, i due test golden `skipped`.
`flutter test` → verde (i test di `test/metrics/` continuano a passare: l'airtime della fixture kite passa da 800 a 1600 ms, ma il refiner attuale include comunque la finestra dell'apice grazie al margine `kJumpPostLandingMs`).
`flutter analyze` → 0 issue.

- [ ] **Step 5: Commit**

```
git add test/fixtures/synth.dart test/fixtures/synth_test.dart test/fixtures/golden.dart test/fixtures/golden_test.dart test/fixtures/golden/README.md test/fixtures/golden/.gitkeep ios/KiteWatchCore/Tests/KiteWatchCoreTests/GoldenFixtures.swift ios/KiteWatchCore/Tests/KiteWatchCoreTests/GoldenFixtureTests.swift
git commit -m "test(metrics): fixture difficili (offset di secondo, virate lente, jitter, dropout) e golden dataset condiviso Dart/Swift

Chiude N233.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E2.2: Traccia pulita — accuratezza ignota, spike ai bordi, distanza e tempo solo dove il rider si è mosso davvero

**Chiude:** A48, A49, A53, A54
**Files:**
- Modify: `lib/metrics/clean_track.dart:1-26` (funzione riscritta: gate accuratezza, plausibilità geometrica, mediano anche sui bordi)
- Modify: `lib/metrics/speed_stats.dart:43-55` (distanza sotto gate di movimento, cap sul gap temporale)
- Modify: `lib/metrics/foil_metrics.dart:42-50` (stesso cap sul gap)
- Modify: `lib/metrics/thresholds.dart:12-13` (+ `kMaxSampleGapMs` subito sotto `kMovingSpeedMs`)
- Test: `test/metrics/clean_track_test.dart` (riscritto), `test/metrics/speed_stats_test.dart` (il test alle righe 14-27 cambia contratto, + 2 nuovi), `test/metrics/foil_metrics_test.dart` (+ 1 nuovo)
**Interfaces:**
- Consumes: da E2.1 `buildStationaryJitterSession({int seconds, double jitterM})`, `buildGpsGapSession({int gapS})` e i campi `SynthSession.expectedDistanceM` / `expectedMovingTimeS`; da `lib/metrics/geo.dart` `haversineM(double, double, double, double)`; le soglie esistenti `kMaxGpsAccuracyM`, `kMaxPlausibleSpeedMs`, `kMovingSpeedMs`.
- Produces: `const int kMaxSampleGapMs = 5000` in `lib/metrics/thresholds.dart`, usata da `computeSpeedStats` e `computeFoilMetrics` (E2.3/E2.4/E2.5 non la toccano; il task che chiude N266 la riusa quando accorpa le passate). Nuovo contratto di `cleanTrack`: ogni punto restituito ha `accuracyM != null && accuracyM <= kMaxGpsAccuracyM`, `tMs` strettamente crescente e uno spostamento compatibile con `kMaxPlausibleSpeedMs` rispetto al punto precedente **tenuto**; la firma `List<TrackPoint> cleanTrack(List<TrackPoint>)` non cambia.

**Soglie su due lati:** `kMaxSampleGapMs` nasce solo in `lib/metrics/thresholds.dart` e **non** ha un gemello in `ios/KiteWatchCore/Sources/KiteWatchCore/WatchThresholds.swift`: il watch non calcola nessuna distanza o tempo in movimento persistito — `SessionRecorder.swift:170-178` accumula `distanceM` solo per il tick live di `onTick`, un valore che non entra mai nel payload e che il motore Dart ricalcola da capo all'ingest. `kMaxGpsAccuracyM`/`kMovingSpeedMs` non cambiano valore, quindi nessun altro allineamento è dovuto qui (`kMaxPlausibleSpeedMs = 40` è già speculare a `LocationSampleMapper.maxPlausibleSpeedMs` di E3.1: questo task non lo modifica).

**Perché `accuracyM == null` diventa uno scarto e non resta un "accetta":** il produttore ha un solo contratto, e lo dichiara due volte — `LocationProvider.swift:47` (`horizontalAccuracy < 0 = non valido → nil`) e, dopo E3.1, `LocationSampleMapper.map` con il test `testNegativeAccuracyBecomesNil`. `null` non significa "il watch ha omesso il campo", significa "CoreLocation dice che questa coordinata non è valida". Il gate Dart va allineato al produttore, non viceversa: cambiare il mapper Swift romperebbe il contratto già testato di E3.1 e perderebbe l'informazione.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/metrics/clean_track_test.dart` — file riscritto per intero:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/metrics/clean_track.dart';

/// Punto di default *valido*: accuratezza 5 m, posizione ferma. I test che
/// vogliono un fix invalido passano `accuracyM: null` esplicitamente.
TrackPoint _p(
  int tMs,
  double speedMs, {
  double? accuracyM = 5,
  double lat = 43.0,
  double lon = 10.0,
}) =>
    TrackPoint(tMs: tMs, lat: lat, lon: lon, speedMs: speedMs, accuracyM: accuracyM);

void main() {
  test('scarta punti con accuratezza GPS oltre soglia', () {
    final List<TrackPoint> out =
        cleanTrack([_p(0, 5, accuracyM: 50), _p(1000, 5, accuracyM: 5)]);
    expect(out, hasLength(1));
    expect(out.single.tMs, 1000);
  });

  test('scarta velocità impossibili (>40 m/s) e negative', () {
    final List<TrackPoint> out = cleanTrack([_p(0, 99), _p(1000, -1), _p(2000, 10)]);
    expect(out, hasLength(1));
    expect(out.single.speedMs, 10);
  });

  test('filtro mediano appiattisce spike isolato di velocità', () {
    final List<TrackPoint> out = cleanTrack([_p(0, 10), _p(1000, 30), _p(2000, 10)]);
    expect(out[1].speedMs, 10); // mediana di [10, 30, 10]
  });

  test('traccia corta (<3 punti) passa invariata dopo i filtri', () {
    final List<TrackPoint> out = cleanTrack([_p(0, 5), _p(1000, 6)]);
    expect(out.map((TrackPoint p) => p.speedMs), [5, 6]);
  });

  // A48 — accuratezza sconosciuta = fix dichiarato non valido dal producer
  test('accuratezza null è scartata: è il valore che il watch usa per «fix non valido»', () {
    expect(cleanTrack([_p(0, 5, accuracyM: null), _p(1000, 5, accuracyM: null)]), isEmpty);

    final List<TrackPoint> mixed = cleanTrack([
      _p(0, 5, accuracyM: null),
      _p(1000, 5),
      _p(2000, 5),
      _p(3000, 5),
    ]);
    expect(mixed, hasLength(3));
    expect(mixed.first.tMs, 1000);
  });

  // A49 — il mediano deve coprire anche il primo e l'ultimo punto
  test('spike di velocità sul PRIMO punto: appiattito dal mediano di bordo', () {
    final List<TrackPoint> out =
        cleanTrack([_p(0, 30), _p(1000, 10), _p(2000, 10), _p(3000, 10)]);
    expect(out.first.speedMs, 10,
        reason: 'un fix in cache con la velocità dell\'auto non può diventare la top speed');
  });

  test('spike di velocità sull\'ULTIMO punto: appiattito dal mediano di bordo', () {
    final List<TrackPoint> out =
        cleanTrack([_p(0, 10), _p(1000, 10), _p(2000, 10), _p(3000, 30)]);
    expect(out.last.speedMs, 10);
  });

  test('un solo spike centrale resta appiattito e i bordi non vengono alterati', () {
    final List<TrackPoint> out =
        cleanTrack([_p(0, 9), _p(1000, 10), _p(2000, 35), _p(3000, 10), _p(4000, 11)]);
    expect(out.map((TrackPoint p) => p.speedMs), [9, 10, 10, 10, 11]);
  });

  // A54 — plausibilità geometrica
  test('punto geometricamente impossibile scartato (2 km in 1 s)', () {
    final List<TrackPoint> out = cleanTrack([
      _p(0, 10),
      _p(1000, 10, lat: 43.02), // ~2,2 km più a nord in 1 s → 2200 m/s
      _p(2000, 10, lat: 43.0001),
      _p(3000, 10, lat: 43.0002),
    ]);
    expect(out, hasLength(3));
    expect(out.every((TrackPoint p) => p.lat < 43.01), isTrue);
  });

  test('timestamp fermo o all\'indietro scartato (mai una divisione per zero)', () {
    final List<TrackPoint> out = cleanTrack([
      _p(0, 10),
      _p(0, 10, lat: 43.0001), // stesso istante
      _p(1000, 10, lat: 43.0002),
      _p(500, 10, lat: 43.0003), // orologio all'indietro
      _p(2000, 10, lat: 43.0004),
    ]);
    expect(out.map((TrackPoint p) => p.tMs), [0, 1000, 2000]);
  });
}
```

`test/metrics/speed_stats_test.dart` — sostituire il test alle righe 14-27 e aggiungere i due nuovi in coda:

```dart
  test('max, media in movimento, distanza e tempo su traccia nota', () {
    // 3 punti a 1s di distanza, spostamento 0.001° lat ≈ 111.2 m ciascuno.
    // Il punto fermo (0.5 m/s) non conta né per la media, né per il tempo in
    // movimento, né per la DISTANZA: quel tratto è jitter, non strada fatta.
    final List<TrackPoint> track = <TrackPoint>[
      const TrackPoint(tMs: 0, lat: 43.000, lon: 10.0, speedMs: 10),
      const TrackPoint(tMs: 1000, lat: 43.001, lon: 10.0, speedMs: 14),
      const TrackPoint(tMs: 2000, lat: 43.002, lon: 10.0, speedMs: 0.5),
    ];
    final SpeedStats s = computeSpeedStats(track);
    expect(s.maxSpeedMs, 14);
    expect(s.avgMovingSpeedMs, closeTo(12, 0.001)); // (10+14)/2
    expect(s.distanceM, closeTo(111.2, 2), reason: 'solo il primo intervallo è in movimento');
    expect(s.movingTimeS, 1);
  });

  // A54 — da fermo il jitter non è distanza
  test('300 s di jitter da fermo: distanza e tempo in movimento restano a zero', () {
    final SynthSession s = buildStationaryJitterSession(seconds: 300);
    final SpeedStats stats = computeSpeedStats(s.payload.track);
    expect(stats.distanceM, s.expectedDistanceM);
    expect(stats.movingTimeS, s.expectedMovingTimeS);
    expect(stats.avgMovingSpeedMs, 0);
  });

  // A53 — un buco temporale non è tempo in movimento
  test('buco GPS di 600 s: il gap non viene accreditato come tempo in movimento', () {
    final SynthSession s = buildGpsGapSession(gapS: 600);
    final SpeedStats stats = computeSpeedStats(s.payload.track);
    expect(stats.movingTimeS, s.expectedMovingTimeS); // 1798, non 2398
    expect(stats.distanceM, closeTo(17980, 50),
        reason: 'i due tratti a 10 m/s, senza inventare il tratto mancante');
  });
```

In testa a `test/metrics/speed_stats_test.dart` aggiungere gli import delle fixture:

```dart
import '../fixtures/synth.dart';
```

`test/metrics/foil_metrics_test.dart` — aggiungere in coda (e in testa `import 'package:kite/domain/imu_window.dart';`, `import 'package:kite/domain/track_point.dart';`):

```dart
  // A53 — il buco temporale non entra né nel foil time né nel denominatore
  test('buco temporale di 600 s tra due tratti on-foil: non diventa foil time', () {
    final List<TrackPoint> track = <TrackPoint>[
      for (var s = 0; s < 3; s++)
        TrackPoint(tMs: s * 1000, lat: 43.0 + s * 0.00005, lon: 10.0, speedMs: 5, accuracyM: 5),
      for (var s = 0; s < 3; s++)
        TrackPoint(
            tMs: 603000 + s * 1000, lat: 43.001 + s * 0.00005, lon: 10.0, speedMs: 5, accuracyM: 5),
    ];
    final List<ImuWindow> imu = <ImuWindow>[
      for (final TrackPoint p in track)
        ImuWindow(tMs: p.tMs, vertPeakG: 1.0, vertRmsG: 0.05, baroAltM: 0.6),
    ];
    final FoilMetrics m = computeFoilMetrics(track: track, imu: imu);
    expect(m.foilTimeS, 4, reason: '2 s + 2 s di volo, non 605 s');
    expect(m.foilRatio, closeTo(1.0, 0.001));
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/metrics/clean_track_test.dart test/metrics/speed_stats_test.dart test/metrics/foil_metrics_test.dart` →
- `accuratezza null è scartata`: `Expected: empty  Actual: [Instance of 'TrackPoint', Instance of 'TrackPoint']`
- `spike di velocità sul PRIMO punto`: `Expected: <10.0>  Actual: <30.0>`
- `spike di velocità sull'ULTIMO punto`: `Expected: <10.0>  Actual: <30.0>`
- `punto geometricamente impossibile scartato`: `Expected: <3>  Actual: <4>`
- `timestamp fermo o all'indietro scartato`: `Expected: [0, 1000, 2000]  Actual: [0, 0, 1000, 500, 2000]`
- `max, media in movimento, distanza e tempo su traccia nota`: `Expected: a numeric value within <2.0> of <111.2>  Actual: <222.4…>`
- `300 s di jitter da fermo`: `Expected: <0.0>  Actual: <7xx.x>` (somma dei jitter)
- `buco GPS di 600 s`: `Expected: <1798>  Actual: <2398>`
- `buco temporale di 600 s tra due tratti on-foil`: `Expected: <4>  Actual: <605>`

- [ ] **Step 3: Implementazione minima**

`lib/metrics/thresholds.dart` — aggiungere subito dopo `kMovingSpeedMs` (riga 13):

```dart
/// Distacco temporale massimo fra due punti traccia consecutivi entro cui
/// l'intervallo è considerato "misurato". Oltre questa soglia c'è un buco
/// (punti scartati da `cleanTrack`, GPS perso, watch in tasca): del tratto
/// mancante non si sa nulla, quindi non viene accreditato né come tempo in
/// movimento né come distanza né come tempo sul foil. 5 s = cinque volte la
/// cadenza nominale a 1 Hz, abbastanza per assorbire un fix saltato senza
/// mai coprire un buco reale. Soglia solo Dart: il watch non calcola
/// distanza o tempo persistiti (cfr. `SessionRecorder.swift:170-178`, valore
/// live mai incluso nel payload).
const int kMaxSampleGapMs = 5000;
```

`lib/metrics/clean_track.dart` — file riscritto per intero:

```dart
import '../domain/track_point.dart';
import 'geo.dart';
import 'thresholds.dart';

/// Pulisce la traccia GPS prima di qualunque metrica.
///
/// Tre passate, in quest'ordine:
/// 1. **scarto dei fix non utilizzabili** — accuratezza assente o oltre
///    soglia, velocità negativa o impossibile. `accuracyM == null` NON è
///    "il watch non l'ha detto": è il valore con cui il producer codifica
///    `CLLocation.horizontalAccuracy < 0`, cioè "questa coordinata non è
///    valida" (`LocationProvider.swift:47`, `LocationSampleMapper.map`);
/// 2. **plausibilità geometrica** — uno spostamento che implicherebbe più di
///    [kMaxPlausibleSpeedMs] rispetto all'ultimo punto *tenuto* è un salto di
///    posizione, non un tratto percorso; stesso trattamento per un orologio
///    fermo o che va all'indietro;
/// 3. **filtro mediano a finestra 3 sulla velocità**, applicato a TUTTI i
///    punti, bordi compresi: sui due estremi la finestra è quella "spostata"
///    (`[p0,p1,p2]` e `[pn-3,pn-2,pn-1]`). Replicare il punto di bordo
///    (`[p0,p0,p1]`) non servirebbe a niente — la mediana di `[30,30,10]` è
///    ancora 30, cioè lo spike sopravvivrebbe esattamente come prima.
List<TrackPoint> cleanTrack(List<TrackPoint> raw) {
  final List<TrackPoint> plausible = <TrackPoint>[];
  for (final TrackPoint p in raw) {
    final double? accuracyM = p.accuracyM;
    if (accuracyM == null || accuracyM > kMaxGpsAccuracyM) continue;
    if (p.speedMs < 0 || p.speedMs > kMaxPlausibleSpeedMs) continue;
    if (plausible.isNotEmpty) {
      final TrackPoint prev = plausible.last;
      final int dtMs = p.tMs - prev.tMs;
      if (dtMs <= 0) continue;
      final double stepM = haversineM(prev.lat, prev.lon, p.lat, p.lon);
      if (stepM / (dtMs / 1000) > kMaxPlausibleSpeedMs) continue;
    }
    plausible.add(p);
  }
  if (plausible.length < 3) return plausible;

  final int last = plausible.length - 1;
  final List<TrackPoint> out = <TrackPoint>[];
  for (var i = 0; i <= last; i++) {
    final int centre = i == 0 ? 1 : (i == last ? last - 1 : i);
    final List<double> window = <double>[
      plausible[centre - 1].speedMs,
      plausible[centre].speedMs,
      plausible[centre + 1].speedMs,
    ]..sort();
    out.add(plausible[i].copyWith(speedMs: window[1]));
  }
  return out;
}
```

`lib/metrics/speed_stats.dart` — sostituire il ciclo (righe 43-55):

```dart
  for (var i = 0; i < track.length; i++) {
    final TrackPoint p = track[i];
    if (p.speedMs > maxS) maxS = p.speedMs;
    if (i > 0) {
      final TrackPoint prev = track[i - 1];
      final int dtMs = p.tMs - prev.tMs;
      // Un intervallo conta solo se è stato davvero misurato (niente buchi,
      // A53) e solo se il rider si stava muovendo (A54): da fermo il jitter
      // GPS a 1 Hz somma chilometri mai percorsi, e quel valore finisce nel
      // tile distanza e nel backend community (`sync_api.dart` `distance_m`).
      if (dtMs > 0 && dtMs <= kMaxSampleGapMs && p.speedMs >= kMovingSpeedMs) {
        distance += haversineM(prev.lat, prev.lon, p.lat, p.lon);
        movingMs += dtMs;
      }
    }
    if (p.speedMs >= kMovingSpeedMs) {
      movingSpeedSum += p.speedMs;
      movingCount++;
    }
  }
```

`lib/metrics/foil_metrics.dart` — sostituire le righe 42-50:

```dart
  for (var i = 1; i < track.length; i++) {
    final TrackPoint p = track[i];
    final int dt = p.tMs - track[i - 1].tMs;
    // A53: oltre kMaxSampleGapMs l'intervallo è un buco, non un secondo di
    // sessione — né a numeratore (foil) né a denominatore (movimento), e
    // interrompe l'eventuale burst di pumping in corso.
    if (dt <= 0 || dt > kMaxSampleGapMs) {
      inPump = false;
      continue;
    }
    final ImuWindow? w = bySecond[p.tMs ~/ 1000];
    if (p.speedMs >= kMovingSpeedMs) movingMs += dt;
    if (w == null) {
      inPump = false;
      continue;
    }
```

(il resto della funzione resta invariato).

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/metrics/` → verde (`clean_track_test.dart` 9 test, `speed_stats_test.dart` 5, `foil_metrics_test.dart` 5).
`flutter test` → verde: `test/fixtures/synth_test.dart` non tocca queste funzioni; `test/metrics/metrics_engine_test.dart` continua a passare (la sessione kite sintetica è tutta a 12 m/s con `accuracyM: 5` e passi di 12 m/s, quindi né il gate di movimento né quello geometrico scartano qualcosa); i test in `test/data/` e `test/ui/` usano metriche seminate a mano.
`flutter analyze` → 0 issue.

- [ ] **Step 5: Commit**

```
git add lib/metrics/clean_track.dart lib/metrics/speed_stats.dart lib/metrics/foil_metrics.dart lib/metrics/thresholds.dart test/metrics/clean_track_test.dart test/metrics/speed_stats_test.dart test/metrics/foil_metrics_test.dart
git commit -m "fix(metrics): traccia pulita — fix non validi scartati, mediano sui bordi, distanza e tempo solo dove misurati

Chiude A48, A49, A53, A54.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E2.3: `JumpDetector` — airtime = tempo di volo vero, atterraggi morbidi che chiudono il salto, cap non più a 5 s

**Chiude:** N227, N228, N229
**Files:**
- Modify: `ios/KiteWatchCore/Sources/KiteWatchCore/WatchThresholds.swift:12-16` (`jumpMaxAirtimeMs` 5000 → 10000, + `jumpLandingPeakWindowMs`, `jumpSettledBandG`, `jumpSettledMs`)
- Modify: `ios/KiteWatchCore/Sources/KiteWatchCore/JumpDetector.swift:5-49` (macchina a stati riscritta: `.landing` nuovo, `tFreefallMs` nello stato, contatore degli scarti)
- Modify: `lib/metrics/thresholds.dart:15-16` (+ `kJumpMaxAirtimeMs`, gemello Dart di `jumpMaxAirtimeMs`)
- Modify: `lib/metrics/jump_refiner.dart:17` (gate massimo oltre a quello minimo)
- Modify: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/JumpDetectorTests.swift:27-35` (airtime atteso 820 → 800) e il test `testJumpWithoutAltitudeKeepsAirtimeAndReportsZeroHeight` aggiunto da E3.9 (airtime 820 → 800 + coda di campioni), + 6 test nuovi
- Modify: `test/metrics/jump_refiner_test.dart` (+ 1 test)
- Test: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/JumpDetectorTests.swift`, `test/metrics/jump_refiner_test.dart`
**Interfaces:**
- Consumes: da E3.9 `JumpDetector.add(vertG: Double, altM: Double?, tMs: Int) -> Jump?` e lo stato con quote opzionali; `WatchThresholds.jumpTakeoffPeakG/jumpFreefallMaxG/jumpFreefallWindowMs/jumpMinAirtimeMs/jumpLandingMinPeakG`; `Jump(tTakeoffMs:airtimeMs:heightM:landingPeakG:)` (`Payload.swift:34-44`, forma invariata).
- Produces: `WatchThresholds.jumpLandingPeakWindowMs`, `WatchThresholds.jumpSettledBandG`, `WatchThresholds.jumpSettledMs`, `WatchThresholds.jumpMaxAirtimeMs = 10_000`; `JumpDetector.rejectedOverMaxAirtimeCount: Int` (`public private(set)`); `kJumpMaxAirtimeMs = 10000` in `lib/metrics/thresholds.dart`. **Nuovo contratto di `Jump.airtimeMs`: durata del volo misurata dal primo campione in caduta libera all'atterraggio, non dallo spike di stacco.** `tTakeoffMs` resta l'istante dello spike (serve al replay per allinearsi alla traccia). E2.4 ed E2.5 leggono `airtimeMs` con questa semantica.

**Prerequisito [UTENTE]:** i valori numerici nuovi (`jumpMaxAirtimeMs = 10_000`, `jumpSettledBandG = 0.35`, `jumpSettledMs = 300`, `jumpLandingPeakWindowMs = 200`) sono euristiche: la taratura definitiva richiede il golden dataset del field test (E13, task E2.1). Il codice e i test di questo task non dipendono da quella taratura.

**Soglie su due lati:** `jumpMaxAirtimeMs` passa da 5000 a **10000** e il gemello Dart `kJumpMaxAirtimeMs = 10000` nasce qui con lo stesso valore, con test su entrambi i lati (Swift: un salto da 6 s viene tenuto, uno da 11 s scartato; Dart: un candidato da 12 s viene rifiutato dal refiner). `jumpMinAirtimeMs` (300) e `kJumpMinAirtimeMs` (300) **non cambiano valore** ma cambiano significato su entrambi i lati insieme (si applicano al volo, non a volo + latenza). `jumpLandingPeakWindowMs`, `jumpSettledBandG` e `jumpSettledMs` restano **solo Swift** e la loro dichiarazione lo dice: descrivono la forma del segnale a 50 Hz, che il motore Dart non vede mai (riceve solo finestre da 1 s).

**Perché il candidato scartato non viene conservato con un flag:** la seconda metà del fix proposto da N229 ("conservare il candidato con flag «non confermato»") richiederebbe un campo nuovo su `Jump`, cioè `schemaVersion 2` del payload e un fallback Dart — esattamente la deviazione che E3 ha deciso per iscritto di non introdurre prima della review (decisione su N57/N62). Qui si alza la soglia al valore fisicamente sensato (un hangtime di kite oltre i 10 s non esiste) e si rende lo scarto **osservabile** con `rejectedOverMaxAirtimeCount`, invece che silenzioso: se il field test mostrerà scarti veri, il contatore lo dirà senza cambiare il payload.

- [ ] **Step 1: Scrivi il test che fallisce**

`ios/KiteWatchCore/Tests/KiteWatchCoreTests/JumpDetectorTests.swift` — sostituire `testDetectsJumpWithBaroHeight` (righe 27-35) e aggiungere i sei test nuovi:

```swift
  func testDetectsJumpWithBaroHeight() {
    var d = JumpDetector()
    let jumps = feed(&d, airtimeMs: 800, peakLanding: 3.5)
    XCTAssertEqual(jumps.count, 1)
    let j = jumps[0]
    XCTAssertEqual(j.airtimeMs, 800,
                   "N227: volo puro (2820-2020), non 820 = volo + latenza spike→freefall")
    XCTAssertEqual(j.tTakeoffMs, 2000, "lo spike resta l'ancora temporale per il replay")
    XCTAssertEqual(j.heightM, 3.0, accuracy: 0.2)
    XCTAssertEqual(j.landingPeakG, 3.5, accuracy: 0.001)
  }

  // MARK: N227 — l'airtime misura il volo, non l'attesa del freefall

  func testAirtimeExcludesTheSpikeToFreefallLatency() {
    var d = JumpDetector()
    var jumps: [Jump] = []
    var t = 0
    func step(_ v: Double) {
      if let j = d.add(vertG: v, altM: 0, tMs: t) { jumps.append(j) }
      t += 20
    }
    for _ in 0..<50 { step(1.0) }     // crociera, t 0…980
    step(4.5)                          // spike di stacco a t = 1000
    for _ in 0..<20 { step(1.0) }      // 400 ms di carico prima del freefall
    for _ in 0..<30 { step(0.1) }      // freefall da t = 1420 a t = 2000
    step(3.0)                          // atterraggio a t = 2020
    for _ in 0..<50 { step(1.0) }

    XCTAssertEqual(jumps.count, 1)
    XCTAssertEqual(jumps[0].airtimeMs, 600,
                   "600 ms di volo: i 420 ms fra spike e freefall non sono hangtime (erano 1020)")
    XCTAssertEqual(jumps[0].tTakeoffMs, 1000)
  }

  func testChopSpikeWithTwentyMillisecondsOfFreefallIsNotAJump() {
    var d = JumpDetector()
    var jumps: [Jump] = []
    var t = 0
    func step(_ v: Double) {
      if let j = d.add(vertG: v, altM: 0, tMs: t) { jumps.append(j) }
      t += 20
    }
    for _ in 0..<50 { step(1.0) }     // crociera
    step(4.5)                          // botta di chop a t = 1000
    for _ in 0..<24 { step(1.0) }      // 480 ms di carico: il rider non è mai in aria
    step(0.1)                          // un solo campione sotto soglia, t = 1500
    step(3.0)                          // colpo successivo a t = 1520
    for _ in 0..<50 { step(1.0) }

    XCTAssertTrue(jumps.isEmpty,
                  "20 ms di volo non superano jumpMinAirtimeMs; prima passavano come 520 ms")
  }

  // MARK: N228 — atterraggi morbidi e picco reale dell'impatto

  func testSoftLandingBelowTwoGClosesTheJump() {
    var d = JumpDetector()
    var jumps: [Jump] = []
    var t = 0
    func step(_ v: Double) {
      if let j = d.add(vertG: v, altM: 0, tMs: t) { jumps.append(j) }
      t += 20
    }
    for _ in 0..<50 { step(1.0) }     // crociera
    step(4.5)                          // stacco a t = 1000
    for _ in 0..<35 { step(0.1) }      // freefall t = 1020…1700
    step(1.8)                          // tocco morbido su acqua piatta, t = 1720
    for _ in 0..<40 { step(1.0) }      // carico assestato da t = 1740

    XCTAssertEqual(jumps.count, 1, "un atterraggio a 1.8 g chiude il salto, non lo perde")
    XCTAssertEqual(jumps[0].airtimeMs, 720, "volo fino al primo campione assestato (1740-1020)")
    XCTAssertEqual(jumps[0].landingPeakG, 1.8, accuracy: 0.001,
                   "il picco vero dell'atterraggio, non la soglia di chiusura")
  }

  func testLandingPeakIsTheMaximumOfTheImpactNotTheCrossingSample() {
    var d = JumpDetector()
    var jumps: [Jump] = []
    var t = 0
    func step(_ v: Double) {
      if let j = d.add(vertG: v, altM: 0, tMs: t) { jumps.append(j) }
      t += 20
    }
    for _ in 0..<50 { step(1.0) }     // crociera
    step(4.5)                          // stacco a t = 1000
    for _ in 0..<30 { step(0.1) }      // freefall t = 1020…1600
    step(2.2)                          // primo campione sopra soglia, t = 1620
    step(3.4)
    step(5.6)                          // impatto vero, t = 1660
    for _ in 0..<50 { step(1.0) }

    XCTAssertEqual(jumps.count, 1)
    XCTAssertEqual(jumps[0].airtimeMs, 600)
    XCTAssertEqual(jumps[0].landingPeakG, 5.6, accuracy: 0.001,
                   "prima usciva 2.2 g: grade A e nessun hardLanding su un botto da 5.6 g")
  }

  // MARK: N229 — il cap non scarta più i salti migliori

  func testSixSecondHangtimeIsStillAJump() {
    var d = JumpDetector()
    var jumps: [Jump] = []
    var t = 0
    func step(_ v: Double, _ alt: Double = 0) {
      if let j = d.add(vertG: v, altM: alt, tMs: t) { jumps.append(j) }
      t += 20
    }
    for _ in 0..<50 { step(1.0) }
    step(4.5)                          // stacco a t = 1000
    for _ in 0..<300 { step(0.1, 6.0) } // 6 s di volo, t = 1020…7000
    step(4.0)                          // atterraggio a t = 7020
    for _ in 0..<50 { step(1.0) }

    XCTAssertEqual(jumps.count, 1, "6 s di hangtime sono un salto, non un artefatto")
    XCTAssertEqual(jumps[0].airtimeMs, 6000)
    XCTAssertEqual(d.rejectedOverMaxAirtimeCount, 0)
  }

  func testAbsurdHangtimeIsRejectedAndCounted() {
    var d = JumpDetector()
    var jumps: [Jump] = []
    var t = 0
    func step(_ v: Double) {
      if let j = d.add(vertG: v, altM: 0, tMs: t) { jumps.append(j) }
      t += 20
    }
    for _ in 0..<50 { step(1.0) }
    step(4.5)                          // stacco a t = 1000
    for _ in 0..<550 { step(0.1) }      // 11 s "in aria": watch caduto, non un salto
    step(3.5)
    for _ in 0..<50 { step(1.0) }

    XCTAssertTrue(jumps.isEmpty)
    XCTAssertEqual(d.rejectedOverMaxAirtimeCount, 1, "lo scarto è osservabile, non silenzioso")
  }
```

Nello stesso file, il test aggiunto da E3.9 va allineato al nuovo contratto (airtime di volo puro e coda di campioni che chiude la finestra di picco):

```swift
  func testJumpWithoutAltitudeKeepsAirtimeAndReportsZeroHeight() {
    var d = JumpDetector()
    var jump: Jump?
    var t = 0
    func step(_ v: Double) {
      if let j = d.add(vertG: v, altM: nil, tMs: t) { jump = j }
      t += 20
    }
    for _ in 0..<50 { step(1.0) }
    step(4.5)
    for _ in 0..<40 { step(0.1) }   // 800 ms di volo
    step(3.0)
    for _ in 0..<20 { step(1.0) }   // chiude la finestra di picco dell'atterraggio

    XCTAssertNotNil(jump)
    XCTAssertEqual(jump?.airtimeMs, 800)
    XCTAssertEqual(jump?.heightM, 0,
                   "senza quota l'altezza non è misurabile: 0 nel payload, ma summary.baroAvailable=false la rende non mostrabile")
  }
```

`test/metrics/jump_refiner_test.dart` — aggiungere in coda:

```dart
  test('scarta candidati oltre l\'airtime massimo (payload da una build watch precedente)', () {
    const Jump absurd = Jump(tTakeoffMs: 0, airtimeMs: 12000, heightM: 9.0, landingPeakG: 3.0);
    expect(refineJumps(onDevice: const [absurd], imu: const []), isEmpty,
        reason: 'kJumpMaxAirtimeMs è il gemello Dart di WatchThresholds.jumpMaxAirtimeMs');
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`cd ios/KiteWatchCore && swift test --filter JumpDetectorTests` →
- `value of type 'JumpDetector' has no member 'rejectedOverMaxAirtimeCount'` (errore di compilazione);
rimosse temporaneamente quelle due righe, i fallimenti sono:
- `testDetectsJumpWithBaroHeight`: `XCTAssertEqual failed: ("820") is not equal to ("800")`
- `testAirtimeExcludesTheSpikeToFreefallLatency`: `("1020") is not equal to ("600")`
- `testChopSpikeWithTwentyMillisecondsOfFreefallIsNotAJump`: `XCTAssertTrue failed` (un salto da 520 ms)
- `testSoftLandingBelowTwoGClosesTheJump`: `("0") is not equal to ("1")`
- `testLandingPeakIsTheMaximumOfTheImpactNotTheCrossingSample`: `("2.2") is not equal to ("5.6")`
- `testSixSecondHangtimeIsStillAJump`: `("0") is not equal to ("1")`

`flutter test test/metrics/jump_refiner_test.dart` → `Undefined name 'kJumpMaxAirtimeMs'` una volta scritto il gate; con il codice attuale il test fallisce con `Expected: empty  Actual: [Instance of 'Jump']`.

- [ ] **Step 3: Implementazione minima**

`ios/KiteWatchCore/Sources/KiteWatchCore/WatchThresholds.swift` — sostituire le righe 12-15 e aggiungere le tre soglie nuove:

```swift
  /// Airtime (volo puro) oltre cui il candidato è scartato come falso (ms;
  /// range 3000-8000 nella prima stesura, alzato a 10 s con N227/N229: da
  /// quando l'airtime non include più la latenza spike→freefall, 5 s
  /// tagliavano hangtime reali. Oltre i 10 s non c'è più un salto: c'è un
  /// watch caduto o un sensore fermo). Gemello Dart: `kJumpMaxAirtimeMs`.
  public static let jumpMaxAirtimeMs = 10_000
  /// Picco g totale che apre la chiusura del salto come atterraggio
  /// (unità g; range 1.5-3). Gemello Dart: nessuno.
  public static let jumpLandingMinPeakG = 2.0
  /// Dopo il primo campione sopra `jumpLandingMinPeakG`, quanto si continua
  /// a cercare il massimo dell'impatto prima di emettere il salto (ms). Il
  /// campione di attraversamento non è il picco: a 50 Hz il massimo arriva
  /// tipicamente 40-120 ms dopo. Solo watch: il motore Dart vede finestre da
  /// 1 s, non il segnale grezzo.
  public static let jumpLandingPeakWindowMs = 200
  /// Semiampiezza della banda attorno a 1 g entro cui il carico è
  /// "assestato" (unità g). Solo watch, per lo stesso motivo.
  public static let jumpSettledBandG = 0.35
  /// Permanenza continua nella banda assestata che chiude un atterraggio
  /// morbido, cioè uno che non supera mai `jumpLandingMinPeakG` (ms). Solo
  /// watch, per lo stesso motivo.
  public static let jumpSettledMs = 300
```

`ios/KiteWatchCore/Sources/KiteWatchCore/JumpDetector.swift` — file riscritto per intero:

```swift
import Foundation

/// Rilevatore salti in tempo reale su stream 50Hz (vertG totale + quota baro
/// opzionale). Macchina a stati:
/// `riding` → `takeoff` (spike) → `airborne` (caduta libera) → `landing`
/// (finestra di picco dell'impatto) → `Jump`.
///
/// Due contratti che valgono anche per il lato Dart:
/// - `airtimeMs` è il tempo di **volo**: dal primo campione in caduta libera
///   all'atterraggio. La latenza fra lo spike di stacco e l'inizio del
///   freefall (fino a `jumpFreefallWindowMs`) non è hangtime e non va né
///   mostrata né sommata in `total_airtime_s` (N227);
/// - `tTakeoffMs` resta l'istante dello spike: è l'ancora con cui il replay
///   e il refiner si allineano alla traccia GPS e alle finestre IMU.
public struct JumpDetector {
  private enum State {
    case riding
    case takeoff(tMs: Int, baseAlt: Double?)
    case airborne(tMs: Int, tFreefallMs: Int, baseAlt: Double?, maxAlt: Double?,
                  settledSinceMs: Int?, peakG: Double)
    case landing(tMs: Int, tFreefallMs: Int, tLandingMs: Int,
                 baseAlt: Double?, maxAlt: Double?, peakG: Double)
  }

  private var state: State = .riding

  /// Candidati buttati via perché il "volo" superava `jumpMaxAirtimeMs`.
  /// Esiste per rendere lo scarto osservabile (test e diagnostica di field
  /// test) invece che silenzioso: il payload non cambia forma.
  public private(set) var rejectedOverMaxAirtimeCount = 0

  public init() {}

  public mutating func add(vertG: Double, altM: Double?, tMs: Int) -> Jump? {
    switch state {
    case .riding:
      if vertG >= WatchThresholds.jumpTakeoffPeakG {
        state = .takeoff(tMs: tMs, baseAlt: altM)
      }
      return nil

    case .takeoff(let t0, let baseAlt):
      if tMs - t0 > WatchThresholds.jumpFreefallWindowMs {
        state = .riding // spike senza freefall in finestra: non era uno stacco
      } else if vertG <= WatchThresholds.jumpFreefallMaxG {
        state = .airborne(tMs: t0, tFreefallMs: tMs, baseAlt: baseAlt, maxAlt: altM,
                          settledSinceMs: nil, peakG: vertG)
      }
      return nil

    case .airborne(let t0, let tFree, let baseAlt, let maxAlt, let settledSince, let peakG):
      // `nil` propaga: se manca una delle due quote l'altezza non è
      // misurabile e vale 0 — il consumatore la scarta via
      // `SessionSummary.baroAvailable == false`, non la mostra.
      let newMax: Double? = [maxAlt, altM].compactMap { $0 }.max()
      let newPeak = max(peakG, vertG)
      if tMs - tFree > WatchThresholds.jumpMaxAirtimeMs {
        rejectedOverMaxAirtimeCount += 1
        state = .riding
        return nil
      }
      if vertG >= WatchThresholds.jumpLandingMinPeakG {
        // Non si chiude qui: il campione di attraversamento non è il picco.
        state = .landing(tMs: t0, tFreefallMs: tFree, tLandingMs: tMs,
                         baseAlt: baseAlt, maxAlt: newMax, peakG: newPeak)
        return nil
      }
      // Atterraggio morbido (< jumpLandingMinPeakG): il carico torna stabile
      // attorno a 1 g e ci resta. Senza questa uscita il salto restava "in
      // aria" fino al prossimo colpo di chop o veniva scartato dal cap.
      let settled = abs(vertG - 1.0) <= WatchThresholds.jumpSettledBandG
      let since: Int? = settled ? (settledSince ?? tMs) : nil
      if let since, tMs - since >= WatchThresholds.jumpSettledMs {
        state = .riding
        return makeJump(t0: t0, tFreefall: tFree, tLanding: since,
                        baseAlt: baseAlt, maxAlt: newMax, peakG: newPeak)
      }
      state = .airborne(tMs: t0, tFreefallMs: tFree, baseAlt: baseAlt, maxAlt: newMax,
                        settledSinceMs: since, peakG: newPeak)
      return nil

    case .landing(let t0, let tFree, let tLanding, let baseAlt, let maxAlt, let peakG):
      // La quota non si aggiorna più: il rider è sull'acqua, ogni salita
      // barometrica da qui in poi è deriva, non salto.
      let newPeak = max(peakG, vertG)
      if tMs - tLanding < WatchThresholds.jumpLandingPeakWindowMs {
        state = .landing(tMs: t0, tFreefallMs: tFree, tLandingMs: tLanding,
                         baseAlt: baseAlt, maxAlt: maxAlt, peakG: newPeak)
        return nil
      }
      state = .riding
      return makeJump(t0: t0, tFreefall: tFree, tLanding: tLanding,
                      baseAlt: baseAlt, maxAlt: maxAlt, peakG: newPeak)
    }
  }

  private func makeJump(t0: Int, tFreefall: Int, tLanding: Int,
                        baseAlt: Double?, maxAlt: Double?, peakG: Double) -> Jump? {
    let airtime = tLanding - tFreefall
    guard airtime >= WatchThresholds.jumpMinAirtimeMs else { return nil }
    let height: Double
    if let base = baseAlt, let peak = maxAlt {
      height = max(0, peak - base)
    } else {
      height = 0
    }
    return Jump(tTakeoffMs: t0, airtimeMs: airtime, heightM: height, landingPeakG: peakG)
  }
}
```

`lib/metrics/thresholds.dart` — sostituire le righe 15-16:

```dart
/// Airtime minimo perché un candidato salto sia valido (ms). Speculare a
/// `WatchThresholds.jumpMinAirtimeMs`. Dopo N227 si applica al **volo**
/// (primo campione in caduta libera → atterraggio), non a volo + latenza di
/// rilevamento: stesso numero, misura diversa, su entrambi i lati insieme.
const int kJumpMinAirtimeMs = 300;

/// Airtime massimo plausibile per un salto (ms). Speculare a
/// `WatchThresholds.jumpMaxAirtimeMs`: il gate esiste anche qui perché un
/// payload prodotto da una build watch precedente può contenere candidati
/// oltre soglia, e il refiner è l'ultimo posto in cui possono essere fermati
/// prima di PB, classifiche e feed.
const int kJumpMaxAirtimeMs = 10000;
```

`lib/metrics/jump_refiner.dart` — sostituire la riga 17:

```dart
  final Iterable<Jump> valid = onDevice.where(
      (Jump j) => j.airtimeMs >= kJumpMinAirtimeMs && j.airtimeMs <= kJumpMaxAirtimeMs);
```

- [ ] **Step 4: Esegui e verifica che passi**

`cd ios/KiteWatchCore && swift test` → verde (`JumpDetectorTests` 11 test; `SessionRecorderTests` continua a passare: `feedJumpStream` chiude con 50 campioni di crociera, più che sufficienti a esaurire `jumpLandingPeakWindowMs`).
`flutter test test/metrics/` → verde.
`flutter test` → verde: `test/fixtures/synth.dart` costruisce i `Jump` a mano con `airtimeMs: 1600` (E2.1), dentro il nuovo intervallo `[300, 10000]`.
`flutter analyze` → 0 issue.

- [ ] **Step 5: Commit**

```
git add ios/KiteWatchCore/Sources/KiteWatchCore/JumpDetector.swift ios/KiteWatchCore/Sources/KiteWatchCore/WatchThresholds.swift ios/KiteWatchCore/Tests/KiteWatchCoreTests/JumpDetectorTests.swift lib/metrics/thresholds.dart lib/metrics/jump_refiner.dart test/metrics/jump_refiner_test.dart
git commit -m "fix(watch): airtime = volo misurato, atterraggi morbidi chiudono il salto, cap a 10 s

Chiude N227, N228, N229.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E2.4: Quota per finestra con min e max, baseline pre-stacco e finestra di atterraggio calcolate per sovrapposizione

**Chiude:** N219, N315, N218, A51
**Files:**
- Modify: `ios/KiteWatchCore/Sources/KiteWatchCore/ImuAggregator.swift:6-49` (min/max per finestra accanto al sample-and-hold)
- Modify: `ios/KiteWatchCore/Sources/KiteWatchCore/Payload.swift:22-32` (`ImuWindow` + `baroMinAltM`/`baroMaxAltM`)
- Modify: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/ImuAggregatorTests.swift:5-30` (le due asserzioni su `baroAltM` diventano opzionali) + 2 test nuovi
- Modify: `lib/domain/imu_window.dart:1-27` (file riscritto: quota opzionale + min/max + getter di fallback)
- Modify: `lib/metrics/jump_refiner.dart:1-44` (file riscritto: selezione per sovrapposizione)
- Modify: `lib/metrics/error_detector.dart:46-55` (touchdown su quote che possono mancare)
- Modify: `lib/metrics/thresholds.dart:51-53` (`kJumpBaroWeight` → `kJumpWindowBaroWeight`, 0.7 → 0.3)
- Modify: `test/fixtures/synth.dart` (blocco del salto in `buildKiteSession` e firma di `_Walker.step`), `test/fixtures/synth_test.dart:25`
- Modify: `test/metrics/jump_refiner_test.dart` (file riscritto)
- Create: `test/domain/imu_window_test.dart`
- Test: `test/metrics/jump_refiner_test.dart`, `test/domain/imu_window_test.dart`, `ios/KiteWatchCore/Tests/KiteWatchCoreTests/ImuAggregatorTests.swift`
**Interfaces:**
- Consumes: da E3.9 `ImuWindow.baroAltM: Double?` (Swift), `ImuAggregator.add(vertG:altM:tMs:)` con quota opzionale e `lastAlt` che sopravvive al reset; da E2.3 `kJumpMaxAirtimeMs` e la semantica di `Jump.airtimeMs` (volo puro); da E2.1 `buildKiteSession({int jumpCount, bool hardLanding, int jumpAirtimeMs, double jumpHeightM, int clockOffsetMs})` e `_Walker.step`.
- Produces: `ImuWindow.baroMinAltM` / `ImuWindow.baroMaxAltM` (`Double?` in Swift, `double?` in Dart), i getter Dart `ImuWindow.minAltM` / `ImuWindow.maxAltM` (fallback su `baroAltM` per i payload prodotti da build precedenti), `kJumpWindowBaroWeight = 0.3`, `_Walker.step({double? baroMinAltM, double? baroMaxAltM})` nelle fixture. `refineJumps({required List<Jump> onDevice, required List<ImuWindow> imu})` conserva la firma (E2.5 la estende con `track:`).

**Dipendenza d'ordine:** dopo E3.9 (rende `baroAltM` opzionale lato Swift e introduce `SessionSummary.baroAvailable`) e dopo E2.3 (`kJumpMaxAirtimeMs`, airtime di volo puro). Eseguirlo prima significherebbe riscrivere `ImuAggregator.swift` e `Payload.swift` due volte.

**Soglie su due lati:** l'unica soglia toccata è `kJumpBaroWeight`, che viene **rinominata** in `kJumpWindowBaroWeight` e passa da 0.7 a **0.3**. Non ha e non deve avere un gemello in `WatchThresholds.swift`: è il peso di una fusione che avviene solo nel motore Dart (il watch non fonde nulla, calcola la sua stima e basta). L'inversione è la conclusione diretta di N219: finché la finestra portava una sola quota di fine secondo, il refiner pesava al 70 % la stima **più grossolana** e degradava quella on-device, che è un max−min a 50 Hz (`JumpDetector.swift`). Con min/max per finestra la stima da finestre diventa un controllo indipendente credibile, ma resta campionata a 1 Hz: 0.3 alla finestra, 0.7 all'on-device.

**Quanto vale davvero il min/max (nessuna promessa gonfiata):** `MotionProvider.swift` riceve gli aggiornamenti di `CMAltimeter` a circa 1 Hz e li tiene in sample-and-hold sui campioni a 50 Hz, quindi dentro un secondo il min e il max valgono al più due letture distinte. Il guadagno reale non è "campionare l'apice", è **non perdere la baseline**: il minimo del secondo di stacco è la quota a terra prima del pop, mentre la quota di fine secondo — l'unico valore disponibile prima di questo task — è già a mezz'aria. È esattamente il termine che `refineJumps` sbagliava (N315).

**Perché `schemaVersion` resta 1:** i due campi sono additivi e opzionali, esattamente come `SessionSummary.baroAvailable` di E3.9. Il caso "app nuova + watch vecchio" (payload senza min/max, p.es. una sessione rimasta nell'outbox durante l'aggiornamento) è gestito dai getter di fallback, che ricadono sul valore che quel payload ha davvero; il caso "watch nuovo + app vecchia" non esiste, watch e app si installano dallo stesso build. Alzare `supportedSchemaVersion` renderebbe illeggibili quei payload in coda, che è il contrario di ciò che serve.

- [ ] **Step 1: Scrivi il test che fallisce**

`ios/KiteWatchCore/Tests/KiteWatchCoreTests/ImuAggregatorTests.swift` — nelle righe 19 e 29 le asserzioni su `baroAltM` diventano `XCTAssertEqual(out[0].baroAltM, 0.0)` / `XCTAssertEqual(w!.baroAltM, 0.6)` (confronto fra `Double?` e letterale, senza `accuracy:`), e si aggiungono in coda:

```swift
  func testWindowKeepsMinAndMaxAltitudeNotJustTheLastSample() {
    var agg = ImuAggregator()
    // salita e ridiscesa dentro lo stesso secondo: l'apice è a metà finestra
    for (i, alt) in [0.0, 1.2, 3.1, 1.4, 0.2].enumerated() {
      _ = agg.add(vertG: 1.0, altM: alt, tMs: i * 20)
    }
    let w = agg.flush()!
    XCTAssertEqual(w.baroAltM, 0.2, "ultimo campione: contratto invariato")
    XCTAssertEqual(w.baroMinAltM, 0.0)
    XCTAssertEqual(w.baroMaxAltM, 3.1, "l'apice dentro il secondo non va più perso")
  }

  func testMinAndMaxResetEveryWindowWhileLastAltitudeSurvives() {
    var agg = ImuAggregator()
    _ = agg.add(vertG: 1.0, altM: 5.0, tMs: 0)
    _ = agg.add(vertG: 1.0, altM: 1.0, tMs: 500)
    let first = agg.add(vertG: 1.0, altM: nil, tMs: 1000) // chiude la finestra 0
    XCTAssertEqual(first?.baroMinAltM, 1.0)
    XCTAssertEqual(first?.baroMaxAltM, 5.0)

    let second = agg.flush()!
    XCTAssertEqual(second.baroAltM, 1.0, "quota non aggiornata: resta l'ultima nota")
    XCTAssertNil(second.baroMinAltM, "nessuna quota misurata in questa finestra: non se ne inventa una")
    XCTAssertNil(second.baroMaxAltM)
  }
```

`test/domain/imu_window_test.dart` (nuovo):

```dart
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
```

`test/metrics/jump_refiner_test.dart` — file riscritto per intero:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/imu_window.dart';
import 'package:kite/domain/jump.dart';
import 'package:kite/metrics/jump_refiner.dart';
import 'package:kite/metrics/thresholds.dart';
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
      const ImuWindow(
          tMs: 10000, vertPeakG: 4.6, vertRmsG: 0.1, baroAltM: 2.0, baroMinAltM: 0.0, baroMaxAltM: 2.4),
      const ImuWindow(
          tMs: 11000, vertPeakG: 5.0, vertRmsG: 0.3, baroAltM: 0.0, baroMinAltM: 0.0, baroMaxAltM: 2.0),
      _cruise(12000),
      _cruise(13000),
    ];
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
      const ImuWindow(
          tMs: 30000, vertPeakG: 4.5, vertRmsG: 0.1, baroAltM: 0.2, baroMinAltM: 0.0, baroMaxAltM: 0.7),
      _cruise(31000),
      _cruise(32000),
    ];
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
    final Jump r = refineJumps(onDevice: const [j], imu: imu).single;
    expect(r.heightM, 0.0);
    expect(r.landingPeakG, 3.6);
  });
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`cd ios/KiteWatchCore && swift test --filter ImuAggregatorTests` → `value of type 'ImuWindow' has no member 'baroMinAltM'`.

`flutter test test/domain/imu_window_test.dart test/metrics/jump_refiner_test.dart` → prima errori di compilazione (`No named parameter with the name 'baroMinAltM'`, `The argument type 'Null' can't be assigned to the parameter type 'double'`, `Undefined name 'kJumpWindowBaroWeight'`); scritte le firme nuove ma non ancora la logica del refiner, restano rossi:
- `stacco fuori dal confine di secondo`: `Expected: a numeric value within <0.01> of <2.72>  Actual: <0.78>` (baseline presa a mezz'aria)
- `atterraggio a 11.9 s`: `Expected: <5.0>  Actual: <1.1>`
- `salto da 350 ms nello stesso secondo dello stacco`: `Expected: <2.2>  Actual: <4.5>`

- [ ] **Step 3: Implementazione minima**

`ios/KiteWatchCore/Sources/KiteWatchCore/Payload.swift` — sostituire le righe 22-32:

```swift
public struct ImuWindow: Codable, Equatable {
  public let tMs: Int
  public let vertPeakG: Double
  public let vertRmsG: Double
  /// Quota dell'ULTIMO campione della finestra (sample-and-hold). `nil` se il
  /// barometro non ha mai prodotto una lettura in questa sessione.
  public let baroAltM: Double?
  /// Quota minima e massima **misurate dentro la finestra**. Servono al
  /// refiner Dart: il minimo del secondo di stacco è la quota a terra prima
  /// del pop, il massimo dei secondi di volo è l'apice. `nil` quando in
  /// quella finestra non è arrivata nessuna lettura barometrica.
  public let baroMinAltM: Double?
  public let baroMaxAltM: Double?

  public init(tMs: Int, vertPeakG: Double, vertRmsG: Double, baroAltM: Double?,
              baroMinAltM: Double? = nil, baroMaxAltM: Double? = nil) {
    self.tMs = tMs; self.vertPeakG = vertPeakG
    self.vertRmsG = vertRmsG; self.baroAltM = baroAltM
    self.baroMinAltM = baroMinAltM; self.baroMaxAltM = baroMaxAltM
  }
}
```

`ios/KiteWatchCore/Sources/KiteWatchCore/ImuAggregator.swift` — file riscritto per intero:

```swift
import Foundation

/// Aggrega campioni IMU 50Hz in finestre da 1 secondo (schema ImuWindow).
/// vertG è l'accelerazione verticale totale in g (≈1.0 da fermo).
/// vertRmsG = deviazione standard nella finestra (vibrazione, non offset da 1g).
///
/// La quota viene riportata tre volte e le tre letture dicono cose diverse:
/// `baroAltM` è l'ultima del secondo (contratto storico, usato dal rilevatore
/// di touch-down in virata), `baroMinAltM`/`baroMaxAltM` sono gli estremi
/// misurati dentro il secondo — senza di essi la baseline pre-stacco di un
/// salto non è ricostruibile a valle (N219/N315).
public struct ImuAggregator {
  private var second: Int = -1
  private var peak = 0.0
  private var sum = 0.0
  private var sumSq = 0.0
  private var count = 0
  /// Ultima quota nota: NON si azzera fra finestre (il barometro consegna a
  /// ~1 Hz, un secondo può non avere letture proprie).
  private var lastAlt: Double?
  /// Estremi della finestra corrente: si azzerano a ogni finestra, e restano
  /// `nil` se in quel secondo non è arrivata nessuna lettura.
  private var minAlt: Double?
  private var maxAlt: Double?

  public init() {}

  public mutating func add(vertG: Double, altM: Double?, tMs: Int) -> ImuWindow? {
    let s = tMs / 1000
    var completed: ImuWindow?
    if s != second, count > 0 {
      completed = makeWindow()
      reset()
    }
    second = s
    peak = max(peak, abs(vertG))
    sum += vertG
    sumSq += vertG * vertG
    count += 1
    if let altM {
      lastAlt = altM
      minAlt = min(minAlt ?? altM, altM)
      maxAlt = max(maxAlt ?? altM, altM)
    }
    return completed
  }

  public mutating func flush() -> ImuWindow? {
    guard count > 0 else { return nil }
    let w = makeWindow()
    reset()
    return w
  }

  private func makeWindow() -> ImuWindow {
    let mean = sum / Double(count)
    let variance = max(0, sumSq / Double(count) - mean * mean)
    return ImuWindow(tMs: second * 1000, vertPeakG: peak,
                     vertRmsG: variance.squareRoot(), baroAltM: lastAlt,
                     baroMinAltM: minAlt, baroMaxAltM: maxAlt)
  }

  private mutating func reset() {
    peak = 0; sum = 0; sumSq = 0; count = 0
    minAlt = nil; maxAlt = nil   // lastAlt NON si azzera: è l'ultima quota nota
  }
}
```

`lib/domain/imu_window.dart` — file riscritto per intero:

```dart
class ImuWindow {
  final int tMs;
  final double vertPeakG;
  final double vertRmsG;

  /// Quota dell'ultimo campione del secondo (sample-and-hold). `null` quando
  /// il barometro non ha prodotto letture (permesso "Movimento e fitness"
  /// negato o altimetro assente): in quel caso `SessionSummary.baroAvailable`
  /// è `false` e nessuna altezza va mostrata.
  final double? baroAltM;

  /// Estremi misurati **dentro** la finestra. Assenti nei payload prodotti da
  /// build precedenti del watch.
  final double? baroMinAltM;
  final double? baroMaxAltM;

  const ImuWindow({
    required this.tMs,
    required this.vertPeakG,
    required this.vertRmsG,
    required this.baroAltM,
    this.baroMinAltM,
    this.baroMaxAltM,
  });

  /// Quota minima/massima utilizzabile: gli estremi quando ci sono, altrimenti
  /// l'unica quota che quel payload contiene davvero. Mai un 0 di comodo.
  double? get minAltM => baroMinAltM ?? baroAltM;
  double? get maxAltM => baroMaxAltM ?? baroAltM;

  Map<String, dynamic> toJson() => {
        'tMs': tMs,
        'vertPeakG': vertPeakG,
        'vertRmsG': vertRmsG,
        'baroAltM': baroAltM,
        'baroMinAltM': baroMinAltM,
        'baroMaxAltM': baroMaxAltM,
      };

  factory ImuWindow.fromJson(Map<String, dynamic> j) => ImuWindow(
        tMs: j['tMs'] as int,
        vertPeakG: (j['vertPeakG'] as num).toDouble(),
        vertRmsG: (j['vertRmsG'] as num).toDouble(),
        baroAltM: (j['baroAltM'] as num?)?.toDouble(),
        baroMinAltM: (j['baroMinAltM'] as num?)?.toDouble(),
        baroMaxAltM: (j['baroMaxAltM'] as num?)?.toDouble(),
      );
}
```

`lib/metrics/thresholds.dart` — sostituire le righe 51-53:

```dart
/// Peso della stima barometrica **ricostruita dalle finestre da 1 s** nella
/// fusione dell'altezza salto; il resto va alla stima on-device del watch,
/// che è un max−min a 50 Hz sullo stesso barometro e quindi più fine.
/// Nessun gemello Swift: la fusione esiste solo nel motore Dart.
const double kJumpWindowBaroWeight = 0.3;
```

`lib/metrics/jump_refiner.dart` — file riscritto per intero:

```dart
import 'dart:math';

import '../domain/imu_window.dart';
import '../domain/jump.dart';
import 'thresholds.dart';

/// Durata coperta da una finestra IMU: `[tMs, tMs + _windowSpanMs)`
/// (`ImuAggregator.swift` emette `tMs = secondo * 1000`).
const int _windowSpanMs = 1000;

/// Inizio del secondo che contiene [tMs].
int _windowStart(int tMs) => (tMs ~/ 1000) * 1000;

/// Raffina i salti rilevati on-device dal watch usando le finestre IMU/baro.
///
/// Tutte le selezioni di finestre sono per **sovrapposizione** con un
/// intervallo, mai per confronto fra un istante e il `tMs` di inizio finestra:
/// lo stacco e l'atterraggio cadono quasi sempre in mezzo a un secondo, e un
/// confronto secco escludeva proprio la finestra che contiene l'evento
/// (N218) o includeva quella dello stacco al posto di quella
/// dell'atterraggio (A51).
///
/// - airtime fuori da `[kJumpMinAirtimeMs, kJumpMaxAirtimeMs]` → scartato;
/// - altezza = fusione fra la stima da finestre (massimo in volo − minimo
///   pre-stacco) e la stima on-device a 50 Hz, pesata da
///   [kJumpWindowBaroWeight]; se nessuna quota è stata misurata resta la sola
///   stima on-device (che vale 0 quando il barometro manca: la sessione lo
///   dichiara con `summary.baroAvailable == false` e la UI mostra `—`);
/// - `landingPeakG` = picco G delle finestre che coprono l'atterraggio,
///   escludendo sempre la finestra dello stacco.
List<Jump> refineJumps({
  required List<Jump> onDevice,
  required List<ImuWindow> imu,
}) {
  final Iterable<Jump> valid = onDevice.where(
      (Jump j) => j.airtimeMs >= kJumpMinAirtimeMs && j.airtimeMs <= kJumpMaxAirtimeMs);
  if (imu.isEmpty) return valid.toList();

  return valid.map((Jump j) {
    final int landingMs = j.tTakeoffMs + j.airtimeMs;
    final int takeoffWindowMs = _windowStart(j.tTakeoffMs);

    final double? baseline = _extreme(imu,
        fromMs: j.tTakeoffMs - kJumpPreTakeoffMs,
        toMs: j.tTakeoffMs,
        value: (ImuWindow w) => w.minAltM,
        pick: min);
    final double? peakAlt = _extreme(imu,
        fromMs: j.tTakeoffMs,
        toMs: landingMs,
        value: (ImuWindow w) => w.maxAltM,
        pick: max);

    final double heightM;
    if (baseline == null || peakAlt == null) {
      heightM = j.heightM;
    } else {
      final double windowHeight = max(0.0, peakAlt - baseline);
      heightM = j.heightM <= 0
          ? windowHeight
          : kJumpWindowBaroWeight * windowHeight +
              (1 - kJumpWindowBaroWeight) * j.heightM;
    }

    // Inizio della finestra di atterraggio: mai prima della metà del volo,
    // così un salto corto non va a pescare il picco dello stacco.
    final int landingFrom =
        max(j.tTakeoffMs + j.airtimeMs ~/ 2, landingMs - kJumpLandingWindowPreMs);
    final double landingPeak;
    if (_windowStart(landingMs) == takeoffWindowMs) {
      // Stacco e atterraggio nello stesso secondo: quella finestra ha un solo
      // `vertPeakG` ed è quello dello stacco; le finestre successive sono già
      // crociera. Nessuna può dire com'è stato l'impatto: vale la misura
      // on-device, presa a 50 Hz nella sua finestra di picco.
      landingPeak = j.landingPeakG;
    } else {
      final List<ImuWindow> landingWindows = imu
          .where((ImuWindow w) =>
              w.tMs != takeoffWindowMs &&
              w.tMs + _windowSpanMs > landingFrom &&
              w.tMs <= landingMs + kJumpPostLandingMs)
          .toList();
      landingPeak = landingWindows.isEmpty
          ? j.landingPeakG
          : landingWindows.map((ImuWindow w) => w.vertPeakG).reduce(max);
    }

    return Jump(
      tTakeoffMs: j.tTakeoffMs,
      airtimeMs: j.airtimeMs,
      heightM: heightM,
      landingPeakG: landingPeak,
    );
  }).toList();
}

/// Estremo di [value] sulle finestre che si sovrappongono a
/// `[fromMs, toMs]`, oppure `null` se nessuna di esse ha una quota misurata.
double? _extreme(
  List<ImuWindow> imu, {
  required int fromMs,
  required int toMs,
  required double? Function(ImuWindow) value,
  required double Function(double, double) pick,
}) {
  double? out;
  for (final ImuWindow w in imu) {
    if (w.tMs + _windowSpanMs <= fromMs || w.tMs > toMs) continue;
    final double? v = value(w);
    if (v == null) continue;
    out = out == null ? v : pick(out, v);
  }
  return out;
}
```

`lib/metrics/error_detector.dart` — sostituire le righe 46-55 (le quote ora possono mancare):

```dart
  for (final Maneuver m in maneuvers) {
    // Solo le finestre che hanno davvero una quota misurata: senza barometro
    // non esiste nessun touch-down da rilevare.
    final List<ImuWindow> windows = imu
        .where((ImuWindow w) =>
            w.tMs >= m.tStartMs && w.tMs <= m.tEndMs && w.minAltM != null)
        .toList();
    if (windows.length < 2) continue;
    // Entrata e fondo con lo STESSO stimatore, il minimo della finestra
    // (ratificato il 2026-09-06, divergenza dalla prima stesura di questo
    // brief): per costruzione `maxAltM >= baroAltM >= minAltM` dentro il
    // secondo, quindi max in entrata contro min sul fondo somma le due code
    // dell'oscillazione barometrica intra-secondo e con
    // `kTurnTouchdownDropM` = 0,5 m basta il rumore di due letture a ~1 Hz
    // per mostrare un touch-down mai avvenuto. Min contro min è
    // conservativo: al più perde un touch-down già iniziato nella finestra
    // d'entrata — un falso negativo, non un numero inventato.
    final double entryAlt = windows.first.minAltM!;
    final double minAlt =
        windows.map((ImuWindow w) => w.minAltM!).reduce(min);
    if (entryAlt - minAlt >= kTurnTouchdownDropM) {
      issues.add(RidingIssue(kind: IssueKind.touchdownInTurn, tMs: m.tStartMs));
    }
  }
```

`test/fixtures/synth.dart` — nella firma di `_Walker.step` aggiungere i due parametri e propagarli alla finestra:

```dart
  void step({
    required double speedMs,
    required double headingDeg,
    double vertPeakG = 1.0,
    double vertRmsG = 0.3,
    double baroAltM = 0.0,
    double? baroMinAltM,
    double? baroMaxAltM,
    double accuracyM = 5,
    int dtMs = 1000,
    bool emitTrack = true,
  }) {
```

e, dentro `step`, la costruzione della finestra:

```dart
      imu.add(ImuWindow(
          tMs: (clockMs ~/ 1000) * 1000,
          vertPeakG: vertPeakG,
          vertRmsG: vertRmsG,
          baroAltM: baroAltM,
          baroMinAltM: baroMinAltM ?? baroAltM,
          baroMaxAltM: baroMaxAltM ?? baroAltM));
```

Il blocco del salto in `buildKiteSession` diventa fisicamente coerente con `jumpAirtimeMs = 1600` (apice a +800 ms, quindi **dentro il secondo dello stacco**; atterraggio a +1600 ms, nel secondo successivo):

```dart
      if (wantJump) {
        final int takeoffMs = w.clockMs;
        // Secondo dello stacco: pop, salita e apice. `CMAltimeter` consegna a
        // ~1 Hz e il sample-and-hold a 50 Hz tiene l'ultima lettura, quindi
        // dentro un secondo la finestra riassume al più DUE letture distinte:
        // la quota a terra prima del pop (0,0) e l'apice (`jumpHeightM`), che
        // essendo l'ultima è anche il sample-and-hold di fine secondo. È
        // l'apice il valore che il vecchio refiner usava come baseline
        // (N315). Ratificato il 2026-09-06: la prima stesura di questo brief
        // scriveva `baroAltM: 1.5`, una terza lettura intermedia che
        // l'hardware non produce; min e max restano 0,0 / `jumpHeightM`,
        // quindi nessuna attesa numerica a valle cambia.
        w.step(
            speedMs: 12,
            headingDeg: heading,
            vertPeakG: 4.5,
            vertRmsG: 0.1,
            baroAltM: jumpHeightM,
            baroMinAltM: 0.0,
            baroMaxAltM: jumpHeightM);
        // Secondo dell'atterraggio: due letture anche qui — quota in discesa
        // (1,5) e suolo (0,0), quest'ultima di fine secondo.
        w.step(
            speedMs: 11,
            headingDeg: heading,
            vertPeakG: hardLanding ? 5.5 : 3.0,
            vertRmsG: 0.2,
            baroAltM: 0.0,
            baroMinAltM: 0.0,
            baroMaxAltM: 1.5);
        // Secondo successivo: crociera.
        w.step(speedMs: 10, headingDeg: heading, vertPeakG: 1.2, vertRmsG: 0.05);
        jumps.add(Jump(
            tTakeoffMs: takeoffMs,
            airtimeMs: jumpAirtimeMs,
            heightM: jumpHeightM - 0.4, // stima on-device volutamente più bassa del baro
            landingPeakG: hardLanding ? 5.5 : 3.0));
      } else {
```

`test/fixtures/synth_test.dart` — riga 25, l'asserzione sul bump barometrico usa il massimo della finestra:

```dart
    expect(windows.any((w) => (w.baroMaxAltM ?? 0) > 2.0), isTrue);
```

- [ ] **Step 4: Esegui e verifica che passi**

`cd ios/KiteWatchCore && swift test` → verde (`ImuAggregatorTests` 6 test; `PayloadTests` e `PayloadAssemblerTests` compilano senza modifiche grazie ai default `= nil` del nuovo init).
`flutter test test/domain/imu_window_test.dart test/metrics/ test/fixtures/` → verde.
`flutter test` → verde: `test/metrics/error_detector_test.dart` continua a passare (le finestre wing hanno `minAltM == maxAltM == baroAltM`, quindi il touch-down si rileva come prima), `test/domain/watch_payload_test.dart` pure (il round-trip confronta `toJson()` con sé stesso).
`flutter analyze` → 0 issue.

- [ ] **Step 5: Commit**

```
git add ios/KiteWatchCore/Sources/KiteWatchCore/ImuAggregator.swift ios/KiteWatchCore/Sources/KiteWatchCore/Payload.swift ios/KiteWatchCore/Tests/KiteWatchCoreTests/ImuAggregatorTests.swift lib/domain/imu_window.dart lib/metrics/jump_refiner.dart lib/metrics/error_detector.dart lib/metrics/thresholds.dart test/fixtures/synth.dart test/fixtures/synth_test.dart test/metrics/jump_refiner_test.dart test/domain/imu_window_test.dart
git commit -m "fix(metrics): quota per finestra con min/max e finestre di salto selezionate per sovrapposizione

Chiude N219, N315, N218, A51.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E2.5: Altezza salto fusa con un termine indipendente dal barometro e limitata dalla fisica, con sanity check GPS

**Chiude:** N220
**Files:**
- Modify: `lib/metrics/thresholds.dart` (blocco nuovo in coda alla sezione salti: `kGravityMs2`, `kJumpBallisticWeight`, `kJumpMaxBallisticRatio`, `kJumpMinTakeoffSpeedMs`, `kJumpTakeoffSpeedWindowMs`)
- Modify: `lib/metrics/jump_refiner.dart` (firma con `track:`, `ballisticHeightM`, clamp, gate GPS)
- Modify: `lib/metrics/metrics_engine.dart:15` (passa la traccia pulita)
- Modify: `lib/dev/dev_seed.dart:228-238` (commento del seed allineato: la fusione non è più un'identità)
- Modify: `test/metrics/jump_refiner_test.dart` (`track:` su ogni chiamata + 7 test nuovi), `test/metrics/error_detector_test.dart:10,21,52` (`track:` su ogni chiamata)
- Test: `test/metrics/jump_refiner_test.dart`, `test/metrics/error_detector_test.dart`, `test/metrics/metrics_engine_test.dart`
**Interfaces:**
- Consumes: da E2.4 `ImuWindow.minAltM`/`maxAltM`, `kJumpWindowBaroWeight`, la selezione per sovrapposizione; da E2.3 `Jump.airtimeMs` come tempo di volo; da E2.2 `cleanTrack` (la traccia passata qui è quella pulita, con velocità mediana e senza fix non validi); `TrackPoint` (`lib/domain/track_point.dart`).
- Produces: `refineJumps({required List<Jump> onDevice, required List<ImuWindow> imu, required List<TrackPoint> track})` — **la firma cambia**, unico chiamante di produzione `metrics_engine.dart:15`; `double ballisticHeightM(int airtimeMs)` (pubblica, riusata dal task che chiude N221 per scrivere una nota di tolleranza vera).

**Dipendenza d'ordine:** dopo E2.4 (altrimenti il termine barometrico che si fonde è ancora quello sbagliato) e dopo E2.3 (il termine balistico si calcola sull'airtime di volo: applicarlo all'airtime che includeva la latenza gonfierebbe la stima e il clamp).

**Soglie su due lati:** tutte le costanti nuove sono **solo Dart** e nascono in `lib/metrics/thresholds.dart` con la dichiarazione esplicita che non hanno gemello in `WatchThresholds.swift`: il watch calcola una stima puramente barometrica in tempo reale e non ha né la traccia GPS né il tempo di CPU per una fusione. La fusione, il clamp e il sanity check sono un lavoro di post-elaborazione, e stanno dove sta il resto della post-elaborazione. Nessuna soglia esistente cambia valore in questo task.

**Cosa questo task NON tocca:** il testo `'Altitude reconstructed from GPS + accelerometer fusion. Shaded band = ±0.2 m tolerance.'` in `lib/ui/screens/session/jump_replay_screen.dart:455-457`. È uno dei cinque punti di copy falso raccolti dal difetto N221, riscritti tutti insieme dal task che lo chiude, che a quel punto potrà citare `ballisticHeightM` e la tolleranza vera invece di un `±0.2` inventato. Toccarlo qui significherebbe due task che si contendono la stessa stringa.

**Perché la balistica è un termine di fusione e non la misura primaria:** `h ≈ g·t²/8` vale per una parabola simmetrica, mentre `airtimeMs` (dopo E2.3) parte dall'inizio della caduta libera, non dallo stacco — quindi la stima balistica è per costruzione un **limite inferiore** leggermente prudente. Va benissimo come secondo termine indipendente dal barometro (peso 0.25) e come tetto di plausibilità (2×, che assorbe con margine l'asimmetria), non come numero da mostrare al posto della misura barometrica. Se il barometro deriva — raffica, polso immerso — è il tetto a fermare il numero, e nel caso limite in cui **nessuna** quota è stata misurata l'altezza resta 0 e la balistica non la sostituisce: 0 con `summary.baroAvailable == false` è il modo, deciso in E3.9, di far mostrare `—` alla UI, e riempirlo qui con una stima sarebbe esattamente il numero inventato che la regola di onestà vieta.

**Il sanity check GPS:** la spec chiede il GPS come controllo, non come sorgente di quota (il GPS verticale su un orologio da polso non è utilizzabile per misurare 2 m). Il controllo utile che il GPS può davvero fare è di plausibilità dell'evento: un salto richiede velocità. Se attorno allo stacco esiste un fix e quel fix dice che il rider era sotto `kJumpMinTakeoffSpeedMs`, non c'era nessun salto — c'era il watch sbatacchiato in spiaggia. Se attorno allo stacco non c'è nessun fix (GPS perso, traccia svuotata da `cleanTrack`) non si conclude nulla e il salto resta: l'assenza di prove non è una prova.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/metrics/jump_refiner_test.dart` — a ogni chiamata di `refineJumps` esistente si aggiunge l'argomento `track:` (`s.payload.track` nei test su fixture, `const <TrackPoint>[]` in quelli costruiti a mano, dove il sanity check non ha dati e per contratto non interviene), si aggiunge `import 'package:kite/domain/track_point.dart';` e in coda i sette test nuovi:

```dart
/// Traccia in planata attorno all'istante [tMs]: velocità ampiamente sopra
/// la soglia di stacco, così il sanity check GPS non ha nulla da ridire.
List<TrackPoint> _planing(int tMs) => <TrackPoint>[
      for (var i = -3; i <= 3; i++)
        TrackPoint(
            tMs: tMs + i * 1000, lat: 43.0 + i * 0.0001, lon: 10.0, speedMs: 11, accuracyM: 5),
    ];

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

  test('deriva barometrica: l\'altezza non supera mai il doppio della balistica', () {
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
```

Il test di E2.4 `finestre senza quota: nessuna altezza inventata, resta la stima on-device` resta valido e diventa la controprova che la balistica non riempie il buco: dopo la modifica deve continuare ad attendersi `0.0`, con `track: _planing(1000)` così che sia il barometro assente — e non il gate GPS — a decidere.

`test/metrics/error_detector_test.dart` — le tre chiamate a `refineJumps` (righe 10, 21, 52) diventano:

```dart
    final List<Jump> jumps = refineJumps(
        onDevice: s.payload.jumpsOnDevice, imu: s.payload.imu, track: s.payload.track);
```

(con `import 'package:kite/domain/jump.dart';` in testa al file).

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/metrics/` → prima errori di compilazione: `The named parameter 'track' isn't defined` (jump_refiner_test, error_detector_test), `Undefined name 'ballisticHeightM'`, `Undefined name 'kJumpBallisticWeight'`. Aggiunta la firma ma non la logica:
- `la balistica entra nella fusione come secondo termine indipendente`: `Expected: a numeric value within <0.02> of <2.825>  Actual: <2.72>`
- `deriva barometrica: l'altezza non supera il tetto di plausibilità`: `Expected: a numeric value within <0.01> of <3.107>  Actual: <5.06>`
- `sanity check GPS: da fermo non esistono salti`: `Expected: empty  Actual: [Instance of 'Jump']`

- [ ] **Step 3: Implementazione minima**

`lib/metrics/thresholds.dart` — aggiungere in coda alla sezione `jump_refiner.dart` (dopo `kJumpLandingWindowPreMs`):

```dart
/// Accelerazione di gravità (m/s²), usata dalla stima balistica dell'altezza
/// di salto. Nessun gemello Swift: il watch non fa questo calcolo.
const double kGravityMs2 = 9.80665;

/// Peso della stima balistica (dall'airtime) nella fusione dell'altezza; il
/// resto va alla stima barometrica. È un secondo termine **indipendente dal
/// barometro**, come chiede la spec §3/§4, non la misura primaria: `h = g·t²/8`
/// vale per una parabola simmetrica, mentre l'airtime parte dall'inizio della
/// caduta libera, quindi la stima è prudente per costruzione.
const double kJumpBallisticWeight = 0.25;

/// Latenza massima fra lo spike di stacco e il primo campione in caduta
/// libera (ms). Speculare a `WatchThresholds.jumpFreefallWindowMs`.
const int kJumpFreefallLatencyMaxMs = 500;

/// Tetto di plausibilità dell'altezza, come multiplo della balistica del
/// **volo massimo compatibile con la misura**, cioè di
/// `ballisticHeightM(airtimeMs + kJumpFreefallLatencyMaxMs)`: `airtimeMs`
/// conta solo la caduta libera e l'altezza cresce col quadrato del tempo,
/// quindi un tetto sul solo airtime tronca i salti corti veri (300 ms
/// misurati + 300 ms di latenza = 600 ms e 0,44 m, contro un tetto a
/// 0,22 m). 1,5 e non 1,0 perché l'apice può superare la base quando
/// l'atterraggio è più alto dello stacco (T = 1,3 s, dislivello 1,5 m →
/// 2,89 m contro 2,07 m, fattore 1,39), più il rumore barometrico. Con
/// 800 ms di caduta libera il tetto resta 3,11 m.
/// [Valore e base rivisti nel round di review 1 di E2.5; il brief diceva
/// 2,0 su `ballisticHeightM(airtimeMs)`. Ratifica nelle «Note di
/// coordinamento fra epic» del piano.]
const double kJumpMaxBallisticRatio = 1.5;

/// Velocità GPS minima attorno allo stacco perché il salto sia plausibile
/// (m/s). Sotto questa soglia il rider non stava planando: il candidato è
/// rumore dell'accelerometro, non un salto.
const double kJumpMinTakeoffSpeedMs = 3.0;

/// Distanza temporale massima fra lo stacco e il fix GPS usato per il sanity
/// check (ms). Oltre, non c'è nessun fix "attorno allo stacco" e il controllo
/// non si esprime.
const int kJumpTakeoffSpeedWindowMs = 2000;
```

`lib/metrics/jump_refiner.dart` — aggiungere l'import `import '../domain/track_point.dart';`, la funzione pubblica e le due modifiche dentro `refineJumps`:

```dart
/// Altezza di una parabola con [airtimeMs] di volo: `h = g·t²/8`. Stima
/// indipendente dal barometro, usata come secondo termine della fusione e
/// come base del tetto di plausibilità.
double ballisticHeightM(int airtimeMs) {
  if (airtimeMs <= 0) return 0;
  final double t = airtimeMs / 1000;
  return kGravityMs2 * t * t / 8;
}

/// Velocità GPS più vicina a [tMs], se esiste un fix entro
/// [kJumpTakeoffSpeedWindowMs]; `null` se la traccia non dice nulla su quel
/// momento.
double? _speedNear(List<TrackPoint> track, int tMs) {
  double? speedMs;
  int bestDeltaMs = kJumpTakeoffSpeedWindowMs + 1;
  for (final TrackPoint p in track) {
    final int delta = (p.tMs - tMs).abs();
    if (delta < bestDeltaMs) {
      bestDeltaMs = delta;
      speedMs = p.speedMs;
    }
  }
  return bestDeltaMs <= kJumpTakeoffSpeedWindowMs ? speedMs : null;
}
```

La firma e il filtro iniziale:

```dart
List<Jump> refineJumps({
  required List<Jump> onDevice,
  required List<ImuWindow> imu,
  required List<TrackPoint> track,
}) {
  final Iterable<Jump> valid = onDevice.where((Jump j) {
    if (j.airtimeMs < kJumpMinAirtimeMs || j.airtimeMs > kJumpMaxAirtimeMs) return false;
    // Sanity check GPS (spec §3/§4): se la traccia dice che il rider era
    // fermo allo stacco, non c'era nessun salto. Se non dice niente, il
    // candidato resta: l'assenza di prove non è una prova.
    final double? speedMs = _speedNear(track, j.tTakeoffMs);
    return speedMs == null || speedMs >= kJumpMinTakeoffSpeedMs;
  });
```

e il calcolo dell'altezza, che sostituisce il blocco `final double heightM; …` scritto in E2.4:

```dart
    final double baroHeight;
    if (baseline == null || peakAlt == null) {
      baroHeight = j.heightM;
    } else {
      final double windowHeight = max(0.0, peakAlt - baseline);
      baroHeight = j.heightM <= 0
          ? windowHeight
          : kJumpWindowBaroWeight * windowHeight +
              (1 - kJumpWindowBaroWeight) * j.heightM;
    }
    final double ballistic = ballisticHeightM(j.airtimeMs);
    // Nessuna quota misurata (barometro assente o negato): l'altezza non
    // esiste e non la si sostituisce con la balistica. Resta 0, e la
    // sessione lo dichiara con `summary.baroAvailable == false`.
    final double heightM = baroHeight <= 0
        ? 0
        : min(kJumpBallisticWeight * ballistic + (1 - kJumpBallisticWeight) * baroHeight,
            _plausibleCeilingM(j.airtimeMs));
```

dove il tetto è (review 1 di E2.5):

```dart
double _plausibleCeilingM(int airtimeMs) =>
    kJumpMaxBallisticRatio * ballisticHeightM(airtimeMs + kJumpFreefallLatencyMaxMs);
```

e **il ritorno anticipato `if (imu.isEmpty) return valid.toList();` non esiste più**: senza
finestre la stima barometrica ricade su quella on-device e fusione e tetto si applicano lo
stesso, perché l'aggregazione IMU fallita è il caso in cui il barometro è meno controllabile.

Il commento di intestazione della funzione va esteso di conseguenza:

```dart
/// - altezza = fusione fra la stima barometrica (finestre + on-device) e la
///   stima balistica ricavata dall'airtime, limitata dal tetto di
///   plausibilità (`_plausibleCeilingM`); fusione e tetto valgono anche
///   senza nessuna finestra IMU; senza nessuna quota
///   misurata resta 0 e la UI mostra `—`;
/// - un candidato con velocità GPS sotto [kJumpMinTakeoffSpeedMs] attorno
///   allo stacco viene scartato.
```

`lib/metrics/metrics_engine.dart` — riga 15:

```dart
  final List<Jump> jumps = refineJumps(
      onDevice: payload.jumpsOnDevice, imu: payload.imu, track: track);
```

`lib/dev/dev_seed.dart` — righe 228-238, il commento del seed non può più promettere un'identità:

```dart
/// Inserisce un salto "su misura" con 4 step (decollo/apice/discesa/
/// atterraggio). Baseline e picco baro sono impostati così che la stima
/// barometrica valga [heightM] e la stima on-device passata sia la stessa,
/// quindi la fusione barometrica restituisce esattamente [heightM]; il
/// valore finale che il motore mostra è però leggermente diverso, perché
/// `jump_refiner.dart` lo fonde con la stima balistica dell'airtime e lo
/// limita al tetto di plausibilità. Gli 8,42 m seminati escono a 8,96 m. I
/// tre salti restano sotto il tetto (p.es. 8,42 m con 2940 ms di volo, tetto
/// ≈ 21,8 m) e la velocità di crociera degli step supera `kJumpMinTakeoffSpeedMs`,
/// quindi il sanity check GPS non li scarta. Il picco G di atterraggio
/// ([landingPeakG]) cade nello step finale, dentro la finestra di
/// atterraggio del refiner per costruzione (valido per airtimeMs nel range
/// 1000–3500ms — i tre casi d'uso qui rientrano tutti).
```

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/metrics/` → verde (`jump_refiner_test.dart` 18 test).
`flutter test` → **non** verde al primo colpo: `metrics_engine_test.dart` continua a trovare 2 salti (la sessione kite sintetica è a 12 m/s), ma i test che girano sul dev seed **asseriscono altezze** e vanno riallineati ai valori fusi (8,42 → 8,96, 7,82 → 7,94, 6,10 → 6,06, `NEW PB +0.60 M` → `+1.03 M`): `test/data/session_providers_test.dart`, `test/ui/home_test.dart`, `test/ui/session_detail_test.dart`, `test/ui/jump_replay_test.dart`. La divergenza dai campioni di ui-spec è ratificata nelle «Note di coordinamento fra epic» del piano.
`flutter analyze` → 0 issue.
`cd ios/KiteWatchCore && swift test` → verde (nessun file Swift toccato da questo task).

- [ ] **Step 5: Commit**

```
git add lib/metrics/jump_refiner.dart lib/metrics/thresholds.dart lib/metrics/metrics_engine.dart lib/dev/dev_seed.dart test/metrics/jump_refiner_test.dart test/metrics/error_detector_test.dart test/data/session_providers_test.dart test/ui/home_test.dart test/ui/session_detail_test.dart test/ui/jump_replay_test.dart
git commit -m "fix(metrics): altezza salto fusa con stima balistica, tetto di plausibilità e sanity check GPS

Chiude N220.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E2.6: Manovre solo dove il rider si muove; foil solo dove l'IMU ha misurato

**Chiude:** A14, A52, N224, A50, N319
**Files:**
- Modify: `lib/metrics/maneuver_detector.dart:39-48` (`_avgSpeed` → `_avgMovingSpeed`, `double?`), `:50-109` (`detectManeuvers` riscritta: gate di velocità, inizio/fine su rotazione cumulata, durata minima, finestra d'uscita che può mancare)
- Modify: `lib/metrics/thresholds.dart:55-73` (nuove `kManeuverStablePoints`, `kManeuverMinDurationMs`, `kMinFoilCoverage`)
- Modify: `lib/domain/maneuver.dart:8-42` (`success`, `entrySpeedMs`, `exitSpeedMs` nullable + JSON tollerante)
- Modify: `lib/metrics/foil_metrics.dart:5-24` (`measuredMovingS`/`unknownMovingS` + `coverage`/`isReliable`), `:30-69` (`FoilMetrics?`: `null` senza finestre IMU; il secondo senza finestra non entra nel denominatore e non spezza il burst)
- Modify: `lib/metrics/metrics_engine.dart:21-23` (`foil` ora nullable per costruzione)
- Modify: `lib/domain/session_metrics.dart` (`currentVersion` 1 → 2, versione del blob: `maneuvers[].success` nullable e `foil` con i due contatori)
- Modify: `lib/ui/screens/session/session_detail_screen.dart:406-452` (tile wing: `—` quando la misura manca, denominatore "Gybes landed" senza le manovre non giudicabili)
- Modify: `lib/ui/screens/history/history_screen.dart:336-358` (`_wingAverages` esclude le sessioni con copertura IMU insufficiente)
- Test: `test/metrics/maneuver_detector_test.dart`, `test/metrics/foil_metrics_test.dart`, `test/metrics/metrics_engine_test.dart`, `test/ui/session_detail_test.dart`, `test/ui/history_test.dart`
**Interfaces:**
- Consumes: `buildKiteSession(...)`, `buildWingSession({int foilSegments, int pumpBursts, bool touchdownInTurn, int imuDropEveryN})`, `buildStationaryJitterSession({int seconds, double jitterM})`, `buildSlowTurnSession({double degPerSecond})` (E2.1); `SessionMetrics.currentVersion` + `SessionMetrics.fromJson(json, {int version})` (E1.2); `kMovingSpeedMs`, `kManeuverHeadingDeg`, `kHeadingStableDeg`, `kManeuverWindowMs`, `kManeuverSkipPoints`, `kManeuverSpeedWindowPoints`, `kManeuverSuccessSpeedRatio` (`lib/metrics/thresholds.dart`)
- Produces: `Maneuver` con `bool? success`, `double? entrySpeedMs`, `double? exitSpeedMs`; `FoilMetrics` con `int measuredMovingS`, `int unknownMovingS`, `double get coverage`, `bool get isReliable`; `FoilMetrics? computeFoilMetrics({required List<TrackPoint> track, required List<ImuWindow> imu})`; costanti `kManeuverStablePoints`, `kManeuverMinDurationMs`, `kMinFoilCoverage`; `SessionMetrics.currentVersion == 2`

- [ ] **Step 1: Scrivi il test che fallisce**

`test/metrics/maneuver_detector_test.dart` — sostituire il corpo di `main()` mantenendo l'helper `_trueTurnStartTimesMs` già presente (:14-30) e aggiungendo i tre casi nuovi:

```dart
/// Traccia che finisce subito dopo una virata, con il rider fermo (jitter
/// GPS sotto la soglia di movimento) fino allo stop: riproduce lo scenario
/// A52 (ultima strambata, poi 20 s da fermo prima di premere stop).
List<TrackPoint> _turnThenStopped(SynthSession s, {int stoppedSeconds = 20}) {
  final List<TrackPoint> track = s.payload.track.toList();
  // taglia 5 s dopo la fine della prima virata: 60 s di bordo + 8 s di
  // virata + 5 s di bordo nuovo
  final List<TrackPoint> cut = track.take(73).toList();
  final TrackPoint last = cut.last;
  for (int k = 1; k <= stoppedSeconds; k++) {
    cut.add(TrackPoint(
      tMs: last.tMs + k * 1000,
      // deriva di pochi metri, alternata: heading da fermo = rumore puro
      lat: last.lat + (k.isEven ? 0.00003 : -0.00002),
      lon: last.lon + (k.isEven ? -0.00002 : 0.00003),
      speedMs: 0.4,
      accuracyM: 5,
    ));
  }
  return cut;
}

void main() {
  test('asse di navigazione della sessione kite ≈ 90°', () {
    final SynthSession s = buildKiteSession();
    final double axis = estimateTravelAxisDeg(s.payload.track);
    expect(axis, closeTo(90, 10));
  });

  test('rileva le 3 virate della sessione kite a 4 bordi', () {
    final SynthSession s = buildKiteSession();
    final List<Maneuver> ms = detectManeuvers(s.payload.track);
    expect(ms, hasLength(s.expectedManeuvers));

    final List<int> trueStarts = _trueTurnStartTimesMs(s.payload.track);
    expect(trueStarts, hasLength(s.expectedManeuvers));

    for (int k = 0; k < ms.length; k++) {
      final Maneuver m = ms[k];
      expect(m.entrySpeedMs, isNotNull);
      expect(m.exitSpeedMs, isNotNull);
      expect(m.success, isTrue);
      expect(m.kind, ManeuverKind.tack);
      expect((m.tStartMs - trueStarts[k]).abs(), lessThanOrEqualTo(2000));
      // la virata sintetica dura 8 s: fine e inizio devono racchiuderla
      expect(m.tEndMs - m.tStartMs, greaterThanOrEqualTo(6000));
    }
  });

  test('traccia rettilinea → nessuna manovra', () {
    final SynthSession s = buildKiteSession();
    expect(detectManeuvers(s.payload.track.take(60).toList()), isEmpty);
  });

  test('rider fermo con jitter GPS → zero manovre fantasma (A14)', () {
    final SynthSession s = buildStationaryJitterSession(seconds: 300, jitterM: 6);
    expect(detectManeuvers(s.payload.track), isEmpty);
  });

  test('manovra a fine traccia: uscita assente, mai exit 0 e success false (A52)', () {
    final List<TrackPoint> track = _turnThenStopped(buildKiteSession(jumpCount: 0));
    final List<Maneuver> ms = detectManeuvers(track);

    expect(ms, hasLength(1));
    final Maneuver m = ms.single;
    // il rider si ferma dopo la virata: nessuna velocità di uscita misurata
    expect(m.exitSpeedMs, isNull);
    expect(m.success, isNull, reason: 'senza uscita non si può dire se è riuscita');
    expect(m.entrySpeedMs, isNotNull);
    // la manovra non deve inglobare i 20 s da fermo
    expect(m.tEndMs - m.tStartMs, lessThanOrEqualTo(12000));
  });

  test('virata lenta (8°/s): una sola manovra, di durata reale (N224)', () {
    final SynthSession s = buildSlowTurnSession(degPerSecond: 8);
    final List<Maneuver> ms = detectManeuvers(s.payload.track);

    expect(ms, hasLength(1), reason: 'una virata sola, non due doppioni');
    final Maneuver m = ms.single;
    // 180° a 8°/s ≈ 22 s: la manovra deve durare quanto la rotazione
    expect(m.tEndMs - m.tStartMs, greaterThanOrEqualTo(18000));
    expect(m.entrySpeedMs, isNotNull);
    expect(m.exitSpeedMs, isNotNull);
  });

  test('round-trip JSON con success/exit assenti (A52)', () {
    const Maneuver m = Maneuver(
      tStartMs: 1000,
      tEndMs: 9000,
      kind: ManeuverKind.gybe,
      success: null,
      entrySpeedMs: 8.5,
      exitSpeedMs: null,
    );
    expect(Maneuver.fromJson(m.toJson()).toJson(), m.toJson());
    expect(Maneuver.fromJson(m.toJson()).success, isNull);
  });

  test('VMG di bolina è positiva e inferiore alla velocità piena', () {
    final SynthSession s = buildKiteSession();
    final double vmg = upwindVmgMs(s.payload.track, 180);
    expect(vmg, greaterThanOrEqualTo(0));
    expect(vmg, lessThan(12));
  });
}
```

(import da aggiungere in testa al file: `import 'package:kite/metrics/thresholds.dart';` non serve, servono invece `package:kite/domain/track_point.dart` — già presente — e i nuovi builder da `../fixtures/synth.dart`, già importato.)

`test/metrics/foil_metrics_test.dart` — sostituire il file:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/metrics/foil_metrics.dart';
import '../fixtures/synth.dart';

void main() {
  test('foil time e pump count sulla sessione wing sintetica', () {
    final SynthSession s = buildWingSession(foilSegments: 2, pumpBursts: 2);
    final FoilMetrics? m =
        computeFoilMetrics(track: s.payload.track, imu: s.payload.imu);
    expect(m, isNotNull);
    expect(m!.foilTimeS, closeTo(s.expectedFoilTimeS, 3));
    expect(m.pumpCount, s.expectedPumpCount);
    expect(m.foilRatio, greaterThan(0.4));
    expect(m.foilRatio, lessThanOrEqualTo(1.0));
    expect(m.unknownMovingS, 0);
    expect(m.coverage, 1.0);
    expect(m.isReliable, isTrue);
  });

  test('sessione kite senza salti (chop costante, rms ≥0.2) → zero foil time', () {
    final SynthSession s = buildKiteSession(jumpCount: 0);
    final FoilMetrics? m =
        computeFoilMetrics(track: s.payload.track, imu: s.payload.imu);
    expect(m, isNotNull);
    expect(m!.foilTimeS, 0);
  });

  test('nessuna finestra IMU → metriche foil assenti, non zero (N319)', () {
    final SynthSession s = buildWingSession();
    expect(computeFoilMetrics(track: s.payload.track, imu: const []), isNull);
    expect(computeFoilMetrics(track: const [], imu: const []), isNull);
  });

  test('buchi IMU: non diluiscono il ratio e non raddoppiano i burst (A50)', () {
    final SynthSession full = buildWingSession(foilSegments: 2, pumpBursts: 2);
    final SynthSession holed =
        buildWingSession(foilSegments: 2, pumpBursts: 2, imuDropEveryN: 4);

    final FoilMetrics a =
        computeFoilMetrics(track: full.payload.track, imu: full.payload.imu)!;
    final FoilMetrics b =
        computeFoilMetrics(track: holed.payload.track, imu: holed.payload.imu)!;

    // il tempo non misurato è dichiarato, non contato come "non sul foil"
    expect(b.unknownMovingS, greaterThan(0));
    expect(b.coverage, lessThan(1.0));
    expect(b.foilRatio, closeTo(a.foilRatio, 0.05),
        reason: 'i secondi senza finestra IMU non stanno nel denominatore');
    // un buco dentro un burst non riapre il burst
    expect(b.pumpCount, a.pumpCount);
  });

  test('copertura sotto soglia → isReliable false', () {
    const FoilMetrics m = FoilMetrics(
      foilTimeS: 30,
      foilRatio: 0.5,
      pumpCount: 3,
      measuredMovingS: 60,
      unknownMovingS: 200,
    );
    expect(m.coverage, closeTo(60 / 260, 0.001));
    expect(m.isReliable, isFalse);
  });

  test('round-trip JSON', () {
    const FoilMetrics m = FoilMetrics(
      foilTimeS: 10,
      foilRatio: 0.5,
      pumpCount: 3,
      measuredMovingS: 20,
      unknownMovingS: 2,
    );
    expect(FoilMetrics.fromJson(m.toJson()).toJson(), m.toJson());
  });

  test('blob v1 senza i contatori: copertura sconosciuta, mai inventata', () {
    final FoilMetrics m = FoilMetrics.fromJson(
        const {'foilTimeS': 10, 'foilRatio': 0.5, 'pumpCount': 3});
    expect(m.measuredMovingS, 0);
    expect(m.unknownMovingS, 0);
    expect(m.isReliable, isFalse);
  });
}
```

`test/metrics/metrics_engine_test.dart` — aggiungere:

```dart
  test('wing senza IMU: foil assente (null), non zero (N319)', () {
    final SynthSession s = buildWingSession();
    final WatchPayload noImu = WatchPayload(
      summary: s.payload.summary,
      track: s.payload.track,
      imu: const [],
      jumpsOnDevice: const [],
    );
    expect(analyzeSession(noImu).metrics.foil, isNull);
  });
```

(import aggiuntivi: `package:kite/domain/watch_payload.dart`.)

`test/ui/session_detail_test.dart` — aggiungere:

```dart
  testWidgets('wing senza metriche foil: tile a "—", mai 0:00 (N319)', (
    tester,
  ) async {
    await db.sessionDao.insertFullSession(
      summary: SessionSummary(
        id: 'wing-no-imu',
        sport: Sport.wing,
        startedAt: DateTime(2026, 1, 2, 10),
        durationS: 1800,
      ),
      metrics: const SessionMetrics(
        speed: SpeedStats(
          maxSpeedMs: 9,
          avgMovingSpeedMs: 7,
          distanceM: 12000,
          movingTimeS: 1500,
        ),
        jumps: [],
        maneuvers: [],
        foil: null,
        issues: [],
      ),
      cleanedTrack: const [],
    );

    await tester.pumpWidget(_appWith(db, 'wing-no-imu'));
    await tester.pumpAndSettle();

    expect(find.text('Foil time · —'), findsOneWidget);
    expect(find.text('0:00'), findsNothing);
    // pump/min senza foil non è zero: è sconosciuto
    expect(find.text('Pump / min'), findsOneWidget);
    expect(find.text('—'), findsWidgets);

    await _settle(tester);
  });
```

`test/ui/history_test.dart` — aggiungere al gruppo delle medie wing:

```dart
  testWidgets('le sessioni con copertura IMU insufficiente non entrano nella media foil (A50)', (
    tester,
  ) async {
    await _insertWing(db, id: 'w-good', foil: const FoilMetrics(
      foilTimeS: 1200, foilRatio: 0.68, pumpCount: 40,
      measuredMovingS: 1765, unknownMovingS: 0));
    await _insertWing(db, id: 'w-blind', foil: const FoilMetrics(
      foilTimeS: 10, foilRatio: 0.02, pumpCount: 1,
      measuredMovingS: 60, unknownMovingS: 1700));

    await tester.pumpWidget(_appWith(db));
    await tester.pumpAndSettle();

    // 68%, non la media 35% falsata dalla sessione senza IMU
    expect(find.text('68'), findsOneWidget);
    await _settle(tester);
  });
```

(`_insertWing` è l'helper già usato nel file per inserire una sessione wing con metriche date — se nel file l'inserimento è inline, replicare lo stesso schema di `history_test.dart:120-146`.)

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
flutter test test/metrics/maneuver_detector_test.dart test/metrics/foil_metrics_test.dart test/metrics/metrics_engine_test.dart
```

Atteso: prima gli errori di compilazione — `The named parameter 'measuredMovingS' isn't defined for the class 'FoilMetrics'` e `The named parameter 'success' isn't defined` con valore `null` (il tipo è ancora `bool`). Se compare invece `The named parameter 'imuDropEveryN' isn't defined` significa che E2.1 non è stato eseguito: fermarsi ed eseguirlo prima. Rimosse le incompatibilità di firma, falliscono a runtime: `nessuna finestra IMU → metriche foil assenti` (`Expected: null  Actual: FoilMetrics:<...>`), `rider fermo con jitter GPS → zero manovre fantasma` (`Expected: empty  Actual: [Maneuver:<...>, ...]`), `manovra a fine traccia` (`Expected: null  Actual: <0.0>`), `virata lenta (8°/s)` (`Expected: an object with length of <1>  Actual: has length of <2>`).

- [ ] **Step 3: Implementazione minima**

`lib/metrics/thresholds.dart` — sostituire il blocco `// --- maneuver_detector.dart ---` (:55-73) con:

```dart
// --- maneuver_detector.dart -----------------------------------------------

/// Variazione di heading punto-punto oltre cui la traccia è considerata
/// ancora "in manovra" (gradi/punto, tipicamente 5-20°). Sotto questa
/// soglia l'heading è considerato stabile (bordo dritto).
const double kHeadingStableDeg = 10;

/// Punti consecutivi che devono restare entro [kHeadingStableDeg] dal primo
/// perché la rotazione sia considerata conclusa. Con traccia a 1 Hz sono 3
/// secondi di bordo dritto: con un punto solo, una virata lenta (rotazione
/// ≤ 10°/punto) veniva chiusa subito e riaperta poco dopo, contando due
/// volte la stessa strambata (N224).
const int kManeuverStablePoints = 3;

/// Durata minima di una manovra credibile (ms). Una virata reale, anche
/// aggressiva, dura secondi: sotto questa soglia si tratta di rumore di
/// heading, non di una manovra (N224 produceva manovre di durata zero).
const int kManeuverMinDurationMs = 2000;

/// Punti saltati dopo la fine di una manovra rilevata (fine manovra +
/// finestra d'uscita), prima di riprendere la ricerca della successiva
/// (conteggio punti, tipicamente 1 Hz).
const int kManeuverSkipPoints = 6;

/// Cono contro vento entro cui un punto è considerato "di bolina" ai fini
/// del calcolo VMG (gradi, tipicamente 60-80°).
const double kUpwindConeDeg = 75;

/// Numero di punti usati per la media di velocità di ingresso/uscita di una
/// manovra (conteggio punti, tipicamente 1 Hz).
const int kManeuverSpeedWindowPoints = 5;
```

e in coda al blocco `// --- foil_metrics.dart ---`:

```dart
/// Frazione minima del tempo in movimento coperta da finestre IMU perché le
/// metriche foil siano presentabili come misura. Sotto questa soglia la UI
/// mostra `—`: una sessione in cui il 70% dei secondi non ha finestra IMU
/// non ha un "foil time basso", ha un foil time non misurato (A50).
const double kMinFoilCoverage = 0.5;
```

`lib/domain/maneuver.dart` — sostituire la classe:

```dart
enum ManeuverKind {
  tack,
  gybe;

  static ManeuverKind fromName(String name) => ManeuverKind.values.byName(name);
}

class Maneuver {
  final int tStartMs;
  final int tEndMs;
  final ManeuverKind kind;

  /// `null` quando la manovra non è giudicabile: senza una velocità di
  /// ingresso o di uscita misurata non si può dire se è riuscita. Succedeva
  /// a ogni manovra che arrivava a fine traccia (o seguita da uno stop),
  /// che finiva nel DB con `exitSpeedMs: 0` e `success: false` per sempre
  /// (A52). Chi conta i successi deve escludere le manovre con `success`
  /// nullo dal denominatore, non contarle come fallite.
  final bool? success;

  final double? entrySpeedMs;
  final double? exitSpeedMs;

  const Maneuver({
    required this.tStartMs,
    required this.tEndMs,
    required this.kind,
    required this.success,
    required this.entrySpeedMs,
    required this.exitSpeedMs,
  });

  Map<String, dynamic> toJson() => {
        'tStartMs': tStartMs,
        'tEndMs': tEndMs,
        'kind': kind.name,
        'success': success,
        'entrySpeedMs': entrySpeedMs,
        'exitSpeedMs': exitSpeedMs,
      };

  factory Maneuver.fromJson(Map<String, dynamic> j) => Maneuver(
        tStartMs: j['tStartMs'] as int,
        tEndMs: j['tEndMs'] as int,
        kind: ManeuverKind.fromName(j['kind'] as String),
        success: j['success'] as bool?,
        entrySpeedMs: (j['entrySpeedMs'] as num?)?.toDouble(),
        exitSpeedMs: (j['exitSpeedMs'] as num?)?.toDouble(),
      );
}
```

`lib/metrics/maneuver_detector.dart` — sostituire `_avgSpeed` (:39-48) e `detectManeuvers` (:50-109):

```dart
/// Media della velocità dei soli punti **in movimento** nell'intervallo
/// [from, to) (estremo escluso). `null` quando l'intervallo non contiene
/// punti in movimento: una finestra vuota (manovra che arriva a fine
/// traccia) o tutta ferma (rider che si ferma subito dopo l'ultima virata)
/// non ha una velocità media, e restituire 0 marcava per sempre come
/// "fallita" una manovra riuscita (A52).
double? _avgMovingSpeed(List<TrackPoint> track, int from, int to) {
  var sum = 0.0;
  var count = 0;
  for (var i = max(0, from); i < min(track.length, to); i++) {
    if (track[i].speedMs < kMovingSpeedMs) continue;
    sum += track[i].speedMs;
    count++;
  }
  return count == 0 ? null : sum / count;
}

/// Vero se, a partire da [k], l'heading resta entro [kHeadingStableDeg] per
/// [kManeuverStablePoints] punti consecutivi: è così che si riconosce il
/// bordo nuovo dopo la rotazione. Guardare il solo delta punto-punto (come
/// prima) chiudeva la manovra al primo punto di una virata lenta (N224).
/// A meno di [kManeuverStablePoints] punti dalla fine della traccia non c'è
/// abbastanza materiale per dichiarare la stabilità: `false`, e sarà il
/// chiamante a chiudere la manovra sull'ultimo punto.
bool _isStableFrom(List<double> hs, int k) {
  final int last = k + kManeuverStablePoints - 1;
  if (last >= hs.length) return false;
  for (var m = k + 1; m <= last; m++) {
    if (angleDiffDeg(hs[k], hs[m]) > kHeadingStableDeg) return false;
  }
  return true;
}

List<Maneuver> detectManeuvers(List<TrackPoint> track) {
  if (track.length < 12) return const [];
  final List<double> hs = _headings(track);
  final double windDeg = (estimateTravelAxisDeg(track) + 90) % 360;
  final List<Maneuver> out = <Maneuver>[];
  var i = 1;
  while (i < track.length) {
    // A14: da fermo l'heading è puro rumore GPS (la posizione oscilla di
    // qualche metro fra un fix e l'altro e il bearing salta di 180°). Un
    // punto sotto la soglia di movimento non può aprire una manovra.
    if (track[i].speedMs < kMovingSpeedMs) {
      i++;
      continue;
    }
    // cerca, in una finestra ≤ kManeuverWindowMs, il primo punto in
    // movimento in cui l'heading si è spostato oltre soglia rispetto a
    // track[i]
    var found = -1;
    for (var j = i + 1;
        j < track.length && track[j].tMs - track[i].tMs <= kManeuverWindowMs;
        j++) {
      if (track[j].speedMs < kMovingSpeedMs) continue;
      if (angleDiffDeg(hs[i], hs[j]) >= kManeuverHeadingDeg) {
        found = j;
        break; // prima soglia superata, non l'ultima: evita finestre gonfiate
      }
    }
    if (found == -1) {
      i++;
      continue;
    }
    // N224: l'inizio è il primo punto che ha lasciato l'heading di entrata,
    // misurato sulla rotazione CUMULATA rispetto a hs[i] — in una virata
    // lenta il delta punto-punto non supera mai kHeadingStableDeg e il
    // vecchio criterio faceva coincidere inizio e fine (durata zero).
    var start = found;
    for (var k = i + 1; k <= found; k++) {
      if (angleDiffDeg(hs[i], hs[k]) > kHeadingStableDeg) {
        start = k;
        break;
      }
    }
    // La manovra finisce dove il rider ritrova un bordo dritto, oppure dove
    // si ferma (dopo, l'heading è di nuovo solo rumore).
    var end = track.length - 1;
    for (var k = found; k < track.length; k++) {
      if (track[k].speedMs < kMovingSpeedMs) {
        end = max(start, k - 1);
        break;
      }
      if (_isStableFrom(hs, k)) {
        end = k;
        break;
      }
    }
    if (track[end].tMs - track[start].tMs < kManeuverMinDurationMs) {
      i = found + 1;
      continue;
    }
    final double? entry =
        _avgMovingSpeed(track, start - kManeuverSpeedWindowPoints, start);
    final double? exit =
        _avgMovingSpeed(track, end + 1, end + 1 + kManeuverSpeedWindowPoints);
    if (entry == null) {
      // nessuna velocità di ingresso misurata: non è una manovra osservata
      i = end + kManeuverSkipPoints;
      continue;
    }
    final double midHeading = hs[start + (end - start) ~/ 2];
    // LIMITE NOTO: vedi commento di modulo sopra (vento a meno di 180°).
    final ManeuverKind kind = angleDiffDeg(midHeading, windDeg) <= 90
        ? ManeuverKind.tack
        : ManeuverKind.gybe;
    // due manovre non possono sovrapporsi: se il salto di ricerca non è
    // bastato (traccia irregolare) la seconda è lo stesso evento
    if (out.isEmpty || track[start].tMs > out.last.tEndMs) {
      out.add(Maneuver(
        tStartMs: track[start].tMs,
        tEndMs: track[end].tMs,
        kind: kind,
        success:
            exit == null ? null : exit / entry >= kManeuverSuccessSpeedRatio,
        entrySpeedMs: entry,
        exitSpeedMs: exit,
      ));
    }
    i = end + kManeuverSkipPoints; // salta oltre la manovra e la sua uscita
  }
  return out;
}
```

`lib/metrics/foil_metrics.dart` — sostituire classe e funzione:

```dart
import '../domain/imu_window.dart';
import '../domain/track_point.dart';
import 'thresholds.dart';

class FoilMetrics {
  final int foilTimeS;

  /// Frazione di tempo sul foil sul solo tempo in movimento **misurato**
  /// (secondi con una finestra IMU): i secondi senza finestra non sono
  /// "fuori dal foil", sono tempo di cui non sappiamo nulla (A50).
  final double foilRatio;

  final int pumpCount;

  /// Secondi in movimento con finestra IMU disponibile (denominatore di
  /// [foilRatio]).
  final int measuredMovingS;

  /// Secondi in movimento senza finestra IMU: tempo non misurato, dichiarato
  /// invece che sommato al denominatore.
  final int unknownMovingS;

  const FoilMetrics({
    required this.foilTimeS,
    required this.foilRatio,
    required this.pumpCount,
    this.measuredMovingS = 0,
    this.unknownMovingS = 0,
  });

  /// Frazione del tempo in movimento effettivamente coperta dall'IMU.
  double get coverage {
    final int total = measuredMovingS + unknownMovingS;
    return total == 0 ? 0 : measuredMovingS / total;
  }

  /// Vero solo se l'IMU ha coperto almeno [kMinFoilCoverage] del tempo in
  /// movimento. Un blob v1 (senza i due contatori) non sa dirlo e vale
  /// `false`: la UI mostrerà `—` invece di una percentuale non verificabile.
  bool get isReliable => coverage >= kMinFoilCoverage;

  Map<String, dynamic> toJson() => {
        'foilTimeS': foilTimeS,
        'foilRatio': foilRatio,
        'pumpCount': pumpCount,
        'measuredMovingS': measuredMovingS,
        'unknownMovingS': unknownMovingS,
      };

  factory FoilMetrics.fromJson(Map<String, dynamic> j) => FoilMetrics(
        foilTimeS: j['foilTimeS'] as int,
        foilRatio: (j['foilRatio'] as num).toDouble(),
        pumpCount: j['pumpCount'] as int,
        // assenti nei blob v1: copertura sconosciuta, mai dedotta
        measuredMovingS: (j['measuredMovingS'] as num?)?.toInt() ?? 0,
        unknownMovingS: (j['unknownMovingS'] as num?)?.toInt() ?? 0,
      );
}

/// On-foil: velocità ≥ kFoilMinSpeedMs con RMS verticale ≤ kFoilMaxRmsG
/// (scafo fuori dall'acqua = niente vibrazioni da chop).
/// Pump: burst con RMS ≥ kPumpMinRmsG a velocità di dislocamento/decollo
/// (tra kMovingSpeedMs e kFoilMinSpeedMs + kPumpMaxSpeedOverFoilMs).
///
/// `null` quando non c'è nulla da misurare (traccia troppo corta o nessuna
/// finestra IMU): una sessione wing registrata senza CoreMotion non ha
/// "0:00 di foil", non ha foil time (N319).
FoilMetrics? computeFoilMetrics({
  required List<TrackPoint> track,
  required List<ImuWindow> imu,
}) {
  if (track.length < 2 || imu.isEmpty) return null;
  final Map<int, ImuWindow> bySecond = {for (final w in imu) w.tMs ~/ 1000: w};
  var foilMs = 0;
  var measuredMovingMs = 0;
  var unknownMovingMs = 0;
  var pumpCount = 0;
  var inPump = false;
  for (var i = 1; i < track.length; i++) {
    final TrackPoint p = track[i];
    final int dt = p.tMs - track[i - 1].tMs;
    final bool moving = p.speedMs >= kMovingSpeedMs;
    final ImuWindow? w = bySecond[p.tMs ~/ 1000];
    if (w == null) {
      // A50: il secondo senza finestra non entra nel denominatore (non è
      // "non sul foil") e non chiude il burst di pumping in corso (un buco
      // a metà burst lo faceva ripartire, raddoppiando i pump/min).
      if (moving) unknownMovingMs += dt;
      continue;
    }
    if (moving) measuredMovingMs += dt;
    if (p.speedMs >= kFoilMinSpeedMs && w.vertRmsG <= kFoilMaxRmsG) {
      foilMs += dt;
    }
    final bool pumping = moving &&
        p.speedMs < kFoilMinSpeedMs + kPumpMaxSpeedOverFoilMs &&
        w.vertRmsG >= kPumpMinRmsG;
    if (pumping && !inPump) {
      pumpCount++;
      inPump = true;
    } else if (!pumping) {
      inPump = false;
    }
  }
  return FoilMetrics(
    foilTimeS: foilMs ~/ 1000,
    foilRatio: measuredMovingMs == 0 ? 0 : foilMs / measuredMovingMs,
    pumpCount: pumpCount,
    measuredMovingS: measuredMovingMs ~/ 1000,
    unknownMovingS: unknownMovingMs ~/ 1000,
  );
}
```

`lib/domain/session_metrics.dart` — alzare la versione del blob (i due campi nuovi di `foil` e `success` nullable sono modifiche di formato):

```dart
  /// v2: `maneuvers[].success` / `entrySpeedMs` / `exitSpeedMs` possono
  /// essere assenti (manovra non giudicabile, A52) e `foil` porta i
  /// contatori di copertura IMU (A50). Entrambi i parser restano tolleranti
  /// verso i blob v1 già in DB: nessuna migrazione di massa.
  static const int currentVersion = 2;
```

`lib/metrics/metrics_engine.dart` — nessuna modifica di firma, `computeFoilMetrics` è già nel ramo `sport == Sport.wing` e ora può restituire `null`; aggiornare solo il commento:

```dart
    // `foil` è null sia per il kite (metrica che non esiste) sia per una
    // sessione wing senza finestre IMU (N319): in entrambi i casi la UI
    // mostra `—`, mai uno zero.
    foil: payload.summary.sport == Sport.wing
        ? computeFoilMetrics(track: track, imu: payload.imu)
        : null,
```

`lib/ui/screens/session/session_detail_screen.dart` — sostituire il blocco wing (:406-452):

```dart
  if (sport == Sport.wing) {
    final FoilMetrics? foil = metrics.foil;
    // `—` quando il foil non è stato misurato (nessuna finestra IMU, o
    // copertura sotto kMinFoilCoverage): una sessione senza dato non ha
    // 0:00 di foil (N319, A50).
    final bool foilMeasured = foil != null && foil.isReliable;
    final String foilValue;
    final String foilLabel;
    if (foilMeasured) {
      final int foilTimeS = foil.foilTimeS;
      foilValue =
          '${foilTimeS ~/ 60}:${(foilTimeS % 60).toString().padLeft(2, '0')}';
      foilLabel = 'Foil time · ${(foil.foilRatio * 100).round()}%';
    } else {
      foilValue = '—';
      foilLabel = 'Foil time · —';
    }

    // Pump rate normalizzato sul tempo in movimento *misurato* (i secondi
    // senza finestra IMU non hanno prodotto burst osservabili, quindi non
    // possono stare al denominatore).
    final String pumpValue = !foilMeasured || foil.measuredMovingS <= 0
        ? '—'
        : (foil.pumpCount / (foil.measuredMovingS / 60)).round().toString();

    final List<Maneuver> gybes = metrics.maneuvers
        .where((m) => m.kind == ManeuverKind.gybe)
        .toList();
    // A52: una manovra senza velocità di uscita non è né riuscita né
    // fallita — fuori dal denominatore, non contata come fallimento.
    final List<Maneuver> judged =
        gybes.where((g) => g.success != null).toList();
    final int landed = judged.where((g) => g.success!).length;
    final int totalGybes = judged.length;
    final double gybeRatio = totalGybes == 0 ? 0 : landed / totalGybes;

    return [
      MetricTile.plain(colors: colors, value: foilValue, label: foilLabel),
      speedTile,
      MetricTile.plain(colors: colors, value: pumpValue, label: 'Pump / min'),
      MetricTile.progress(
        colors: colors,
        value: totalGybes == 0 ? '—' : '${(gybeRatio * 100).round()}',
        unit: totalGybes == 0 ? '' : '%',
        fraction: totalGybes == 0 ? '—' : '$landed/$totalGybes',
        progress: gybeRatio,
        label: 'Gybes landed',
      ),
    ];
  }
```

(aggiungere `import '../../../metrics/foil_metrics.dart';` se non già presente.)

`lib/ui/screens/history/history_screen.dart` — `_wingAverages` (:336-358):

```dart
_WingAverages _wingAverages(List<SessionListItem> sessions) {
  // Solo le sessioni wing il cui foil è stato davvero misurato: una
  // sessione con IMU quasi assente ha foilRatio ~0 per mancanza di dato e
  // trascinerebbe giù la media storica (A50, N319).
  final List<SessionListItem> wing = sessions
      .where((s) =>
          s.sport == Sport.wing &&
          s.metrics.foil != null &&
          s.metrics.foil!.isReliable)
      .toList();
  if (wing.isEmpty) return const _WingAverages();

  double foilSum = 0;
  double pumpSum = 0;
  var pumpCount = 0;
  for (final SessionListItem s in wing) {
    final FoilMetrics foil = s.metrics.foil!;
    foilSum += foil.foilRatio;
    if (foil.measuredMovingS > 0) {
      pumpSum += foil.pumpCount / (foil.measuredMovingS / 60);
      pumpCount++;
    }
  }

  return _WingAverages(
    avgFoilPct: ((foilSum / wing.length) * 100).round(),
    avgPumpPerMin: pumpCount == 0 ? null : (pumpSum / pumpCount).round(),
  );
}
```

(aggiungere `import '../../../metrics/foil_metrics.dart';` se non già presente; aggiornare il commento di `_WingAverages` :333-335 con «solo sessioni wing con metriche foil misurate».)

- [ ] **Step 4: Esegui e verifica che passi**

```bash
flutter test test/metrics/ test/ui/session_detail_test.dart test/ui/history_test.dart
flutter analyze
```

Atteso: tutti verdi, `flutter analyze` 0 issue. Verifica manuale del round-trip storico: `flutter test test/data/session_dao_test.dart` deve restare verde (i blob v1 già inseriti dai test si rileggono senza i contatori, con `isReliable == false`).

- [ ] **Step 5: Commit**

```bash
git add lib/metrics/maneuver_detector.dart lib/metrics/foil_metrics.dart lib/metrics/thresholds.dart lib/metrics/metrics_engine.dart lib/domain/maneuver.dart lib/domain/session_metrics.dart lib/ui/screens/session/session_detail_screen.dart lib/ui/screens/history/history_screen.dart test/metrics/maneuver_detector_test.dart test/metrics/foil_metrics_test.dart test/metrics/metrics_engine_test.dart test/ui/session_detail_test.dart test/ui/history_test.dart
git commit -m "fix(metrics): manovre con gate di velocità e uscita opzionale, foil assente invece che zero (A14, A52, N224, A50, N319)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E2.7: Vento reale come sorgente di tack/gybe, con fallback onesto

**Chiude:** N222
**Files:**
- Create: `lib/domain/session_wind.dart`, `lib/metrics/wind.dart`, `test/metrics/wind_test.dart`
- Modify: `lib/metrics/maneuver_detector.dart:8-11` (via il commento che promette una correzione manuale mai esistita), `:50-109` (`detectManeuvers` prende il vento; `kind` assegnata solo se il vento è noto)
- Modify: `lib/domain/maneuver.dart` (`ManeuverKind? kind`)
- Modify: `lib/domain/session_metrics.dart` (campo `wind`, `currentVersion` 2 → 3)
- Modify: `lib/metrics/metrics_engine.dart:12-28` (`analyzeSession(payload, {double? forecastWindFromDeg})` + `relabelWithWind`)
- Modify: `lib/metrics/error_detector.dart:31-78` (`detectIssues` riceve il vento; `detectUpwindIssue` isolata)
- Modify: `lib/metrics/thresholds.dart` (`kWindAxisAmbiguousDeg`)
- Modify: `lib/data/session_dao.dart` (nuovo `replaceMetrics`)
- Modify: `lib/data/session_enricher.dart` (dopo le condizioni, rietichetta le manovre col vento)
- Modify: `lib/ui/screens/session/session_detail_screen.dart:268-282` (nota di provenienza del vento), `:406-452` (tile "Gybes landed" / "Turns landed")
- Test: `test/metrics/wind_test.dart`, `test/metrics/maneuver_detector_test.dart`, `test/metrics/metrics_engine_test.dart`, `test/data/session_enricher_test.dart`, `test/ui/session_detail_test.dart`
**Interfaces:**
- Consumes: `class SessionConditions { const SessionConditions({required int windKn, required int gustKn, required int dirDeg, int? tempC, required DateTime observedAtUtc, required String source}); factory SessionConditions.fromJson(Map<String, dynamic>); Map<String, dynamic> toJson(); String get dirLabel; }` e `abstract interface class SessionConditionsSource { Future<SessionConditions?> conditionsAt(String spotId, DateTime instantUtc); }` + `class SessionEnricher { SessionEnricher({required KiteDb db, SpotRepository? spots, SessionConditionsSource? weather}); Future<void> enrich(String sessionId); }` (E1.10); `SessionMeta` con `metricsJson`/`metricsVersion`, `SessionDao.metaById(String)`, `SessionDao.trackJsonById(String)`, `decodeTrack(String)`, `SessionMetrics.fromJson(json, {int version})` (E1.2); `KiteLog.warn` (E0); `Maneuver` con `success`/`exitSpeedMs` nullable (E2.6)
- Produces: `enum WindSource { forecast, forecastAxis }` e `class SessionWind { const SessionWind({required double fromDeg, required WindSource source}); Map<String, dynamic> toJson(); factory SessionWind.fromJson(Map<String, dynamic>); }` (`lib/domain/session_wind.dart`); `SessionWind? resolveSessionWind({required List<TrackPoint> track, required double? forecastFromDeg, double? travelAxisDeg})` (`lib/metrics/wind.dart`); `List<Maneuver> detectManeuvers(List<TrackPoint> track, {SessionWind? wind})`; `analyzeSession(WatchPayload payload, {double? forecastWindFromDeg})`; `SessionMetrics relabelWithWind({required SessionMetrics metrics, required List<TrackPoint> cleanedTrack, required SessionWind wind})`; `RidingIssue? detectUpwindIssue({required List<TrackPoint> track, required List<Maneuver> maneuvers, required SessionWind? wind})`; `Future<int> SessionDao.replaceMetrics({required String id, required SessionMetrics metrics})`; `SessionMetrics.wind` (`SessionWind?`), `SessionMetrics.currentVersion == 3`; `String windProvenanceNote(SessionWind? wind)` (`session_detail_screen.dart`)

- [ ] **Step 1: Scrivi il test che fallisce**

`test/metrics/wind_test.dart` (nuovo):

```dart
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
```

`test/metrics/maneuver_detector_test.dart` — aggiungere:

```dart
  test('senza vento le manovre restano non classificate (N222)', () {
    final SynthSession s = buildKiteSession();
    final List<Maneuver> ms = detectManeuvers(s.payload.track);
    expect(ms, isNotEmpty);
    expect(ms.every((Maneuver m) => m.kind == null), isTrue,
        reason: 'tack/gybe senza vento reale è una moneta truccata');
  });

  test('lo stesso tracciato con venti opposti dà etichette opposte (N222)', () {
    final SynthSession s = buildKiteSession();
    // bordi 90/270, virate che passano per sud: con vento da sud le virate
    // attraversano il vento (tack), con vento da nord sono strambate.
    final List<Maneuver> south = detectManeuvers(s.payload.track,
        wind: const SessionWind(fromDeg: 180, source: WindSource.forecastAxis));
    final List<Maneuver> north = detectManeuvers(s.payload.track,
        wind: const SessionWind(fromDeg: 0, source: WindSource.forecastAxis));

    expect(south.map((Maneuver m) => m.kind), everyElement(ManeuverKind.tack));
    expect(north.map((Maneuver m) => m.kind), everyElement(ManeuverKind.gybe));
    // il vento cambia solo l'etichetta, non i tempi
    expect(south.map((Maneuver m) => m.tStartMs).toList(),
        north.map((Maneuver m) => m.tStartMs).toList());
  });
```

(import da aggiungere: `package:kite/domain/session_wind.dart`.)

`test/metrics/metrics_engine_test.dart` — aggiungere:

```dart
  test('analyzeSession senza forecast: wind null e manovre non classificate', () {
    final SynthSession s = buildKiteSession();
    final SessionMetrics m = analyzeSession(s.payload).metrics;
    expect(m.wind, isNull);
    expect(m.maneuvers.every((Maneuver x) => x.kind == null), isTrue);
  });

  test('analyzeSession con forecast: wind persistito e manovre etichettate', () {
    final SynthSession s = buildKiteSession();
    final SessionMetrics m =
        analyzeSession(s.payload, forecastWindFromDeg: 195).metrics;
    expect(m.wind, isNotNull);
    expect(m.wind!.source, WindSource.forecastAxis);
    expect(m.maneuvers.every((Maneuver x) => x.kind != null), isTrue);
  });

  test('relabelWithWind etichetta senza toccare velocità, salti e foil', () {
    final SynthSession s = buildKiteSession();
    final analyzed = analyzeSession(s.payload);
    final SessionMetrics before = analyzed.metrics;

    final SessionMetrics after = relabelWithWind(
      metrics: before,
      cleanedTrack: analyzed.cleanedTrack,
      wind: const SessionWind(fromDeg: 180, source: WindSource.forecastAxis),
    );

    expect(after.wind!.fromDeg, 180);
    expect(after.maneuvers.map((Maneuver m) => m.kind),
        everyElement(ManeuverKind.tack));
    expect(after.maneuvers.map((Maneuver m) => m.tStartMs).toList(),
        before.maneuvers.map((Maneuver m) => m.tStartMs).toList());
    expect(after.speed.toJson(), before.speed.toJson());
    expect(after.jumps.map((j) => j.toJson()).toList(),
        before.jumps.map((j) => j.toJson()).toList());
    expect(after.foil?.toJson(), before.foil?.toJson());
  });

  test('SessionMetrics round-trip JSON con wind e kind assenti', () {
    final SessionMetrics m = analyzeSession(buildKiteSession().payload).metrics;
    expect(SessionMetrics.fromJson(m.toJson()).toJson(), m.toJson());
    expect(SessionMetrics.fromJson(m.toJson()).wind, isNull);
  });
```

(import: `package:kite/domain/maneuver.dart`, `package:kite/domain/session_wind.dart`.)

`test/data/session_enricher_test.dart` — aggiungere (usa `_FakeSpotApiNearby`/`_FakeConditions` già definite dal task E1.10 in questo stesso file):

```dart
  test('quando arrivano le condizioni, le manovre vengono etichettate col vento reale (N222)', () async {
    final SessionRow before = (await db.sessionDao.sessionById(sessionId))!;
    expect(
      SessionMetrics.fromJson(jsonDecodeMap(before.metricsJson),
              version: before.metricsVersion)
          .maneuvers
          .every((Maneuver m) => m.kind == null),
      isTrue,
    );

    final SessionEnricher enricher = SessionEnricher(
      db: db,
      spots: SpotRepository(_FakeSpotApiNearby(
        id: '550e8400-e29b-41d4-a716-446655440000',
        name: 'Lo Stagnone',
        lat: 37.8700,
        lon: 12.4500,
      )),
      weather: _FakeConditions(SessionConditions(
        windKn: 18,
        gustKn: 24,
        dirDeg: 195,
        tempC: 29,
        observedAtUtc: startedAt.toUtc(),
        source: 'open-meteo',
      )),
    );

    await enricher.enrich(sessionId);

    final SessionRow after = (await db.sessionDao.sessionById(sessionId))!;
    final SessionMetrics m = SessionMetrics.fromJson(
        jsonDecodeMap(after.metricsJson),
        version: after.metricsVersion);
    expect(m.wind, isNotNull);
    expect(m.wind!.fromDeg, closeTo(180, 12));
    expect(m.maneuvers.every((Maneuver x) => x.kind != null), isTrue);
    // la riga resta leggibile da questa build: metricsVersion è la versione
    // di FORMATO, non un contatore di revisioni
    expect(after.metricsVersion, SessionMetrics.currentVersion);
    // traccia e velocità non toccate
    expect(after.trackJson, before.trackJson);
    expect(m.speed.toJson(),
        SessionMetrics.fromJson(jsonDecodeMap(before.metricsJson),
                version: before.metricsVersion)
            .speed
            .toJson());
  });

  test('sessione già pubblicata: metriche mai riscritte (immutabilità §4.2)', () async {
    await db.sessionDao.markPublished(sessionId, DateTime.utc(2026, 9, 1));
    final SessionRow before = (await db.sessionDao.sessionById(sessionId))!;

    final SessionEnricher enricher = SessionEnricher(
      db: db,
      spots: SpotRepository(_FakeSpotApiNearby(
        id: '550e8400-e29b-41d4-a716-446655440000',
        name: 'Lo Stagnone',
        lat: 37.8700,
        lon: 12.4500,
      )),
      weather: _FakeConditions(SessionConditions(
        windKn: 18,
        gustKn: 24,
        dirDeg: 195,
        tempC: 29,
        observedAtUtc: startedAt.toUtc(),
        source: 'open-meteo',
      )),
    );

    await enricher.enrich(sessionId);

    final SessionRow after = (await db.sessionDao.sessionById(sessionId))!;
    expect(after.metricsJson, before.metricsJson);
  });
```

(se il DAO non espone `markPublished`, marcare la riga con
`await (db.update(db.sessions)..where((t) => t.id.equals(sessionId))).write(SessionsCompanion(publishedAt: Value(DateTime.utc(2026, 9, 1))));`.)

`test/ui/session_detail_test.dart` — aggiungere:

```dart
  testWidgets('senza vento il tile conta le virate e la nota lo dice (N222)', (
    tester,
  ) async {
    final SynthSession s = buildWingSession();
    final analyzed = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(
      summary: s.payload.summary,
      metrics: analyzed.metrics,
      cleanedTrack: analyzed.cleanedTrack,
    );

    await tester.pumpWidget(_appWith(db, s.payload.summary.id));
    await tester.pumpAndSettle();

    expect(find.text('Turns landed'), findsOneWidget);
    expect(find.text('Gybes landed'), findsNothing);
    expect(
      find.text(
        'Wind unknown for this session: turns are counted, not classified.',
      ),
      findsOneWidget,
    );

    await _settle(tester);
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
flutter test test/metrics/wind_test.dart test/metrics/maneuver_detector_test.dart test/metrics/metrics_engine_test.dart
```

Atteso: `Error: Couldn't resolve the package 'kite' ... lib/metrics/wind.dart` → più precisamente `Target of URI doesn't exist: 'package:kite/metrics/wind.dart'` e `The getter 'wind' isn't defined for the class 'SessionMetrics'`, `The method 'relabelWithWind' isn't defined`.

- [ ] **Step 3: Implementazione minima**

`lib/domain/session_wind.dart` (nuovo):

```dart
/// Direzione del vento durante una sessione, con la sua provenienza.
///
/// Convenzione meteorologica, la stessa di Open-Meteo e di
/// `SessionConditions.dirDeg`: [SessionWind.fromDeg] è la direzione **da
/// cui** soffia il vento, 0 = da nord, 90 = da est.
///
/// Non esiste un "vento stimato per convenzione": l'asse di navigazione dà
/// la perpendicolare a meno di 180°, e sceglierne sempre un lato (`asse +
/// 90`) sbagliava lato in circa metà delle sessioni (N222). Senza una
/// sorgente reale questo oggetto è `null` e le metriche che ne dipendono
/// non vengono calcolate.
library;

enum WindSource {
  /// Forecast orario dello spot all'ora della sessione (Open-Meteo, via
  /// `SessionConditions.dirDeg`). Usato così com'è quando l'asse di
  /// navigazione non aggiunge informazione.
  forecast,

  /// Forecast dello spot, affinato con l'asse di navigazione della
  /// sessione: si sceglie fra `asse+90` e `asse-90` il lato più vicino al
  /// forecast. Più preciso del solo forecast, e non ambiguo.
  forecastAxis;

  static WindSource fromName(String name) => WindSource.values.byName(name);
}

class SessionWind {
  /// Direzione da cui soffia il vento, in [0, 360).
  final double fromDeg;
  final WindSource source;

  const SessionWind({required this.fromDeg, required this.source});

  Map<String, dynamic> toJson() => {
        'fromDeg': fromDeg,
        'source': source.name,
      };

  factory SessionWind.fromJson(Map<String, dynamic> j) => SessionWind(
        fromDeg: (j['fromDeg'] as num).toDouble(),
        source: WindSource.fromName(j['source'] as String),
      );
}
```

`lib/metrics/wind.dart` (nuovo):

```dart
import '../domain/session_wind.dart';
import '../domain/track_point.dart';
import 'geo.dart';
import 'maneuver_detector.dart';
import 'thresholds.dart';

/// Vento della sessione a partire dal forecast dello spot
/// ([forecastFromDeg], direzione **da cui** soffia) e dall'asse di
/// navigazione della traccia.
///
/// L'asse (statistica assiale, [estimateTravelAxisDeg]) è preciso ma
/// ambiguo a 180°: i candidati perpendicolari sono `asse+90` e `asse-90`.
/// Il forecast è grossolano (una cella oraria di modello) ma non ambiguo:
/// si sceglie il candidato più vicino al forecast. Quando i due candidati
/// sono quasi equidistanti (asse parallelo al vento, entro
/// [kWindAxisAmbiguousDeg]) l'asse non porta informazione utile e si
/// restituisce il forecast così com'è.
///
/// Senza forecast restituisce `null`: nessun vento inventato (N222).
/// [travelAxisDeg] permette di riusare un asse già calcolato.
SessionWind? resolveSessionWind({
  required List<TrackPoint> track,
  required double? forecastFromDeg,
  double? travelAxisDeg,
}) {
  if (forecastFromDeg == null) return null;
  final double forecast = ((forecastFromDeg % 360) + 360) % 360;
  final bool hasMotion =
      track.any((TrackPoint p) => p.speedMs >= kMovingSpeedMs);
  if (track.length < 12 || !hasMotion) {
    // Nessun asse stimabile: estimateTravelAxisDeg restituirebbe 0, che è
    // indistinguibile da un asse nord-sud reale.
    return SessionWind(fromDeg: forecast, source: WindSource.forecast);
  }
  final double axis = travelAxisDeg ?? estimateTravelAxisDeg(track);
  final double a = (axis + 90) % 360;
  final double b = (axis + 270) % 360;
  final double da = angleDiffDeg(a, forecast);
  final double db = angleDiffDeg(b, forecast);
  if ((da - db).abs() <= kWindAxisAmbiguousDeg) {
    return SessionWind(fromDeg: forecast, source: WindSource.forecast);
  }
  return SessionWind(
    fromDeg: da < db ? a : b,
    source: WindSource.forecastAxis,
  );
}
```

`lib/metrics/thresholds.dart` — in coda al blocco `maneuver_detector.dart`:

```dart
/// Differenza massima fra le distanze dei due candidati perpendicolari
/// (asse±90°) dal forecast perché l'asse sia considerato inutile a
/// disambiguare il lato del vento. `a` e `b` sono opposti, quindi le loro
/// distanze dal forecast sommano sempre 180°: una differenza ≤ 20° vuol
/// dire che entrambi distano ~90°, cioè che l'asse è parallelo al vento.
const double kWindAxisAmbiguousDeg = 20;
```

`lib/domain/maneuver.dart` — `kind` diventa nullable:

```dart
  /// `null` quando la direzione del vento della sessione non è nota: senza
  /// vento reale non si può dire se una virata è una tack o una gybe, e
  /// l'etichetta "per convenzione" (asse + 90°) era sbagliata in circa metà
  /// delle sessioni (N222). Chi mostra "gybes" deve dire "turns" quando
  /// `kind` è nullo, non indovinare.
  final ManeuverKind? kind;
```

```dart
        'kind': kind?.name,
```

```dart
        kind: j['kind'] == null
            ? null
            : ManeuverKind.fromName(j['kind'] as String),
```

`lib/metrics/maneuver_detector.dart` — cancellare il commento di modulo :8-11 (prometteva una correzione manuale che non è mai esistita) e sostituirlo con:

```dart
/// La direzione del vento **non** si stima dalla traccia: arriva dal
/// forecast dello spot all'ora della sessione (`SessionWind`, E1.10 +
/// `metrics/wind.dart`). Senza vento le manovre vengono rilevate lo stesso
/// — sono virate osservate — ma restano senza etichetta tack/gybe (N222).
```

Nella firma e nel corpo:

```dart
List<Maneuver> detectManeuvers(List<TrackPoint> track, {SessionWind? wind}) {
```

sostituire la riga `final double windDeg = (estimateTravelAxisDeg(track) + 90) % 360;` con nulla (l'asse non serve più qui) e il blocco `kind`:

```dart
    final double midHeading = hs[start + (end - start) ~/ 2];
    // Tack = la prua attraversa il settore da cui viene il vento; gybe = il
    // settore opposto. Senza vento noto non si etichetta.
    final ManeuverKind? kind = wind == null
        ? null
        : (angleDiffDeg(midHeading, wind.fromDeg) <= 90
            ? ManeuverKind.tack
            : ManeuverKind.gybe);
```

(aggiungere `import '../domain/session_wind.dart';`.)

`lib/domain/session_metrics.dart` — nuovo campo e versione:

```dart
  /// Vento della sessione, `null` quando non è noto (nessuno spot risolto o
  /// forecast non disponibile per quell'ora). Da esso dipendono le etichette
  /// tack/gybe delle manovre: se è `null`, `Maneuver.kind` è `null` (N222).
  final SessionWind? wind;
```

```dart
  const SessionMetrics({
    required this.speed,
    required this.jumps,
    required this.maneuvers,
    required this.foil,
    required this.issues,
    this.wind,
  });
```

```dart
  /// v3: blocco `wind` e `maneuvers[].kind` che può mancare (N222).
  static const int currentVersion = 3;
```

```dart
        'wind': wind?.toJson(),
```

```dart
      wind: j['wind'] is Map
          ? SessionWind.fromJson((j['wind'] as Map).cast<String, dynamic>())
          : null,
```

`lib/metrics/error_detector.dart` — il vento arriva dal chiamante e l'issue di bolina diventa una funzione a sé (serve a `relabelWithWind`, che non ha le finestre IMU):

```dart
List<RidingIssue> detectIssues({
  required List<Jump> jumps,
  required List<Maneuver> maneuvers,
  required List<TrackPoint> track,
  required List<ImuWindow> imu,
  required SessionWind? wind,
}) {
  final issues = <RidingIssue>[];

  for (final j in jumps) {
    if (j.landingPeakG >= kHardLandingG) {
      issues.add(RidingIssue(
          kind: IssueKind.hardLanding, tMs: j.tTakeoffMs + j.airtimeMs));
    }
  }

  // COPIA DA E2.4, NON DA RIMANEGGIARE: le quote di finestra sono opzionali
  // (`ImuWindow.baroAltM` e i getter `minAltM`/`maxAltM` sono `double?`) e
  // entrata e fondo si misurano con lo STESSO stimatore, `minAltM`. Scrivere
  // `baroAltM` qui non compila; sistemarlo "nel modo ovvio" prendendo
  // `maxAltM` in entrata e `minAltM` sul fondo sommerebbe le due code
  // dell'oscillazione barometrica dentro il secondo e, con
  // `kTurnTouchdownDropM` = 0,5 m, produrrebbe touch-down mai avvenuti.
  for (final Maneuver m in maneuvers) {
    // Solo le finestre che hanno davvero una quota misurata: senza barometro
    // non esiste nessun touch-down da rilevare.
    final List<ImuWindow> windows = imu
        .where((ImuWindow w) =>
            w.tMs >= m.tStartMs && w.tMs <= m.tEndMs && w.minAltM != null)
        .toList();
    if (windows.length < 2) continue;
    final double entryAlt = windows.first.minAltM!;
    final double minAlt = windows.map((ImuWindow w) => w.minAltM!).reduce(min);
    if (entryAlt - minAlt >= kTurnTouchdownDropM) {
      issues.add(RidingIssue(kind: IssueKind.touchdownInTurn, tMs: m.tStartMs));
    }
  }

  final RidingIssue? upwind =
      detectUpwindIssue(track: track, maneuvers: maneuvers, wind: wind);
  if (upwind != null) issues.add(upwind);

  return issues;
}

/// L'unica issue che dipende dal vento e non dalle finestre IMU: isolata
/// perché [relabelWithWind] la ricalcola quando il vento arriva dopo
/// l'ingest, senza rifare l'analisi completa (le finestre IMU non sono
/// persistite). Senza vento reale non si giudica la bolina: la vecchia
/// convenzione `asse+90` rendeva "in cono" solo il rumore di heading dei
/// bordi dritti (N225, chiuso in E2.8).
RidingIssue? detectUpwindIssue({
  required List<TrackPoint> track,
  required List<Maneuver> maneuvers,
  required SessionWind? wind,
}) {
  if (wind == null || track.length < 12) return null;
  final excludeRanges = [
    for (final m in maneuvers) (m.tStartMs, m.tEndMs),
  ];
  final stats =
      upwindVmgStats(track, wind.fromDeg, excludeRanges: excludeRanges);
  final double avg = computeSpeedStats(track).avgMovingSpeedMs;
  if (stats.count >= kMinUpwindPoints &&
      stats.vmgMs > 0 &&
      avg > 0 &&
      stats.vmgMs / avg < kLowVmgRatio) {
    return const RidingIssue(kind: IssueKind.lowUpwindVmg, tMs: 0);
  }
  return null;
}
```

(aggiungere `import '../domain/session_wind.dart';`.)

`lib/metrics/metrics_engine.dart` — sostituire il file:

```dart
import '../domain/maneuver.dart';
import '../domain/session_metrics.dart';
import '../domain/session_wind.dart';
import '../domain/sport.dart';
import '../domain/track_point.dart';
import '../domain/watch_payload.dart';
import 'clean_track.dart';
import 'error_detector.dart';
import 'foil_metrics.dart';
import 'jump_refiner.dart';
import 'maneuver_detector.dart';
import 'speed_stats.dart';
import 'wind.dart';

/// [forecastWindFromDeg] è la direzione da cui soffia il vento allo spot
/// all'ora della sessione (`SessionConditions.dirDeg`). Quando l'ingest
/// avviene prima che lo spot sia risolto — il caso normale, l'arricchimento
/// è asincrono — resta `null` e le metriche che dipendono dal vento restano
/// assenti finché `SessionEnricher` non chiama [relabelWithWind] (N222).
({SessionMetrics metrics, List<TrackPoint> cleanedTrack}) analyzeSession(
  WatchPayload payload, {
  double? forecastWindFromDeg,
}) {
  final List<TrackPoint> track = cleanTrack(payload.track);
  final SessionWind? wind = resolveSessionWind(
    track: track,
    forecastFromDeg: forecastWindFromDeg,
  );
  final jumps = refineJumps(onDevice: payload.jumpsOnDevice, imu: payload.imu);
  final List<Maneuver> maneuvers = detectManeuvers(track, wind: wind);
  final metrics = SessionMetrics(
    speed: computeSpeedStats(track),
    jumps: jumps,
    maneuvers: maneuvers,
    // `foil` è null sia per il kite (metrica che non esiste) sia per una
    // sessione wing senza finestre IMU (N319).
    foil: payload.summary.sport == Sport.wing
        ? computeFoilMetrics(track: track, imu: payload.imu)
        : null,
    issues: detectIssues(
      jumps: jumps,
      maneuvers: maneuvers,
      track: track,
      imu: payload.imu,
      wind: wind,
    ),
    wind: wind,
  );
  return (metrics: metrics, cleanedTrack: track);
}

/// Riscrive le sole metriche che dipendono dal vento — etichette tack/gybe
/// e issue di bolina — su una sessione già analizzata, quando il vento
/// arriva dopo l'ingest (`SessionEnricher`).
///
/// Le manovre vengono ricalcolate sulla traccia pulita **persistita**: il
/// rilevamento è deterministico e indipendente dal vento (E2.6), quindi
/// tempi, velocità di ingresso/uscita ed esito restano identici e cambia
/// solo l'etichetta. Velocità, salti e foil non dipendono dal vento e non
/// vengono toccati; le issue basate sulle finestre IMU (che non sono
/// persistite) vengono conservate così come sono.
SessionMetrics relabelWithWind({
  required SessionMetrics metrics,
  required List<TrackPoint> cleanedTrack,
  required SessionWind wind,
}) {
  final List<Maneuver> maneuvers = detectManeuvers(cleanedTrack, wind: wind);
  final List<RidingIssue> issues = [
    for (final RidingIssue i in metrics.issues)
      if (i.kind != IssueKind.lowUpwindVmg) i,
  ];
  final RidingIssue? upwind = detectUpwindIssue(
    track: cleanedTrack,
    maneuvers: maneuvers,
    wind: wind,
  );
  if (upwind != null) issues.add(upwind);
  return SessionMetrics(
    speed: metrics.speed,
    jumps: metrics.jumps,
    maneuvers: maneuvers,
    foil: metrics.foil,
    issues: issues,
    wind: wind,
  );
}
```

`lib/data/session_dao.dart` — dopo `sessionById`:

```dart
  /// Riscrive il solo blob metriche di una sessione **non pubblicata** (le
  /// pubblicate sono immutabili, spec §4.2). Restituisce il numero di righe
  /// scritte: 0 significa "sessione già pubblicata", non "errore".
  ///
  /// `metricsVersion` viene riportato a [SessionMetrics.currentVersion] e
  /// non incrementato: è la versione **di formato** che
  /// `SessionMetrics.fromJson(version:)` usa per decidere come leggere il
  /// blob, non un contatore di revisioni — incrementarla renderebbe la riga
  /// illeggibile a questa stessa build (`UnsupportedMetricsVersion`). La
  /// revisione, per il last-write-wins del sync, la marca `clientUpdatedAt`.
  Future<int> replaceMetrics({
    required String id,
    required SessionMetrics metrics,
  }) =>
      (update(sessions)
            ..where((t) => t.id.equals(id) & t.publishedAt.isNull()))
          .write(
        SessionsCompanion(
          metricsJson: Value(jsonEncode(metrics.toJson())),
          metricsVersion: const Value(SessionMetrics.currentVersion),
          clientUpdatedAt: Value(DateTime.now()),
        ),
      );
```

`lib/data/session_enricher.dart` — dopo la scrittura di `conditionsJson` in `enrich`:

```dart
      await db.sessionDao.updateAnnotations(
        id: sessionId,
        conditionsJson: Value(jsonEncode(conditions.toJson())),
      );
      await _relabelWithWind(sessionId, conditions.dirDeg.toDouble());
```

e il metodo privato:

```dart
  /// Le manovre sono state rilevate all'ingest, quando il vento non era
  /// ancora noto: ora che c'è il forecast dello spot per quell'ora si
  /// possono etichettare (N222). Non ricalcola nulla che non dipenda dal
  /// vento e non tocca la traccia.
  Future<void> _relabelWithWind(String sessionId, double windFromDeg) async {
    final SessionMeta? meta = await db.sessionDao.metaById(sessionId);
    if (meta == null) return;
    final String? trackJson = await db.sessionDao.trackJsonById(sessionId);
    if (trackJson == null) return;
    final List<TrackPoint> track = decodeTrack(trackJson);
    final SessionWind? wind =
        resolveSessionWind(track: track, forecastFromDeg: windFromDeg);
    if (wind == null) return;
    final SessionMetrics metrics = SessionMetrics.fromJson(
      (jsonDecode(meta.metricsJson) as Map).cast<String, dynamic>(),
      version: meta.metricsVersion,
    );
    final int written = await db.sessionDao.replaceMetrics(
      id: sessionId,
      metrics: relabelWithWind(
        metrics: metrics,
        cleanedTrack: track,
        wind: wind,
      ),
    );
    if (written == 0) {
      KiteLog.warn(
        'session',
        'vento arrivato dopo la pubblicazione di $sessionId: '
            'manovre non etichettate (sessione immutabile)',
      );
    }
  }
```

(import da aggiungere: `../domain/session_metrics.dart`, `../domain/session_wind.dart`, `../domain/track_codec.dart`, `../metrics/metrics_engine.dart`, `../metrics/wind.dart`; il `try/catch (e, st)` che già avvolge `enrich` copre anche questo blocco.)

`lib/ui/screens/session/session_detail_screen.dart` — nota di provenienza al posto della vecchia nota-promessa (E1.10 ha già rimosso `'Conditions logging arrives with forecast sync.'`), subito sotto `_ConditionsRow`:

```dart
                ToleranceNote.inline(
                  colors: colors,
                  text: windProvenanceNote(detail.metrics.wind),
                ),
```

e la funzione, accanto a `_metricTiles`:

```dart
/// Da dove viene il vento usato per etichettare le manovre e per la VMG.
/// Mai una direzione senza provenienza, e mai una direzione quando non c'è:
/// se il vento non è noto lo dice, invece di mostrare "gybes" contate su
/// virate qualsiasi (N222).
String windProvenanceNote(SessionWind? wind) {
  if (wind == null) {
    return 'Wind unknown for this session: turns are counted, not classified.';
  }
  final int deg = wind.fromDeg.round() % 360;
  return switch (wind.source) {
    WindSource.forecast =>
      'Wind $deg° from the spot forecast at session time.',
    WindSource.forecastAxis =>
      'Wind $deg° — spot forecast, refined with this session\'s sailing axis.',
  };
}
```

e il tile delle manovre (dentro il ramo wing, sostituendo il calcolo di `gybes` scritto in E2.6):

```dart
    // Senza vento reale le virate non sono classificabili: si contano tutte
    // e l'etichetta lo dice (N222). La nota sopra spiega perché.
    final bool classified =
        metrics.maneuvers.any((Maneuver m) => m.kind != null);
    final List<Maneuver> turns = classified
        ? metrics.maneuvers
            .where((Maneuver m) => m.kind == ManeuverKind.gybe)
            .toList()
        : metrics.maneuvers;
    final String turnLabel = classified ? 'Gybes landed' : 'Turns landed';
    final List<Maneuver> judged =
        turns.where((Maneuver m) => m.success != null).toList();
    final int landed = judged.where((Maneuver m) => m.success!).length;
    final int totalTurns = judged.length;
    final double turnRatio = totalTurns == 0 ? 0 : landed / totalTurns;
```

con il tile che usa `turnLabel`, `totalTurns`, `turnRatio` al posto dei nomi `gybe*`.

(import: `../../../domain/session_wind.dart`.)

- [ ] **Step 4: Esegui e verifica che passi**

```bash
flutter test test/metrics/ test/data/session_enricher_test.dart test/data/session_dao_test.dart test/ui/session_detail_test.dart
flutter analyze
```

Atteso: tutti verdi, 0 issue. Controllo aggiuntivo di non-regressione sul resto della suite (il tipo di `Maneuver.kind` è cambiato): `flutter test`.

- [ ] **Step 5: Commit**

```bash
git add lib/domain/session_wind.dart lib/metrics/wind.dart lib/metrics/maneuver_detector.dart lib/metrics/metrics_engine.dart lib/metrics/error_detector.dart lib/metrics/thresholds.dart lib/domain/maneuver.dart lib/domain/session_metrics.dart lib/data/session_dao.dart lib/data/session_enricher.dart lib/ui/screens/session/session_detail_screen.dart test/metrics/wind_test.dart test/metrics/maneuver_detector_test.dart test/metrics/metrics_engine_test.dart test/data/session_enricher_test.dart test/ui/session_detail_test.dart
git commit -m "feat(metrics): vento reale dal forecast dello spot come sorgente di tack/gybe (N222)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E2.8: VMG/angolo al vento come metrica persistita e mostrata; issue di bolina e touch-down oneste

**Chiude:** N223, N225, N226
**Files:**
- Create: `lib/metrics/upwind.dart`, `test/metrics/upwind_test.dart`
- Modify: `lib/metrics/maneuver_detector.dart:111-146` (rimosse `UpwindVmgStats`, `upwindVmgStats`, `upwindVmgMs`: si spostano in `upwind.dart` con la definizione corretta)
- Modify: `lib/metrics/thresholds.dart` (`kLowVmgRatio` → `kMinUpwindEfficiency`, nuova `kMinUpwindRunPoints`)
- Modify: `lib/metrics/error_detector.dart` (`detectIssues` riceve `sport` e `upwind`; touch-down solo per il wing; `detectUpwindIssue` riscritta)
- Modify: `lib/metrics/metrics_engine.dart` (calcolo e persistenza di `upwind`, `sport` a `detectIssues`, `relabelWithWind` ricalcola la bolina)
- Modify: `lib/domain/session_metrics.dart` (campo `upwind`, `currentVersion` 3 → 4)
- Modify: `lib/ui/screens/session/session_detail_screen.dart:268-282` (riga VMG sotto la griglia)
- Test: `test/metrics/upwind_test.dart`, `test/metrics/error_detector_test.dart`, `test/metrics/maneuver_detector_test.dart` (rimozione del vecchio caso VMG), `test/metrics/metrics_engine_test.dart`, `test/ui/session_detail_test.dart`
**Interfaces:**
- Consumes: `SessionWind` + `WindSource` + `resolveSessionWind` (E2.7), `detectManeuvers(track, {SessionWind? wind})` (E2.7), `relabelWithWind` (E2.7), `Maneuver.kind`/`success` nullable (E2.6/E2.7), `kUpwindConeDeg`/`kMinUpwindPoints`/`kMovingSpeedMs` (`thresholds.dart`), `kMsToKt` (`lib/ui/foundation/units.dart`, già usato in `session_detail_screen.dart`)
- Produces: `class UpwindStats { const UpwindStats({required double vmgMs, required double avgAngleDeg, required double avgSpeedMs, required int pointCount}); double get efficiency; Map<String, dynamic> toJson(); factory UpwindStats.fromJson(Map<String, dynamic>); }`; `UpwindStats computeUpwindStats({required List<TrackPoint> track, required SessionWind wind, List<(int, int)> excludeRanges})`; `SessionMetrics.upwind` (`UpwindStats?`), `SessionMetrics.currentVersion == 4`; `detectIssues({required Sport sport, required List<Jump> jumps, required List<Maneuver> maneuvers, required List<TrackPoint> track, required List<ImuWindow> imu, required SessionWind? wind, UpwindStats? upwind})`; `RidingIssue? detectUpwindIssue({required SessionWind? wind, required UpwindStats? upwind})`; costanti `kMinUpwindEfficiency`, `kMinUpwindRunPoints`

- [ ] **Step 1: Scrivi il test che fallisce**

`test/metrics/upwind_test.dart` (nuovo):

```dart
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/session_wind.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/metrics/upwind.dart';

/// Traccia di bolina reale: bordi alternati a ±[legAngleDeg] dal vento (che
/// soffia da nord, 0°), a [speedMs], con virate istantanee fra un bordo e
/// l'altro. Deterministica: nessuna casualità.
List<TrackPoint> _upwindTrack({
  required double legAngleDeg,
  double speedMs = 8,
  int legSeconds = 60,
  int legs = 4,
}) {
  double lat = 43.0;
  double lon = 10.0;
  int tMs = 0;
  final List<TrackPoint> out = <TrackPoint>[];
  for (int leg = 0; leg < legs; leg++) {
    // vento da nord ⇒ bolina = prua verso nord, a legAngleDeg dal vento
    final double heading = leg.isEven ? legAngleDeg : 360 - legAngleDeg;
    final double h = heading * pi / 180;
    for (int s = 0; s < legSeconds; s++) {
      lat += speedMs * cos(h) / 111111;
      lon += speedMs * sin(h) / (111111 * cos(lat * pi / 180));
      out.add(TrackPoint(
          tMs: tMs, lat: lat, lon: lon, speedMs: speedMs, accuracyM: 5));
      tMs += 1000;
    }
  }
  return out;
}

/// Bordi al traverso (90° dal vento) con rumore di heading: è il caso che
/// generava il falso positivo strutturale N225 (i soli punti "in cono"
/// erano le deviazioni di 15-20° dovute al rumore GPS).
List<TrackPoint> _beamReachWithJitter({double jitterDeg = 20}) {
  double lat = 43.0;
  double lon = 10.0;
  int tMs = 0;
  final List<TrackPoint> out = <TrackPoint>[];
  for (int leg = 0; leg < 4; leg++) {
    final double base = leg.isEven ? 90.0 : 270.0;
    for (int s = 0; s < 60; s++) {
      // jitter deterministico: alterna +/- ampiezza piena, il caso peggiore
      final double heading = base + (s.isEven ? jitterDeg : -jitterDeg);
      final double h = heading * pi / 180;
      lat += 10 * cos(h) / 111111;
      lon += 10 * sin(h) / (111111 * cos(lat * pi / 180));
      out.add(
          TrackPoint(tMs: tMs, lat: lat, lon: lon, speedMs: 10, accuracyM: 5));
      tMs += 1000;
    }
  }
  return out;
}

const SessionWind _northWind =
    SessionWind(fromDeg: 0, source: WindSource.forecastAxis);

void main() {
  test('bolina a 45°: VMG ≈ v·cos45 e angolo medio ≈ 45° (N223)', () {
    final UpwindStats s = computeUpwindStats(
      track: _upwindTrack(legAngleDeg: 45),
      wind: _northWind,
    );

    expect(s.pointCount, greaterThan(200));
    expect(s.avgAngleDeg, closeTo(45, 3));
    expect(s.avgSpeedMs, closeTo(8, 0.3));
    expect(s.vmgMs, closeTo(8 * cos(45 * pi / 180), 0.4));
    expect(s.efficiency, closeTo(0.707, 0.05));
  });

  test('bordi al traverso con rumore di heading: nessuna bolina misurata (N225)', () {
    final UpwindStats s = computeUpwindStats(
      track: _beamReachWithJitter(),
      wind: _northWind,
    );

    // i punti "in cono" sono singoli picchi di rumore, non tratti di bolina
    expect(s.pointCount, lessThan(kMinUpwindPoints),
        reason: 'un punto isolato dentro il cono non è un bordo di bolina');
  });

  test('esclusione delle manovre: i punti in virata non entrano nella statistica', () {
    final List<TrackPoint> track = _upwindTrack(legAngleDeg: 45);
    final UpwindStats all =
        computeUpwindStats(track: track, wind: _northWind);
    final UpwindStats cut = computeUpwindStats(
      track: track,
      wind: _northWind,
      excludeRanges: const [(0, 60000)],
    );
    expect(cut.pointCount, lessThan(all.pointCount));
  });

  test('round-trip JSON', () {
    const UpwindStats s = UpwindStats(
        vmgMs: 5.6, avgAngleDeg: 45.2, avgSpeedMs: 8.0, pointCount: 210);
    expect(UpwindStats.fromJson(s.toJson()).toJson(), s.toJson());
  });
}
```

(import aggiuntivo per `kMinUpwindPoints`: `package:kite/metrics/thresholds.dart`.)

`test/metrics/error_detector_test.dart` — aggiornare le chiamate esistenti (`detectIssues` ora vuole `sport` e `wind`) e aggiungere:

```dart
  test('touchdown in virata non viene valutato sulle sessioni kite (N226)', () {
    final SynthSession s = buildWingSession(touchdownInTurn: true);
    // stessa traccia e stesse finestre IMU, dichiarate come sessione kite:
    // il touch-down è un concetto del wing, sul kite è un braccio abbassato
    final List<RidingIssue> asKite = detectIssues(
      sport: Sport.kite,
      jumps: const [],
      maneuvers: detectManeuvers(s.payload.track),
      track: s.payload.track,
      imu: s.payload.imu,
      wind: null,
    );
    expect(asKite.where((i) => i.kind == IssueKind.touchdownInTurn), isEmpty);

    final List<RidingIssue> asWing = detectIssues(
      sport: Sport.wing,
      jumps: const [],
      maneuvers: detectManeuvers(s.payload.track),
      track: s.payload.track,
      imu: s.payload.imu,
      wind: null,
    );
    expect(asWing.where((i) => i.kind == IssueKind.touchdownInTurn), isNotEmpty);
  });

  test('senza vento reale la bolina non viene giudicata (N225)', () {
    final SynthSession s = buildKiteSession();
    final List<RidingIssue> issues = detectIssues(
      sport: Sport.kite,
      jumps: const [],
      maneuvers: detectManeuvers(s.payload.track),
      track: s.payload.track,
      imu: s.payload.imu,
      wind: null,
    );
    expect(issues.where((i) => i.kind == IssueKind.lowUpwindVmg), isEmpty);
  });

  test('bolina larga (70° dal vento) → lowUpwindVmg; bolina stretta (45°) → nessuna issue', () {
    const SessionWind north =
        SessionWind(fromDeg: 0, source: WindSource.forecastAxis);

    final UpwindStats wide = computeUpwindStats(
        track: _upwindTrack(legAngleDeg: 70), wind: north);
    expect(detectUpwindIssue(wind: north, upwind: wide), isNotNull);

    final UpwindStats tight = computeUpwindStats(
        track: _upwindTrack(legAngleDeg: 45), wind: north);
    expect(detectUpwindIssue(wind: north, upwind: tight), isNull);
  });
```

(`_upwindTrack` va copiata in questo file o estratta in `test/fixtures/upwind.dart` e importata da entrambi: preferire l'estrazione, un solo generatore.)

`test/metrics/maneuver_detector_test.dart` — **rimuovere** il caso `'VMG di bolina è positiva e inferiore alla velocità piena'` (la funzione `upwindVmgMs` non esiste più: la statistica di bolina vive in `upwind_test.dart`).

`test/metrics/metrics_engine_test.dart` — aggiungere:

```dart
  test('la VMG di bolina è una metrica persistita (N223)', () {
    final SynthSession s = buildKiteSession();
    // vento da sud: i bordi 90/270 sono al traverso, nessuna bolina
    final SessionMetrics beam =
        analyzeSession(s.payload, forecastWindFromDeg: 195).metrics;
    expect(beam.upwind, anyOf(isNull, predicate<UpwindStats>((u) => u.pointCount == 0)));

    // senza vento la metrica è assente, mai zero
    expect(analyzeSession(s.payload).metrics.upwind, isNull);
  });
```

`test/ui/session_detail_test.dart` — aggiungere:

```dart
  testWidgets('mostra VMG e angolo al vento, "—" quando non ci sono dati (N223)', (
    tester,
  ) async {
    await db.sessionDao.insertFullSession(
      summary: SessionSummary(
        id: 'upwind-session',
        sport: Sport.wing,
        startedAt: DateTime(2026, 1, 3, 10),
        durationS: 3600,
      ),
      metrics: const SessionMetrics(
        speed: SpeedStats(
          maxSpeedMs: 11,
          avgMovingSpeedMs: 8,
          distanceM: 24000,
          movingTimeS: 3000,
        ),
        jumps: [],
        maneuvers: [],
        foil: null,
        issues: [],
        wind: SessionWind(fromDeg: 0, source: WindSource.forecastAxis),
        upwind: UpwindStats(
          vmgMs: 5.66,
          avgAngleDeg: 45.2,
          avgSpeedMs: 8,
          pointCount: 240,
        ),
      ),
      cleanedTrack: const [],
    );

    await tester.pumpWidget(_appWith(db, 'upwind-session'));
    await tester.pumpAndSettle();

    expect(find.text('Upwind VMG kt'), findsOneWidget);
    expect(find.text('11.0'), findsOneWidget); // 5.66 m/s ≈ 11.0 kt
    expect(find.text('Upwind angle °'), findsOneWidget);
    expect(find.text('45'), findsOneWidget);

    await _settle(tester);
  });

  testWidgets('senza bolina misurata i tile VMG mostrano "—" (data honesty)', (
    tester,
  ) async {
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb'));
    await tester.pumpAndSettle();

    expect(find.text('Upwind VMG kt'), findsOneWidget);
    expect(find.text('Upwind angle °'), findsOneWidget);
    expect(find.text('—'), findsWidgets);

    await _settle(tester);
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
flutter test test/metrics/upwind_test.dart test/metrics/error_detector_test.dart
```

Atteso: `Target of URI doesn't exist: 'package:kite/metrics/upwind.dart'`, poi (dopo aver creato il file vuoto) `The named parameter 'sport' isn't defined` su `detectIssues` e `The getter 'upwind' isn't defined for the class 'SessionMetrics'`.

- [ ] **Step 3: Implementazione minima**

`lib/metrics/upwind.dart` (nuovo):

```dart
import 'dart:math';

import '../domain/session_wind.dart';
import '../domain/track_point.dart';
import 'geo.dart';
import 'thresholds.dart';

/// Statistica di bolina della sessione: quanto il rider guadagna verso il
/// vento e con che angolo. Spec §3 la elenca fra le metriche Must del
/// wingfoil ("VMG/angolo al vento") e l'onboarding la promette
/// esplicitamente; finora esisteva solo come booleano interno (N223).
class UpwindStats {
  /// Componente della velocità diretta verso il vento, media sui punti di
  /// bolina (m/s).
  final double vmgMs;

  /// Angolo medio dal vento dei punti di bolina (gradi): il "quanto stretto
  /// punta" del rider. 40-45° è ottimo, oltre 60° è largo.
  final double avgAngleDeg;

  /// Velocità media **degli stessi punti** che producono [vmgMs]: è il
  /// riferimento corretto per l'efficienza, non la media di sessione (che
  /// include i bordi di lasco e rendeva l'efficienza strutturalmente bassa,
  /// N225).
  final double avgSpeedMs;

  /// Punti di bolina qualificanti (appartenenti a tratti sostenuti, non
  /// picchi isolati di rumore).
  final int pointCount;

  const UpwindStats({
    required this.vmgMs,
    required this.avgAngleDeg,
    required this.avgSpeedMs,
    required this.pointCount,
  });

  /// `vmg / velocità` sugli stessi punti: coincide con il coseno
  /// dell'angolo medio dal vento. 0,71 ≈ 45°, 0,50 ≈ 60°, 0,34 ≈ 70°.
  double get efficiency => avgSpeedMs <= 0 ? 0 : vmgMs / avgSpeedMs;

  Map<String, dynamic> toJson() => {
        'vmgMs': vmgMs,
        'avgAngleDeg': avgAngleDeg,
        'avgSpeedMs': avgSpeedMs,
        'pointCount': pointCount,
      };

  factory UpwindStats.fromJson(Map<String, dynamic> j) => UpwindStats(
        vmgMs: (j['vmgMs'] as num).toDouble(),
        avgAngleDeg: (j['avgAngleDeg'] as num).toDouble(),
        avgSpeedMs: (j['avgSpeedMs'] as num).toDouble(),
        pointCount: (j['pointCount'] as num).toInt(),
      );
}

/// Heading punto-a-punto (grado i = bearing da i-1 a i). Duplicato minimo di
/// quello di `maneuver_detector.dart`: E2.9 li unifica in un'unica passata.
List<double> _headings(List<TrackPoint> track) {
  final out = <double>[0];
  for (var i = 1; i < track.length; i++) {
    out.add(bearingDeg(
        track[i - 1].lat, track[i - 1].lon, track[i].lat, track[i].lon));
  }
  if (track.isNotEmpty) out[0] = out.length > 1 ? out[1] : 0;
  return out;
}

/// Statistica di bolina sui punti che navigano entro [kUpwindConeDeg] dal
/// vento **reale** [wind] e che appartengono a un tratto di almeno
/// [kMinUpwindRunPoints] punti consecutivi in cono.
///
/// Il vincolo sul tratto consecutivo è ciò che distingue un bordo di bolina
/// da un picco di rumore: con bordi al traverso e un jitter di heading di
/// ±20° (realistico a 1 Hz), i punti dentro il cono sono singoli e
/// alternati — sommati producevano una "bolina" inesistente e un falso
/// positivo strutturale (N225).
///
/// [excludeRanges] sono coppie `(tStartMs, tEndMs)` incluse, tipicamente le
/// finestre di manovra: una virata attraversa per definizione la prua
/// contro vento.
UpwindStats computeUpwindStats({
  required List<TrackPoint> track,
  required SessionWind wind,
  List<(int, int)> excludeRanges = const [],
}) {
  final List<double> hs = _headings(track);
  final List<int> keep = <int>[];
  final List<int> run = <int>[];

  void flush() {
    if (run.length >= kMinUpwindRunPoints) keep.addAll(run);
    run.clear();
  }

  for (var i = 1; i < track.length; i++) {
    final TrackPoint p = track[i];
    final bool excluded = excludeRanges
        .any((r) => p.tMs >= r.$1 && p.tMs <= r.$2);
    final bool qualifies = !excluded &&
        p.speedMs >= kMovingSpeedMs &&
        angleDiffDeg(hs[i], wind.fromDeg) <= kUpwindConeDeg;
    if (qualifies) {
      run.add(i);
    } else {
      flush();
    }
  }
  flush();

  if (keep.isEmpty) {
    return const UpwindStats(
        vmgMs: 0, avgAngleDeg: 0, avgSpeedMs: 0, pointCount: 0);
  }
  var vmgSum = 0.0;
  var angleSum = 0.0;
  var speedSum = 0.0;
  for (final int i in keep) {
    final double toWind = angleDiffDeg(hs[i], wind.fromDeg);
    vmgSum += track[i].speedMs * cos(toWind * pi / 180);
    angleSum += toWind;
    speedSum += track[i].speedMs;
  }
  final int n = keep.length;
  return UpwindStats(
    vmgMs: vmgSum / n,
    avgAngleDeg: angleSum / n,
    avgSpeedMs: speedSum / n,
    pointCount: n,
  );
}
```

`lib/metrics/maneuver_detector.dart` — cancellare `UpwindVmgStats`, `upwindVmgStats` e `upwindVmgMs` (:111-146): la statistica di bolina ora vive in `upwind.dart` con la definizione corretta.

`lib/metrics/thresholds.dart` — sostituire `kLowVmgRatio` (:42-43) con:

```dart
/// Efficienza di bolina (VMG / velocità **sugli stessi punti**, cioè il
/// coseno dell'angolo medio dal vento) sotto la quale la bolina è
/// considerata larga: 0,50 ≈ 60° medi dal vento. Sostituisce il vecchio
/// `kLowVmgRatio`, che confrontava la VMG con la velocità media di TUTTA la
/// sessione (bordi di lasco inclusi) e produceva un falso positivo su
/// qualunque sessione con bordi dritti (N225).
const double kMinUpwindEfficiency = 0.5;
```

e aggiungere, accanto a `kUpwindConeDeg`:

```dart
/// Punti consecutivi dentro il cono di bolina perché il tratto conti come
/// bordo di bolina e non come picco di rumore di heading (conteggio punti,
/// tipicamente 1 Hz → 15 secondi).
const int kMinUpwindRunPoints = 15;
```

`lib/metrics/error_detector.dart` — `detectIssues` riceve lo sport e la statistica già calcolata:

```dart
List<RidingIssue> detectIssues({
  required Sport sport,
  required List<Jump> jumps,
  required List<Maneuver> maneuvers,
  required List<TrackPoint> track,
  required List<ImuWindow> imu,
  required SessionWind? wind,
  UpwindStats? upwind,
}) {
  final issues = <RidingIssue>[];

  for (final j in jumps) {
    if (j.landingPeakG >= kHardLandingG) {
      issues.add(RidingIssue(
          kind: IssueKind.hardLanding, tMs: j.tTakeoffMs + j.airtimeMs));
    }
  }

  // Il touch-down in virata è un concetto del wingfoil (l'ala tocca l'acqua
  // e il foil smette di volare). Sul kite un calo barometrico di mezzo metro
  // in virata è solo un braccio abbassato: valutarlo produceva un'issue
  // priva di senso, destinata al prompt del coach (N226).
  if (sport == Sport.wing) {
    // COPIA DA E2.4, NON DA RIMANEGGIARE: le quote di finestra sono opzionali
    // (`ImuWindow.baroAltM` e i getter `minAltM`/`maxAltM` sono `double?`) e
    // entrata e fondo si misurano con lo STESSO stimatore, `minAltM`. Scrivere
    // `baroAltM` qui non compila; sistemarlo "nel modo ovvio" prendendo
    // `maxAltM` in entrata e `minAltM` sul fondo sommerebbe le due code
    // dell'oscillazione barometrica dentro il secondo e, con
    // `kTurnTouchdownDropM` = 0,5 m, produrrebbe touch-down mai avvenuti.
    for (final Maneuver m in maneuvers) {
      // Solo le finestre che hanno davvero una quota misurata: senza
      // barometro non esiste nessun touch-down da rilevare.
      final List<ImuWindow> windows = imu
          .where((ImuWindow w) =>
              w.tMs >= m.tStartMs && w.tMs <= m.tEndMs && w.minAltM != null)
          .toList();
      if (windows.length < 2) continue;
      final double entryAlt = windows.first.minAltM!;
      final double minAlt =
          windows.map((ImuWindow w) => w.minAltM!).reduce(min);
      if (entryAlt - minAlt >= kTurnTouchdownDropM) {
        issues
            .add(RidingIssue(kind: IssueKind.touchdownInTurn, tMs: m.tStartMs));
      }
    }
  }

  final UpwindStats? stats = upwind ??
      (wind == null
          ? null
          : computeUpwindStats(
              track: track,
              wind: wind,
              excludeRanges: [
                for (final m in maneuvers) (m.tStartMs, m.tEndMs),
              ],
            ));
  final RidingIssue? upwindIssue =
      detectUpwindIssue(wind: wind, upwind: stats);
  if (upwindIssue != null) issues.add(upwindIssue);

  return issues;
}

/// L'unica issue che dipende dal vento e non dalle finestre IMU: isolata
/// perché `relabelWithWind` la ricalcola quando il vento arriva dopo
/// l'ingest, senza rifare l'analisi completa.
///
/// Tre condizioni, tutte necessarie: un vento reale (senza, non c'è nulla da
/// giudicare — N225), abbastanza punti di bolina sostenuta
/// ([kMinUpwindPoints]) e un'efficienza sotto [kMinUpwindEfficiency],
/// misurata sugli stessi punti e non contro la media di sessione.
RidingIssue? detectUpwindIssue({
  required SessionWind? wind,
  required UpwindStats? upwind,
}) {
  if (wind == null || upwind == null) return null;
  if (upwind.pointCount < kMinUpwindPoints) return null;
  if (upwind.avgSpeedMs <= 0) return null;
  if (upwind.efficiency >= kMinUpwindEfficiency) return null;
  return const RidingIssue(kind: IssueKind.lowUpwindVmg, tMs: 0);
}
```

(import da aggiungere: `../domain/sport.dart`, `upwind.dart`; `speed_stats.dart` non serve più qui.)

`lib/domain/session_metrics.dart`:

```dart
  /// Statistica di bolina (VMG e angolo medio dal vento). `null` quando il
  /// vento non è noto o quando la sessione non contiene tratti di bolina:
  /// mai zero, che si leggerebbe come "VMG nulla" (N223).
  final UpwindStats? upwind;
```

```dart
    this.upwind,
```

```dart
  /// v4: blocco `upwind` (VMG e angolo al vento persistiti, N223).
  static const int currentVersion = 4;
```

```dart
        'upwind': upwind?.toJson(),
```

```dart
      upwind: j['upwind'] is Map
          ? UpwindStats.fromJson((j['upwind'] as Map).cast<String, dynamic>())
          : null,
```

`lib/metrics/metrics_engine.dart` — calcolare la statistica una volta e usarla sia per la metrica sia per l'issue:

```dart
  final List<Maneuver> maneuvers = detectManeuvers(track, wind: wind);
  final UpwindStats? upwind = wind == null
      ? null
      : computeUpwindStats(
          track: track,
          wind: wind,
          excludeRanges: [
            for (final Maneuver m in maneuvers) (m.tStartMs, m.tEndMs),
          ],
        );
  final metrics = SessionMetrics(
    ...
    issues: detectIssues(
      sport: payload.summary.sport,
      jumps: jumps,
      maneuvers: maneuvers,
      track: track,
      imu: payload.imu,
      wind: wind,
      upwind: upwind,
    ),
    wind: wind,
    // pointCount 0 = nessun tratto di bolina misurato: metrica assente
    upwind: upwind != null && upwind.pointCount > 0 ? upwind : null,
  );
```

e in `relabelWithWind`, dopo il ricalcolo delle manovre:

```dart
  final UpwindStats upwind = computeUpwindStats(
    track: cleanedTrack,
    wind: wind,
    excludeRanges: [
      for (final Maneuver m in maneuvers) (m.tStartMs, m.tEndMs),
    ],
  );
  final RidingIssue? upwindIssue =
      detectUpwindIssue(wind: wind, upwind: upwind);
  if (upwindIssue != null) issues.add(upwindIssue);
  return SessionMetrics(
    speed: metrics.speed,
    jumps: metrics.jumps,
    maneuvers: maneuvers,
    foil: metrics.foil,
    issues: issues,
    wind: wind,
    upwind: upwind.pointCount > 0 ? upwind : null,
  );
```

`lib/ui/screens/session/session_detail_screen.dart` — riga VMG subito sotto `_MetricGrid` (la griglia resta 2×2 per contratto, ui-spec §3 3.1):

```dart
                _MetricGrid(tiles: tiles),
                const SizedBox(height: KiteSpacing.s2),
                _UpwindRow(colors: colors, upwind: detail.metrics.upwind),
                const SizedBox(height: KiteSpacing.s4),
```

```dart
/// VMG e angolo al vento (spec §3, Must). Due tile a `—` quando la bolina
/// non è misurata: senza vento reale o senza tratti di bolina sostenuti la
/// metrica non esiste, e uno zero sarebbe una VMG nulla inventata (N223).
class _UpwindRow extends StatelessWidget {
  const _UpwindRow({required this.colors, required this.upwind});

  final KiteColors colors;
  final UpwindStats? upwind;

  @override
  Widget build(BuildContext context) {
    final UpwindStats? u = upwind;
    final bool measured = u != null && u.pointCount >= kMinUpwindPoints;
    return Row(
      children: [
        Expanded(
          child: MetricTile.plain(
            colors: colors,
            value: measured ? (u.vmgMs * kMsToKt).toStringAsFixed(1) : '—',
            label: 'Upwind VMG kt',
          ),
        ),
        const SizedBox(width: KiteSpacing.s2),
        Expanded(
          child: MetricTile.plain(
            colors: colors,
            value: measured ? '${u.avgAngleDeg.round()}' : '—',
            label: 'Upwind angle °',
          ),
        ),
      ],
    );
  }
}
```

(import: `../../../metrics/upwind.dart`, `../../../metrics/thresholds.dart`.)

- [ ] **Step 4: Esegui e verifica che passi**

```bash
flutter test
flutter analyze
```

Atteso: suite verde (inclusi `test/metrics/upwind_test.dart` e i casi N225/N226 in `error_detector_test.dart`), `flutter analyze` 0 issue.

- [ ] **Step 5: Commit**

```bash
git add lib/metrics/upwind.dart lib/metrics/maneuver_detector.dart lib/metrics/error_detector.dart lib/metrics/metrics_engine.dart lib/metrics/thresholds.dart lib/domain/session_metrics.dart lib/ui/screens/session/session_detail_screen.dart test/metrics/upwind_test.dart test/metrics/error_detector_test.dart test/metrics/maneuver_detector_test.dart test/metrics/metrics_engine_test.dart test/ui/session_detail_test.dart test/fixtures/upwind.dart
git commit -m "feat(metrics): VMG e angolo al vento come metrica persistita; issue di bolina e touch-down oneste (N223, N225, N226)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E2.9: Nota di tolleranza derivata dai parametri reali; motore metriche in una passata sola

**Chiude:** N221, N266
**Files:**
- Create: `lib/domain/measurement_profile.dart`, `lib/metrics/track_analysis.dart`, `lib/metrics/imu_index.dart`, `test/ui/tolerance_note_test.dart`, `test/metrics/track_analysis_test.dart`
- Modify: `lib/ui/foundation/widgets/tolerance_note.dart:15-27` (copy derivato, niente `100 Hz`, niente `±0.2`, niente WOO)
- Modify: `lib/ui/screens/session/session_detail_screen.dart:1063` (`Height m · ±0.2` → `Height m`)
- Modify: `lib/ui/screens/session/jump_replay_screen.dart:12-22` (commento di modulo), `:453-460` (nota dell'arco → `kJumpArcNote`), `:674-684` (`METRES · ±0.2` → `METRES`), `:765-775` e `:905-915` (commenti)
- Modify: `lib/ui/screens/feed/post_detail_screen.dart:429-436` (`METRES ±0.2` → `METRES`)
- Modify: `lib/ui/foundation/widgets/hero_numeral.dart:36-40` (esempio nel dartdoc)
- Modify: `lib/metrics/maneuver_detector.dart` (heading e asse ricevuti, non ricalcolati), `lib/metrics/upwind.dart` (heading ricevuti, `excludeRanges` come maschera booleana), `lib/metrics/error_detector.dart` (nessun ricalcolo di asse e speed stats; finestre IMU da indice), `lib/metrics/jump_refiner.dart` (finestre IMU da indice), `lib/metrics/foil_metrics.dart` (indice condiviso), `lib/metrics/metrics_engine.dart` (una `TrackAnalysis` e un `ImuIndex` per sessione)
- Test: `test/ui/tolerance_note_test.dart`, `test/metrics/track_analysis_test.dart`, `test/metrics/metrics_engine_test.dart`
**Interfaces:**
- Consumes: `SessionWind` + `resolveSessionWind(..., double? travelAxisDeg)` (E2.7), `UpwindStats` + `computeUpwindStats` (E2.8), `detectIssues`/`detectUpwindIssue` (E2.8), `computeFoilMetrics` (E2.6), `KiteText.note` + `KiteColors` (`lib/ui/foundation/`)
- Produces: costanti `kImuSampleHz`, `kImuWindowMs`, `kGpsNominalHz`, `kJumpHeightToleranceM` (`lib/domain/measurement_profile.dart`); `kToleranceNoteHeadline`, `kToleranceNoteBody`, `kToleranceNoteInline`, **`kJumpArcNote`** (`lib/ui/foundation/widgets/tolerance_note.dart`, consumati da E5.7); `class TrackAnalysis { factory TrackAnalysis.of(List<TrackPoint> track); final List<TrackPoint> track; final List<double> headings; final double? travelAxisDeg; final SpeedStats speed; }`; `class ImuIndex { factory ImuIndex(List<ImuWindow> windows); ImuWindow? at(int tMs); List<ImuWindow> range(int fromMs, int toMs); bool get isEmpty; }`; parametri opzionali `TrackAnalysis? analysis` su `detectManeuvers`/`computeUpwindStats`/`detectIssues` e `ImuIndex? imuIndex` su `refineJumps`/`computeFoilMetrics`/`detectIssues`

- [ ] **Step 1: Scrivi il test che fallisce**

`test/ui/tolerance_note_test.dart` (nuovo):

```dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/measurement_profile.dart';
import 'package:kite/ui/foundation/widgets/tolerance_note.dart';

/// Guardia permanente contro il ritorno del copy di mockup: `100 Hz` (il
/// watch campiona a 50), `±0.2 m` (tolleranza mai misurata) e il confronto
/// con WOO (validazione mai eseguita). Erano trascritti verbatim da
/// `docs/design/ui-spec.md`, che è un mockup, e mostrati in Profile e in
/// ogni dettaglio sessione come se fossero dati (N221).
void main() {
  test('nessun claim di misura non verificato in lib/ (N221)', () {
    final RegExp banned = RegExp(r'±\s?0\.2|100\s?Hz|\bWOO\b');
    final List<String> hits = <String>[];
    for (final FileSystemEntity e in Directory('lib').listSync(recursive: true)) {
      if (e is! File || !e.path.endsWith('.dart')) continue;
      final List<String> lines = e.readAsLinesSync();
      for (int i = 0; i < lines.length; i++) {
        if (banned.hasMatch(lines[i])) {
          hits.add('${e.path}:${i + 1}: ${lines[i].trim()}');
        }
      }
    }
    expect(hits, isEmpty,
        reason: 'claim di tolleranza o validazione mai misurati:\n'
            '${hits.join('\n')}');
  });

  test('il copy cita le frequenze reali di campionamento', () {
    expect(kToleranceNoteBody, contains('$kImuSampleHz Hz'));
    expect(kToleranceNoteBody, contains('$kGpsNominalHz Hz'));
    expect(kToleranceNoteInline, contains('$kImuSampleHz Hz'));
  });

  test('finché la tolleranza non è misurata, il copy lo dice e non dà numeri', () {
    expect(kJumpHeightToleranceM, isNull,
        reason: 'nessun ± può comparire prima del field test (E13)');
    expect(kToleranceNoteBody.toLowerCase(), contains('not published yet'));
    expect(kJumpArcNote.toLowerCase(), contains('not yet measured'));
  });

  test('il valore di kImuSampleHz è quello imposto dal watch', () {
    // ios/KiteWatch/Sensors/MotionProvider.swift: deviceMotionUpdateInterval = 0.02
    final File provider = File('ios/KiteWatch/Sensors/MotionProvider.swift');
    expect(provider.existsSync(), isTrue);
    expect(provider.readAsStringSync(), contains('deviceMotionUpdateInterval = 0.02'));
    expect(kImuSampleHz, 50);
  });
}
```

`test/metrics/track_analysis_test.dart` (nuovo):

```dart
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/imu_window.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/metrics/imu_index.dart';
import 'package:kite/metrics/metrics_engine.dart';
import 'package:kite/metrics/track_analysis.dart';

import '../fixtures/synth.dart';

/// Sessione lunga sintetica: [legs] bordi da [legSeconds] secondi con virate
/// di 8 s fra l'uno e l'altro. Serve solo a misurare come scala il motore.
WatchPayload _longSession({required int legs, int legSeconds = 60}) {
  double lat = 43.0;
  double lon = 10.0;
  int tMs = 0;
  final List<TrackPoint> track = <TrackPoint>[];
  final List<ImuWindow> imu = <ImuWindow>[];
  void step(double speedMs, double headingDeg) {
    final double h = headingDeg * pi / 180;
    lat += speedMs * cos(h) / 111111;
    lon += speedMs * sin(h) / (111111 * cos(lat * pi / 180));
    track.add(TrackPoint(
        tMs: tMs, lat: lat, lon: lon, speedMs: speedMs, accuracyM: 5));
    imu.add(ImuWindow(
        tMs: tMs, vertPeakG: 1.0, vertRmsG: 0.3, baroAltM: 0));
    tMs += 1000;
  }

  for (int leg = 0; leg < legs; leg++) {
    final double heading = leg.isEven ? 90.0 : 270.0;
    for (int s = 0; s < legSeconds; s++) {
      step(12, heading);
    }
    if (leg < legs - 1) {
      final double from = leg.isEven ? 90.0 : 270.0;
      final double to = leg.isEven ? 270.0 : 90.0;
      for (int s = 0; s < 8; s++) {
        step(6, (from + (to - from) * ((s + 1) / 8) + 360) % 360);
      }
    }
  }
  return WatchPayload(
    summary: SessionSummary(
        id: 'perf-${track.length}',
        sport: Sport.kite,
        startedAt: DateTime.utc(2026, 8, 1, 10),
        durationS: tMs ~/ 1000),
    track: track,
    imu: imu,
    jumpsOnDevice: const [],
  );
}

void main() {
  test('TrackAnalysis calcola heading, asse e velocità in una passata', () {
    final SynthSession s = buildKiteSession();
    final TrackAnalysis a = TrackAnalysis.of(s.payload.track);

    expect(a.headings, hasLength(s.payload.track.length));
    expect(a.travelAxisDeg, isNotNull);
    expect(a.travelAxisDeg!, closeTo(90, 10));
    expect(a.speed.maxSpeedMs, closeTo(12, 0.5));
  });

  test('traccia tutta ferma: nessun asse, mai lo zero di comodo', () {
    final SynthSession still =
        buildStationaryJitterSession(seconds: 120, jitterM: 5);
    expect(TrackAnalysis.of(still.payload.track).travelAxisDeg, isNull);
  });

  test('ImuIndex: lookup per secondo e finestra per intervallo', () {
    final SynthSession s = buildKiteSession();
    final ImuIndex index = ImuIndex(s.payload.imu);

    expect(index.isEmpty, isFalse);
    expect(index.at(s.payload.imu[10].tMs)?.tMs, s.payload.imu[10].tMs);
    expect(index.at(-1), isNull);

    final List<ImuWindow> range = index.range(10000, 14000);
    expect(range.map((ImuWindow w) => w.tMs),
        s.payload.imu
            .where((ImuWindow w) => w.tMs >= 10000 && w.tMs <= 14000)
            .map((ImuWindow w) => w.tMs));
  });

  test('il costo di analyzeSession cresce circa linearmente (N266)', () {
    // Un limite in millisecondi sarebbe un numero inventato: dipende dalla
    // macchina. Il rapporto fra due dimensioni no — con le scansioni O(M×N)
    // di prima, 10× punti (e 10× manovre) costavano ~100×.
    final WatchPayload small = _longSession(legs: 8);    // ~550 punti
    final WatchPayload big = _longSession(legs: 80);     // ~5.400 punti

    analyzeSession(small); // scalda i percorsi caldi, esclude il primo JIT
    final Stopwatch t1 = Stopwatch()..start();
    for (int i = 0; i < 5; i++) {
      analyzeSession(small);
    }
    t1.stop();
    final Stopwatch t2 = Stopwatch()..start();
    for (int i = 0; i < 5; i++) {
      analyzeSession(big);
    }
    t2.stop();

    final double ratio =
        t2.elapsedMicroseconds / max(1, t1.elapsedMicroseconds);
    expect(ratio, lessThan(25),
        reason: '10× punti non devono costare ~100×: rapporto misurato $ratio');
  });
}
```

(import aggiuntivi: `package:kite/domain/session_summary.dart`, `package:kite/domain/sport.dart`, `package:kite/domain/watch_payload.dart`.)

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
flutter test test/ui/tolerance_note_test.dart test/metrics/track_analysis_test.dart
```

Atteso: `Target of URI doesn't exist: 'package:kite/domain/measurement_profile.dart'` e `'package:kite/metrics/track_analysis.dart'`; una volta creati i file vuoti, `nessun claim di misura non verificato in lib/` fallisce elencando `lib/ui/foundation/widgets/tolerance_note.dart:22`, `:23`, `:27`, `lib/ui/foundation/widgets/hero_numeral.dart:38`, `lib/ui/screens/session/session_detail_screen.dart:1063`, `lib/ui/screens/feed/post_detail_screen.dart:431`, `lib/ui/screens/session/jump_replay_screen.dart:18`, `:457`, `:676`, `:770`.

- [ ] **Step 3: Implementazione minima**

`lib/domain/measurement_profile.dart` (nuovo):

```dart
/// Parametri **reali** con cui la misura viene raccolta, letti dal codice
/// che li impone e non dal mockup. Ogni copy di tolleranza mostrato in app
/// si deriva da qui: finché una tolleranza non è misurata su dati reali,
/// non esiste una costante da mostrare (N221).
library;

/// Frequenza dei campioni CoreMotion sul watch.
/// Fonte: `ios/KiteWatch/Sensors/MotionProvider.swift`,
/// `motionManager.deviceMotionUpdateInterval = 0.02`.
const int kImuSampleHz = 50;

/// I campioni IMU vengono aggregati in finestre da un secondo prima di
/// essere spediti all'app.
/// Fonte: `ios/KiteWatchCore/Sources/KiteWatchCore/ImuAggregator.swift`.
const int kImuWindowMs = 1000;

/// Cadenza tipica dei fix GPS di CoreLocation con
/// `kCLLocationAccuracyBestForNavigation`
/// (`ios/KiteWatch/Sensors/LocationProvider.swift`): circa 1 Hz. È una
/// cadenza osservata, non un periodo garantito — CoreLocation non ne
/// promette nessuno.
const int kGpsNominalHz = 1;

/// Tolleranza sull'altezza dei salti, in metri, **misurata** confrontando
/// le stime del motore con una verità nota. `null` finché il field test
/// (E13) non produce i residui: nessun `±` può comparire in app prima di
/// allora. Quando ci sarà, questo è l'unico posto da cui prenderlo.
const double? kJumpHeightToleranceM = null;
```

`lib/ui/foundation/widgets/tolerance_note.dart` — sostituire il blocco di copy (:15-27):

```dart
/// Copy della nota di misura, derivato dai parametri reali di campionamento
/// (`domain/measurement_profile.dart`) e non dal mockup di `ui-spec.md`.
///
/// Il testo precedente prometteva `100 Hz` (il watch campiona a 50), una
/// tolleranza di `±0.2 m · ±0.05 s · ±0.3 kt` che nessuno ha mai misurato e
/// una validazione «against WOO 3.0 over 240 jumps» che non è mai stata
/// eseguita: era copy di mockup trascritto verbatim e mostrato all'utente
/// come dato (N221). Finché il field test non produce i residui, la nota
/// dichiara *come* si misura e ammette che la tolleranza non c'è ancora.
const String kToleranceNoteHeadline =
    'MEASUREMENT NOTE — always on screen, never hidden:';
const String kToleranceNoteBody =
    'Watch GPS at about $kGpsNominalHz Hz + IMU at $kImuSampleHz Hz, '
    'aggregated into ${kImuWindowMs ~/ 1000} s windows. Heights, airtimes '
    'and speeds are estimates from these samples: tolerance is not '
    'published yet — it will be measured against reference sessions before '
    'it appears here.';

/// Variante inline (ui-spec §2: "no box, just note-style mono text").
const String kToleranceNoteInline =
    'Watch GPS ~$kGpsNominalHz Hz + IMU $kImuSampleHz Hz. '
    'Tolerance not yet measured.';

/// Nota sotto l'arco di altitudine del jump replay. L'arco è una parabola
/// stilizzata costruita dai valori del salto (altezza e airtime), non una
/// traiettoria ricostruita, e l'area ombreggiata è decorazione: chiamarla
/// "banda di tolleranza ±0.2 m" attribuiva alla figura una precisione che
/// non ha (N221).
const String kJumpArcNote =
    'Arc drawn from the height and airtime measured by the watch, not a '
    'reconstructed trajectory. Tolerance not yet measured.';
```

(aggiungere `import '../../../domain/measurement_profile.dart';`.)

`lib/ui/screens/session/session_detail_screen.dart:1063`:

```dart
                      MonoLabel('Height m', color: colors.textMuted),
```

`lib/ui/screens/session/jump_replay_screen.dart`:

- :18-19 → `/// - 900–1100ms: apex dot/callout settle; the shaded area under the arc`
  `///   fades in behind it at 24% opacity.`
- :453-460 → 

```dart
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                  child: Text(
                    kJumpArcNote,
                    style: KiteText.note(color: colors.textTertiary),
                  ),
                ),
```

- :674-684 → `'METRES',`
- :770 → `/// markers, APEX callout, shaded area under the arc).`
- :910-911 → `// Shaded area under the drawn arc down to baseline at 24%` / `// opacity (ui-spec §1.7) — decoration, not an error band.`

`lib/ui/screens/feed/post_detail_screen.dart:431` → `'METRES',`.

`lib/ui/foundation/widgets/hero_numeral.dart:38` → `/// Caption below the numeral (e.g. `'HEIGHT M'`), rendered as a`.

`lib/metrics/track_analysis.dart` (nuovo):

```dart
import 'dart:math';

import '../domain/track_point.dart';
import 'geo.dart';
import 'speed_stats.dart';
import 'thresholds.dart';

/// Tutto ciò che si ricava dalla sola traccia, calcolato una volta sola e
/// passato ai detector.
///
/// Prima gli heading punto-punto (una `bearingDeg` trigonometrica per
/// punto) venivano ricalcolati quattro volte per ogni `analyzeSession` —
/// dentro `detectManeuvers`, dentro `estimateTravelAxisDeg` chiamata da
/// essa, di nuovo in `detectIssues` e ancora nella statistica di bolina — e
/// `computeSpeedStats` due volte (N266).
class TrackAnalysis {
  const TrackAnalysis._({
    required this.track,
    required this.headings,
    required this.travelAxisDeg,
    required this.speed,
  });

  final List<TrackPoint> track;

  /// Heading punto-a-punto: `headings[i]` = bearing da `i-1` a `i`
  /// (`headings[0]` replica `headings[1]`, come prima).
  final List<double> headings;

  /// Asse dominante di navigazione in [0, 180), col metodo dell'angolo
  /// doppio. `null` quando nessun punto supera [kMovingSpeedMs]: prima in
  /// quel caso si restituiva `0`, indistinguibile da un asse nord-sud reale.
  final double? travelAxisDeg;

  final SpeedStats speed;

  factory TrackAnalysis.of(List<TrackPoint> track) {
    final List<double> headings = List<double>.filled(track.length, 0);
    var s = 0.0;
    var c = 0.0;
    var moving = 0;
    for (var i = 1; i < track.length; i++) {
      final double h = bearingDeg(
          track[i - 1].lat, track[i - 1].lon, track[i].lat, track[i].lon);
      headings[i] = h;
      if (track[i].speedMs < kMovingSpeedMs) continue;
      final double r = h * pi / 180;
      s += sin(2 * r);
      c += cos(2 * r);
      moving++;
    }
    if (headings.length > 1) headings[0] = headings[1];
    return TrackAnalysis._(
      track: track,
      headings: headings,
      travelAxisDeg: moving == 0 || (s == 0 && c == 0)
          ? null
          : ((atan2(s, c) / 2) * 180 / pi + 360) % 180,
      speed: computeSpeedStats(track),
    );
  }
}
```

`lib/metrics/imu_index.dart` (nuovo):

```dart
import '../domain/imu_window.dart';

/// Indice delle finestre IMU: lookup per secondo in O(1) e finestra per
/// intervallo in O(log n + k).
///
/// Prima ogni salto (`refineJumps`) e ogni manovra (`detectIssues`)
/// filtravano l'intera lista: con 22 salti e 119 manovre su 10.800 finestre
/// erano milioni di confronti evitabili a ogni sessione ricevuta (N266).
class ImuIndex {
  ImuIndex(List<ImuWindow> windows)
      : _sorted = (List<ImuWindow>.of(windows)
          ..sort((a, b) => a.tMs.compareTo(b.tMs))),
        _bySecond = {for (final ImuWindow w in windows) w.tMs ~/ 1000: w};

  final List<ImuWindow> _sorted;
  final Map<int, ImuWindow> _bySecond;

  bool get isEmpty => _sorted.isEmpty;

  /// Finestra del secondo che contiene [tMs], o `null` se quel secondo non
  /// è stato misurato.
  ImuWindow? at(int tMs) => tMs < 0 ? null : _bySecond[tMs ~/ 1000];

  /// Finestre con `tMs` in `[fromMs, toMs]`, estremi inclusi.
  List<ImuWindow> range(int fromMs, int toMs) {
    if (toMs < fromMs) return const [];
    final int start = _lowerBound(fromMs);
    final List<ImuWindow> out = <ImuWindow>[];
    for (var i = start; i < _sorted.length && _sorted[i].tMs <= toMs; i++) {
      out.add(_sorted[i]);
    }
    return out;
  }

  int _lowerBound(int tMs) {
    var lo = 0;
    var hi = _sorted.length;
    while (lo < hi) {
      final int mid = (lo + hi) >> 1;
      if (_sorted[mid].tMs < tMs) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }
}
```

`lib/metrics/maneuver_detector.dart` — `_headings` e `estimateTravelAxisDeg` restano (li usano ancora i test e `resolveSessionWind` come fallback), ma `detectManeuvers` accetta l'analisi già fatta:

```dart
List<Maneuver> detectManeuvers(
  List<TrackPoint> track, {
  SessionWind? wind,
  TrackAnalysis? analysis,
}) {
  if (track.length < 12) return const [];
  final List<double> hs = analysis?.headings ?? _headings(track);
  ...
```

`lib/metrics/upwind.dart` — stessa cosa, più la maschera al posto di `excludeRanges.any` per punto:

```dart
UpwindStats computeUpwindStats({
  required List<TrackPoint> track,
  required SessionWind wind,
  List<(int, int)> excludeRanges = const [],
  TrackAnalysis? analysis,
}) {
  final List<double> hs = analysis?.headings ?? _headings(track);
  // Una maschera booleana costruita una volta, invece di scorrere tutte le
  // finestre di manovra per ogni punto (O(N×M) → O(N + M log M), N266).
  final List<bool> excluded = List<bool>.filled(track.length, false);
  if (excludeRanges.isNotEmpty) {
    final List<(int, int)> ranges = List<(int, int)>.of(excludeRanges)
      ..sort((a, b) => a.$1.compareTo(b.$1));
    var r = 0;
    for (var i = 0; i < track.length; i++) {
      final int t = track[i].tMs;
      while (r < ranges.length && ranges[r].$2 < t) {
        r++;
      }
      if (r < ranges.length && t >= ranges[r].$1) excluded[i] = true;
    }
  }
  ...
    final bool qualifies = !excluded[i] && ...
```

`lib/metrics/jump_refiner.dart` — le finestre di ogni salto vengono dall'indice:

```dart
List<Jump> refineJumps({
  required List<Jump> onDevice,
  required List<ImuWindow> imu,
  ImuIndex? imuIndex,
}) {
  final valid = onDevice.where((j) => j.airtimeMs >= kJumpMinAirtimeMs);
  final ImuIndex index = imuIndex ?? ImuIndex(imu);
  if (index.isEmpty) return valid.toList();

  return valid.map((j) {
    final List<ImuWindow> windows = index.range(
      j.tTakeoffMs - kJumpPreTakeoffMs,
      j.tTakeoffMs + j.airtimeMs + kJumpPostLandingMs,
    );
    ...
```

`lib/metrics/foil_metrics.dart` — la mappa per secondo diventa l'indice condiviso:

```dart
FoilMetrics? computeFoilMetrics({
  required List<TrackPoint> track,
  required List<ImuWindow> imu,
  ImuIndex? imuIndex,
}) {
  if (track.length < 2 || imu.isEmpty) return null;
  final ImuIndex index = imuIndex ?? ImuIndex(imu);
  ...
    final ImuWindow? w = index.at(p.tMs);
```

`lib/metrics/error_detector.dart` — niente più `estimateTravelAxisDeg` né `computeSpeedStats` qui (l'asse arriva dal vento, le velocità da `TrackAnalysis`), e le finestre di manovra dall'indice:

```dart
List<RidingIssue> detectIssues({
  required Sport sport,
  required List<Jump> jumps,
  required List<Maneuver> maneuvers,
  required List<TrackPoint> track,
  required List<ImuWindow> imu,
  required SessionWind? wind,
  UpwindStats? upwind,
  TrackAnalysis? analysis,
  ImuIndex? imuIndex,
}) {
  final issues = <RidingIssue>[];
  final ImuIndex index = imuIndex ?? ImuIndex(imu);
  ...
  if (sport == Sport.wing) {
    for (final m in maneuvers) {
      final List<ImuWindow> windows = index.range(m.tStartMs, m.tEndMs);
      ...
```

`lib/metrics/metrics_engine.dart` — una `TrackAnalysis` e un `ImuIndex` per sessione, passati a tutti:

```dart
({SessionMetrics metrics, List<TrackPoint> cleanedTrack}) analyzeSession(
  WatchPayload payload, {
  double? forecastWindFromDeg,
}) {
  final List<TrackPoint> track = cleanTrack(payload.track);
  // Una sola passata per heading, asse e statistiche di velocità; un solo
  // indice per le finestre IMU (N266).
  final TrackAnalysis analysis = TrackAnalysis.of(track);
  final ImuIndex imuIndex = ImuIndex(payload.imu);
  final SessionWind? wind = resolveSessionWind(
    track: track,
    forecastFromDeg: forecastWindFromDeg,
    travelAxisDeg: analysis.travelAxisDeg,
  );
  final jumps = refineJumps(
      onDevice: payload.jumpsOnDevice, imu: payload.imu, imuIndex: imuIndex);
  final List<Maneuver> maneuvers =
      detectManeuvers(track, wind: wind, analysis: analysis);
  final UpwindStats? upwind = wind == null
      ? null
      : computeUpwindStats(
          track: track,
          wind: wind,
          analysis: analysis,
          excludeRanges: [
            for (final Maneuver m in maneuvers) (m.tStartMs, m.tEndMs),
          ],
        );
  final metrics = SessionMetrics(
    speed: analysis.speed,
    jumps: jumps,
    maneuvers: maneuvers,
    foil: payload.summary.sport == Sport.wing
        ? computeFoilMetrics(
            track: track, imu: payload.imu, imuIndex: imuIndex)
        : null,
    issues: detectIssues(
      sport: payload.summary.sport,
      jumps: jumps,
      maneuvers: maneuvers,
      track: track,
      imu: payload.imu,
      wind: wind,
      upwind: upwind,
      analysis: analysis,
      imuIndex: imuIndex,
    ),
    wind: wind,
    upwind: upwind != null && upwind.pointCount > 0 ? upwind : null,
  );
  return (metrics: metrics, cleanedTrack: track);
}
```

e in `relabelWithWind`, che parte dalla sola traccia persistita:

```dart
  final TrackAnalysis analysis = TrackAnalysis.of(cleanedTrack);
  final List<Maneuver> maneuvers =
      detectManeuvers(cleanedTrack, wind: wind, analysis: analysis);
  final UpwindStats upwind = computeUpwindStats(
    track: cleanedTrack,
    wind: wind,
    analysis: analysis,
    excludeRanges: [
      for (final Maneuver m in maneuvers) (m.tStartMs, m.tEndMs),
    ],
  );
```

(`resolveSessionWind` in `SessionEnricher._relabelWithWind` può passare `travelAxisDeg: TrackAnalysis.of(track).travelAxisDeg`, ma non è necessario: lì l'analisi si fa comunque una volta sola dentro `relabelWithWind`.)

- [ ] **Step 4: Esegui e verifica che passi**

```bash
flutter test
flutter analyze
```

Atteso: suite verde. Verifica manuale del claim rimosso:

```bash
grep -rn "±0.2\|100 Hz\|100Hz\|WOO" lib/ || echo "nessun claim inventato"
```

Atteso: `nessun claim inventato`.

- [ ] **Step 5: Commit**

```bash
git add lib/domain/measurement_profile.dart lib/metrics/track_analysis.dart lib/metrics/imu_index.dart lib/ui/foundation/widgets/tolerance_note.dart lib/ui/foundation/widgets/hero_numeral.dart lib/ui/screens/session/session_detail_screen.dart lib/ui/screens/session/jump_replay_screen.dart lib/ui/screens/feed/post_detail_screen.dart lib/metrics/maneuver_detector.dart lib/metrics/upwind.dart lib/metrics/error_detector.dart lib/metrics/jump_refiner.dart lib/metrics/foil_metrics.dart lib/metrics/metrics_engine.dart test/ui/tolerance_note_test.dart test/metrics/track_analysis_test.dart test/metrics/metrics_engine_test.dart
git commit -m "fix(metrics): nota di tolleranza derivata dai parametri reali e motore in una passata (N221, N266)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```
