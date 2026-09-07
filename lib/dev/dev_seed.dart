/// Seed di sviluppo — solo `kDebugMode`, mai in release. Se il DB locale è
/// vuoto al primo avvio, ingesta 4 sessioni sintetiche realistiche attraverso
/// la stessa pipeline di analisi usata per un payload watch reale
/// (`analyzeSession` + `insertFullSession`), così anche in dev le schermate
/// REAL (Home, History, Session detail, Profile, Gear) hanno qualcosa da
/// mostrare senza dover accoppiare un Watch.
///
/// Logica adattata da `test/fixtures/synth.dart` (quel file è test-only,
/// non importabile da `lib/`): stesso walker lat/lon + finestre IMU/baro,
/// generalizzato per accettare un salto "su misura" (altezza/airtime/G di
/// atterraggio target) invece dei valori fissi dei generatori di test.
///
/// Le 4 sessioni ricalcano, dove possibile, le righe campione di ui-spec §3
/// 4.1 (History): 02 AGO Lo Stagnone WING PB 8.42 M, 31 LUG Punta San
/// Teodoro KITE 6.10 M, 28 LUG Lo Stagnone WING 7.82 M, 26 LUG dimmed NO
/// JUMPS — ma le date sono relative a "adesso", non fisse, come richiesto
/// ("vary dates over the last month"). **Quei numeri sono gli input del
/// seed, non ciò che le schermate mostrano**: da E2.5 `jump_refiner.dart`
/// fonde la stima barometrica con quella balistica dell'airtime, quindi le
/// schermate leggono 8,96 / 6,06 / 7,94 M. La divergenza dai mockup è
/// ratificata nelle «Note di coordinamento fra epic» del piano
/// `docs/superpowers/plans/2026-09-04-kite-release-readiness.md`. Le metriche secondarie (foil ratio,
/// pump/min, gybes) NON sono forzate a combaciare col mock di design: sono
/// dati REALI calcolati dal motore metriche su un percorso sintetico
/// plausibile, non i valori campione MOCK di `data/mock/`.
library;

import 'dart:math';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show kDebugMode;

import '../data/db.dart';
import '../domain/imu_window.dart';
import '../domain/jump.dart';
import '../domain/session_summary.dart';
import '../domain/sport.dart';
import '../domain/track_point.dart';
import '../domain/watch_payload.dart';
import '../metrics/metrics_engine.dart';

/// Prefisso di TUTTI gli id inseriti dal seed (sessioni e gear): unica
/// chiave per riconoscerli e rimuoverli fuori dal debug (N177).
const String kDevSeedIdPrefix = 'dev-seed-';

/// Rimuove ogni riga del seed (sessioni, gear, link, outbox) — chiamata da
/// `main()` in ogni build NON debug, perché un device passato da `flutter
/// run` a una build Ad Hoc condivide lo stesso DB `kite` e avrebbe 4
/// sessioni finte pubblicabili. Ritorna il numero di sessioni rimosse.
Future<int> purgeDevSeedData(KiteDb db) {
  final String pattern = '$kDevSeedIdPrefix%';
  return db.transaction(() async {
    await (db.delete(db.sessionGear)
          ..where((t) => t.sessionId.like(pattern) | t.gearId.like(pattern)))
        .go();
    await (db.delete(db.gearItems)..where((t) => t.id.like(pattern))).go();
    await (db.delete(db.syncOutbox)..where((t) => t.refId.like(pattern))).go();
    return (db.delete(db.sessions)..where((t) => t.id.like(pattern))).go();
  });
}

/// Se il DB è vuoto, ingesta le 4 sessioni seed (+ il quiver gear seed sotto).
/// No-op fuori da `kDebugMode` e no-op se il DB ha già almeno una sessione
/// (mai duplicare dati reali dell'utente con dati sintetici).
Future<void> seedDevDataIfEmpty(KiteDb db) async {
  if (!kDebugMode) return;
  if (await db.sessionDao.hasAnySession()) return;

  for (final seed in buildDevSeedSessions(DateTime.now())) {
    final analyzed = analyzeSession(seed.payload);
    await db.sessionDao.insertFullSession(
      summary: seed.payload.summary,
      metrics: analyzed.metrics,
      cleanedTrack: analyzed.cleanedTrack,
      spotName: seed.spotName,
    );
  }

  await _seedDevGear(db);
}

