/// Dopo ogni ingest dal watch — e a ogni ritorno in foreground, per le
/// sessioni rimaste indietro — risolve lo spot dal primo fix GPS e, se lo
/// trova, salva anche uno snapshot delle condizioni all'ora della sessione.
/// È l'unico writer automatico di `sessions.spot_id`/`spot_name`/
/// `conditions_json` (audit 13, N45/N88) — l'utente può sempre sovrascriverli
/// dall'editor di Session Detail (E4.5), e questa classe non tocca mai uno
/// spot già scelto: la scelta umana vince.
///
/// **Perché non basta un colpo solo all'ingest** (fix round 1, Rilievo 1): il
/// caso normale sul campo è il watch sincronizzato in spiaggia con il
/// telefono senza dati. Lì `nearest`/`conditionsAt` falliscono, e prima di
/// [enrichPending] la sessione restava senza spot né condizioni *per sempre*.
/// Ora ogni avvio e ogni `AppLifecycleState.resumed` ripassa sulle sessioni
/// con spot o condizioni mancanti ([SessionDao.idsNeedingEnrichment]), con
/// [_attempted] a evitare di ribattere sulla stessa sessione più volte nello
/// stesso processo quando la risposta è già arrivata ed era "nessuno spot
/// noto abbastanza vicino".
///
/// La stessa passata recupera le sessioni **già** arricchite ma rimaste con
/// le manovre non classificate — quelle scritte prima che il vento reale
/// esistesse (N222): hanno lo snapshot condizioni, quindi la direzione del
/// vento è nota, e vengono rietichettate senza toccare la rete né la
/// traccia. Le pubblicate no: sono immutabili (§4.2) e la nota di
/// provenienza in Session Detail dice che il vento è noto ma non applicato
/// alle manovre di quella sessione.
///
/// Best-effort per costruzione: gira fuori dal percorso critico e ogni
/// fallimento è loggato e ignorato — una sessione senza rete resta comunque
/// salvata e visibile.
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/kite_log.dart';
import '../domain/session_conditions.dart';
import '../domain/session_metrics.dart';
import '../domain/session_wind.dart';
import '../domain/track_codec.dart';
import '../domain/track_point.dart';
import '../metrics/metrics_engine.dart';
import '../metrics/wind.dart';
import 'community/spot_repository.dart';
import 'community/weather_providers.dart';
import 'db.dart';
import 'providers.dart';
import 'remote/supabase_providers.dart';
import 'session_dao.dart';
import 'sync/sync_service.dart';

class SessionEnricher {
  SessionEnricher({
    required this.db,
    required this.sync,
    this.spots,
    this.weather,
  });

  final KiteDb db;

  /// Le scritture passano da [SyncService.saveEnrichment], mai dritte al
  /// DAO: solo lì `clientUpdatedAt` viene bumpato e, se la sessione è già
  /// pubblicata, viene accodato l'`update_session_meta` che porta spot e
  /// condizioni anche sul record remoto.
  final SyncService sync;

  final SpotRepository? spots;
  final SessionConditionsSource? weather;

  /// Sessioni già arrivate a una conclusione in questo processo: o sono
  /// state arricchite, o la risposta è stata "niente da scrivere" (nessuno
  /// spot noto entro il raggio, nessuna ora di forecast utile). Non è una
  /// cache di errori: un tentativo che *lancia* non entra qui, così il
  /// prossimo foreground lo ritenta. Si azzera con il processo, quindi anche
  /// i casi conclusi vengono riprovati al prossimo avvio.
  final Set<String> _attempted = <String>{};

  /// Passata su tutte le sessioni a cui manca ancora spot o condizioni.
  /// Chiamata all'avvio e a ogni ritorno in foreground da `main.dart`.
  Future<void> enrichPending({int limit = 20}) async {
    if (spots == null) return;
    try {
      final List<String> ids = await db.sessionDao.idsNeedingEnrichment(
        limit: limit,
      );
      for (final String id in ids) {
        if (_attempted.contains(id)) continue;
        await enrich(id);
      }
    } catch (e, st) {
      KiteLog.w(
        'session',
        'riprova arricchimento fallita',
        error: e,
        stackTrace: st,
      );
    }
  }

  Future<void> enrich(String sessionId) async {
    if (spots == null) return; // offline: niente da risolvere, niente da scrivere.
    try {
      await _enrichOnce(sessionId);
      _attempted.add(sessionId);
    } catch (e, st) {
      KiteLog.w(
        'session',
        'enrichment fallito per $sessionId, si ritenta al prossimo foreground',
        error: e,
        stackTrace: st,
      );
    }
  }

