/// Trend avanzati (E10.5) — funzioni pure sopra la lista di sessioni già in
/// memoria (`sessionsStreamProvider`): nessuna query nuova, nessun provider
/// con stato. History le chiama sul suo periodo selezionato.
///
/// Ogni metrica sa dire "non ho dati" con `null`: una sessione senza salti
/// non vale 0 m, una sessione kite non vale 0% di foil. Le serie saltano i
/// `null` invece di appiattirli a zero (regola data honesty).
///
/// Le etichette parlate della metrica (chip e titolo) NON stanno qui: sono
/// copy e vivono nell'ARB, raggiunte da `TrendMetricL10n`
/// (`ui/foundation/l10n_ext.dart`), esattamente come `Sport.label(l10n)`.
/// Qui restano solo unità, decimali e gate premium, che sono contratto.
library;

import '../domain/jump.dart';
import '../domain/maneuver.dart';
import '../metrics/foil_metrics.dart';
import 'session_providers.dart';

/// m/s → nodi. Quarta copia consapevole della stessa costante
/// (`ui/foundation/format.dart:21`, `session_providers.dart:514`,
/// `domain/units.dart:11`): questo file sta in `data/` e non deve dipendere
/// da `ui/`.
const double _kMsToKt = 1.9438444924;

enum TrendMetric { maxHeight, airtime, topSpeed, foilPct, pumpPerMin, gybeSuccess }

extension TrendMetricX on TrendMetric {
  /// Simbolo dell'unità (ui-spec §1.3): non è copy, non si traduce.
  String get unit => switch (this) {
    TrendMetric.maxHeight => 'M',
    TrendMetric.airtime => 'S',
    TrendMetric.topSpeed => 'KT',
    TrendMetric.foilPct => '%',
    TrendMetric.pumpPerMin => '/MIN',
    TrendMetric.gybeSuccess => '%',
  };

  int get decimals => switch (this) {
    TrendMetric.maxHeight => 2,
    TrendMetric.airtime => 2,
    TrendMetric.topSpeed => 1,
    TrendMetric.foilPct => 0,
    TrendMetric.pumpPerMin => 1,
    TrendMetric.gybeSuccess => 0,
  };

  /// L'altezza resta gratis: è il grafico che History ha sempre avuto e
  /// nessun paywall può togliere lo storico (BRIEF). Le altre cinque sono
  /// il benefit "Deep trends" del paywall.
  bool get isPremium => this != TrendMetric.maxHeight;
}

/// `null` = questa sessione non ha niente da dire su questa metrica.
double? trendValueFor(SessionListItem session, TrendMetric metric) {
  switch (metric) {
    case TrendMetric.maxHeight:
      final List<Jump> jumps = session.metrics.jumps;
      if (jumps.isEmpty) return null;
      return jumps.map((j) => j.heightM).reduce((a, b) => a > b ? a : b);
    case TrendMetric.airtime:
      final List<Jump> jumps = session.metrics.jumps;
      if (jumps.isEmpty) return null;
      return jumps.map((j) => j.airtimeMs).reduce((a, b) => a > b ? a : b) / 1000;
    case TrendMetric.topSpeed:
      final double ms = session.metrics.speed.maxSpeedMs;
      if (ms <= 0) return null;
      return ms * _kMsToKt;
    case TrendMetric.foilPct:
      // Stesso gate delle medie foil di History (`_wingAverages`, A50/N319):
      // senza copertura IMU sufficiente il rapporto non è una misura, è
      // tempo di cui non sappiamo nulla — e sul grafico diventerebbe un
      // punto basso inventato.
      final FoilMetrics? foil = session.metrics.foil;
      if (foil == null || !foil.isReliable) return null;
      return foil.foilRatio * 100;
    case TrendMetric.pumpPerMin:
      final FoilMetrics? foil = session.metrics.foil;
      if (foil == null || !foil.isReliable || foil.measuredMovingS <= 0) {
        return null;
      }
      return foil.pumpCount / (foil.measuredMovingS / 60);
    case TrendMetric.gybeSuccess:
      // Solo le manovre giudicabili (A52): una gybe senza velocità di uscita
      // misurata non è un fallimento, è un esito ignoto.
      final List<Maneuver> gybes = session.metrics.maneuvers
          .where((m) => m.kind == ManeuverKind.gybe && m.success != null)
          .toList();
      if (gybes.isEmpty) return null;
      final int ok = gybes.where((m) => m.success!).length;
      return ok / gybes.length * 100;
  }
}

class TrendPoint {
  const TrendPoint({required this.sessionId, required this.date, required this.value});

