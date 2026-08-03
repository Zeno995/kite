# Fase 1a — Flutter Core (dominio, motore metriche, persistenza, bridge) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fondamenta dell'app Flutter: modelli di dominio, motore metriche kite/wing testato su fixture sintetiche, DB locale Drift, pipeline di ingest dal watch (contratto method channel con fake).

**Architecture:** Tre strati puri e testabili in isolamento: `domain` (modelli + JSON schema v1 del payload watch), `metrics` (funzioni pure Dart, zero dipendenze Flutter), `data` (Drift offline-first). Il bridge watch è solo un contratto (`WatchSync` + fake): l'implementazione Swift arriva nel piano 1b. Niente UI in questo piano (attende il design), niente BE (fase 2).

**Tech Stack:** Flutter 3.41.7 / Dart 3.11.5 (installati), flutter_riverpod, drift + drift_dev + build_runner, sqlite3_flutter_libs, path_provider, uuid.

## Global Constraints

- Spec di riferimento: `docs/superpowers/specs/2026-08-03-kite-app-design.md`.
- Il progetto Flutter vive alla **root del repo** (`/Users/enzocorsiero/Projects/Personal/kite`), project name `kite`, org `com.enzocorsiero`, piattaforme `ios,android`.
- Payload watch: JSON con `schemaVersion` = **1**. Versioni maggiori → `UnsupportedSchemaError`.
- Tutte le soglie di calibrazione vivono in `lib/metrics/thresholds.dart` — mai numeri magici nei moduli.
- I moduli `lib/domain/` e `lib/metrics/` sono **Dart puro**: vietato importare `package:flutter`.
- Limite noto e accettato (documentato nel codice): la direzione del vento è stimata dall'asse di navigazione a meno di 180° → l'etichetta tack/gybe può risultare invertita; correzione manuale prevista in UI futura.
- TDD: ogni task scrive prima il test, lo vede fallire, implementa, lo vede passare, committa.
- Ogni commit termina con: `Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>`.
- Comando test: `flutter test` (deve restare verde a fine di ogni task).

---

### Task 1: Scaffold progetto Flutter

**Files:**
- Create: intero scaffold via `flutter create` (root repo)
- Modify: `pubspec.yaml` (dipendenze), `lib/main.dart` (app minima), `test/widget_test.dart` → sostituito da `test/smoke_test.dart`

**Interfaces:**
- Consumes: —
- Produces: progetto compilabile; `flutter test` verde; dipendenze disponibili per tutti i task successivi.

- [ ] **Step 1: Scaffold e dipendenze**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter create . --project-name kite --org com.enzocorsiero --platforms ios,android
flutter pub add flutter_riverpod drift path_provider sqlite3_flutter_libs uuid
flutter pub add --dev drift_dev build_runner
```

- [ ] **Step 2: App minima**

Sostituire integralmente `lib/main.dart` con:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

void main() {
  runApp(const ProviderScope(child: KiteApp()));
}

class KiteApp extends StatelessWidget {
  const KiteApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Kite',
      theme: ThemeData(colorSchemeSeed: Colors.teal, brightness: Brightness.light),
      darkTheme: ThemeData(colorSchemeSeed: Colors.teal, brightness: Brightness.dark),
      home: const Scaffold(body: Center(child: Text('Kite'))),
    );
  }
}
```

- [ ] **Step 3: Smoke test**

Eliminare `test/widget_test.dart`. Creare `test/smoke_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/main.dart';

void main() {
  testWidgets('app parte e mostra il titolo', (tester) async {
    await tester.pumpWidget(const KiteApp());
    expect(find.text('Kite'), findsOneWidget);
  });
}
```

Nota: si pompa `KiteApp` direttamente (senza `ProviderScope`) perché l'app minima non legge provider; quando serviranno, il test aggiungerà lo scope.

- [ ] **Step 4: Verifica**

Run: `flutter test`
Expected: PASS (1 test)

- [ ] **Step 5: Commit**

```bash
git add -A
git commit -m "feat: scaffold progetto Flutter con riverpod e drift

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 2: Modelli di dominio + WatchPayload JSON v1

**Files:**
- Create: `lib/domain/sport.dart`, `lib/domain/track_point.dart`, `lib/domain/imu_window.dart`, `lib/domain/jump.dart`, `lib/domain/maneuver.dart`, `lib/domain/session_summary.dart`, `lib/domain/watch_payload.dart`
- Test: `test/domain/watch_payload_test.dart`

**Interfaces:**
- Consumes: —
- Produces (usate da tutti i task successivi):
  - `enum Sport { kite, wing }`
  - `TrackPoint({required int tMs, required double lat, required double lon, required double speedMs, double? accuracyM, double? baroAltM})` + `copyWith({double? speedMs})` + JSON
  - `ImuWindow({required int tMs, required double vertPeakG, required double vertRmsG, required double baroAltM})` + JSON
  - `Jump({required int tTakeoffMs, required int airtimeMs, required double heightM, required double landingPeakG})` + JSON
  - `enum ManeuverKind { tack, gybe }`; `Maneuver({required int tStartMs, required int tEndMs, required ManeuverKind kind, required bool success, required double entrySpeedMs, required double exitSpeedMs})` + JSON
  - `SessionSummary({required String id, required Sport sport, required DateTime startedAt, required int durationS})` + JSON
  - `WatchPayload({required SessionSummary summary, required List<TrackPoint> track, required List<ImuWindow> imu, required List<Jump> jumpsOnDevice})`, `WatchPayload.fromJson(Map<String, dynamic>)`, `toJson()`, `static const supportedSchemaVersion = 1`, `class UnsupportedSchemaError implements Exception`

- [ ] **Step 1: Test round-trip e versioning**

Creare `test/domain/watch_payload_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/jump.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/domain/watch_payload.dart';

Map<String, dynamic> _validJson() => {
      'schemaVersion': 1,
      'summary': {
        'id': 'abc-123',
        'sport': 'kite',
        'startedAt': '2026-08-01T10:30:00.000Z',
        'durationS': 3600,
      },
      'track': [
        {'tMs': 0, 'lat': 43.0, 'lon': 10.0, 'speedMs': 8.5, 'accuracyM': 5.0, 'baroAltM': 0.0},
        {'tMs': 1000, 'lat': 43.0001, 'lon': 10.0, 'speedMs': 9.0, 'accuracyM': null, 'baroAltM': 0.1},
      ],
      'imu': [
        {'tMs': 0, 'vertPeakG': 1.1, 'vertRmsG': 0.3, 'baroAltM': 0.0},
      ],
      'jumpsOnDevice': [
        {'tTakeoffMs': 500, 'airtimeMs': 800, 'heightM': 2.5, 'landingPeakG': 3.2},
      ],
    };

void main() {
  test('fromJson/toJson round-trip conserva tutti i campi', () {
    final p = WatchPayload.fromJson(_validJson());
    expect(p.summary.id, 'abc-123');
    expect(p.summary.sport, Sport.kite);
    expect(p.summary.durationS, 3600);
    expect(p.track, hasLength(2));
    expect(p.track[1].accuracyM, isNull);
    expect(p.imu.single.vertRmsG, 0.3);
    expect(p.jumpsOnDevice.single.heightM, 2.5);

    final back = WatchPayload.fromJson(p.toJson());
    expect(back.toJson(), p.toJson());
  });

  test('schemaVersion maggiore di quella supportata lancia UnsupportedSchemaError', () {
    final j = _validJson()..['schemaVersion'] = 2;
    expect(() => WatchPayload.fromJson(j), throwsA(isA<UnsupportedSchemaError>()));
  });

  test('sport wing viene parsato', () {
    final j = _validJson();
    (j['summary'] as Map<String, dynamic>)['sport'] = 'wing';
    expect(WatchPayload.fromJson(j).summary.sport, Sport.wing);
  });

  test('Jump round-trip', () {
    const jump = Jump(tTakeoffMs: 1, airtimeMs: 2, heightM: 3.0, landingPeakG: 4.0);
    expect(Jump.fromJson(jump.toJson()).toJson(), jump.toJson());
  });
}
```

- [ ] **Step 2: Verifica fallimento**

Run: `flutter test test/domain/watch_payload_test.dart`
Expected: FAIL (file domain inesistenti)

- [ ] **Step 3: Implementazione**

`lib/domain/sport.dart`:

```dart
enum Sport {
  kite,
  wing;

  static Sport fromName(String name) => Sport.values.byName(name);
}
```

`lib/domain/track_point.dart`:

```dart
class TrackPoint {
  final int tMs;
  final double lat;
  final double lon;
  final double speedMs;
  final double? accuracyM;
  final double? baroAltM;

  const TrackPoint({
    required this.tMs,
    required this.lat,
    required this.lon,
    required this.speedMs,
    this.accuracyM,
    this.baroAltM,
  });

  TrackPoint copyWith({double? speedMs}) => TrackPoint(
        tMs: tMs,
        lat: lat,
        lon: lon,
        speedMs: speedMs ?? this.speedMs,
        accuracyM: accuracyM,
        baroAltM: baroAltM,
      );

  Map<String, dynamic> toJson() => {
        'tMs': tMs,
        'lat': lat,
        'lon': lon,
        'speedMs': speedMs,
        'accuracyM': accuracyM,
        'baroAltM': baroAltM,
      };

  factory TrackPoint.fromJson(Map<String, dynamic> j) => TrackPoint(
        tMs: j['tMs'] as int,
        lat: (j['lat'] as num).toDouble(),
        lon: (j['lon'] as num).toDouble(),
        speedMs: (j['speedMs'] as num).toDouble(),
        accuracyM: (j['accuracyM'] as num?)?.toDouble(),
        baroAltM: (j['baroAltM'] as num?)?.toDouble(),
      );
}
```

`lib/domain/imu_window.dart`:

```dart
class ImuWindow {
  final int tMs;
  final double vertPeakG;
  final double vertRmsG;
  final double baroAltM;

