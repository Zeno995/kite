/// Dopo ogni ingest dal watch: risolve lo spot dal primo fix GPS e, se lo
/// trova, salva anche uno snapshot delle condizioni all'ora della sessione.
/// È l'unico writer automatico di `sessions.spot_id`/`spot_name`/
/// `conditions_json` (audit 13, N45/N88) — l'utente può sempre sovrascriverli
/// dall'editor di Session Detail (E4.5), e questa classe non tocca mai una
/// sessione che ha già uno spot: la scelta umana vince.
///
/// Best-effort per costruzione: gira dopo l'ingest, fuori dal percorso
/// critico, e ogni fallimento è loggato e ignorato — una sessione senza rete
/// resta comunque salvata e visibile.
library;

import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/kite_log.dart';
import '../domain/session_conditions.dart';
import '../domain/track_codec.dart';
import '../domain/track_point.dart';
import 'community/spot_repository.dart';
import 'community/weather_providers.dart';
import 'db.dart';
import 'providers.dart';
import 'session_dao.dart';

class SessionEnricher {
  SessionEnricher({required this.db, this.spots, this.weather});

  final KiteDb db;
  final SpotRepository? spots;
  final SessionConditionsSource? weather;

  Future<void> enrich(String sessionId) async {
    final SpotRepository? spotRepo = spots;
    if (spotRepo == null) return; // offline: niente da risolvere, niente da scrivere.
    try {
      final SessionMeta? meta = await db.sessionDao.metaById(sessionId);
      if (meta == null || meta.spotId != null) return;

      final String? trackJson = await db.sessionDao.trackJsonById(sessionId);
      if (trackJson == null) return;
      final List<TrackPoint> track = decodeTrack(trackJson);
      if (track.isEmpty) return;
      final TrackPoint first = track.first;

      final SpotMatch? match = await spotRepo.nearest(lat: first.lat, lon: first.lon);
      if (match == null) return;

      await db.sessionDao.updateAnnotations(
        id: sessionId,
        spotId: Value(match.info.id),
        // Solo se l'utente non ha già scritto un nome a mano.
        spotName: meta.spotName == null ? Value(match.info.name) : const Value.absent(),
      );

      final SessionConditionsSource? weatherSource = weather;
      if (weatherSource == null) return;
      final SessionConditions? conditions = await weatherSource.conditionsAt(
        match.info.id,
        meta.startedAt.toUtc(),
      );
      if (conditions == null) return;
      await db.sessionDao.updateAnnotations(
        id: sessionId,
        conditionsJson: Value(jsonEncode(conditions.toJson())),
      );
    } catch (e, st) {
      KiteLog.w('session', 'enrichment fallito per $sessionId', error: e, stackTrace: st);
    }
  }
}

/// `null` quando il backend non è configurato: senza `spots` non c'è nulla da
/// risolvere e la sessione resta locale e completa comunque.
final sessionEnricherProvider = Provider<SessionEnricher?>((ref) {
  final SpotRepository? spots = ref.watch(spotRepositoryProvider);
  if (spots == null) return null;
  return SessionEnricher(
    db: ref.watch(kiteDbProvider),
    spots: spots,
    weather: ref.watch(weatherRepositoryProvider),
  );
});
