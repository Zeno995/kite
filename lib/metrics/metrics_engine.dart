import '../domain/maneuver.dart';
import '../domain/session_metrics.dart';
import '../domain/session_wind.dart';
import '../domain/sport.dart';
import '../domain/track_point.dart';
import '../domain/watch_payload.dart';
import 'clean_track.dart';
import 'error_detector.dart';
import 'foil_metrics.dart';
import 'imu_index.dart';
import 'jump_refiner.dart';
import 'maneuver_detector.dart';
import 'track_analysis.dart';
import 'upwind.dart';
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
  // Una sola `TrackAnalysis` (heading, asse, statistiche di velocità) e un
  // solo `ImuIndex` per sessione, condivisi da tutti i detector qui sotto:
  // prima venivano ricalcolati fino a quattro volte e le finestre IMU
  // scansionate per intero a ogni salto/manovra (N266).
  final TrackAnalysis analysis = TrackAnalysis.of(track);
  final ImuIndex imuIndex = ImuIndex(payload.imu);
  final SessionWind? wind = resolveSessionWind(
    track: track,
    forecastFromDeg: forecastWindFromDeg,
    travelAxisDeg: analysis.travelAxisDeg,
  );
  final jumps = refineJumps(
      onDevice: payload.jumpsOnDevice,
      imu: payload.imu,
      track: track,
      imuIndex: imuIndex);
  final List<Maneuver> maneuvers =
      detectManeuvers(track, wind: wind, analysis: analysis);
  // Una sola passata di bolina per sessione: la stessa statistica alimenta
  // la metrica persistita e l'issue `lowUpwindVmg`.
  final UpwindStats? upwind = wind == null
      ? null
      : computeUpwindStats(
          track: track,
          wind: wind,
          analysis: analysis,
          excludeRanges: <(int, int)>[
            for (final Maneuver m in maneuvers) (m.tStartMs, m.tEndMs),
          ],
        );
  final metrics = SessionMetrics(
    speed: analysis.speed,
    jumps: jumps,
    maneuvers: maneuvers,
    // `foil` è null sia per il kite (metrica che non esiste) sia per una
    // sessione wing senza finestre IMU (N319): in entrambi i casi la UI
    // mostra `—`, mai uno zero.
    foil: payload.summary.sport == Sport.wing
        ? computeFoilMetrics(track: track, imu: payload.imu, imuIndex: imuIndex)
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
    // Stesso gate della UI (`UpwindStats.isReliable`): sotto
    // `kMinUpwindPoints` la bolina non è misurata abbastanza per essere
    // mostrata, quindi non viene nemmeno persistita né sincronizzata. Un
    // campione che l'app non mostra non deve poter finire nel coach, nelle
    // statistiche o nel feed (fix round 1).
    upwind: upwind != null && upwind.isReliable ? upwind : null,
  );
  return (metrics: metrics, cleanedTrack: track);
}

/// Riscrive le sole metriche che dipendono dal vento — etichette tack/gybe
/// e issue di bolina — su una sessione già analizzata, quando il vento
/// arriva dopo l'ingest (`SessionEnricher`).
///
/// Le manovre **non** vengono rilevate di nuovo: si prendono quelle già
/// persistite e si aggiunge l'etichetta ([labelManeuvers]), così tempi,
/// velocità di ingresso/uscita ed esito restano identici per costruzione e
/// non per fiducia nella ripetibilità del rilevamento. Rilanciare
/// `detectManeuvers` qui sarebbe stato un ricalcolo su un input diverso da
/// quello dell'ingest — la traccia persistita è arrotondata a 6 decimali di
/// lat/lon e 2 di velocità (`encodeTrackCompact`) — con il rischio di
/// sostituire in blocco manovre misurate e di lasciare le issue conservate
/// (es. `touchdownInTurn`) ancorate a tMs non più esistenti (fix round 1).
///
/// Velocità, salti e foil non dipendono dal vento e non vengono toccati; le
/// issue basate sulle finestre IMU (che non sono persistite) vengono
/// conservate così come sono.
SessionMetrics relabelWithWind({
  required SessionMetrics metrics,
  required List<TrackPoint> cleanedTrack,
  required SessionWind wind,
}) {
  final List<Maneuver> maneuvers = labelManeuvers(
    maneuvers: metrics.maneuvers,
    track: cleanedTrack,
    wind: wind,
  );
  final List<RidingIssue> issues = [
    for (final RidingIssue i in metrics.issues)
      if (i.kind != IssueKind.lowUpwindVmg) i,
  ];
  // L'heading serve una volta sola anche qui: `labelManeuvers` sopra e
  // `computeUpwindStats` sotto altrimenti lo ricalcolerebbero entrambi sulla
  // stessa traccia persistita (N266).
  final UpwindStats upwind = computeUpwindStats(
    track: cleanedTrack,
    wind: wind,
    analysis: TrackAnalysis.of(cleanedTrack),
    excludeRanges: <(int, int)>[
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
    // Stesso gate di `analyzeSession` e della UI: vedi `UpwindStats.isReliable`.
    upwind: upwind.isReliable ? upwind : null,
  );
}