/// Additive dev-only quiver seed for S10 Gear quiver (ui-spec §3 9.1) —
/// `GearItems`/`SessionGear` started genuinely empty (no gear seed existed
/// before this function), so the Gear screen had nothing real to roll up in
/// debug. Guarded by the exact same "only when the session table was empty"
/// gate as the 4 sessions above (this is only ever called from inside that
/// gate in [seedDevDataIfEmpty]) — never duplicates onto a real user's data.
///
/// 4 items, names matching ui-spec §3 9.1's sample quiver one-to-one:
/// - `Duotone Slick 6.0` (wing) — linked to *both* seeded wing sessions
///   (`dev-seed-wing-pb`, the all-time-PB session, and `dev-seed-wing-2`),
///   so it comes out as the real most-used-by-hours item with a real PB —
///   matching the mockup's featured card — instead of a hardcoded "featured"
///   flag.
/// - `Duotone Slick 4.5` (wing) — deliberately left unlinked to any session:
///   a genuinely under-used item, so the Gear screen's recommendation
///   footnote has a real (if extreme — 0 sessions) "under-used" example
///   instead of a fabricated session count.
/// - `Armstrong HA 1120` (foil) — `'foil'` is a new `GearItems.kind` value;
///   the column is plain text with only `'kite'|'wing'|'board'` documented
///   in `db.dart`'s comment, nothing schema-enforced, so this is additive,
///   not a schema change. Linked to `dev-seed-wing-2` (plausible: foiled
///   that session, not the PB session — keeps `dev-seed-wing-pb`'s own gear
///   links to exactly one item, matching `test/data/session_providers_test
///   .dart`'s pre-existing fixture shape as closely as possible).
/// - `North Reach 9.0` (kite) — the mockup's "retired" row. `GearItems` has
///   no retired column, so it's seeded and rendered exactly like every other
///   item — the Gear screen documents that gap for fase 2 rather than
///   inventing a naming convention to fake it. Linked to `dev-seed-kite-1`.
Future<void> _seedDevGear(KiteDb db) async {
  Future<void> gear(String id, String kind, String name, String sizeLabel) =>
      db
          .into(db.gearItems)
          .insert(
            GearItemsCompanion.insert(
              id: id,
              kind: kind,
              name: name,
              sizeLabel: sizeLabel,
            ),
          );
  Future<void> link(String sessionId, String gearId) => db
      .into(db.sessionGear)
      .insert(SessionGearCompanion.insert(sessionId: sessionId, gearId: gearId));

  await gear('dev-seed-gear-wing-60', 'wing', 'Duotone Slick 6.0', '6.0');
  await gear('dev-seed-gear-wing-45', 'wing', 'Duotone Slick 4.5', '4.5');
  await gear('dev-seed-gear-foil-1120', 'foil', 'Armstrong HA 1120', '1120');
  await gear('dev-seed-gear-kite-90', 'kite', 'North Reach 9.0', '9.0');

  await link('dev-seed-wing-pb', 'dev-seed-gear-wing-60');
  await link('dev-seed-wing-2', 'dev-seed-gear-wing-60');
  await link('dev-seed-wing-2', 'dev-seed-gear-foil-1120');
  await link('dev-seed-kite-1', 'dev-seed-gear-kite-90');
}

class DevSeedSession {
  const DevSeedSession(this.payload, this.spotName);

  final WatchPayload payload;
  final String spotName;
}

