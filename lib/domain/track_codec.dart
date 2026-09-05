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