  const ImuWindow({
    required this.tMs,
    required this.vertPeakG,
    required this.vertRmsG,
    required this.baroAltM,
  });

  Map<String, dynamic> toJson() => {
        'tMs': tMs,
        'vertPeakG': vertPeakG,
        'vertRmsG': vertRmsG,
        'baroAltM': baroAltM,
      };

  factory ImuWindow.fromJson(Map<String, dynamic> j) => ImuWindow(
        tMs: j['tMs'] as int,
        vertPeakG: (j['vertPeakG'] as num).toDouble(),
        vertRmsG: (j['vertRmsG'] as num).toDouble(),
        baroAltM: (j['baroAltM'] as num).toDouble(),
      );
}
```

`lib/domain/jump.dart`:

```dart
class Jump {
  final int tTakeoffMs;
  final int airtimeMs;
  final double heightM;
  final double landingPeakG;

  const Jump({
    required this.tTakeoffMs,
    required this.airtimeMs,
    required this.heightM,
    required this.landingPeakG,
  });

  Map<String, dynamic> toJson() => {
        'tTakeoffMs': tTakeoffMs,
        'airtimeMs': airtimeMs,
        'heightM': heightM,
        'landingPeakG': landingPeakG,
      };

  factory Jump.fromJson(Map<String, dynamic> j) => Jump(
        tTakeoffMs: j['tTakeoffMs'] as int,
        airtimeMs: j['airtimeMs'] as int,
        heightM: (j['heightM'] as num).toDouble(),
        landingPeakG: (j['landingPeakG'] as num).toDouble(),
      );
}
```

`lib/domain/maneuver.dart`:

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
  final bool success;
  final double entrySpeedMs;
  final double exitSpeedMs;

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
        success: j['success'] as bool,
        entrySpeedMs: (j['entrySpeedMs'] as num).toDouble(),
        exitSpeedMs: (j['exitSpeedMs'] as num).toDouble(),
      );
}
```

`lib/domain/session_summary.dart`:

```dart
import 'sport.dart';

class SessionSummary {
  final String id;
  final Sport sport;
  final DateTime startedAt;
  final int durationS;

  const SessionSummary({
    required this.id,
    required this.sport,
    required this.startedAt,
    required this.durationS,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'sport': sport.name,
        'startedAt': startedAt.toIso8601String(),
        'durationS': durationS,
      };

  factory SessionSummary.fromJson(Map<String, dynamic> j) => SessionSummary(
        id: j['id'] as String,
        sport: Sport.fromName(j['sport'] as String),
        startedAt: DateTime.parse(j['startedAt'] as String),
        durationS: j['durationS'] as int,
      );
}
```

`lib/domain/watch_payload.dart`:

```dart
import 'imu_window.dart';
import 'jump.dart';
import 'session_summary.dart';
import 'track_point.dart';

class UnsupportedSchemaError implements Exception {
  final int found;
  const UnsupportedSchemaError(this.found);

  @override
  String toString() =>
      'UnsupportedSchemaError: schemaVersion $found > ${WatchPayload.supportedSchemaVersion}';
}

class WatchPayload {
  static const int supportedSchemaVersion = 1;

  final SessionSummary summary;
  final List<TrackPoint> track;
  final List<ImuWindow> imu;
  final List<Jump> jumpsOnDevice;

  const WatchPayload({
    required this.summary,
    required this.track,
    required this.imu,
    required this.jumpsOnDevice,
  });

  Map<String, dynamic> toJson() => {
        'schemaVersion': supportedSchemaVersion,
        'summary': summary.toJson(),
        'track': track.map((p) => p.toJson()).toList(),
        'imu': imu.map((w) => w.toJson()).toList(),
        'jumpsOnDevice': jumpsOnDevice.map((j) => j.toJson()).toList(),
      };

  factory WatchPayload.fromJson(Map<String, dynamic> j) {
    final version = j['schemaVersion'] as int;
    if (version > supportedSchemaVersion) throw UnsupportedSchemaError(version);
    return WatchPayload(
      summary: SessionSummary.fromJson((j['summary'] as Map).cast<String, dynamic>()),
      track: (j['track'] as List)
          .map((e) => TrackPoint.fromJson((e as Map).cast<String, dynamic>()))
          .toList(),
      imu: (j['imu'] as List)
          .map((e) => ImuWindow.fromJson((e as Map).cast<String, dynamic>()))
          .toList(),
      jumpsOnDevice: (j['jumpsOnDevice'] as List)
          .map((e) => Jump.fromJson((e as Map).cast<String, dynamic>()))
          .toList(),
    );
  }
}
```

- [ ] **Step 4: Verifica**

Run: `flutter test test/domain/watch_payload_test.dart`
Expected: PASS (4 test)

- [ ] **Step 5: Commit**

```bash
git add lib/domain test/domain
git commit -m "feat: modelli dominio e payload watch schema v1

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 3: Utility geo (haversine, bearing, differenza angolare)

**Files:**
- Create: `lib/metrics/geo.dart`
- Test: `test/metrics/geo_test.dart`

**Interfaces:**
- Consumes: —
- Produces: `double haversineM(double lat1, double lon1, double lat2, double lon2)`, `double bearingDeg(double lat1, double lon1, double lat2, double lon2)`, `double angleDiffDeg(double a, double b)` (valore assoluto in [0, 180])

- [ ] **Step 1: Test**

Creare `test/metrics/geo_test.dart`:

```dart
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
```

- [ ] **Step 2: Verifica fallimento**

Run: `flutter test test/metrics/geo_test.dart`
Expected: FAIL (geo.dart inesistente)

- [ ] **Step 3: Implementazione**

`lib/metrics/geo.dart`:

```dart
import 'dart:math';

const double _earthRadiusM = 6371000;

double _rad(double deg) => deg * pi / 180;

double haversineM(double lat1, double lon1, double lat2, double lon2) {
  final dLat = _rad(lat2 - lat1);
  final dLon = _rad(lon2 - lon1);
  final a = pow(sin(dLat / 2), 2) +
      cos(_rad(lat1)) * cos(_rad(lat2)) * pow(sin(dLon / 2), 2);
  return _earthRadiusM * 2 * atan2(sqrt(a), sqrt(1 - a));
}

double bearingDeg(double lat1, double lon1, double lat2, double lon2) {
  final y = sin(_rad(lon2 - lon1)) * cos(_rad(lat2));
  final x = cos(_rad(lat1)) * sin(_rad(lat2)) -
      sin(_rad(lat1)) * cos(_rad(lat2)) * cos(_rad(lon2 - lon1));
  return (atan2(y, x) * 180 / pi + 360) % 360;
}

/// Differenza angolare assoluta minima tra due heading, in [0, 180].
double angleDiffDeg(double a, double b) {
  final d = (b - a + 540) % 360 - 180;
  return d.abs();
}
```

- [ ] **Step 4: Verifica**

Run: `flutter test test/metrics/geo_test.dart`
Expected: PASS (4 test)

- [ ] **Step 5: Commit**

```bash
git add lib/metrics/geo.dart test/metrics/geo_test.dart
git commit -m "feat: utility geografiche haversine/bearing/angle-diff

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 4: Soglie di calibrazione + pulizia traccia

**Files:**
- Create: `lib/metrics/thresholds.dart`, `lib/metrics/clean_track.dart`
- Test: `test/metrics/clean_track_test.dart`

**Interfaces:**
- Consumes: `TrackPoint` (Task 2)
- Produces: `List<TrackPoint> cleanTrack(List<TrackPoint> raw)` e tutte le costanti di `thresholds.dart` elencate sotto (usate dai task 5-10)

- [ ] **Step 1: Test**

Creare `test/metrics/clean_track_test.dart`:

```dart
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
```

- [ ] **Step 2: Verifica fallimento**

Run: `flutter test test/metrics/clean_track_test.dart`
Expected: FAIL

- [ ] **Step 3: Implementazione**

`lib/metrics/thresholds.dart`:

```dart
/// Costanti di calibrazione del motore metriche.
/// Valori iniziali euristici: da tarare con il golden dataset di sessioni
/// reali (Watch Ultra) previsto dalla spec §6.
library;

/// Velocità oltre cui un punto GPS è considerato spurio (~78 nodi).
const double kMaxPlausibleSpeedMs = 40;

/// Accuratezza orizzontale GPS oltre cui il punto è scartato.
const double kMaxGpsAccuracyM = 20;

/// Sotto questa velocità il rider è considerato fermo.
const double kMovingSpeedMs = 1.5;

/// Airtime minimo perché un candidato salto sia valido.
const int kJumpMinAirtimeMs = 300;

/// Picco G all'atterraggio oltre cui l'atterraggio è "duro".
const double kHardLandingG = 4.0;

/// Velocità minima perché il wing sia considerato in volo sul foil.
const double kFoilMinSpeedMs = 3.0;

/// RMS verticale massimo compatibile col volo sul foil (acqua non toccata).
const double kFoilMaxRmsG = 0.15;

/// RMS verticale minimo che segnala pumping attivo.
const double kPumpMinRmsG = 0.25;

/// Variazione di heading che identifica una manovra (virata/strambata).
const double kManeuverHeadingDeg = 60;

/// Finestra temporale massima di una manovra.
const int kManeuverWindowMs = 15000;

/// Rapporto velocità uscita/ingresso perché la manovra sia "riuscita".
const double kManeuverSuccessSpeedRatio = 0.5;

/// Perdita di quota barometrica in manovra che segnala un touch-down (wing).
const double kTurnTouchdownDropM = 0.5;

/// VMG di bolina sotto questa frazione della velocità media = bolina inefficiente.
const double kLowVmgRatio = 0.4;

/// Peso della quota barometrica nella fusione altezza salto (il resto va
/// alla stima on-device del watch).
const double kJumpBaroWeight = 0.7;
```

