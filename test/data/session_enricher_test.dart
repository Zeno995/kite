import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/community/spot_repository.dart';
import 'package:kite/data/community/weather_providers.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/session_enricher.dart';
import 'package:kite/data/sync/sync_api.dart';
import 'package:kite/data/sync/sync_service.dart';
import 'package:kite/domain/maneuver.dart';
import 'package:kite/domain/session_conditions.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/metrics/metrics_engine.dart';

import '../fixtures/fake_sync_api.dart';
import '../fixtures/synth.dart';

/// Uno spot noto e uno solo: `nearby` lo restituisce se cade nel riquadro
/// richiesto, esattamente come farebbe PostgREST con i quattro `gte`/`lte`.
class _FakeSpotApiNearby implements SpotApi {
  _FakeSpotApiNearby({
    required this.id,
    required this.name,
    required this.lat,
    required this.lon,
    this.failFirstCalls = 0,
  });

  final String id;
  final String name;
  final double lat;
  final double lon;

  /// Quante delle prime chiamate a [nearby] devono fallire come farebbe un
  /// telefono senza dati in spiaggia.
  final int failFirstCalls;
  int nearbyCalls = 0;

  Map<String, dynamic> get _row => {'id': id, 'name': name, 'lat': lat, 'lon': lon, 'country': 'IT'};

  @override
  Future<List<Map<String, dynamic>>> nearby({
    required double lat,
    required double lon,
    double deltaDeg = 0.25,
    int limit = 20,
  }) async {
    nearbyCalls++;
    if (nearbyCalls <= failFirstCalls) {
      throw const SocketException('rete assente');
    }
    final bool inBox = (this.lat - lat).abs() <= deltaDeg && (this.lon - lon).abs() <= deltaDeg;
    return inBox ? [_row] : const [];
  }

  @override
  Future<Map<String, dynamic>?> fetchById(String id) async => id == this.id ? _row : null;

  @override
  Future<List<Map<String, dynamic>>> searchByName(String query, {int limit = 20}) async => const [];
}

/// Sorgente condizioni deterministica: restituisce sempre [conditions] e
/// registra per quale spot è stata interrogata.
class _FakeConditions implements SessionConditionsSource {
  _FakeConditions(this.conditions);

  final SessionConditions? conditions;
  final List<String> askedSpotIds = [];

  @override
  Future<SessionConditions?> conditionsAt(String spotId, DateTime instantUtc) async {
    askedSpotIds.add(spotId);
    return conditions;
  }
}

class _ThrowingConditions implements SessionConditionsSource {
  @override
  Future<SessionConditions?> conditionsAt(String spotId, DateTime instantUtc) async =>
      throw StateError('rete assente');
}

Map<String, dynamic> jsonDecodeMap(String s) => (jsonDecode(s) as Map).cast<String, dynamic>();

