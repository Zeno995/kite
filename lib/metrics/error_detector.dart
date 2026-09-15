import 'dart:math';

import '../domain/imu_window.dart';
import '../domain/jump.dart';
import '../domain/maneuver.dart';
import '../domain/session_wind.dart';
import '../domain/sport.dart';
import '../domain/track_point.dart';
import 'imu_index.dart';
import 'thresholds.dart';
import 'track_analysis.dart';
import 'upwind.dart';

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

/// [upwind] è la statistica di bolina già calcolata dal motore (una sola
/// passata per sessione, cfr. `metrics_engine.dart`); quando non viene
/// passata e il vento è noto, viene ricalcolata qui sulle stesse esclusioni.
/// [analysis] e [imuIndex] sono gli stessi calcolati una volta sola da
/// `analyzeSession` per l'intera sessione (E2.9, N266): quando assenti
/// (chiamate dirette dai test) vengono ricostruiti qui.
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
  // E2.9: indice condiviso con `refineJumps`/`computeFoilMetrics` invece di
  // filtrare `imu` per intero a ogni manovra (N266).
  final ImuIndex index = imuIndex ?? ImuIndex(imu);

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

  // Il touch-down in virata è un concetto del wingfoil (l'ala tocca l'acqua
  // e il foil smette di volare). Sul kite un calo barometrico di mezzo metro
  // in virata è solo un braccio abbassato: valutarlo produceva un'issue
  // priva di senso, destinata al prompt del coach (N226).
  if (sport == Sport.wing) {
    // ATTENZIONE ai task che riscrivono questo blocco per intero (E2.9 ne
    // porta una copia): le quote di finestra sono opzionali (`ImuWindow`
    // espone `minAltM`/`maxAltM` come `double?` da E2.4) ed entrata e fondo
    // si misurano con lo STESSO stimatore, `minAltM`. Le copie anteriori a
    // E2.4 usano `baroAltM` e qui non compilano; «sistemarle nel modo ovvio»
    // prendendo `maxAltM` in entrata e `minAltM` sul fondo rimetterebbe lo
    // stimatore asimmetrico che produce touch-down mai avvenuti.
    for (final Maneuver m in maneuvers) {
      // Solo le finestre che hanno davvero una quota misurata: senza
      // barometro non esiste nessun touch-down da rilevare.
      final List<ImuWindow> windows = index
          .range(m.tStartMs, m.tEndMs)
          .where((ImuWindow w) => w.minAltM != null)
          .toList();
      if (windows.length < 2) continue;
      // Entrata e fondo si misurano con lo STESSO stimatore, il minimo della
      // finestra. Prendere il massimo in entrata e il minimo sul fondo
      // sommerebbe le due code dell'oscillazione barometrica dentro il
      // secondo (`maxAltM >= baroAltM >= minAltM` per costruzione), e con
      // `kTurnTouchdownDropM` = 0,5 m basterebbe il rumore di due letture a
      // ~1 Hz per mostrare all'utente un «touch-down in virata» mai avvenuto.
      // Min contro min cancella il rumore intra-secondo: la stima è
      // conservativa e semmai perde un touch-down che inizia già dentro la
      // finestra d'entrata — un falso negativo, non un numero inventato.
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
              analysis: analysis,
              excludeRanges: <(int, int)>[
                for (final Maneuver m in maneuvers) (m.tStartMs, m.tEndMs),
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