`lib/metrics/clean_track.dart`:

```dart
import '../domain/track_point.dart';
import 'thresholds.dart';

/// Pulisce la traccia GPS: scarta punti inaccurati o impossibili, poi
/// appiattisce gli spike isolati di velocità con un filtro mediano (finestra 3).
List<TrackPoint> cleanTrack(List<TrackPoint> raw) {
  final filtered = raw
      .where((p) =>
          (p.accuracyM == null || p.accuracyM! <= kMaxGpsAccuracyM) &&
          p.speedMs >= 0 &&
          p.speedMs <= kMaxPlausibleSpeedMs)
      .toList();
  if (filtered.length < 3) return filtered;

  final out = <TrackPoint>[filtered.first];
  for (var i = 1; i < filtered.length - 1; i++) {
    final w = [
      filtered[i - 1].speedMs,
      filtered[i].speedMs,
      filtered[i + 1].speedMs,
    ]..sort();
    out.add(filtered[i].copyWith(speedMs: w[1]));
  }
  out.add(filtered.last);
  return out;
}
```

- [ ] **Step 4: Verifica**

Run: `flutter test test/metrics/clean_track_test.dart`
Expected: PASS (5 test)

- [ ] **Step 5: Commit**

```bash
git add lib/metrics/thresholds.dart lib/metrics/clean_track.dart test/metrics/clean_track_test.dart
git commit -m "feat: soglie calibrazione e pulizia traccia GPS

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 5: Statistiche velocità/distanza

**Files:**
- Create: `lib/metrics/speed_stats.dart`
- Test: `test/metrics/speed_stats_test.dart`

**Interfaces:**
- Consumes: `TrackPoint` (Task 2), `haversineM` (Task 3), `kMovingSpeedMs` (Task 4)
- Produces: `class SpeedStats { final double maxSpeedMs; final double avgMovingSpeedMs; final double distanceM; final int movingTimeS; }` con `toJson`/`fromJson`, e `SpeedStats computeSpeedStats(List<TrackPoint> track)`

- [ ] **Step 1: Test**

Creare `test/metrics/speed_stats_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/metrics/speed_stats.dart';

void main() {
  test('traccia vuota → tutto zero', () {
    final s = computeSpeedStats([]);
    expect(s.maxSpeedMs, 0);
    expect(s.avgMovingSpeedMs, 0);
    expect(s.distanceM, 0);
    expect(s.movingTimeS, 0);
  });

  test('max, media in movimento, distanza e tempo su traccia nota', () {
    // 3 punti a 1s di distanza, spostamento 0.001° lat ≈ 111.2 m ciascuno.
    // Il punto fermo (0.5 m/s) non conta per media e tempo in movimento.
    final track = [
      const TrackPoint(tMs: 0, lat: 43.000, lon: 10.0, speedMs: 10),
      const TrackPoint(tMs: 1000, lat: 43.001, lon: 10.0, speedMs: 14),
      const TrackPoint(tMs: 2000, lat: 43.002, lon: 10.0, speedMs: 0.5),
    ];
    final s = computeSpeedStats(track);
    expect(s.maxSpeedMs, 14);
    expect(s.avgMovingSpeedMs, closeTo(12, 0.001)); // (10+14)/2
    expect(s.distanceM, closeTo(222.4, 2));
    expect(s.movingTimeS, 1); // solo il secondo 0→1000 termina su punto in movimento
  });

  test('round-trip JSON', () {
    const s = SpeedStats(maxSpeedMs: 1, avgMovingSpeedMs: 2, distanceM: 3, movingTimeS: 4);
    expect(SpeedStats.fromJson(s.toJson()).toJson(), s.toJson());
  });
}
```

- [ ] **Step 2: Verifica fallimento**

Run: `flutter test test/metrics/speed_stats_test.dart`
Expected: FAIL

- [ ] **Step 3: Implementazione**

`lib/metrics/speed_stats.dart`:

```dart
import '../domain/track_point.dart';
import 'geo.dart';
import 'thresholds.dart';

class SpeedStats {
  final double maxSpeedMs;
  final double avgMovingSpeedMs;
  final double distanceM;
  final int movingTimeS;

  const SpeedStats({
    required this.maxSpeedMs,
    required this.avgMovingSpeedMs,
    required this.distanceM,
    required this.movingTimeS,
  });

  Map<String, dynamic> toJson() => {
        'maxSpeedMs': maxSpeedMs,
        'avgMovingSpeedMs': avgMovingSpeedMs,
        'distanceM': distanceM,
        'movingTimeS': movingTimeS,
      };

  factory SpeedStats.fromJson(Map<String, dynamic> j) => SpeedStats(
        maxSpeedMs: (j['maxSpeedMs'] as num).toDouble(),
        avgMovingSpeedMs: (j['avgMovingSpeedMs'] as num).toDouble(),
        distanceM: (j['distanceM'] as num).toDouble(),
        movingTimeS: j['movingTimeS'] as int,
      );
}

SpeedStats computeSpeedStats(List<TrackPoint> track) {
  if (track.isEmpty) {
    return const SpeedStats(
        maxSpeedMs: 0, avgMovingSpeedMs: 0, distanceM: 0, movingTimeS: 0);
  }
  var maxS = 0.0;
  var distance = 0.0;
  var movingMs = 0;
  var movingSpeedSum = 0.0;
  var movingCount = 0;
  for (var i = 0; i < track.length; i++) {
    final p = track[i];
    if (p.speedMs > maxS) maxS = p.speedMs;
    if (i > 0) {
      final prev = track[i - 1];
      distance += haversineM(prev.lat, prev.lon, p.lat, p.lon);
      if (p.speedMs >= kMovingSpeedMs) movingMs += p.tMs - prev.tMs;
    }
    if (p.speedMs >= kMovingSpeedMs) {
      movingSpeedSum += p.speedMs;
      movingCount++;
    }
  }
  return SpeedStats(
    maxSpeedMs: maxS,
    avgMovingSpeedMs: movingCount == 0 ? 0 : movingSpeedSum / movingCount,
    distanceM: distance,
    movingTimeS: movingMs ~/ 1000,
  );
}
```

- [ ] **Step 4: Verifica**

Run: `flutter test test/metrics/speed_stats_test.dart`
Expected: PASS (3 test)

- [ ] **Step 5: Commit**

```bash
git add lib/metrics/speed_stats.dart test/metrics/speed_stats_test.dart
git commit -m "feat: statistiche velocità e distanza sessione

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 6: Generatore fixture sintetiche con ground truth

**Files:**
- Create: `test/fixtures/synth.dart`
- Test: `test/fixtures/synth_test.dart`

**Interfaces:**
- Consumes: tutti i modelli di Task 2
- Produces (usate dai test dei task 7-11 e 13):
  - `class SynthSession { final WatchPayload payload; final List<Jump> expectedJumps; final int expectedManeuvers; final double travelAxisDeg; final int expectedFoilTimeS; final int expectedPumpCount; }`
  - `SynthSession buildKiteSession({int jumpCount = 2, bool hardLanding = false})`
  - `SynthSession buildWingSession({int foilSegments = 2, int pumpBursts = 2, bool touchdownInTurn = false})`

- [ ] **Step 1: Test degli invarianti del generatore**

Creare `test/fixtures/synth_test.dart`:

```dart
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
```

- [ ] **Step 2: Verifica fallimento**

Run: `flutter test test/fixtures/synth_test.dart`
Expected: FAIL (synth.dart inesistente)

- [ ] **Step 3: Implementazione**

`test/fixtures/synth.dart`:

