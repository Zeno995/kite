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
      // `tTakeoffMs + airtimeMs` è un limite inferiore dell'atterraggio, non
      // l'atterraggio: dopo N227 `airtimeMs` misura il solo volo e la latenza
      // spike→freefall (fino a 500 ms) non viaggia nel payload — vedi la
      // sezione «Ancora temporale» nel doc di `refineJumps`. L'issue è quindi
      // ancorata fino a mezzo secondo prima dell'impatto reale. A51 (la
      // finestra di atterraggio che ingloba lo stacco) è chiuso nel task
      // E2.4; la correzione piena dell'ancora richiede l'istante di freefall
      // nel payload (`schemaVersion 2`, fuori da E3) e resta aperta.
      issues.add(RidingIssue(
          kind: IssueKind.hardLanding, tMs: j.tTakeoffMs + j.airtimeMs));
    }
  }

  // ATTENZIONE ai task che riscrivono questo blocco per intero (E2.7, E2.8 e
  // E2.9 ne portano una copia letterale): quelle copie sono anteriori a E2.4
  // — usano `windows.first.baroAltM` contro `min(baroAltM)`, senza filtro
  // sulle finestre senza quota. Applicarle alla lettera non compilerebbe
  // (`baroAltM` è `double?` da E2.4) e, corrette a mano nel modo ovvio,
  // rimetterebbero lo stimatore asimmetrico che produce touch-down mai
  // avvenuti. Il codice giusto è questo.
  for (final Maneuver m in maneuvers) {
    // Solo le finestre che hanno davvero una quota misurata: senza barometro
    // non esiste nessun touch-down da rilevare.
    final List<ImuWindow> windows = imu
        .where((ImuWindow w) =>
            w.tMs >= m.tStartMs && w.tMs <= m.tEndMs && w.minAltM != null)
        .toList();
    if (windows.length < 2) continue;
    // Entrata e fondo si misurano con lo STESSO stimatore, il minimo della
    // finestra. Prendere il massimo in entrata e il minimo sul fondo
    // sommerebbe le due code dell'oscillazione barometrica dentro il secondo
    // (`maxAltM >= baroAltM >= minAltM` per costruzione), e con
    // `kTurnTouchdownDropM` = 0,5 m basterebbe il rumore di due letture a
    // ~1 Hz per mostrare all'utente un «touch-down in virata» mai avvenuto.
    // Min contro min cancella il rumore intra-secondo: la stima è
    // conservativa e semmai perde un touch-down che inizia già dentro la
    // finestra d'entrata — un falso negativo, non un numero inventato.
    final double entryAlt = windows.first.minAltM!;
    final double minAlt =
        windows.map((ImuWindow w) => w.minAltM!).reduce(min);
    if (entryAlt - minAlt >= kTurnTouchdownDropM) {
      issues.add(RidingIssue(kind: IssueKind.touchdownInTurn, tMs: m.tStartMs));
    }
  }

  if (track.length >= 12) {
    final windDeg = (estimateTravelAxisDeg(track) + 90) % 360;
    // Esclude i punti in manovra: sui bordi dritti (90° dal vento stimato,
    // fuori dal cono di bolina) non c'è mai "vera" bolina, quindi senza
    // esclusione i soli punti in cono sarebbero quelli delle virate lente,
    // che confrontati con la velocità media di sessione danno un rapporto
    // strutturalmente basso e un falso positivo (vedi thresholds.dart).
    final excludeRanges = [
      for (final m in maneuvers) (m.tStartMs, m.tEndMs),
    ];
    final stats = upwindVmgStats(track, windDeg, excludeRanges: excludeRanges);
    final avg = computeSpeedStats(track).avgMovingSpeedMs;
    if (stats.count >= kMinUpwindPoints &&
        stats.vmgMs > 0 &&
        avg > 0 &&
        stats.vmgMs / avg < kLowVmgRatio) {
      issues.add(RidingIssue(kind: IssueKind.lowUpwindVmg, tMs: 0));
    }
  }

  return issues;
}
