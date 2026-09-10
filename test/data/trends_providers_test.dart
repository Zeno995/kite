import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/session_providers.dart';
import 'package:kite/data/trends_providers.dart';
import 'package:kite/domain/jump.dart';
import 'package:kite/domain/maneuver.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/metrics/foil_metrics.dart';
import 'package:kite/metrics/speed_stats.dart';

SessionListItem _s({
  required String id,
  required DateTime startedAt,
  String? spotName = 'Lo Stagnone',
  Sport sport = Sport.wing,
  List<Jump> jumps = const [],
  List<Maneuver> maneuvers = const [],
  FoilMetrics? foil,
  double maxSpeedMs = 10,
  int movingTimeS = 3000,
}) => SessionListItem(
  id: id,
  sport: sport,
  startedAt: startedAt,
  durationS: 3600,
  spotName: spotName,
  spotId: null,
  feeling: null,
  metrics: SessionMetrics(
    speed: SpeedStats(
      maxSpeedMs: maxSpeedMs,
      avgMovingSpeedMs: maxSpeedMs / 2,
      distanceM: 9000,
      movingTimeS: movingTimeS,
    ),
    jumps: jumps,
    maneuvers: maneuvers,
    foil: foil,
    issues: const [],
  ),
  visibility: 'private',
  syncStatus: 'local',
  syncError: null,
  publishedAt: null,
  fingerprint: id.hashCode,
);

Jump _j(double h, {int airtimeMs = 2000}) =>
    Jump(tTakeoffMs: 1000, airtimeMs: airtimeMs, heightM: h, landingPeakG: 1.8);

Maneuver _gybe({required bool? success}) => Maneuver(
  tStartMs: 0,
  tEndMs: 1000,
  kind: ManeuverKind.gybe,
  success: success,
  entrySpeedMs: 9,
  exitSpeedMs: 8,
);

