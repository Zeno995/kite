import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/export/gpx_writer.dart';

void main() {
  test('writes GPX 1.1 with one trkpt per point, ISO time and speed extension', () {
    final String gpx = buildGpx(
      sessionId: 's1',
      startedAt: DateTime.utc(2026, 8, 2, 15, 10),
      sport: 'wing',
      spotName: 'Lo <Stagnone> & co',
      track: const [
        TrackPoint(tMs: 0, lat: 37.87, lon: 12.45, speedMs: 0),
        TrackPoint(tMs: 1000, lat: 37.8701, lon: 12.4501, speedMs: 8.5, baroAltM: 1.2),
      ],
    );
    expect(gpx, startsWith('<?xml version="1.0" encoding="UTF-8"?>'));
    expect(gpx, contains('<gpx version="1.1"'));
    expect(RegExp('<trkpt ').allMatches(gpx).length, 2);
    expect(gpx, contains('<time>2026-08-02T15:10:01.000Z</time>'));
    expect(gpx, contains('<ele>1.2</ele>'));
    expect(gpx, contains('<kite:speed>8.5</kite:speed>'));
    // Escape XML: il nome spot non rompe il documento.
    expect(gpx, contains('Lo &lt;Stagnone&gt; &amp; co'));
    expect(gpx, isNot(contains('<Stagnone>')));
  });

  test('an empty track still yields a valid document with no trkpt', () {
    final String gpx = buildGpx(sessionId: 's', startedAt: DateTime.utc(2026), sport: 'kite', spotName: null, track: const []);
    expect(gpx, contains('</gpx>'));
    expect(gpx, isNot(contains('<trkpt')));
  });
}
