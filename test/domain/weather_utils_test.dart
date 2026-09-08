import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/community_models.dart';
import 'package:kite/domain/weather_utils.dart';

List<HourlyForecast> _hours(Map<String, int> hourLabelToWindKt) => [
  for (final entry in hourLabelToWindKt.entries)
    HourlyForecast(hourLabel: entry.key, windKt: entry.value, isBestWindow: false),
];

void main() {
  group('bestWindow (T11 brief)', () {
    test('flat wind: picks the first eligible pair deterministically', () {
      final List<HourlyForecast> hours = _hours({
        '08:00': 15,
        '09:00': 15,
        '10:00': 15,
        '11:00': 15,
      });

      final BestWindowResult? result = bestWindow(hours);

      expect(result, isNotNull);
      expect(result!.startHourLabel, '08:00');
      expect(result.endHourLabel, '09:00');
      expect(result.avgWindKt, 15);
      expect(result.label, 'BEST WINDOW 08:00–09:00');
    });

    test('evening peak: picks the strongest consecutive pair, not the first', () {
      final List<HourlyForecast> hours = _hours({
        '08:00': 10,
        '09:00': 11,
        '10:00': 12,
        '17:00': 22,
        '18:00': 26,
        '19:00': 24,
        '20:00': 18,
      });

      final BestWindowResult? result = bestWindow(hours);

      // Pair averages: 17-18 -> 24, 18-19 -> 25, 19-20 -> 21 — 18-19 wins.
      expect(result, isNotNull);
      expect(result!.startHourLabel, '18:00');
      expect(result.endHourLabel, '19:00');
      expect(result.avgWindKt, 25);
    });

    test('fewer than 2h of data: returns null, never a guessed window', () {
      final List<HourlyForecast> oneHour = _hours({'12:00': 20});
      expect(bestWindow(oneHour), isNull);
      expect(bestWindow(const []), isNull);
    });

    test('hours outside 08:00–20:00 are excluded from the window search', () {
      final List<HourlyForecast> hours = _hours({
        '05:00': 30,
        '06:00': 30,
        '21:00': 30,
        '22:00': 30,
        '13:00': 12,
        '14:00': 14,
      });

      final BestWindowResult? result = bestWindow(hours);

      expect(result, isNotNull);
      expect(result!.startHourLabel, '13:00');
      expect(result.endHourLabel, '14:00');
    });

    test('a gap in the hour sequence never yields a fabricated window across it', () {
      // 09:00 and 15:00 are both eligible individually but not consecutive
      // — with no other pair available, there is no valid 2h window.
      final List<HourlyForecast> hours = _hours({'09:00': 20, '15:00': 25});
      expect(bestWindow(hours), isNull);
    });

    test('nowHour scarta le finestre già chiuse (A45): alle 19 il picco 10-11 non vale più', () {
      final List<HourlyForecast> hours = _hours({
        '09:00': 10,
        '10:00': 28,
        '11:00': 27,
        '12:00': 9,
        '13:00': 9,
      });

      expect(bestWindow(hours), isNotNull, reason: 'senza nowHour il comportamento storico non cambia');
      expect(bestWindow(hours, nowHour: 19), isNull);
    });

    test('nowHour tiene la finestra ancora utile: alle 15 sceglie 17-18', () {
      final List<HourlyForecast> hours = _hours({
        '10:00': 28,
        '11:00': 27,
        '16:00': 14,
        '17:00': 22,
        '18:00': 26,
      });

      final BestWindowResult? result = bestWindow(hours, nowHour: 15);

      expect(result, isNotNull);
      expect(result!.startHourLabel, '17:00');
      expect(result.endHourLabel, '18:00');
    });
  });

  group('compassLabelFor', () {
    test('maps cardinal and intercardinal degrees to their labels', () {
      expect(compassLabelFor(0), 'N');
      expect(compassLabelFor(157.5), 'SSE');
      expect(compassLabelFor(180), 'S');
      expect(compassLabelFor(359), 'N');
    });
  });

  group('hourlyWindSummary / windRoseSummary (N272)', () {
    test('elenca ogni ora e chiude con la finestra migliore', () {
      expect(
        hourlyWindSummary(const [
          HourlyForecast(hourLabel: '08:00', windKt: 12, isBestWindow: false),
          HourlyForecast(hourLabel: '09:00', windKt: 14, isBestWindow: true),
          HourlyForecast(hourLabel: '10:00', windKt: 16, isBestWindow: true),
        ]),
        'Vento orario: 08:00 12 nodi, 09:00 14 nodi, 10:00 16 nodi. '
        'Finestra migliore 09:00–10:00.',
      );
    });

    test('senza finestra migliore si ferma alle ore, non ne inventa una', () {
      expect(
        hourlyWindSummary(const [
          HourlyForecast(hourLabel: '08:00', windKt: 12, isBestWindow: false),
        ]),
        'Vento orario: 08:00 12 nodi.',
      );
    });

    test('senza ore dichiara il dato mancante (data honesty)', () {
      expect(hourlyWindSummary(const []), 'Previsione oraria non disponibile.');
    });

    test('la rosa senza gradi si ferma alla sigla', () {
      expect(windRoseSummary(dirLabel: 'SSE'), 'Vento da SSE.');
      expect(windRoseSummary(dirLabel: 'SSE', dirDeg: 157), 'Vento da SSE, 157 gradi.');
    });
  });
}