  /// Il lavoro vero. Ogni `return` qui dentro è una conclusione (non c'è
  /// altro da fare per questa sessione, ora); ogni eccezione risale a
  /// [enrich], che la logga e lascia la sessione nella coda di riprova.
  Future<void> _enrichOnce(String sessionId) async {
    final SpotRepository spotRepo = spots!;
    final SessionMeta? meta = await db.sessionDao.metaById(sessionId);
    if (meta == null) return;

    String? spotId = meta.spotId;
    if (spotId == null) {
      final String? trackJson = await db.sessionDao.trackJsonById(sessionId);
      if (trackJson == null) return;
      final List<TrackPoint> track = decodeTrack(trackJson);
      if (track.isEmpty) return;
      final TrackPoint first = track.first;

      final SpotMatch? match = await spotRepo.nearest(
        lat: first.lat,
        lon: first.lon,
      );
      if (match == null) return;

      spotId = match.info.id;
      await sync.saveEnrichment(
        sessionId,
        spotId: spotId,
        // Solo se l'utente non ha già scritto un nome a mano.
        spotName: meta.spotName == null ? match.info.name : null,
      );
    }

    final String? savedConditions = meta.conditionsJson;
    if (savedConditions != null) {
      // Le condizioni ci sono già (build precedente a N222, o riga
      // arricchita e mai rietichettata): niente da chiedere al meteo, ma le
      // manovre possono essere ancora senza vento. Si recuperano da qui,
      // senza rete e senza riscrivere nulla se sono già etichettate.
      await _relabelFromSavedConditions(sessionId, meta, savedConditions);
      return;
    }
    final SessionConditionsSource? weatherSource = weather;
    if (weatherSource == null) return;
    final SessionConditions? conditions = await weatherSource.conditionsAt(
      spotId,
      meta.startedAt.toUtc(),
    );
    if (conditions == null) return;
    await sync.saveEnrichment(
      sessionId,
      conditionsJson: jsonEncode(conditions.toJson()),
    );
    await _relabelWithWind(sessionId, conditions.dirDeg.toDouble());
  }

  /// Backfill delle sessioni che hanno già lo snapshot condizioni ma non il
  /// vento nelle metriche: senza questo, una riga arricchita da una build
  /// precedente resterebbe per sempre con le manovre non classificate,
  /// mentre il quad WIND/GUST/DIR della stessa schermata mostra la
  /// direzione dal forecast salvato — la schermata affermerebbe e negherebbe
  /// di conoscere il vento (fix round 1).
  ///
  /// Una sessione già pubblicata resta immutabile: `replaceMetrics` non la
  /// tocca e la nota di provenienza lo dice al posto suo.
  Future<void> _relabelFromSavedConditions(
    String sessionId,
    SessionMeta meta,
    String conditionsJson,
  ) async {
    try {
      final SessionMetrics metrics = SessionMetrics.fromJson(
        (jsonDecode(meta.metricsJson) as Map).cast<String, dynamic>(),
        version: meta.metricsVersion,
      );
      if (metrics.wind != null) return; // già etichettate con vento reale
      final SessionConditions conditions = SessionConditions.fromJson(
        (jsonDecode(conditionsJson) as Map).cast<String, dynamic>(),
      );
      await _relabelWithWind(sessionId, conditions.dirDeg.toDouble());
    } catch (e, st) {
      KiteLog.w(
        'session',
        'condizioni o metriche illeggibili per $sessionId: '
            'manovre lasciate non classificate',
        error: e,
        stackTrace: st,
      );
    }
  }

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
      KiteLog.w(
        'session',
        'vento arrivato dopo la pubblicazione di $sessionId: '
            'manovre non etichettate (sessione immutabile)',
      );
    }
  }
}

/// `null` quando il backend non è configurato: senza `spots` non c'è nulla da
/// risolvere e senza [SyncService] non c'è modo di far arrivare la scrittura
/// al record remoto — la sessione resta locale e completa comunque.
final sessionEnricherProvider = Provider<SessionEnricher?>((ref) {
  final SpotRepository? spots = ref.watch(spotRepositoryProvider);
  final SyncService? sync = ref.watch(syncServiceProvider);
  if (spots == null || sync == null) return null;
  return SessionEnricher(
    db: ref.watch(kiteDbProvider),
    sync: sync,
    spots: spots,
    weather: ref.watch(weatherRepositoryProvider),
  );
});