void main() {
  late KiteDb db;
  late FakeSyncApi api;
  late SyncService sync;
  late String sessionId;
  late DateTime startedAt;
  int tick = 0;

  setUp(() async {
    db = KiteDb(NativeDatabase.memory());
    api = FakeSyncApi();
    tick = 0;
    // `SyncService` vero, non un finto writer: è lui che bumpa
    // `clientUpdatedAt` e accoda l'`update_session_meta`, ed è esattamente il
    // pezzo che mancava. Clock monotono a passi di un secondo così il LWW è
    // deterministico; `autoDrain: false` perché ogni test decide quando
    // drenare.
    sync = SyncService(
      db: db,
      api: api,
      autoDrain: false,
      currentUserId: () => 'user-a',
      now: () => DateTime.utc(2026, 9, 6, 12).add(Duration(seconds: tick++)),
    );
    final SynthSession s = buildKiteSession();
    final analyzed = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(
      summary: s.payload.summary,
      metrics: analyzed.metrics,
      cleanedTrack: analyzed.cleanedTrack,
    );
    sessionId = s.payload.summary.id;
    startedAt = s.payload.summary.startedAt;
  });
  tearDown(() => db.close());

  test('risolve lo spot dal primo fix e salva nome, id e condizioni (A13/N45)', () async {
    final _FakeSpotApiNearby spots = _FakeSpotApiNearby(
      // Il `_Walker` di `synth.dart` parte da (43.0, 10.0), costa toscana:
      // lo spot noto è a poche decine di metri dal primo TrackPoint.
      id: '550e8400-e29b-41d4-a716-446655440000',
      name: 'Talamone',
      lat: 43.0,
      lon: 10.0,
    );
    final _FakeConditions weather = _FakeConditions(
      SessionConditions(
        windKn: 18,
        gustKn: 24,
        dirDeg: 200,
        tempC: 29,
        observedAtUtc: startedAt.toUtc(),
        source: 'open-meteo',
      ),
    );
    final SessionEnricher enricher = SessionEnricher(
      db: db,
      sync: sync,
      spots: SpotRepository(spots),
      weather: weather,
    );

    await enricher.enrich(sessionId);

    final SessionRow row = (await db.sessionDao.sessionById(sessionId))!;
    expect(row.spotId, '550e8400-e29b-41d4-a716-446655440000');
    expect(row.spotName, 'Talamone');
    expect(SessionConditions.fromJson(jsonDecodeMap(row.conditionsJson!)).windKn, 18);
    expect(weather.askedSpotIds, ['550e8400-e29b-41d4-a716-446655440000']);
  });

  test('nessuno spot vicino: nessuna scrittura, nessuna eccezione', () async {
    final SessionEnricher enricher = SessionEnricher(
      db: db,
      sync: sync,
      spots: SpotRepository(_FakeSpotApiNearby(id: 'x', name: 'Milano', lat: 45.46, lon: 9.19)),
      weather: _FakeConditions(null),
    );

    await enricher.enrich(sessionId);

    final SessionRow row = (await db.sessionDao.sessionById(sessionId))!;
    expect(row.spotId, isNull);
    expect(row.conditionsJson, isNull);
  });

  test('meteo non raggiungibile: lo spot viene comunque salvato', () async {
    final SessionEnricher enricher = SessionEnricher(
      db: db,
      sync: sync,
      spots: SpotRepository(
        _FakeSpotApiNearby(
          id: '550e8400-e29b-41d4-a716-446655440000',
          name: 'Talamone',
          lat: 43.0,
          lon: 10.0,
        ),
      ),
      weather: _ThrowingConditions(),
    );

    await enricher.enrich(sessionId);

    final SessionRow row = (await db.sessionDao.sessionById(sessionId))!;
    expect(row.spotName, 'Talamone');
    expect(row.conditionsJson, isNull);
  });

  test('non sovrascrive uno spot già scelto dall\'utente', () async {
    await db.sessionDao.updateAnnotations(
      id: sessionId,
      spotId: const Value('11111111-1111-1111-1111-111111111111'),
      spotName: const Value('Scelto a mano'),
    );
    final SessionEnricher enricher = SessionEnricher(
      db: db,
      sync: sync,
      spots: SpotRepository(
        _FakeSpotApiNearby(
          id: '550e8400-e29b-41d4-a716-446655440000',
          name: 'Talamone',
          lat: 43.0,
          lon: 10.0,
        ),
      ),
      weather: _FakeConditions(null),
    );

    await enricher.enrich(sessionId);

    final SessionRow row = (await db.sessionDao.sessionById(sessionId))!;
    expect(row.spotName, 'Scelto a mano');
  });

  group('riprova (fix round 1, Rilievo 1)', () {
    test('rete assente all\'ingest: enrichPending riprova e completa', () async {
      // Il caso normale sul campo: watch sincronizzato in spiaggia, telefono
      // senza dati. Il primo `nearby` fallisce.
      final _FakeSpotApiNearby spots = _FakeSpotApiNearby(
        id: '550e8400-e29b-41d4-a716-446655440000',
        name: 'Talamone',
        lat: 43.0,
        lon: 10.0,
        failFirstCalls: 1,
      );
      final SessionEnricher enricher = SessionEnricher(
        db: db,
        sync: sync,
        spots: SpotRepository(spots),
        weather: _FakeConditions(
          SessionConditions(
            windKn: 18,
            gustKn: 24,
            dirDeg: 200,
            tempC: 29,
            observedAtUtc: startedAt.toUtc(),
            source: 'open-meteo',
          ),
        ),
      );

      await enricher.enrich(sessionId);
      SessionRow row = (await db.sessionDao.sessionById(sessionId))!;
      expect(row.spotId, isNull, reason: 'il primo tentativo è caduto sulla rete');

      // Ritorno in foreground con la rete: la sessione è ancora in coda.
      await enricher.enrichPending();

      row = (await db.sessionDao.sessionById(sessionId))!;
      expect(row.spotId, '550e8400-e29b-41d4-a716-446655440000');
      expect(row.spotName, 'Talamone');
      expect(row.conditionsJson, isNotNull);
      expect(spots.nearbyCalls, 2);
    });

    test('una conclusione senza errori non viene ribattuta nello stesso processo', () async {
      // Nessuno spot noto vicino: risposta deterministica, non un guasto.
      // Ripassare non deve costare un\'altra chiamata di rete per sessione a
      // ogni foreground.
      final _FakeSpotApiNearby spots = _FakeSpotApiNearby(
        id: 'x',
        name: 'Milano',
        lat: 45.46,
        lon: 9.19,
      );
      final SessionEnricher enricher = SessionEnricher(
        db: db,
        sync: sync,
        spots: SpotRepository(spots),
        weather: _FakeConditions(null),
      );

      await enricher.enrichPending();
      await enricher.enrichPending();

      expect(spots.nearbyCalls, 1);
    });

    test('enrichPending ripassa anche su chi ha lo spot ma non le condizioni', () async {
      await db.sessionDao.updateAnnotations(
        id: sessionId,
        spotId: const Value('550e8400-e29b-41d4-a716-446655440000'),
        spotName: const Value('Talamone'),
      );
      final _FakeConditions weather = _FakeConditions(
        SessionConditions(
          windKn: 21,
          gustKn: 27,
          dirDeg: 205,
          observedAtUtc: startedAt.toUtc(),
          source: 'open-meteo',
        ),
      );
      final SessionEnricher enricher = SessionEnricher(
        db: db,
        sync: sync,
        spots: SpotRepository(
          _FakeSpotApiNearby(id: 'x', name: 'Milano', lat: 45.46, lon: 9.19),
        ),
        weather: weather,
      );

      await enricher.enrichPending();

      final SessionRow row = (await db.sessionDao.sessionById(sessionId))!;
      expect(weather.askedSpotIds, ['550e8400-e29b-41d4-a716-446655440000']);
      expect(SessionConditions.fromJson(jsonDecodeMap(row.conditionsJson!)).windKn, 21);
    });
  });

  group('riparazione del record remoto (fix round 1, Rilievo 2)', () {
    SessionEnricher enricherWithSpot() => SessionEnricher(
      db: db,
      sync: sync,
      spots: SpotRepository(
        _FakeSpotApiNearby(
          id: '550e8400-e29b-41d4-a716-446655440000',
          name: 'Talamone',
          lat: 43.0,
          lon: 10.0,
        ),
      ),
      weather: _FakeConditions(
        SessionConditions(
          windKn: 18,
          gustKn: 24,
          dirDeg: 200,
          tempC: 29,
          observedAtUtc: startedAt.toUtc(),
          source: 'open-meteo',
        ),
      ),
    );

    test('pubblicata prima che l\'arricchimento finisse: l\'outbox la ripara', () async {
      // La corsa reale: l\'utente tocca PUBBLICA appena sincronizzato il
      // watch, il drain legge la riga mentre le chiamate dell\'enricher sono
      // ancora in volo.
      await sync.publishSession(sessionId, 'public');
      await sync.drainOnce();
      expect(api.sessions[sessionId]!.spotId, isNull);
      expect(api.sessions[sessionId]!.conditions, isNull);

      await enricherWithSpot().enrich(sessionId);
      await sync.drainOnce();

      final RemoteSession remote = api.sessions[sessionId]!;
      expect(remote.spotId, '550e8400-e29b-41d4-a716-446655440000');
      expect(remote.conditions!['windKn'], 18);
      expect(remote.visibility, 'public', reason: 'la visibilità non viene toccata');
    });

    test('bumpa clientUpdatedAt, altrimenti il LWW scarterebbe la riparazione', () async {
      await sync.publishSession(sessionId, 'public');
      final DateTime? beforeEnrich =
          (await db.sessionDao.metaById(sessionId))!.clientUpdatedAt;

      await enricherWithSpot().enrich(sessionId);

      final DateTime? afterEnrich =
          (await db.sessionDao.metaById(sessionId))!.clientUpdatedAt;
      expect(afterEnrich!.isAfter(beforeEnrich!), isTrue);
    });

    test('sessione mai pubblicata: scrittura locale, nessuna entry in outbox', () async {
      await enricherWithSpot().enrich(sessionId);

      final SessionRow row = (await db.sessionDao.sessionById(sessionId))!;
      expect(row.spotId, '550e8400-e29b-41d4-a716-446655440000');
      final List<SyncOutboxData> queue = await db.select(db.syncOutbox).get();
      expect(queue, isEmpty);
      expect(api.callLog, isEmpty);
    });
  });

  group('etichette tack/gybe dal vento reale (N222)', () {
    SessionEnricher enricherWithWind() => SessionEnricher(
      db: db,
      sync: sync,
      spots: SpotRepository(
        _FakeSpotApiNearby(
          id: '550e8400-e29b-41d4-a716-446655440000',
          name: 'Talamone',
          lat: 43.0,
          lon: 10.0,
        ),
      ),
      weather: _FakeConditions(
        SessionConditions(
          windKn: 18,
          gustKn: 24,
          dirDeg: 195,
          tempC: 29,
          observedAtUtc: startedAt.toUtc(),
          source: 'open-meteo',
        ),
      ),
    );

    test('quando arrivano le condizioni, le manovre vengono etichettate col vento reale', () async {
      final SessionRow before = (await db.sessionDao.sessionById(sessionId))!;
      final SessionMetrics beforeMetrics = SessionMetrics.fromJson(
        jsonDecodeMap(before.metricsJson),
        version: before.metricsVersion,
      );
      expect(
        beforeMetrics.maneuvers.every((Maneuver m) => m.kind == null),
        isTrue,
      );

      await enricherWithWind().enrich(sessionId);

      final SessionRow after = (await db.sessionDao.sessionById(sessionId))!;
      final SessionMetrics m = SessionMetrics.fromJson(
        jsonDecodeMap(after.metricsJson),
        version: after.metricsVersion,
      );
      expect(m.wind, isNotNull);
      expect(m.wind!.fromDeg, closeTo(180, 12));
      expect(m.maneuvers, isNotEmpty);
      expect(m.maneuvers.every((Maneuver x) => x.kind != null), isTrue);
      // la riga resta leggibile da questa build: metricsVersion è la versione
      // di FORMATO, non un contatore di revisioni
      expect(after.metricsVersion, SessionMetrics.currentVersion);
      // traccia e velocità non toccate
      expect(after.trackJson, before.trackJson);
      expect(m.speed.toJson(), beforeMetrics.speed.toJson());
      // il vento cambia SOLO l'etichetta: le manovre restano quelle
      // misurate all'ingest, anche se la traccia riletta dal DB è
      // arrotondata da encodeTrackCompact (fix round 1)
      expect(m.maneuvers, hasLength(beforeMetrics.maneuvers.length));
      for (int i = 0; i < beforeMetrics.maneuvers.length; i++) {
        final Maneuver b = beforeMetrics.maneuvers[i];
        final Maneuver a = m.maneuvers[i];
        expect(a.tStartMs, b.tStartMs);
        expect(a.tEndMs, b.tEndMs);
        expect(a.success, b.success);
        expect(a.entrySpeedMs, b.entrySpeedMs);
        expect(a.exitSpeedMs, b.exitSpeedMs);
      }
    });

    // Sessione arricchita da una build precedente a N222: le condizioni ci
    // sono già (il quad WIND/GUST/DIR le mostra), le manovre no. Senza
    // questo recupero la schermata direbbe e negherebbe di conoscere il
    // vento per sempre (fix round 1).
    test('condizioni già salvate ma manovre non etichettate: backfill', () async {
      final SessionRow seed = (await db.sessionDao.sessionById(sessionId))!;
      // blob "vecchia build": kind scritti dalla convenzione asse+90°,
      // nessun blocco wind, metricsVersion 2.
      final Map<String, dynamic> v2 = jsonDecodeMap(seed.metricsJson)
        ..remove('wind');
      v2['maneuvers'] = [
        for (final Object? raw in v2['maneuvers'] as List)
          {...(raw as Map).cast<String, dynamic>(), 'kind': 'gybe'},
      ];
      await (db.update(db.sessions)..where((t) => t.id.equals(sessionId)))
          .write(
            SessionsCompanion(
              metricsJson: Value(jsonEncode(v2)),
              metricsVersion: const Value(2),
              conditionsJson: Value(
                jsonEncode(
                  SessionConditions(
                    windKn: 18,
                    gustKn: 24,
                    dirDeg: 195,
                    tempC: 29,
                    observedAtUtc: startedAt.toUtc(),
                    source: 'open-meteo',
                  ).toJson(),
                ),
              ),
            ),
          );

      // la riga entra nella coda di riprova proprio perché il suo blob è di
      // un formato che non può portare il vento
      expect(await db.sessionDao.idsNeedingEnrichment(), contains(sessionId));

      final _FakeConditions weather = _FakeConditions(null);
      await SessionEnricher(
        db: db,
        sync: sync,
        spots: SpotRepository(
          _FakeSpotApiNearby(
            id: '550e8400-e29b-41d4-a716-446655440000',
            name: 'Talamone',
            lat: 43.0,
            lon: 10.0,
          ),
        ),
        weather: weather,
      ).enrich(sessionId);

      final SessionRow after = (await db.sessionDao.sessionById(sessionId))!;
      final SessionMetrics m = SessionMetrics.fromJson(
        jsonDecodeMap(after.metricsJson),
        version: after.metricsVersion,
      );
      expect(m.wind, isNotNull);
      expect(m.maneuvers, isNotEmpty);
      expect(m.maneuvers.every((Maneuver x) => x.kind != null), isTrue);
      expect(after.metricsVersion, SessionMetrics.currentVersion);
      // il forecast era già in casa: nessuna chiamata meteo per recuperarlo
      expect(weather.askedSpotIds, isEmpty);
      // e la riga esce dalla coda di riprova
      expect(
        await db.sessionDao.idsNeedingEnrichment(),
        isNot(contains(sessionId)),
      );
    });

    test('sessione già pubblicata: metriche mai riscritte (immutabilità §4.2)', () async {
      await (db.update(db.sessions)..where((t) => t.id.equals(sessionId)))
          .write(SessionsCompanion(publishedAt: Value(DateTime.utc(2026, 9, 1))));
      final SessionRow before = (await db.sessionDao.sessionById(sessionId))!;

      await enricherWithWind().enrich(sessionId);

      final SessionRow after = (await db.sessionDao.sessionById(sessionId))!;
      expect(after.metricsJson, before.metricsJson);
    });
  });
}