```dart
import 'dart:math';

import 'package:kite/domain/imu_window.dart';
import 'package:kite/domain/jump.dart';
import 'package:kite/domain/session_summary.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/domain/watch_payload.dart';

/// Sessione sintetica con ground truth nota per costruzione.
/// Deterministica: nessuna casualità, così i test sono ripetibili.
class SynthSession {
  final WatchPayload payload;
  final List<Jump> expectedJumps;
  final int expectedManeuvers;
  final double travelAxisDeg;
  final int expectedFoilTimeS;
  final int expectedPumpCount;

  const SynthSession({
    required this.payload,
    required this.expectedJumps,
    required this.expectedManeuvers,
    required this.travelAxisDeg,
    this.expectedFoilTimeS = 0,
    this.expectedPumpCount = 0,
  });
}

class _Walker {
  double lat = 43.0;
  double lon = 10.0;
  int tMs = 0;
  final track = <TrackPoint>[];
  final imu = <ImuWindow>[];

  /// Avanza di un secondo alla velocità/heading dati, aggiungendo un punto
  /// traccia e una finestra IMU.
  void step({
    required double speedMs,
    required double headingDeg,
    double vertPeakG = 1.0,
    double vertRmsG = 0.3,
    double baroAltM = 0.0,
  }) {
    final h = headingDeg * pi / 180;
    // Approssimazione locale: 1° lat ≈ 111111 m; 1° lon ≈ 111111*cos(lat) m.
    lat += speedMs * cos(h) / 111111;
    lon += speedMs * sin(h) / (111111 * cos(lat * pi / 180));
    track.add(TrackPoint(
        tMs: tMs, lat: lat, lon: lon, speedMs: speedMs, accuracyM: 5, baroAltM: baroAltM));
    imu.add(ImuWindow(
        tMs: tMs, vertPeakG: vertPeakG, vertRmsG: vertRmsG, baroAltM: baroAltM));
    tMs += 1000;
  }
}

/// Kite: bordi alternati est/ovest (heading 90/270) a 12 m/s, virate di 8s,
/// [jumpCount] salti da 3 m / 800 ms distribuiti sui bordi.
SynthSession buildKiteSession({int jumpCount = 2, bool hardLanding = false}) {
  final w = _Walker();
  final jumps = <Jump>[];
  const legSeconds = 60;
  const legs = 4;
  for (var leg = 0; leg < legs; leg++) {
    final heading = leg.isEven ? 90.0 : 270.0;
    for (var s = 0; s < legSeconds; s++) {
      final wantJump = jumps.length < jumpCount && leg < jumpCount && s == 30;
      if (wantJump) {
        final takeoffMs = w.tMs;
        // secondo di stacco: picco G e inizio salita baro
        w.step(speedMs: 12, headingDeg: heading, vertPeakG: 4.5, vertRmsG: 0.1, baroAltM: 1.5);
        // apice
        w.step(speedMs: 11, headingDeg: heading, vertPeakG: 1.2, vertRmsG: 0.05, baroAltM: 3.0);
        // atterraggio
        w.step(
            speedMs: 10,
            headingDeg: heading,
            vertPeakG: hardLanding ? 5.5 : 3.0,
            vertRmsG: 0.2,
            baroAltM: 0.0);
        jumps.add(Jump(
            tTakeoffMs: takeoffMs,
            airtimeMs: 800,
            heightM: 2.6, // stima on-device volutamente più bassa del baro (3.0)
            landingPeakG: hardLanding ? 5.5 : 3.0));
      } else {
        w.step(speedMs: 12, headingDeg: heading);
      }
    }
    if (leg < legs - 1) {
      // virata: 8 secondi di rotazione graduale verso l'heading opposto
      final from = leg.isEven ? 90.0 : 270.0;
      final to = leg.isEven ? 270.0 : 90.0;
      for (var s = 0; s < 8; s++) {
        final frac = (s + 1) / 8;
        // interpolazione lineare 90↔270: l'heading passa per sud (180)
        final heading = (from + (to - from) * frac + 360) % 360;
        w.step(speedMs: 6, headingDeg: heading, vertRmsG: 0.2);
      }
    }
  }
  final payload = WatchPayload(
    summary: SessionSummary(
        id: 'synth-kite-1',
        sport: Sport.kite,
        startedAt: DateTime.utc(2026, 8, 1, 10, 30),
        durationS: w.tMs ~/ 1000),
    track: w.track,
    imu: w.imu,
    jumpsOnDevice: jumps,
  );
  return SynthSession(
    payload: payload,
    expectedJumps: jumps,
    expectedManeuvers: legs - 1,
    travelAxisDeg: 90,
  );
}

/// Wing: segmenti alternati on-foil (5 m/s, rms 0.05, 40s) e off-foil
/// (2 m/s, rms 0.2, 20s), con [pumpBursts] burst di pumping (3.5 m/s,
/// rms 0.3, 5s) tra i segmenti; le virate (4 m/s, rms 0.1) restano on-foil.
SynthSession buildWingSession(
    {int foilSegments = 2, int pumpBursts = 2, bool touchdownInTurn = false}) {
  final w = _Walker();
  const foilSeconds = 40;
  var pumpDone = 0;
  for (var seg = 0; seg < foilSegments; seg++) {
    final heading = seg.isEven ? 90.0 : 270.0;
    // off-foil in dislocamento: rms 0.2 = sopra soglia foil (0.15) ma sotto
    // soglia pump (0.25), così non conta né come volo né come pumping
    for (var s = 0; s < 20; s++) {
      w.step(speedMs: 2.0, headingDeg: heading, vertRmsG: 0.2);
    }
    // pumping per salire sul foil
    if (pumpDone < pumpBursts) {
      for (var s = 0; s < 5; s++) {
        w.step(speedMs: 3.5, headingDeg: heading, vertRmsG: 0.3);
      }
      pumpDone++;
    }
    // in volo sul foil
    for (var s = 0; s < foilSeconds; s++) {
      w.step(speedMs: 5.0, headingDeg: heading, vertRmsG: 0.05, baroAltM: 0.6);
    }
    if (seg < foilSegments - 1) {
      // virata di 8s; con touchdown la quota baro crolla a metà manovra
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
  // Nota su pumping e soglia foil: 3.5 m/s ≥ kFoilMinSpeedMs (3.0) ma
  // rms 0.3 > kFoilMaxRmsG (0.15) → il burst NON conta come foil time.
  final payload = WatchPayload(
    summary: SessionSummary(
        id: 'synth-wing-1',
        sport: Sport.wing,
        startedAt: DateTime.utc(2026, 8, 2, 15, 0),
        durationS: w.tMs ~/ 1000),
    track: w.track,
    imu: w.imu,
    jumpsOnDevice: const [],
  );
  return SynthSession(
    payload: payload,
    expectedJumps: const [],
    expectedManeuvers: foilSegments - 1,
    travelAxisDeg: 90,
    // le virate (8s, rms 0.1, ≥3 m/s) restano sul foil: contano nel foil time
    expectedFoilTimeS: foilSegments * foilSeconds + (foilSegments - 1) * 8,
    expectedPumpCount: pumpBursts,
  );
}
```

- [ ] **Step 4: Verifica**

Run: `flutter test test/fixtures/synth_test.dart`
Expected: PASS (3 test)

- [ ] **Step 5: Commit**

```bash
git add test/fixtures
git commit -m "test: generatore sessioni sintetiche con ground truth

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 7: Raffinamento salti (fusione baro + stima on-device)

**Files:**
- Create: `lib/metrics/jump_refiner.dart`
- Test: `test/metrics/jump_refiner_test.dart`

**Interfaces:**
- Consumes: `Jump`, `ImuWindow` (Task 2); `kJumpMinAirtimeMs`, `kJumpBaroWeight` (Task 4); fixture (Task 6)
- Produces: `List<Jump> refineJumps({required List<Jump> onDevice, required List<ImuWindow> imu})`

- [ ] **Step 1: Test**

Creare `test/metrics/jump_refiner_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/imu_window.dart';
import 'package:kite/domain/jump.dart';
import 'package:kite/metrics/jump_refiner.dart';
import '../fixtures/synth.dart';

void main() {
  test('fonde altezza baro (3.0) e stima on-device (2.6) con peso 0.7/0.3', () {
    final s = buildKiteSession(jumpCount: 1);
    final refined = refineJumps(onDevice: s.payload.jumpsOnDevice, imu: s.payload.imu);
    expect(refined, hasLength(1));
    // baseline baro = finestra a takeoff-1s (0.0), picco = 3.0
    expect(refined.single.heightM, closeTo(0.7 * 3.0 + 0.3 * 2.6, 0.01));
  });

  test('scarta candidati con airtime sotto soglia (falsi positivi chop)', () {
    const fake = Jump(tTakeoffMs: 0, airtimeMs: 100, heightM: 0.5, landingPeakG: 2.0);
    expect(refineJumps(onDevice: const [fake], imu: const []), isEmpty);
  });

  test('senza IMU restituisce le stime on-device (airtime valido)', () {
    const j = Jump(tTakeoffMs: 0, airtimeMs: 800, heightM: 2.0, landingPeakG: 3.0);
    final out = refineJumps(onDevice: const [j], imu: const []);
    expect(out.single.heightM, 2.0);
  });

  test('landingPeakG aggiornato dal picco IMU nella finestra del salto', () {
    final s = buildKiteSession(jumpCount: 1, hardLanding: true);
    final refined = refineJumps(onDevice: s.payload.jumpsOnDevice, imu: s.payload.imu);
    expect(refined.single.landingPeakG, 5.5);
  });
}
```

- [ ] **Step 2: Verifica fallimento**

Run: `flutter test test/metrics/jump_refiner_test.dart`
Expected: FAIL

- [ ] **Step 3: Implementazione**

`lib/metrics/jump_refiner.dart`:

```dart
import 'dart:math';

import '../domain/imu_window.dart';
import '../domain/jump.dart';
import 'thresholds.dart';

/// Raffina i salti rilevati on-device dal watch usando le finestre IMU/baro:
/// - scarta airtime sotto soglia (falsi positivi da chop)
/// - altezza = fusione pesata baro (delta rispetto alla baseline pre-stacco)
///   e stima on-device
/// - landingPeakG = picco G nella sola finestra di atterraggio (da fine
///   airtime - 500ms in poi), per non catturare il picco dello stacco
List<Jump> refineJumps({
  required List<Jump> onDevice,
  required List<ImuWindow> imu,
}) {
  final valid = onDevice.where((j) => j.airtimeMs >= kJumpMinAirtimeMs);
  if (imu.isEmpty) return valid.toList();

  return valid.map((j) {
    final windows = imu
        .where((w) =>
            w.tMs >= j.tTakeoffMs - 1000 &&
            w.tMs <= j.tTakeoffMs + j.airtimeMs + 2000)
        .toList();
    if (windows.isEmpty) return j;

    final baseline = windows.first.baroAltM;
    final peakAlt = windows.map((w) => w.baroAltM).reduce(max);
    final baroHeight = max(0.0, peakAlt - baseline);
    final landingWindows = windows
        .where((w) => w.tMs >= j.tTakeoffMs + j.airtimeMs - 500)
        .toList();
    final landingPeak = landingWindows.isEmpty
        ? j.landingPeakG
        : landingWindows.map((w) => w.vertPeakG).reduce(max);
    return Jump(
      tTakeoffMs: j.tTakeoffMs,
      airtimeMs: j.airtimeMs,
      heightM: kJumpBaroWeight * baroHeight + (1 - kJumpBaroWeight) * j.heightM,
      landingPeakG: landingPeak,
    );
  }).toList();
}
```

- [ ] **Step 4: Verifica**

Run: `flutter test test/metrics/jump_refiner_test.dart`
Expected: PASS (4 test)

- [ ] **Step 5: Commit**

```bash
git add lib/metrics/jump_refiner.dart test/metrics/jump_refiner_test.dart
git commit -m "feat: raffinamento salti con fusione barometrica

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 8: Metriche wingfoil (foil time, pump)

