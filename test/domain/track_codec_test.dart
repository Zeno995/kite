import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/track_codec.dart';
import 'package:kite/domain/track_point.dart';

void main() {
  test('encodeTrackCompact: 6 decimali lat/lon, 2 su speed, chiavi null omesse', () {
    const TrackPoint p = TrackPoint(
      tMs: 1000, lat: 37.8612345678, lon: 12.4698765432, speedMs: 7.123456, accuracyM: null, baroAltM: 3.14159,
    );
    final String json = encodeTrackCompact([p]);
    final Map<String, dynamic> row = ((jsonDecode(json) as List).single as Map).cast<String, dynamic>();
    expect(row['lat'], 37.861235);
    expect(row['lon'], 12.469877);
    expect(row['speedMs'], 7.12);
    expect(row['baroAltM'], 3.14);
    expect(row.containsKey('accuracyM'), isFalse);
    // Round trip col decoder esistente.
    final List<TrackPoint> back = decodeTrack(json);
    expect(back.single.accuracyM, isNull);
    expect(back.single.lat, closeTo(37.861235, 1e-9));
  });

  test('il compatto è almeno il 30% più piccolo del toJson pieno su 3600 punti', () {
    final List<TrackPoint> track = [
      for (int i = 0; i < 3600; i++)
        TrackPoint(tMs: i * 1000, lat: 37.86 + i * 1e-5, lon: 12.46 + i * 1e-5, speedMs: 6.0 + (i % 7) / 3, baroAltM: null),
    ];
    final int full = jsonEncode(track.map((p) => p.toJson()).toList()).length;
    final int compact = encodeTrackCompact(track).length;
    expect(compact, lessThan(full * 0.7));
  });
}