/// Le 4 sessioni seed, relative a [now] così ogni avvio in debug le vede
/// "nell'ultimo mese" indipendentemente da quando gira. Funzione pura
/// (nessun accesso a `DateTime.now()` al suo interno) per essere testabile
/// con una data fissa.
List<DevSeedSession> buildDevSeedSessions(DateTime now) {
  DateTime daysAgoAt(int daysAgo, int hour, int minute) {
    final DateTime d = now.subtract(Duration(days: daysAgo));
    return DateTime(d.year, d.month, d.day, hour, minute);
  }

  return [
    // 02 AGO (ieri) — Lo Stagnone, WING, 2h21: il salto "hero" che
    // riproduce l'altezza/airtime campione di ui-spec 3.1/3.2 (8.42 M,
    // 2.94 S), atterraggio pulito (1.8G, non hard-landing).
    _buildJumpSession(
      id: 'dev-seed-wing-pb',
      sport: Sport.wing,
      startedAt: daysAgoAt(1, 15, 10),
      spotName: 'Lo Stagnone',
      totalS: 8460,
      jumpHeightM: 8.42,
      jumpAirtimeMs: 2940,
      jumpLandingG: 1.8,
      cruiseSpeedMs: 5.0,
      baseBaroM: 0.6,
      cruiseVertRmsG: 0.05,
    ),
    // 31 LUG — Punta San Teodoro, KITE, 1h48.
    _buildJumpSession(
      id: 'dev-seed-kite-1',
      sport: Sport.kite,
      startedAt: daysAgoAt(3, 13, 0),
      spotName: 'Punta San Teodoro',
      totalS: 6480,
      jumpHeightM: 6.10,
      jumpAirtimeMs: 2200,
      jumpLandingG: 2.6,
      cruiseSpeedMs: 12.0,
      baseBaroM: 0,
      cruiseVertRmsG: 0.15,
    ),
    // 28 LUG — Lo Stagnone, WING, 3h02.
    _buildJumpSession(
      id: 'dev-seed-wing-2',
      sport: Sport.wing,
      startedAt: daysAgoAt(6, 9, 30),
      spotName: 'Lo Stagnone',
      totalS: 10920,
      jumpHeightM: 7.82,
      jumpAirtimeMs: 2600,
      jumpLandingG: 1.6,
      cruiseSpeedMs: 5.0,
      baseBaroM: 0.6,
      cruiseVertRmsG: 0.05,
    ),
    // 26 LUG — sessione corta senza salti, dimmed/NO JUMPS in History.
    _buildNoJumpSession(
      id: 'dev-seed-no-jump',
      sport: Sport.kite,
      startedAt: daysAgoAt(8, 11, 0),
      spotName: 'Lo Stagnone',
      totalS: 2520,
      cruiseSpeedMs: 3.0,
      cruiseVertRmsG: 0.1,
    ),
  ];
}

/// Ripercorre lat/lon/IMU un secondo alla volta — stessa forma del walker
/// di `test/fixtures/synth.dart`, non condivisibile da lì (test-only).
class _Walker {
  double lat = 43.0;
  double lon = 10.0;
  int tMs = 0;
  final List<TrackPoint> track = [];
  final List<ImuWindow> imu = [];

  void step({
    required double speedMs,
    required double headingDeg,
    double vertPeakG = 1.0,
    double vertRmsG = 0.15,
    double baroAltM = 0.0,
  }) {
    final double h = headingDeg * pi / 180;
    lat += speedMs * cos(h) / 111111;
    lon += speedMs * sin(h) / (111111 * cos(lat * pi / 180));
    track.add(
      TrackPoint(
        tMs: tMs,
        lat: lat,
        lon: lon,
        speedMs: speedMs,
        accuracyM: 5,
        baroAltM: baroAltM,
      ),
    );
    imu.add(
      ImuWindow(
        tMs: tMs,
        vertPeakG: vertPeakG,
        vertRmsG: vertRmsG,
        baroAltM: baroAltM,
      ),
    );
    tMs += 1000;
  }
}

