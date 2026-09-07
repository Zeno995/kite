import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/jump.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/ui/foundation/track_geometry.dart';

TrackPoint _p(int tMs) => TrackPoint(tMs: tMs, lat: 45.0, lon: 12.0, speedMs: 5);

/// Traccia che si muove davvero: la longitudine avanza di 1e-5° al secondo,
/// così due punti a istanti diversi hanno anche posizioni diverse.
TrackPoint _moving(int tMs) => TrackPoint(
  tMs: tMs,
  lat: 45.0,
  lon: 12.0 + tMs * 1e-8,
  speedMs: 12,
);

Jump _jump(int tTakeoffMs) => Jump(
  tTakeoffMs: tTakeoffMs,
  airtimeMs: 2000,
  heightM: 5,
  landingPeakG: 1.8,
);

void main() {
  group('subsampleTrack', () {
    test('tracce corte restano identiche (stessa istanza)', () {
      final List<TrackPoint> short = [for (int i = 0; i < 50; i++) _p(i * 1000)];
      expect(identical(subsampleTrack(short), short), isTrue);
    });

    test('10.800 punti → 400, con primo e ultimo conservati', () {
      final List<TrackPoint> long = [for (int i = 0; i < 10800; i++) _p(i * 1000)];
      final List<TrackPoint> out = subsampleTrack(long);
      expect(out, hasLength(400));
      expect(out.first.tMs, 0);
      expect(out.last.tMs, 10799 * 1000);
      // Monotona: mai punti fuori ordine temporale.
      for (int i = 1; i < out.length; i++) {
        expect(out[i].tMs, greaterThan(out[i - 1].tMs));
      }
    });
  });

  group('nearestTrackIndex', () {
    final List<TrackPoint> track = [for (int i = 0; i < 1000; i++) _p(i * 1000)];

    test('trova lo stesso indice del reduce lineare, agli estremi e nel mezzo', () {
      for (final int t in [-5000, 0, 1, 499_400, 499_600, 999_000, 5_000_000]) {
        final int expected = track.indexOf(
          track.reduce((a, b) => (a.tMs - t).abs() <= (b.tMs - t).abs() ? a : b),
        );
        expect(nearestTrackIndex(track, t), expected, reason: 't=$t');
      }
    });

    test('traccia vuota → -1', () {
      expect(nearestTrackIndex(const [], 100), -1);
    });
  });

  group('jumpTakeoffPoints', () {
    // 3 h a 1 Hz: `subsampleTrack` scende a 400 punti, passo ~27 s.
    final List<TrackPoint> track = [
      for (int i = 0; i < 10800; i++) _moving(i * 1000),
    ];

    test('il punto è quello del takeoff reale, non quello sottocampionato', () {
      // Fix round 1, rilievo 1: agganciare il marker alla traccia disegnata
      // lo spostava fino a mezzo passo di campionamento dal takeoff.
      const int tTakeoff = 5_000_000; // 5.000 s, in mezzo a due campioni
      final List<TrackPoint> plotted = subsampleTrack(track);

      // Premessa del rilievo: quell'istante NON esiste nella sottocampionata.
      expect(plotted.any((TrackPoint p) => p.tMs == tTakeoff), isFalse);
      final TrackPoint snapped = plotted[nearestTrackIndex(plotted, tTakeoff)];
      expect((snapped.tMs - tTakeoff).abs(), greaterThan(5000));

      final List<TrackPoint> marks = jumpTakeoffPoints(track, [_jump(tTakeoff)]);
      expect(marks, hasLength(1));
      expect(marks.single.tMs, tTakeoff);
      expect(marks.single.lon, track[5000].lon);
      // E non è il punto su cui sarebbe scivolato.
      expect(marks.single.lon, isNot(snapped.lon));
    });

    test('un punto per salto, nell ordine dei salti', () {
      final List<TrackPoint> marks = jumpTakeoffPoints(track, [
        _jump(120_000),
        _jump(60_000),
        _jump(9_000_000),
      ]);
      expect(marks.map((TrackPoint p) => p.tMs).toList(), [
        120_000,
        60_000,
        9_000_000,
      ]);
    });

    test('traccia vuota o nessun salto → nessun marker inventato', () {
      expect(jumpTakeoffPoints(const [], [_jump(1000)]), isEmpty);
      expect(jumpTakeoffPoints(track, const []), isEmpty);
    });

    test('un takeoff oltre la fine della traccia si aggancia all ultimo punto', () {
      final List<TrackPoint> marks = jumpTakeoffPoints(track, [
        _jump(99_000_000),
      ]);
      expect(marks.single.tMs, track.last.tMs);
    });
  });
}
