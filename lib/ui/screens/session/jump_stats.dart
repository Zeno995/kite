/// Statistiche derivate del Jump replay, estratte dallo screen (N255): sono
/// scansioni O(sessioni × salti) e O(log N) sulla traccia, da eseguire una
/// volta per dato — mai a ogni frame di animazione.
library;

import '../../../data/session_providers.dart';
import '../../../domain/jump.dart';
import '../../../domain/track_point.dart';
import '../../foundation/format.dart';
import '../../foundation/track_geometry.dart';

/// Miglior altezza fra tutti gli *altri* salti, inclusi quelli della stessa
/// sessione. Identifica "questo salto" con (sessionId, tTakeoffMs) perché
/// [Jump] non ha un id proprio. `null` se non esiste nessun altro salto.
double? previousBestExcludingJump(
  List<SessionListItem> allSessions,
  String sessionId,
  Jump thisJump,
) {
  double? best;
  for (final SessionListItem s in allSessions) {
    for (final Jump j in s.metrics.jumps) {
      if (s.id == sessionId && j.tTakeoffMs == thisJump.tTakeoffMs) continue;
      if (best == null || j.heightM > best) best = j.heightM;
    }
  }
  return best;
}

/// Velocità (kt) al punto di traccia più vicino a [tTakeoffMs] — ricerca
/// binaria invece del `reduce` lineare di prima. `null` su traccia vuota,
/// così il chiamante omette la tile invece di mostrare un valore inventato.
double? popSpeedKtAt(List<TrackPoint> track, int tTakeoffMs) {
  final int i = nearestTrackIndex(track, tTakeoffMs);
  return i < 0 ? null : track[i].speedMs * kMsToKt;
}
