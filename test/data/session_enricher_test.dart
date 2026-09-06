import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/community/spot_repository.dart';
import 'package:kite/data/community/weather_providers.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/session_enricher.dart';
import 'package:kite/domain/session_conditions.dart';
import 'package:kite/metrics/metrics_engine.dart';

import '../fixtures/synth.dart';

/// Uno spot noto e uno solo: `nearby` lo restituisce se cade nel riquadro
/// richiesto, esattamente come farebbe PostgREST con i quattro `gte`/`lte`.
class _FakeSpotApiNearby implements SpotApi {
  _FakeSpotApiNearby({required this.id, required this.name, required this.lat, required this.lon});

  final String id;
  final String name;
  final double lat;
  final double lon;

  Map<String, dynamic> get _row => {'id': id, 'name': name, 'lat': lat, 'lon': lon, 'country': 'IT'};

  @override
  Future<List<Map<String, dynamic>>> nearby({
    required double lat,
    required double lon,
    double deltaDeg = 0.25,
    int limit = 20,
  }) async {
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
  late String sessionId;
  late DateTime startedAt;

  setUp(() async {
    db = KiteDb(NativeDatabase.memory());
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
}