**Files:**
- Create: `lib/metrics/foil_metrics.dart`
- Test: `test/metrics/foil_metrics_test.dart`

**Interfaces:**
- Consumes: `TrackPoint`, `ImuWindow` (Task 2); soglie foil/pump (Task 4); fixture wing (Task 6)
- Produces: `class FoilMetrics { final int foilTimeS; final double foilRatio; final int pumpCount; }` con `toJson`/`fromJson`, e `FoilMetrics computeFoilMetrics({required List<TrackPoint> track, required List<ImuWindow> imu})`

- [ ] **Step 1: Test**

Creare `test/metrics/foil_metrics_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/metrics/foil_metrics.dart';
import '../fixtures/synth.dart';

void main() {
  test('foil time e pump count sulla sessione wing sintetica', () {
    final s = buildWingSession(foilSegments: 2, pumpBursts: 2);
    final m = computeFoilMetrics(track: s.payload.track, imu: s.payload.imu);
    expect(m.foilTimeS, closeTo(s.expectedFoilTimeS, 3));
    expect(m.pumpCount, s.expectedPumpCount);
    expect(m.foilRatio, greaterThan(0.4));
    expect(m.foilRatio, lessThanOrEqualTo(1.0));
  });

  test('sessione kite senza salti (chop costante, rms ≥0.2) → zero foil time', () {
    // jumpCount 0: le finestre IMU "lisce" dei salti (rms ≤0.15) verrebbero
    // altrimenti classificate come foil — per il kite l'engine non chiama
    // comunque questa funzione (Task 11)
    final s = buildKiteSession(jumpCount: 0);
    final m = computeFoilMetrics(track: s.payload.track, imu: s.payload.imu);
    expect(m.foilTimeS, 0);
  });

  test('input vuoto → zero', () {
    final m = computeFoilMetrics(track: const [], imu: const []);
    expect(m.foilTimeS, 0);
    expect(m.pumpCount, 0);
    expect(m.foilRatio, 0);
  });

  test('round-trip JSON', () {
    const m = FoilMetrics(foilTimeS: 10, foilRatio: 0.5, pumpCount: 3);
    expect(FoilMetrics.fromJson(m.toJson()).toJson(), m.toJson());
  });
}
```

- [ ] **Step 2: Verifica fallimento**

Run: `flutter test test/metrics/foil_metrics_test.dart`
Expected: FAIL

- [ ] **Step 3: Implementazione**

`lib/metrics/foil_metrics.dart`:

```dart
import '../domain/imu_window.dart';
import '../domain/track_point.dart';
import 'thresholds.dart';

class FoilMetrics {
  final int foilTimeS;
  final double foilRatio;
  final int pumpCount;

  const FoilMetrics({
    required this.foilTimeS,
    required this.foilRatio,
    required this.pumpCount,
  });

  Map<String, dynamic> toJson() =>
      {'foilTimeS': foilTimeS, 'foilRatio': foilRatio, 'pumpCount': pumpCount};

  factory FoilMetrics.fromJson(Map<String, dynamic> j) => FoilMetrics(
        foilTimeS: j['foilTimeS'] as int,
        foilRatio: (j['foilRatio'] as num).toDouble(),
        pumpCount: j['pumpCount'] as int,
      );
}

/// On-foil: velocità ≥ kFoilMinSpeedMs con RMS verticale ≤ kFoilMaxRmsG
/// (scafo fuori dall'acqua = niente vibrazioni da chop).
/// Pump: burst con RMS ≥ kPumpMinRmsG a velocità di dislocamento/decollo
/// (tra kMovingSpeedMs e kFoilMinSpeedMs + 1).
FoilMetrics computeFoilMetrics({
  required List<TrackPoint> track,
  required List<ImuWindow> imu,
}) {
  if (track.length < 2 || imu.isEmpty) {
    return const FoilMetrics(foilTimeS: 0, foilRatio: 0, pumpCount: 0);
  }
  final bySecond = {for (final w in imu) w.tMs ~/ 1000: w};
  var foilMs = 0;
  var movingMs = 0;
  var pumpCount = 0;
  var inPump = false;
  for (var i = 1; i < track.length; i++) {
    final p = track[i];
    final dt = p.tMs - track[i - 1].tMs;
    final w = bySecond[p.tMs ~/ 1000];
    if (p.speedMs >= kMovingSpeedMs) movingMs += dt;
    if (w == null) {
      inPump = false;
      continue;
    }
    if (p.speedMs >= kFoilMinSpeedMs && w.vertRmsG <= kFoilMaxRmsG) {
      foilMs += dt;
    }
    final pumping = p.speedMs >= kMovingSpeedMs &&
        p.speedMs < kFoilMinSpeedMs + 1 &&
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
    foilRatio: movingMs == 0 ? 0 : foilMs / movingMs,
    pumpCount: pumpCount,
  );
}
```

- [ ] **Step 4: Verifica**

Run: `flutter test test/metrics/foil_metrics_test.dart`
Expected: PASS (4 test)

- [ ] **Step 5: Commit**

```bash
git add lib/metrics/foil_metrics.dart test/metrics/foil_metrics_test.dart
git commit -m "feat: metriche wingfoil foil-time e pumping

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 9: Rilevamento manovre (virate/strambate) + asse di navigazione

**Files:**
- Create: `lib/metrics/maneuver_detector.dart`
- Test: `test/metrics/maneuver_detector_test.dart`

**Interfaces:**
- Consumes: `TrackPoint`, `Maneuver`, `ManeuverKind` (Task 2); `bearingDeg`, `angleDiffDeg` (Task 3); soglie manovra (Task 4); fixture (Task 6)
- Produces:
  - `double estimateTravelAxisDeg(List<TrackPoint> track)` — asse dominante di navigazione in [0, 180)
  - `List<Maneuver> detectManeuvers(List<TrackPoint> track)`
  - `double upwindVmgMs(List<TrackPoint> track, double windDeg)` (usata da Task 10)

- [ ] **Step 1: Test**

Creare `test/metrics/maneuver_detector_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/metrics/maneuver_detector.dart';
import '../fixtures/synth.dart';

void main() {
  test('asse di navigazione della sessione kite ≈ 90°', () {
    final s = buildKiteSession();
    final axis = estimateTravelAxisDeg(s.payload.track);
    expect(axis, closeTo(90, 10));
  });

  test('rileva le 3 virate della sessione kite a 4 bordi', () {
    final s = buildKiteSession();
    final ms = detectManeuvers(s.payload.track);
    expect(ms, hasLength(s.expectedManeuvers));
    for (final m in ms) {
      expect(m.entrySpeedMs, greaterThan(0));
      expect(m.exitSpeedMs, greaterThan(0));
      // uscita a 12 m/s dopo virata a 6 m/s: sempre "riuscita"
      expect(m.success, isTrue);
    }
  });

  test('traccia rettilinea → nessuna manovra', () {
    final s = buildKiteSession();
    // solo il primo bordo (60 punti): nessuna virata
    final straight = s.payload.track.take(60).toList();
    expect(detectManeuvers(straight), isEmpty);
  });

  test('VMG di bolina è positiva e inferiore alla velocità piena', () {
    final s = buildKiteSession();
    // convenzione del modulo: vento = asse di navigazione + 90°
    final vmg = upwindVmgMs(s.payload.track, 180);
    expect(vmg, greaterThanOrEqualTo(0));
    expect(vmg, lessThan(12));
  });
}
```

- [ ] **Step 2: Verifica fallimento**

Run: `flutter test test/metrics/maneuver_detector_test.dart`
Expected: FAIL

- [ ] **Step 3: Implementazione**

`lib/metrics/maneuver_detector.dart`:

```dart
import 'dart:math';

import '../domain/maneuver.dart';
import '../domain/track_point.dart';
import 'geo.dart';
import 'thresholds.dart';

/// LIMITE NOTO (spec, vincoli globali): la direzione del vento è stimata
/// dall'asse di navigazione a meno di 180°. L'etichetta tack/gybe usa la
/// convenzione vento = asse + 90° e può risultare invertita; la UI futura
/// permetterà la correzione manuale.

/// Heading punto-a-punto della traccia (grado i = bearing da i-1 a i).
List<double> _headings(List<TrackPoint> track) {
  final out = <double>[0];
  for (var i = 1; i < track.length; i++) {
    out.add(bearingDeg(
        track[i - 1].lat, track[i - 1].lon, track[i].lat, track[i].lon));
  }
  if (track.isNotEmpty) out[0] = out.length > 1 ? out[1] : 0;
  return out;
}

/// Asse dominante di navigazione in [0, 180), stimato con il metodo
/// dell'angolo doppio (statistica assiale).
double estimateTravelAxisDeg(List<TrackPoint> track) {
  var s = 0.0, c = 0.0;
  final hs = _headings(track);
  for (var i = 1; i < track.length; i++) {
    if (track[i].speedMs < kMovingSpeedMs) continue;
    final h = hs[i] * pi / 180;
    s += sin(2 * h);
    c += cos(2 * h);
  }
  if (s == 0 && c == 0) return 0;
  return ((atan2(s, c) / 2) * 180 / pi + 360) % 180;
}

