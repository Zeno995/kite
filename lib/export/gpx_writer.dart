/// GPX 1.1 puro Dart (nessuna dipendenza): un `<trk>` per sessione, un
/// `<trkpt>` per punto con `<time>` assoluto (startedAt + tMs), `<ele>` dal
/// barometro se presente e la velocità in m/s nell'estensione `kite:speed`.
///
/// Due API sulla stessa implementazione: [writeGpx] scrive punto per punto su
/// uno `StringSink` qualsiasi — in produzione l'`IOSink` del file, così il
/// documento non esiste mai per intero in memoria — e [buildGpx] è la stessa
/// cosa su uno `StringBuffer`, comoda nei test e per tracce corte.
library;

import '../domain/track_point.dart';

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// Scrive il documento su [out] mentre scorre [track]: nessuna copia
/// intermedia della traccia, nessuna stringa grande da tenere in RAM.
/// [track] è un `Iterable` proprio perché possa essere pigro (la `.map` sul
/// JSON decodificato): i `TrackPoint` nascono e muoiono uno alla volta.
void writeGpx(
  StringSink out, {
  required String sessionId,
  required DateTime startedAt,
  required String sport,
  required String? spotName,
  required Iterable<TrackPoint> track,
}) {
  final DateTime start = startedAt.toUtc();
  out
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
    out.writeln('      <trkpt lat="${p.lat}" lon="${p.lon}">');
    if (p.baroAltM != null) out.writeln('        <ele>${p.baroAltM}</ele>');
    out
      ..writeln('        <time>${t.toIso8601String()}</time>')
      ..writeln('        <extensions><kite:speed>${p.speedMs}</kite:speed></extensions>')
      ..writeln('      </trkpt>');
  }
  out
    ..writeln('    </trkseg>')
    ..writeln('  </trk>')
    ..writeln('</gpx>');
}

/// Il documento completo come stringa. Materializza tutto: usalo per tracce
/// corte e nei test, altrove passa da [writeGpx].
String buildGpx({
  required String sessionId,
  required DateTime startedAt,
  required String sport,
  required String? spotName,
  required Iterable<TrackPoint> track,
}) {
  final StringBuffer b = StringBuffer();
  writeGpx(
    b,
    sessionId: sessionId,
    startedAt: startedAt,
    sport: sport,
    spotName: spotName,
    track: track,
  );
  return b.toString();
}