  final String sessionId;
  final DateTime date;
  final double value;
}

class TrendSeries {
  const TrendSeries({
    required this.points,
    required this.movingAvg,
    required this.best,
    required this.changePct,
  });

  /// Cronologico crescente (sinistra → destra sul grafico).
  final List<TrendPoint> points;

  /// Stessa lunghezza di [points]: media mobile, finestra parziale sui primi
  /// punti (mai un valore inventato per riempire la finestra).
  final List<double> movingAvg;

  /// Il punto col valore massimo della serie — `null` se la serie è vuota.
  final TrendPoint? best;

  /// Variazione percentuale primo→ultimo punto; `null` con meno di 2 punti
  /// o con primo punto a 0 (divisione impossibile).
  final int? changePct;

  bool get isEmpty => points.isEmpty;
}

/// [newestFirst] è la lista del DAO (decrescente). Prende le [take] sessioni
/// più recenti che hanno un valore per [metric] e le restituisce in ordine
/// cronologico crescente.
TrendSeries buildTrendSeries(
  List<SessionListItem> newestFirst,
  TrendMetric metric, {
  int take = 8,
  int window = 3,
}) {
  final List<TrendPoint> collected = [];
  for (final SessionListItem s in newestFirst) {
    if (collected.length >= take) break;
    final double? v = trendValueFor(s, metric);
    if (v == null) continue;
    collected.add(TrendPoint(sessionId: s.id, date: s.startedAt, value: v));
  }
  final List<TrendPoint> points = collected.reversed.toList();

  final List<double> movingAvg = [];
  for (var i = 0; i < points.length; i++) {
    final int from = i - window + 1 < 0 ? 0 : i - window + 1;
    double sum = 0;
    for (var j = from; j <= i; j++) {
      sum += points[j].value;
    }
    movingAvg.add(sum / (i - from + 1));
  }

  TrendPoint? best;
  for (final TrendPoint p in points) {
    if (best == null || p.value > best.value) best = p;
  }

  int? changePct;
  if (points.length >= 2 && points.first.value != 0) {
    changePct = (((points.last.value - points.first.value) / points.first.value) * 100)
        .round();
  }

  return TrendSeries(points: points, movingAvg: movingAvg, best: best, changePct: changePct);
}

class SpotTrendRow {
  const SpotTrendRow({
    required this.spot,
    required this.sessions,
    required this.best,
    required this.avg,
  });

  final String spot;
  final int sessions;
  final double best;
  final double avg;
}

/// Un breakdown per spot ha senso solo sulle sessioni che hanno un valore
/// per la metrica e un nome di spot: `spotName == null` non diventa
/// "Sconosciuto", viene semplicemente escluso.
List<SpotTrendRow> buildSpotBreakdown(
  List<SessionListItem> sessions,
  TrendMetric metric, {
  int limit = 5,
}) {
  final Map<String, List<double>> bySpot = {};
  for (final SessionListItem s in sessions) {
    final String? spot = s.spotName;
    final double? v = trendValueFor(s, metric);
    if (spot == null || spot.trim().isEmpty || v == null) continue;
    (bySpot[spot] ??= []).add(v);
  }

  final List<SpotTrendRow> rows = [
    for (final MapEntry<String, List<double>> e in bySpot.entries)
      SpotTrendRow(
        spot: e.key,
        sessions: e.value.length,
        best: e.value.reduce((a, b) => a > b ? a : b),
        avg: e.value.reduce((a, b) => a + b) / e.value.length,
      ),
  ]..sort((a, b) {
    final int byCount = b.sessions.compareTo(a.sessions);
    return byCount != 0 ? byCount : b.best.compareTo(a.best);
  });

  return rows.length <= limit ? rows : rows.sublist(0, limit);
}

class PbStep {
  const PbStep({required this.sessionId, required this.at, required this.value});

  final String sessionId;
  final DateTime at;
  final double value;
}

/// Massimi progressivi in ordine cronologico: una riga per ogni volta che il
/// record personale su [metric] è stato battuto.
List<PbStep> buildPbTimeline(List<SessionListItem> sessions, TrendMetric metric) {
  final List<SessionListItem> chronological = [...sessions]
    ..sort((a, b) => a.startedAt.compareTo(b.startedAt));
  final List<PbStep> steps = [];
  double? running;
  for (final SessionListItem s in chronological) {
    final double? v = trendValueFor(s, metric);
    if (v == null) continue;
    if (running == null || v > running) {
      running = v;
      steps.add(PbStep(sessionId: s.id, at: s.startedAt, value: v));
    }
  }
  return steps;
}