/// Media velocità dei [n] punti prima/dopo l'indice dato (esclusо).
double _avgSpeed(List<TrackPoint> track, int from, int to) {
  var sum = 0.0;
  var count = 0;
  for (var i = max(0, from); i < min(track.length, to); i++) {
    sum += track[i].speedMs;
    count++;
  }
  return count == 0 ? 0 : sum / count;
}

List<Maneuver> detectManeuvers(List<TrackPoint> track) {
  if (track.length < 12) return const [];
  final hs = _headings(track);
  final windDeg = (estimateTravelAxisDeg(track) + 90) % 360;
  final out = <Maneuver>[];
  var i = 1;
  while (i < track.length) {
    // cerca una finestra ≤ kManeuverWindowMs in cui l'heading cambia oltre soglia
    var j = i + 1;
    var found = -1;
    while (j < track.length &&
        track[j].tMs - track[i].tMs <= kManeuverWindowMs) {
      if (angleDiffDeg(hs[i], hs[j]) >= kManeuverHeadingDeg) {
        found = j;
      }
      j++;
    }
    if (found == -1) {
      i++;
      continue;
    }
    // estende fino a heading stabile (variazione <10° per punto)
    var end = found;
    while (end + 1 < track.length && angleDiffDeg(hs[end], hs[end + 1]) > 10) {
      end++;
    }
    final entry = _avgSpeed(track, i - 5, i);
    final exit = _avgSpeed(track, end + 1, end + 6);
    final midHeading = hs[i + (end - i) ~/ 2];
    final kind = angleDiffDeg(midHeading, windDeg) <= 90
        ? ManeuverKind.tack
        : ManeuverKind.gybe;
    out.add(Maneuver(
      tStartMs: track[i].tMs,
      tEndMs: track[end].tMs,
      kind: kind,
      success: entry > 0 && exit / entry >= kManeuverSuccessSpeedRatio,
      entrySpeedMs: entry,
      exitSpeedMs: exit,
    ));
    i = end + 6; // salta oltre la manovra e la finestra di uscita
  }
  return out;
}

/// VMG media verso il vento stimato, sui punti che navigano entro 75° dal
/// vento (bolina). Restituisce 0 se non c'è bolina nella traccia.
double upwindVmgMs(List<TrackPoint> track, double windDeg) {
  final hs = _headings(track);
  var sum = 0.0;
  var count = 0;
  for (var i = 1; i < track.length; i++) {
    if (track[i].speedMs < kMovingSpeedMs) continue;
    final toWind = angleDiffDeg(hs[i], windDeg);
    if (toWind <= 75) {
      sum += track[i].speedMs * cos(toWind * pi / 180);
      count++;
    }
  }
  return count == 0 ? 0 : sum / count;
}
```

- [ ] **Step 4: Verifica**

Run: `flutter test test/metrics/maneuver_detector_test.dart`
Expected: PASS (4 test). Se il numero di manovre rilevate non combacia, tarare il criterio di estensione (`>10°`) o il salto `end + 6` — NON allargare le tolleranze dei test.

- [ ] **Step 5: Commit**

```bash
git add lib/metrics/maneuver_detector.dart test/metrics/maneuver_detector_test.dart
git commit -m "feat: rilevamento virate/strambate e asse di navigazione

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 10: Rilevamento errori di riding

**Files:**
- Create: `lib/metrics/error_detector.dart`
- Test: `test/metrics/error_detector_test.dart`

**Interfaces:**
- Consumes: `Jump`, `Maneuver`, `TrackPoint`, `ImuWindow` (Task 2); soglie (Task 4); `estimateTravelAxisDeg`, `upwindVmgMs` (Task 9); fixture (Task 6); `computeSpeedStats` (Task 5)
- Produces:
  - `enum IssueKind { hardLanding, touchdownInTurn, lowUpwindVmg }`
  - `class RidingIssue { final IssueKind kind; final int tMs; }` con `toJson`/`fromJson`
  - `List<RidingIssue> detectIssues({required List<Jump> jumps, required List<Maneuver> maneuvers, required List<TrackPoint> track, required List<ImuWindow> imu})`

- [ ] **Step 1: Test**

Creare `test/metrics/error_detector_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/metrics/error_detector.dart';
import 'package:kite/metrics/jump_refiner.dart';
import 'package:kite/metrics/maneuver_detector.dart';
import '../fixtures/synth.dart';

void main() {
  test('atterraggio duro (5.5g) rilevato', () {
    final s = buildKiteSession(jumpCount: 1, hardLanding: true);
    final jumps = refineJumps(onDevice: s.payload.jumpsOnDevice, imu: s.payload.imu);
    final issues = detectIssues(
        jumps: jumps,
        maneuvers: detectManeuvers(s.payload.track),
        track: s.payload.track,
        imu: s.payload.imu);
    expect(issues.where((i) => i.kind == IssueKind.hardLanding), hasLength(1));
  });

  test('atterraggio morbido (3.0g) → nessun hardLanding', () {
    final s = buildKiteSession(jumpCount: 1);
    final jumps = refineJumps(onDevice: s.payload.jumpsOnDevice, imu: s.payload.imu);
    final issues = detectIssues(
        jumps: jumps,
        maneuvers: detectManeuvers(s.payload.track),
        track: s.payload.track,
        imu: s.payload.imu);
    expect(issues.where((i) => i.kind == IssueKind.hardLanding), isEmpty);
  });

  test('touchdown in virata rilevato sulla sessione wing', () {
    final s = buildWingSession(touchdownInTurn: true);
    final issues = detectIssues(
        jumps: const [],
        maneuvers: detectManeuvers(s.payload.track),
        track: s.payload.track,
        imu: s.payload.imu);
    expect(issues.where((i) => i.kind == IssueKind.touchdownInTurn), isNotEmpty);
  });

  test('wing senza touchdown → nessun touchdownInTurn', () {
    final s = buildWingSession();
    final issues = detectIssues(
        jumps: const [],
        maneuvers: detectManeuvers(s.payload.track),
        track: s.payload.track,
        imu: s.payload.imu);
    expect(issues.where((i) => i.kind == IssueKind.touchdownInTurn), isEmpty);
  });

  test('round-trip JSON', () {
    const i = RidingIssue(kind: IssueKind.hardLanding, tMs: 1234);
    expect(RidingIssue.fromJson(i.toJson()).toJson(), i.toJson());
  });
}
```

- [ ] **Step 2: Verifica fallimento**

Run: `flutter test test/metrics/error_detector_test.dart`
Expected: FAIL

- [ ] **Step 3: Implementazione**

`lib/metrics/error_detector.dart`:

```dart
import 'dart:math';

import '../domain/imu_window.dart';
import '../domain/jump.dart';
import '../domain/maneuver.dart';
import '../domain/track_point.dart';
import 'maneuver_detector.dart';
import 'speed_stats.dart';
import 'thresholds.dart';

enum IssueKind {
  hardLanding,
  touchdownInTurn,
  lowUpwindVmg;

  static IssueKind fromName(String name) => IssueKind.values.byName(name);
}

class RidingIssue {
  final IssueKind kind;
  final int tMs;

  const RidingIssue({required this.kind, required this.tMs});

  Map<String, dynamic> toJson() => {'kind': kind.name, 'tMs': tMs};

  factory RidingIssue.fromJson(Map<String, dynamic> j) =>
      RidingIssue(kind: IssueKind.fromName(j['kind'] as String), tMs: j['tMs'] as int);
}

List<RidingIssue> detectIssues({
  required List<Jump> jumps,
  required List<Maneuver> maneuvers,
  required List<TrackPoint> track,
  required List<ImuWindow> imu,
}) {
  final issues = <RidingIssue>[];

  for (final j in jumps) {
    if (j.landingPeakG >= kHardLandingG) {
      issues.add(RidingIssue(
          kind: IssueKind.hardLanding, tMs: j.tTakeoffMs + j.airtimeMs));
    }
  }

  for (final m in maneuvers) {
    final windows =
        imu.where((w) => w.tMs >= m.tStartMs && w.tMs <= m.tEndMs).toList();
    if (windows.length < 2) continue;
    final entryAlt = windows.first.baroAltM;
    final minAlt = windows.map((w) => w.baroAltM).reduce(min);
    if (entryAlt - minAlt >= kTurnTouchdownDropM) {
      issues.add(RidingIssue(kind: IssueKind.touchdownInTurn, tMs: m.tStartMs));
    }
  }

  if (track.length >= 12) {
    final windDeg = (estimateTravelAxisDeg(track) + 90) % 360;
    final vmg = upwindVmgMs(track, windDeg);
    final avg = computeSpeedStats(track).avgMovingSpeedMs;
    if (vmg > 0 && avg > 0 && vmg / avg < kLowVmgRatio) {
      issues.add(RidingIssue(kind: IssueKind.lowUpwindVmg, tMs: 0));
    }
  }

  return issues;
}
```

- [ ] **Step 4: Verifica**

Run: `flutter test test/metrics/error_detector_test.dart`
Expected: PASS (5 test)

- [ ] **Step 5: Commit**

```bash
git add lib/metrics/error_detector.dart test/metrics/error_detector_test.dart
git commit -m "feat: rilevamento errori di riding

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 11: Orchestratore motore metriche

**Files:**
- Create: `lib/metrics/metrics_engine.dart`, `lib/domain/session_metrics.dart`
- Test: `test/metrics/metrics_engine_test.dart`

**Interfaces:**
- Consumes: tutto da Task 2-10
- Produces:
  - `class SessionMetrics { final SpeedStats speed; final List<Jump> jumps; final List<Maneuver> maneuvers; final FoilMetrics? foil; final List<RidingIssue> issues; }` con `toJson`/`fromJson`
  - `({SessionMetrics metrics, List<TrackPoint> cleanedTrack}) analyzeSession(WatchPayload payload)`

- [ ] **Step 1: Test**

Creare `test/metrics/metrics_engine_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/metrics/metrics_engine.dart';
import '../fixtures/synth.dart';

