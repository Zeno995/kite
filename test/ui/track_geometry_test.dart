import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/ui/foundation/track_geometry.dart';

TrackPoint _p(int tMs) => TrackPoint(tMs: tMs, lat: 45.0, lon: 12.0, speedMs: 5);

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
}
