/// Codifica/decodifica della traccia GPS persistita in `Sessions.trackJson`.
/// Puro Dart: usato sia sull'isolate UI sia dentro `Isolate.run`.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'track_point.dart';

List<TrackPoint> decodeTrack(String json) => [
  for (final Object? e in jsonDecode(json) as List)
    TrackPoint.fromJson((e as Map).cast<String, dynamic>()),
];

double _round(double v, int decimals) {
  final num f = math.pow(10, decimals);
  return (v * f).round() / f;
}

/// Traccia persistita: lat/lon a 6 decimali (≈11 cm), velocità a 2,
/// baro/accuracy a 2/1, chiavi null omesse (N262). `TrackPoint.toJson`
/// resta a piena precisione per il contratto watch → app.
String encodeTrackCompact(List<TrackPoint> track) => jsonEncode([
  for (final TrackPoint p in track)
    {
      'tMs': p.tMs,
      'lat': _round(p.lat, 6),
      'lon': _round(p.lon, 6),
      'speedMs': _round(p.speedMs, 2),
      if (p.accuracyM != null) 'accuracyM': _round(p.accuracyM!, 1),
      if (p.baroAltM != null) 'baroAltM': _round(p.baroAltM!, 2),
    },
]);

/// Al massimo [maxPoints] punti, equispaziati per indice, primo e ultimo
/// sempre inclusi — per thumbnail/anteprime, mai per il calcolo metriche.
List<TrackPoint> downsampleTrack(List<TrackPoint> track, int maxPoints) {
  if (track.length <= maxPoints || maxPoints < 2) return track;
  final double step = (track.length - 1) / (maxPoints - 1);
  return [
    for (int i = 0; i < maxPoints; i++)
      track[math.min(track.length - 1, (i * step).round())],
  ];
}