void main() {
  test('sessione kite: velocità, salti e manovre popolati, foil null', () {
    final s = buildKiteSession();
    final r = analyzeSession(s.payload);
    expect(r.metrics.speed.maxSpeedMs, closeTo(12, 0.5));
    expect(r.metrics.jumps, hasLength(2));
    expect(r.metrics.maneuvers, hasLength(s.expectedManeuvers));
    expect(r.metrics.foil, isNull);
    expect(r.cleanedTrack, isNotEmpty);
  });

  test('sessione wing: foil popolato, zero salti', () {
    final s = buildWingSession();
    final r = analyzeSession(s.payload);
    expect(r.metrics.foil, isNotNull);
    expect(r.metrics.foil!.foilTimeS, greaterThan(0));
    expect(r.metrics.jumps, isEmpty);
  });

  test('SessionMetrics round-trip JSON (kite e wing)', () {
    for (final s in [buildKiteSession(), buildWingSession()]) {
      final m = analyzeSession(s.payload).metrics;
      expect(SessionMetrics.fromJson(m.toJson()).toJson(), m.toJson());
    }
  });
}
```

- [ ] **Step 2: Verifica fallimento**

Run: `flutter test test/metrics/metrics_engine_test.dart`
Expected: FAIL

- [ ] **Step 3: Implementazione**

`lib/domain/session_metrics.dart`:

```dart
import '../metrics/error_detector.dart';
import '../metrics/foil_metrics.dart';
import '../metrics/speed_stats.dart';
import 'jump.dart';
import 'maneuver.dart';

class SessionMetrics {
  final SpeedStats speed;
  final List<Jump> jumps;
  final List<Maneuver> maneuvers;
  final FoilMetrics? foil;
  final List<RidingIssue> issues;

  const SessionMetrics({
    required this.speed,
    required this.jumps,
    required this.maneuvers,
    required this.foil,
    required this.issues,
  });

  Map<String, dynamic> toJson() => {
        'speed': speed.toJson(),
        'jumps': jumps.map((j) => j.toJson()).toList(),
        'maneuvers': maneuvers.map((m) => m.toJson()).toList(),
        'foil': foil?.toJson(),
        'issues': issues.map((i) => i.toJson()).toList(),
      };