void main() {
  final DateTime now = DateTime(2026, 9, 5, 12);

  group('trendValueFor', () {
    test('maxHeight: massimo dei salti, null senza salti', () {
      expect(
        trendValueFor(
          _s(id: 'a', startedAt: now, jumps: [_j(5), _j(8.42)]),
          TrendMetric.maxHeight,
        ),
        8.42,
      );
      expect(
        trendValueFor(_s(id: 'b', startedAt: now), TrendMetric.maxHeight),
        isNull,
      );
    });

    test('airtime: massimo airtime in secondi', () {
      final SessionListItem s = _s(
        id: 'a',
        startedAt: now,
        jumps: [_j(5, airtimeMs: 2940), _j(6, airtimeMs: 1500)],
      );
      expect(trendValueFor(s, TrendMetric.airtime), closeTo(2.94, 1e-9));
    });

    test('topSpeed: m/s convertiti in nodi', () {
      expect(
        trendValueFor(
          _s(id: 'a', startedAt: now, maxSpeedMs: 10),
          TrendMetric.topSpeed,
        ),
        closeTo(19.438444924, 1e-9),
      );
    });

    test('foilPct e pumpPerMin: null senza metriche foil', () {
      expect(
        trendValueFor(_s(id: 'a', startedAt: now), TrendMetric.foilPct),
        isNull,
      );
      expect(
        trendValueFor(_s(id: 'a', startedAt: now), TrendMetric.pumpPerMin),
        isNull,
      );

      final SessionListItem s = _s(
        id: 'b',
        startedAt: now,
        foil: const FoilMetrics(
          foilTimeS: 1800,
          foilRatio: 0.68,
          pumpCount: 40,
          measuredMovingS: 3000,
        ),
        movingTimeS: 3000,
      );
      expect(trendValueFor(s, TrendMetric.foilPct), closeTo(68, 1e-9));
      expect(trendValueFor(s, TrendMetric.pumpPerMin), closeTo(0.8, 1e-9));
    });

    test(
      'foilPct e pumpPerMin: la sessione senza copertura IMU non ha valore '
      '(A50/N319), non uno 0 da disegnare',
      () {
        final SessionListItem blind = _s(
          id: 'c',
          startedAt: now,
          foil: const FoilMetrics(
            foilTimeS: 10,
            foilRatio: 0.02,
            pumpCount: 1,
            measuredMovingS: 60,
            unknownMovingS: 1700,
          ),
          movingTimeS: 1760,
        );
        expect(trendValueFor(blind, TrendMetric.foilPct), isNull);
        expect(trendValueFor(blind, TrendMetric.pumpPerMin), isNull);
      },
    );

    test('gybeSuccess: percentuale sui soli gybe, null se non ce ne sono', () {
      expect(
        trendValueFor(_s(id: 'a', startedAt: now), TrendMetric.gybeSuccess),
        isNull,
      );
      final SessionListItem s = _s(
        id: 'b',
        startedAt: now,
        maneuvers: [
          _gybe(success: true),
          _gybe(success: true),
          _gybe(success: false),
          _gybe(success: false),
        ],
      );
      expect(trendValueFor(s, TrendMetric.gybeSuccess), closeTo(50, 1e-9));
    });

    test(
      'gybeSuccess: la manovra non giudicabile resta fuori dal denominatore '
      '(A52)',
      () {
        final SessionListItem s = _s(
          id: 'b',
          startedAt: now,
          maneuvers: [
            _gybe(success: true),
            _gybe(success: false),
            _gybe(success: null),
            _gybe(success: null),
          ],
        );
        expect(trendValueFor(s, TrendMetric.gybeSuccess), closeTo(50, 1e-9));

        final SessionListItem onlyUnjudged = _s(
          id: 'c',
          startedAt: now,
          maneuvers: [_gybe(success: null)],
        );
        expect(
          trendValueFor(onlyUnjudged, TrendMetric.gybeSuccess),
          isNull,
        );
      },
    );
  });

  group('buildTrendSeries', () {
    test(
      'salta le sessioni senza valore, ordina in avanti nel tempo e limita a '
      'take',
      () {
        final List<SessionListItem> newestFirst = [
          _s(
            id: 's1',
            startedAt: now.subtract(const Duration(days: 1)),
            jumps: [_j(9)],
          ),
          _s(
            id: 's2',
            startedAt: now.subtract(const Duration(days: 2)),
          ), // niente salti
          _s(
            id: 's3',
            startedAt: now.subtract(const Duration(days: 3)),
            jumps: [_j(6)],
          ),
          _s(
            id: 's4',
            startedAt: now.subtract(const Duration(days: 4)),
            jumps: [_j(3)],
          ),
        ];
        final TrendSeries series = buildTrendSeries(
          newestFirst,
          TrendMetric.maxHeight,
          take: 2,
        );

        expect(series.points.map((p) => p.sessionId), ['s3', 's1']);
        expect(series.points.map((p) => p.value), [6, 9]);
        expect(series.best?.sessionId, 's1');
        expect(series.changePct, 50);
      },
    );

    test('media mobile su finestra 3, con finestra parziale a inizio serie', () {
      final List<SessionListItem> newestFirst = [
        _s(
          id: 'c',
          startedAt: now.subtract(const Duration(days: 1)),
          jumps: [_j(9)],
        ),
        _s(
          id: 'b',
          startedAt: now.subtract(const Duration(days: 2)),
          jumps: [_j(6)],
        ),
        _s(
          id: 'a',
          startedAt: now.subtract(const Duration(days: 3)),
          jumps: [_j(3)],
        ),
      ];
      final TrendSeries series = buildTrendSeries(
        newestFirst,
        TrendMetric.maxHeight,
      );
      expect(series.movingAvg, [3, 4.5, 6]);
    });

    test('serie vuota: nessun best, nessuna variazione', () {
      final TrendSeries series = buildTrendSeries(
        const [],
        TrendMetric.maxHeight,
      );
      expect(series.isEmpty, isTrue);
      expect(series.best, isNull);
      expect(series.changePct, isNull);
    });
  });

  group('buildSpotBreakdown', () {
    test('raggruppa per spot, ordina per numero di sessioni e taglia a limit', () {
      final List<SessionListItem> sessions = [
        _s(id: 'a', startedAt: now, spotName: 'Lo Stagnone', jumps: [_j(8)]),
        _s(id: 'b', startedAt: now, spotName: 'Lo Stagnone', jumps: [_j(6)]),
        _s(
          id: 'c',
          startedAt: now,
          spotName: 'Punta S. Teodoro',
          jumps: [_j(9)],
        ),
        _s(id: 'd', startedAt: now, spotName: null, jumps: [_j(4)]),
      ];
      final List<SpotTrendRow> rows = buildSpotBreakdown(
        sessions,
        TrendMetric.maxHeight,
        limit: 2,
      );

      expect(rows.map((r) => r.spot), ['Lo Stagnone', 'Punta S. Teodoro']);
      expect(rows.first.sessions, 2);
      expect(rows.first.best, 8);
      expect(rows.first.avg, 7);
    });
  });

  group('buildPbTimeline', () {
    test('solo i massimi progressivi, in ordine cronologico', () {
      final List<SessionListItem> sessions = [
        _s(
          id: 'd',
          startedAt: now.subtract(const Duration(days: 1)),
          jumps: [_j(7)],
        ),
        _s(
          id: 'c',
          startedAt: now.subtract(const Duration(days: 2)),
          jumps: [_j(9)],
        ),
        _s(
          id: 'b',
          startedAt: now.subtract(const Duration(days: 3)),
          jumps: [_j(5)],
        ),
        _s(
          id: 'a',
          startedAt: now.subtract(const Duration(days: 4)),
          jumps: [_j(6)],
        ),
      ];
      final List<PbStep> steps = buildPbTimeline(
        sessions,
        TrendMetric.maxHeight,
      );
      expect(steps.map((s) => s.sessionId), ['a', 'c']);
      expect(steps.map((s) => s.value), [6, 9]);
    });
  });
}
