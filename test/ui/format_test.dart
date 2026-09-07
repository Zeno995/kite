import 'package:flutter_test/flutter_test.dart';
import 'package:kite/ui/foundation/format.dart';

void main() {
  test('dayTabLabels: TODAY, TOMORROW, then the real weekday of +2 (A24)', () {
    // 2026-08-07 è venerdì → +2 = domenica.
    expect(dayTabLabels(DateTime(2026, 8, 7)), ['TODAY', 'TOMORROW', 'SUN']);
    // Martedì → giovedì: mai 'TUE'/'WED' fissi.
    expect(dayTabLabels(DateTime(2026, 8, 4)), ['TODAY', 'TOMORROW', 'THU']);
    // Attraversa il cambio mese.
    expect(dayTabLabels(DateTime(2026, 8, 31)), ['TODAY', 'TOMORROW', 'WED']);
  });

  group('monthsAgo (A99)', () {
    test('clampa il giorno all\'ultimo giorno del mese di destinazione', () {
      // Senza clamp Dart normalizza DateTime(2026, 2, 31) in 2026-03-03.
      expect(monthsAgo(DateTime(2026, 8, 31), 6), DateTime(2026, 2, 28));
      expect(monthsAgo(DateTime(2026, 3, 31), 1), DateTime(2026, 2, 28));
      expect(monthsAgo(DateTime(2026, 10, 31), 1), DateTime(2026, 9, 30));
      // Anno bisestile: il 29 esiste davvero.
      expect(monthsAgo(DateTime(2024, 3, 31), 1), DateTime(2024, 2, 29));
      // Attraversa il cambio anno all'indietro.
      expect(monthsAgo(DateTime(2026, 1, 31), 2), DateTime(2025, 11, 30));
    });

    test('preserva giorno e orario quando il mese di destinazione è lungo abbastanza', () {
      expect(
        monthsAgo(DateTime(2026, 8, 15, 9, 30, 15), 6),
        DateTime(2026, 2, 15, 9, 30, 15),
      );
    });

    test('le due finestre di History restano ordinate e contigue', () {
      for (final DateTime now in [
        DateTime(2026, 8, 31, 10, 30),
        DateTime(2026, 3, 31),
        DateTime(2026, 10, 31),
        DateTime(2026, 5, 15, 18),
      ]) {
        final DateTime currentStart = monthsAgo(now, 6);
        final DateTime previousStart = monthsAgo(now, 12);
        expect(previousStart.isBefore(currentStart), isTrue);
        expect(currentStart.isBefore(now), isTrue);
        // La finestra precedente finisce esattamente dove inizia quella
        // corrente (previousEnd == currentStart in `_rangeFor`).
        expect(currentStart.difference(previousStart).inDays, greaterThan(178));
      }
    });
  });
}