  factory SessionMetrics.fromJson(Map<String, dynamic> j) => SessionMetrics(
        speed: SpeedStats.fromJson((j['speed'] as Map).cast<String, dynamic>()),
        jumps: (j['jumps'] as List)
            .map((e) => Jump.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
        maneuvers: (j['maneuvers'] as List)
            .map((e) => Maneuver.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
        foil: j['foil'] == null
            ? null
            : FoilMetrics.fromJson((j['foil'] as Map).cast<String, dynamic>()),
        issues: (j['issues'] as List)
            .map((e) => RidingIssue.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
      );
}
```

`lib/metrics/metrics_engine.dart`:

```dart
import '../domain/session_metrics.dart';
import '../domain/sport.dart';
import '../domain/track_point.dart';
import '../domain/watch_payload.dart';
import 'clean_track.dart';
import 'error_detector.dart';
import 'foil_metrics.dart';
import 'jump_refiner.dart';
import 'maneuver_detector.dart';
import 'speed_stats.dart';

({SessionMetrics metrics, List<TrackPoint> cleanedTrack}) analyzeSession(
    WatchPayload payload) {
  final track = cleanTrack(payload.track);
  final jumps = refineJumps(onDevice: payload.jumpsOnDevice, imu: payload.imu);
  final maneuvers = detectManeuvers(track);
  final metrics = SessionMetrics(
    speed: computeSpeedStats(track),
    jumps: jumps,
    maneuvers: maneuvers,
    foil: payload.summary.sport == Sport.wing
        ? computeFoilMetrics(track: track, imu: payload.imu)
        : null,
    issues: detectIssues(
        jumps: jumps, maneuvers: maneuvers, track: track, imu: payload.imu),
  );
  return (metrics: metrics, cleanedTrack: track);
}
```

- [ ] **Step 4: Verifica**

Run: `flutter test`
Expected: PASS (tutti i test del progetto)

- [ ] **Step 5: Commit**

```bash
git add lib/metrics/metrics_engine.dart lib/domain/session_metrics.dart test/metrics/metrics_engine_test.dart
git commit -m "feat: orchestratore motore metriche

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 12: DB Drift (tabelle + DAO)

**Files:**
- Create: `lib/data/db.dart`, `lib/data/session_dao.dart`
- Generated: `lib/data/db.g.dart` (build_runner)
- Test: `test/data/session_dao_test.dart`

**Interfaces:**
- Consumes: `Sport` (Task 2), `SessionMetrics` (Task 11), `SessionSummary`, `TrackPoint` (Task 2)
- Produces:
  - `class KiteDb extends _$KiteDb { KiteDb(super.e); }` — tabelle `Sessions`, `GearItems`, `SessionGear`; `schemaVersion => 1`
  - `SessionDao` con: `Future<void> insertFullSession({required SessionSummary summary, required SessionMetrics metrics, required List<TrackPoint> cleanedTrack, String? spotName, String? notes})`, `Future<List<SessionRow>> allSessions()` (ordinate per `startedAt` desc), `Future<SessionRow?> sessionById(String id)`, `Stream<List<SessionRow>> watchSessions()`
  - Riga tabella `Sessions` (nome classe generata: `SessionRow`, via `@DataClassName('SessionRow')`): campi `id`, `sport` (int index dell'enum), `startedAt`, `durationS`, `spotName`, `notes`, `metricsJson`, `trackJson`

- [ ] **Step 1: Test**

Creare `test/data/session_dao_test.dart`:

```dart
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/metrics/metrics_engine.dart';
import '../fixtures/synth.dart';

void main() {
  late KiteDb db;

  setUp(() => db = KiteDb(NativeDatabase.memory()));
  tearDown(() => db.close());

  test('insert e lettura sessione completa', () async {
    final s = buildKiteSession();
    final r = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(
        summary: s.payload.summary,
        metrics: r.metrics,
        cleanedTrack: r.cleanedTrack,
        spotName: 'Talamone');

    final rows = await db.sessionDao.allSessions();
    expect(rows, hasLength(1));
    expect(rows.single.id, 'synth-kite-1');
    expect(rows.single.spotName, 'Talamone');

    final metrics = SessionMetrics.fromJson(
        (jsonDecode(rows.single.metricsJson) as Map).cast<String, dynamic>());
    expect(metrics.jumps, hasLength(2));
  });

  test('sessionById restituisce null per id inesistente', () async {
    expect(await db.sessionDao.sessionById('nope'), isNull);
  });

  test('allSessions ordina per data decrescente', () async {
    final kite = buildKiteSession();
    final wing = buildWingSession(); // startedAt successivo (2 ago vs 1 ago)
    for (final s in [kite, wing]) {
      final r = analyzeSession(s.payload);
      await db.sessionDao.insertFullSession(
          summary: s.payload.summary,
          metrics: r.metrics,
          cleanedTrack: r.cleanedTrack);
    }
    final rows = await db.sessionDao.allSessions();
    expect(rows.first.id, 'synth-wing-1');
  });

  test('watchSessions emette dopo insert', () async {
    final events = <int>[];
    final sub = db.sessionDao.watchSessions().listen((rows) => events.add(rows.length));
    final s = buildKiteSession();
    final r = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(
        summary: s.payload.summary, metrics: r.metrics, cleanedTrack: r.cleanedTrack);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(events.last, 1);
    await sub.cancel();
  });
}
```

- [ ] **Step 2: Verifica fallimento**

Run: `flutter test test/data/session_dao_test.dart`
Expected: FAIL (db.dart inesistente)

- [ ] **Step 3: Implementazione**

`lib/data/db.dart`:

```dart
import 'package:drift/drift.dart';

import '../domain/sport.dart';
import 'session_dao.dart';

part 'db.g.dart';

@DataClassName('SessionRow')
class Sessions extends Table {
  TextColumn get id => text()();
  IntColumn get sport => intEnum<Sport>()();
  DateTimeColumn get startedAt => dateTime()();
  IntColumn get durationS => integer()();
  TextColumn get spotName => text().nullable()();
  TextColumn get notes => text().nullable()();
  TextColumn get metricsJson => text()();
  TextColumn get trackJson => text()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('GearRow')
class GearItems extends Table {
  TextColumn get id => text()();
  TextColumn get kind => text()(); // 'kite' | 'wing' | 'board'
  TextColumn get name => text()();
  TextColumn get sizeLabel => text()();

  @override
  Set<Column> get primaryKey => {id};
}

class SessionGear extends Table {
  TextColumn get sessionId => text().references(Sessions, #id)();
  TextColumn get gearId => text().references(GearItems, #id)();

  @override
  Set<Column> get primaryKey => {sessionId, gearId};
}

@DriftDatabase(tables: [Sessions, GearItems, SessionGear], daos: [SessionDao])
class KiteDb extends _$KiteDb {
  KiteDb(super.e);

  @override
  int get schemaVersion => 1;
}
```

`lib/data/session_dao.dart`:

```dart
import 'dart:convert';

import 'package:drift/drift.dart';

import '../domain/session_metrics.dart';
import '../domain/session_summary.dart';
import '../domain/track_point.dart';
import 'db.dart';

part 'session_dao.g.dart';

@DriftAccessor(tables: [Sessions, GearItems, SessionGear])
class SessionDao extends DatabaseAccessor<KiteDb> with _$SessionDaoMixin {
  SessionDao(super.db);

  Future<void> insertFullSession({
    required SessionSummary summary,
    required SessionMetrics metrics,
    required List<TrackPoint> cleanedTrack,
    String? spotName,
    String? notes,
  }) {
    return into(sessions).insert(
      SessionsCompanion.insert(
        id: summary.id,
        sport: summary.sport,
        startedAt: summary.startedAt,
        durationS: summary.durationS,
        spotName: Value(spotName),
        notes: Value(notes),
        metricsJson: jsonEncode(metrics.toJson()),
        trackJson: jsonEncode(cleanedTrack.map((p) => p.toJson()).toList()),
      ),
      mode: InsertMode.insertOrReplace,
    );
  }

  Future<List<SessionRow>> allSessions() => (select(sessions)
        ..orderBy([(t) => OrderingTerm.desc(t.startedAt)]))
      .get();

  Future<SessionRow?> sessionById(String id) =>
      (select(sessions)..where((t) => t.id.equals(id))).getSingleOrNull();

  Stream<List<SessionRow>> watchSessions() => (select(sessions)
        ..orderBy([(t) => OrderingTerm.desc(t.startedAt)]))
      .watch();
}
```

Poi generare il codice:

```bash
dart run build_runner build --delete-conflicting-outputs
```

Nota: `part 'session_dao.g.dart';` è generato da build_runner insieme a `db.g.dart`. Se il build fallisce per import mancanti, verificare che `db.dart` importi `session_dao.dart` e viceversa solo tramite `part`/`import` come sopra.

- [ ] **Step 4: Verifica**

Run: `flutter test test/data/session_dao_test.dart`
Expected: PASS (4 test)

- [ ] **Step 5: Commit**

```bash
git add lib/data test/data pubspec.lock
git commit -m "feat: database Drift con sessioni e attrezzatura

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 13: Repository di ingest (payload watch → metriche → DB)

**Files:**
- Create: `lib/data/session_repository.dart`
- Test: `test/data/session_repository_test.dart`

**Interfaces:**
- Consumes: `WatchPayload` (Task 2), `analyzeSession` (Task 11), `KiteDb`/`SessionDao` (Task 12)
- Produces: `class SessionRepository { SessionRepository(this.db); final KiteDb db; Future<String> ingestWatchPayload(Map<String, dynamic> json); }` — ritorna l'id sessione; propaga `UnsupportedSchemaError`

- [ ] **Step 1: Test**

Creare `test/data/session_repository_test.dart`:

```dart
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/session_repository.dart';
import 'package:kite/domain/watch_payload.dart';
import '../fixtures/synth.dart';

void main() {
  late KiteDb db;
  late SessionRepository repo;

  setUp(() {
    db = KiteDb(NativeDatabase.memory());
    repo = SessionRepository(db);
  });
  tearDown(() => db.close());

  test('ingest end-to-end: JSON watch → sessione persistita con metriche', () async {
    final s = buildKiteSession();
    final id = await repo.ingestWatchPayload(s.payload.toJson());
    expect(id, 'synth-kite-1');
    final row = await db.sessionDao.sessionById(id);
    expect(row, isNotNull);
    expect(row!.metricsJson, contains('jumps'));
  });

  test('ingest idempotente: stesso payload due volte → una sessione', () async {
    final s = buildKiteSession();
    await repo.ingestWatchPayload(s.payload.toJson());
    await repo.ingestWatchPayload(s.payload.toJson());
    expect(await db.sessionDao.allSessions(), hasLength(1));
  });

  test('schema futuro → UnsupportedSchemaError, niente scritture', () async {
    final j = buildKiteSession().payload.toJson()..['schemaVersion'] = 99;
    await expectLater(repo.ingestWatchPayload(j), throwsA(isA<UnsupportedSchemaError>()));
    expect(await db.sessionDao.allSessions(), isEmpty);
  });
}
```

- [ ] **Step 2: Verifica fallimento**

Run: `flutter test test/data/session_repository_test.dart`
Expected: FAIL

- [ ] **Step 3: Implementazione**

`lib/data/session_repository.dart`:

```dart
import '../domain/watch_payload.dart';
import '../metrics/metrics_engine.dart';
import 'db.dart';

/// Pipeline di ingest: payload JSON dal watch → parse (con controllo schema)
/// → motore metriche → persistenza locale. Idempotente sull'id sessione.
class SessionRepository {
  final KiteDb db;

  SessionRepository(this.db);

  Future<String> ingestWatchPayload(Map<String, dynamic> json) async {
    final payload = WatchPayload.fromJson(json);
    final result = analyzeSession(payload);
    await db.sessionDao.insertFullSession(
      summary: payload.summary,
      metrics: result.metrics,
      cleanedTrack: result.cleanedTrack,
    );
    return payload.summary.id;
  }
}
```

- [ ] **Step 4: Verifica**

Run: `flutter test test/data/session_repository_test.dart`
Expected: PASS (3 test)

- [ ] **Step 5: Commit**

```bash
git add lib/data/session_repository.dart test/data/session_repository_test.dart
git commit -m "feat: repository ingest sessioni dal watch

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 14: Contratto bridge watch (method channel + fake)

**Files:**
- Create: `lib/platform/watch_sync.dart`
- Test: `test/platform/watch_sync_test.dart`

**Interfaces:**
- Consumes: `SessionRepository` (Task 13) — solo nel test di integrazione
- Produces (il piano 1b implementerà il lato Swift di questo contratto):
  - `abstract interface class WatchSync { Stream<Map<String, dynamic>> incomingPayloads(); }`
  - `class MethodChannelWatchSync implements WatchSync` — canale `kite/watch_sync`, metodo in ingresso `sessionPayload` con argomento `String` (JSON del `WatchPayload`)
  - `class FakeWatchSync implements WatchSync { void emit(Map<String, dynamic> payload); }`

- [ ] **Step 1: Test**

Creare `test/platform/watch_sync_test.dart`:

```dart
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/session_repository.dart';
import 'package:kite/platform/watch_sync.dart';
import '../fixtures/synth.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('MethodChannelWatchSync decodifica il JSON in arrivo dal canale', () async {
    final sync = MethodChannelWatchSync();
    final received = <Map<String, dynamic>>[];
    final sub = sync.incomingPayloads().listen(received.add);

    final payload = buildKiteSession().payload.toJson();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    await messenger.handlePlatformMessage(
      'kite/watch_sync',
      const StandardMethodCodec()
          .encodeMethodCall(MethodCall('sessionPayload', jsonEncode(payload))),
      (_) {},
    );
    await Future<void>.delayed(Duration.zero);

    expect(received, hasLength(1));
    expect(received.single['schemaVersion'], 1);
    await sub.cancel();
  });

  test('FakeWatchSync + repository: payload emesso finisce nel DB', () async {
    final db = KiteDb(NativeDatabase.memory());
    final repo = SessionRepository(db);
    final fake = FakeWatchSync();
    final done = fake
        .incomingPayloads()
        .asyncMap(repo.ingestWatchPayload)
        .first;

    fake.emit(buildKiteSession().payload.toJson());
    expect(await done, 'synth-kite-1');
    expect(await db.sessionDao.allSessions(), hasLength(1));
    await db.close();
  });
}
```

- [ ] **Step 2: Verifica fallimento**

Run: `flutter test test/platform/watch_sync_test.dart`
Expected: FAIL

- [ ] **Step 3: Implementazione**

`lib/platform/watch_sync.dart`:

```dart
import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

/// Contratto di ricezione sessioni dal watch. Il lato Swift (piano 1b)
/// invia sul canale `kite/watch_sync` il metodo `sessionPayload` con una
/// stringa JSON conforme allo schema WatchPayload v1.
abstract interface class WatchSync {
  Stream<Map<String, dynamic>> incomingPayloads();
}

class MethodChannelWatchSync implements WatchSync {
  static const MethodChannel _channel = MethodChannel('kite/watch_sync');
  final StreamController<Map<String, dynamic>> _controller =
      StreamController.broadcast();

  MethodChannelWatchSync() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'sessionPayload') {
        final decoded =
            (jsonDecode(call.arguments as String) as Map).cast<String, dynamic>();
        _controller.add(decoded);
      }
      return null;
    });
  }

  @override
  Stream<Map<String, dynamic>> incomingPayloads() => _controller.stream;
}

class FakeWatchSync implements WatchSync {
  final StreamController<Map<String, dynamic>> _controller =
      StreamController.broadcast();

  void emit(Map<String, dynamic> payload) => _controller.add(payload);

  @override
  Stream<Map<String, dynamic>> incomingPayloads() => _controller.stream;
}
```

- [ ] **Step 4: Verifica completa**

Run: `flutter test`
Expected: PASS — tutti i test del progetto verdi.

- [ ] **Step 5: Commit**

```bash
git add lib/platform test/platform
git commit -m "feat: contratto method channel per sync dal watch

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

## Fuori da questo piano

- **UI Flutter** (lista sessioni, dettaglio con mappa, trend, quiver, diario manuale): piano dedicato quando arriva il design da claude design — la UI consumerà `watchSessions()` e `SessionMetrics` definiti qui.
- **Watch app SwiftUI** (HKWorkoutSession, sensori, salti on-device, WatchConnectivity): piano 1b — implementa il lato Swift del contratto di Task 14 e produce payload schema v1 di Task 2.
- **BE/sync Supabase, community, AI coach**: fasi 2-3 della spec.