/// Inserisce un salto "su misura" con 4 step (decollo/apice/discesa/
/// atterraggio). Baseline e picco baro sono impostati così che la stima
/// barometrica valga [heightM] e la stima on-device passata sia la stessa,
/// quindi la fusione barometrica restituisce esattamente [heightM]; il
/// valore finale che il motore mostra è però diverso, perché
/// `jump_refiner.dart` lo fonde con la stima balistica dell'airtime e lo
/// limita al tetto di plausibilità (`kJumpMaxBallisticRatio` volte la
/// balistica del volo massimo compatibile, `airtimeMs +
/// kJumpFreefallLatencyMaxMs`). Gli 8,42 m seminati qui escono a 8,96 m. I
/// tre salti restano sotto il tetto (p.es. 8,42 m con 2940 ms di volo, tetto
/// ≈ 21,8 m) e la velocità di crociera degli step supera `kJumpMinTakeoffSpeedMs`,
/// quindi il sanity check GPS non li scarta. Il picco G di atterraggio
/// ([landingPeakG]) cade nello step finale, dentro la finestra di
/// atterraggio del refiner per costruzione (valido per airtimeMs nel range
/// 1000–3500ms — i tre casi d'uso qui rientrano tutti).
Jump _insertJump(
  _Walker w, {
  required double heightM,
  required int airtimeMs,
  required double landingPeakG,
  required double cruiseSpeedMs,
  required double headingDeg,
  required double baseBaroM,
}) {
  final int takeoffMs = w.tMs;
  w.step(
    speedMs: cruiseSpeedMs,
    headingDeg: headingDeg,
    vertPeakG: 4.5,
    vertRmsG: 0.1,
    baroAltM: baseBaroM,
  );
  w.step(
    speedMs: cruiseSpeedMs * 0.9,
    headingDeg: headingDeg,
    vertPeakG: 1.2,
    vertRmsG: 0.05,
    baroAltM: baseBaroM + heightM,
  );
  w.step(
    speedMs: cruiseSpeedMs * 0.85,
    headingDeg: headingDeg,
    vertPeakG: 1.0,
    vertRmsG: 0.1,
    baroAltM: baseBaroM + heightM * 0.3,
  );
  w.step(
    speedMs: cruiseSpeedMs,
    headingDeg: headingDeg,
    vertPeakG: landingPeakG,
    vertRmsG: 0.2,
    baroAltM: baseBaroM,
  );
  return Jump(
    tTakeoffMs: takeoffMs,
    airtimeMs: airtimeMs,
    heightM: heightM,
    landingPeakG: landingPeakG,
  );
}

DevSeedSession _buildJumpSession({
  required String id,
  required Sport sport,
  required DateTime startedAt,
  required String spotName,
  required int totalS,
  required double jumpHeightM,
  required int jumpAirtimeMs,
  required double jumpLandingG,
  required double cruiseSpeedMs,
  required double baseBaroM,
  required double cruiseVertRmsG,
}) {
  final _Walker w = _Walker();
  final int totalMs = totalS * 1000;
  final int halfMs = totalMs ~/ 2;

  while (w.tMs < halfMs) {
    w.step(
      speedMs: cruiseSpeedMs,
      headingDeg: 90.0,
      vertRmsG: cruiseVertRmsG,
      baroAltM: baseBaroM,
    );
  }
  final Jump jump = _insertJump(
    w,
    heightM: jumpHeightM,
    airtimeMs: jumpAirtimeMs,
    landingPeakG: jumpLandingG,
    cruiseSpeedMs: cruiseSpeedMs,
    headingDeg: 90.0,
    baseBaroM: baseBaroM,
  );
  while (w.tMs < totalMs) {
    w.step(
      speedMs: cruiseSpeedMs,
      headingDeg: 270.0,
      vertRmsG: cruiseVertRmsG,
      baroAltM: baseBaroM,
    );
  }

  final WatchPayload payload = WatchPayload(
    summary: SessionSummary(
      id: id,
      sport: sport,
      startedAt: startedAt,
      durationS: w.tMs ~/ 1000,
    ),
    track: w.track,
    imu: w.imu,
    jumpsOnDevice: [jump],
  );
  return DevSeedSession(payload, spotName);
}

DevSeedSession _buildNoJumpSession({
  required String id,
  required Sport sport,
  required DateTime startedAt,
  required String spotName,
  required int totalS,
  required double cruiseSpeedMs,
  required double cruiseVertRmsG,
}) {
  final _Walker w = _Walker();
  final int totalMs = totalS * 1000;
  while (w.tMs < totalMs) {
    w.step(speedMs: cruiseSpeedMs, headingDeg: 90.0, vertRmsG: cruiseVertRmsG);
  }
  final WatchPayload payload = WatchPayload(
    summary: SessionSummary(
      id: id,
      sport: sport,
      startedAt: startedAt,
      durationS: w.tMs ~/ 1000,
    ),
    track: w.track,
    imu: w.imu,
    jumpsOnDevice: const [],
  );
  return DevSeedSession(payload, spotName);
}
