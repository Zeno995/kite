/// Pure helpers for turning raw hourly wind data into UI-ready shapes — no
/// I/O, no `supabase_flutter` import, so both `data/community/
/// weather_providers.dart` (the real caller) and a plain `flutter_test` unit
/// test (T11 brief: "unit `bestWindow`") can exercise them directly.
library;

import 'community_models.dart';

/// 16-point compass, 0 = N clockwise — the mirror of `home_screen.dart`/
/// `spot_screen.dart`'s own local `_kCompass` (label → degrees) tables.
const List<String> _kCompassLabels = [
  'N',
  'NNE',
  'NE',
  'ENE',
  'E',
  'ESE',
  'SE',
  'SSE',
  'S',
  'SSW',
  'SW',
  'WSW',
  'W',
  'WNW',
  'NW',
  'NNW',
];

/// Nearest 16-point compass label for [degrees] (0 = N, clockwise,
/// wraps past 360) — used by `WeatherRepository` to derive [WindNow.dirLabel]
/// from the `weather` Edge Function's raw `dirDeg`.
String compassLabelFor(double degrees) {
  final double normalized = degrees % 360;
  final int index = ((normalized / 22.5) + 0.5).floor() % 16;
  return _kCompassLabels[index];
}

/// Result of [bestWindow]: the best 2h-consecutive window found, plus its
/// average wind speed.
class BestWindowResult {
  const BestWindowResult({
    required this.startHourLabel,
    required this.endHourLabel,
    required this.avgWindKt,
  });

  final String startHourLabel;
  final String endHourLabel;
  final double avgWindKt;

  /// `BEST WINDOW HH–HH` — the exact token label `home_screen.dart`'s
  /// `_HomeSpotHero` already renders inline for the mock data; kept here so
  /// the real weather path can reuse the identical wording.
  String get label => 'BEST WINDOW $startHourLabel–$endHourLabel';
}

/// Best 2h-consecutive window (max average [HourlyForecast.windKt]) among
/// the entries whose [HourlyForecast.hourLabel] falls between 08:00 and
/// 20:00 inclusive (T11 contract) — i.e. the last eligible pair is
/// `19:00`–`20:00`. Ties keep the earliest window. `null` when fewer than 2
/// eligible, *consecutive* hours exist — mai una finestra inventata.
///
/// [nowHour] (ora di orologio **allo spot**, non del telefono) scarta le
/// coppie già concluse: senza di esso la hero card annunciava alle 19:00 una
/// "BEST WINDOW 10:00–11:00" del mattino passato (audit 45). Va passato solo
/// per il giorno corrente; per i giorni futuri resta `null`.
BestWindowResult? bestWindow(List<HourlyForecast> hours, {int? nowHour}) {
  final List<HourlyForecast> eligible = [
    for (final h in hours)
      if (_hourOf(h.hourLabel) >= 8 && _hourOf(h.hourLabel) <= 20) h,
  ]..sort((a, b) => _hourOf(a.hourLabel).compareTo(_hourOf(b.hourLabel)));

  BestWindowResult? best;
  double bestAvg = double.negativeInfinity;
  for (int i = 0; i < eligible.length - 1; i++) {
    // Only genuinely consecutive hour pairs — guards against gaps in the
    // input (e.g. a day bucket missing an hour of upstream data).
    if (_hourOf(eligible[i + 1].hourLabel) != _hourOf(eligible[i].hourLabel) + 1) {
      continue;
    }
    // La finestra vale finché la sua ora di fine non è passata: alle 17:05 la
    // coppia 17-18 è ancora utile, la 16-17 no.
    if (nowHour != null && _hourOf(eligible[i + 1].hourLabel) <= nowHour) continue;
    final double avg = (eligible[i].windKt + eligible[i + 1].windKt) / 2;
    if (avg > bestAvg) {
      bestAvg = avg;
      best = BestWindowResult(
        startHourLabel: eligible[i].hourLabel,
        endHourLabel: eligible[i + 1].hourLabel,
        avgWindKt: avg,
      );
    }
  }
  return best;
}

int _hourOf(String hourLabel) => int.parse(hourLabel.split(':').first);

/// Riassunto parlato della striscia oraria (N272) — la previsione è una
/// feature Must e a VoiceOver arrivava solo come barre mute.
/// Elenca ogni ora e chiude con la finestra migliore quando esiste; con zero
/// ore lo dichiara invece di inventare un intervallo (data honesty).
String hourlyWindSummary(List<HourlyForecast> hours) {
  if (hours.isEmpty) return 'Previsione oraria non disponibile.';
  final String body = [
    for (final HourlyForecast h in hours) '${h.hourLabel} ${h.windKt} nodi',
  ].join(', ');
  final List<HourlyForecast> best = [
    for (final HourlyForecast h in hours)
      if (h.isBestWindow) h,
  ];
  if (best.isEmpty) return 'Vento orario: $body.';
  return 'Vento orario: $body. '
      'Finestra migliore ${best.first.hourLabel}–${best.last.hourLabel}.';
}

/// Riassunto parlato della rosa dei venti (N272). I gradi compaiono solo se
/// la sorgente li ha ([WindNow.dirDeg] è `null` su Home).
String windRoseSummary({required String dirLabel, int? dirDeg}) {
  if (dirDeg == null) return 'Vento da $dirLabel.';
  return 'Vento da $dirLabel, $dirDeg gradi.';
}
