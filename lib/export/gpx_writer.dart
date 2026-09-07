/// GPX 1.1 puro Dart (nessuna dipendenza): un `<trk>` per sessione, un
/// `<trkpt>` per punto con `<time>` assoluto (startedAt + tMs), `<ele>` dal
/// barometro se presente e la velocità in m/s nell'estensione `kite:speed`.
library;

import '../domain/track_point.dart';

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String buildGpx({
  required String sessionId,
  required DateTime startedAt,
  required String sport,
  required String? spotName,
  required List<TrackPoint> track,
}) {
  final DateTime start = startedAt.toUtc();
  final StringBuffer b = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln('<gpx version="1.1" creator="Kite" xmlns="http://www.topografix.com/GPX/1/1" '
        'xmlns:kite="https://kite.app/gpx/1">')
    ..writeln('  <metadata><time>${start.toIso8601String()}</time></metadata>')
    ..writeln('  <trk>')
    ..writeln('    <name>${_esc(spotName ?? sessionId)}</name>')
    ..writeln('    <type>${_esc(sport)}</type>')
    ..writeln('    <trkseg>');
  for (final TrackPoint p in track) {
    final DateTime t = start.add(Duration(milliseconds: p.tMs));
    b.writeln('      <trkpt lat="${p.lat}" lon="${p.lon}">');
    if (p.baroAltM != null) b.writeln('        <ele>${p.baroAltM}</ele>');
    b
      ..writeln('        <time>${t.toIso8601String()}</time>')
      ..writeln('        <extensions><kite:speed>${p.speedMs}</kite:speed></extensions>')
      ..writeln('      </trkpt>');
  }
  b
    ..writeln('    </trkseg>')
    ..writeln('  </trk>')
    ..writeln('</gpx>');
  return b.toString();
}
