import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:kite/domain/time_format.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/ui/foundation/format.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('it');
    await initializeDateFormatting('en');
  });

  const Locale it = Locale('it');
  const Locale en = Locale('en');
  final DateTime d = DateTime(2026, 9, 4, 15, 7); // venerdì 4 settembre 2026

  group('KiteFormat.dateHeader (Home greeting caption)', () {
    test('it: weekday day month, uppercase', () {
      expect(KiteFormat.dateHeader(it, d), 'VENERDÌ 4 SETTEMBRE');
    });
    test('en: weekday, month day (US order), uppercase', () {
      expect(KiteFormat.dateHeader(en, d), 'FRIDAY, SEPTEMBER 4');
    });
  });

  group('KiteFormat.monthYear (History group header)', () {
    test('it', () => expect(KiteFormat.monthYear(it, d), 'SETTEMBRE 2026'));
    test('en', () => expect(KiteFormat.monthYear(en, d), 'SEPTEMBER 2026'));
  });

  group('KiteFormat.dayMonth (History row / session caption)', () {
    test('it', () => expect(KiteFormat.dayMonth(it, d), '4 SET'));
    test('en', () => expect(KiteFormat.dayMonth(en, d), 'SEP 4'));
  });

  group('KiteFormat.monthName (spot intelligence, best_month dal server)', () {
    test('it', () => expect(KiteFormat.monthName(it, 7), 'LUGLIO'));
    test('en', () => expect(KiteFormat.monthName(en, 7), 'JULY'));
    test('fuori range: nessun mese inventato', () {
      expect(KiteFormat.monthName(it, 0), isNull);
      expect(KiteFormat.monthName(it, 13), isNull);
    });
  });

  group('KiteFormat.monthAbbrev (Gear histogram)', () {
    test('it strips the trailing dot intl adds', () {
      expect(KiteFormat.monthAbbrev(it, d), 'SET');
    });
    test('en', () => expect(KiteFormat.monthAbbrev(en, d), 'SEP'));
  });

  group('hours are 24h HH:mm in every locale (ui-spec §1.4 decision)', () {
    test('formatHm24 pads', () => expect(formatHm24(DateTime(2026, 1, 1, 9, 5)), '09:05'));
    test('KiteFormat.hm delegates', () => expect(KiteFormat.hm(d), '15:07'));
  });

  group('KiteFormat.euro (mock paywall until E10)', () {
    test('it: comma decimal, symbol after', () {
      expect(KiteFormat.euro(it, 4.99), '4,99\u00a0€');
      expect(KiteFormat.euro(it, 34.99), '34,99\u00a0€');
    });
    test('en: dot decimal, symbol before', () {
      expect(KiteFormat.euro(en, 4.99), '€4.99');
    });
    test('whole amounts drop decimals', () {
      expect(KiteFormat.euro(it, 39), '39\u00a0€');
      expect(KiteFormat.euro(en, 39), '€39');
    });
  });

  test('dayTabLabels: oggi/domani e il vero giorno di +2, localizzati (A24, N20)', () {
    final AppLocalizations enL10n = lookupAppLocalizations(en);
    final AppLocalizations itL10n = lookupAppLocalizations(it);
    // 2026-08-07 è venerdì → +2 = domenica.
    expect(dayTabLabels(enL10n, en, DateTime(2026, 8, 7)), ['TODAY', 'TOMORROW', 'SUN']);
    expect(dayTabLabels(itL10n, it, DateTime(2026, 8, 7)), ['OGGI', 'DOMANI', 'DOM']);
    // Martedì → giovedì: mai 'TUE'/'WED' fissi.
    expect(dayTabLabels(enL10n, en, DateTime(2026, 8, 4)), ['TODAY', 'TOMORROW', 'THU']);
    // Attraversa il cambio mese.
    expect(dayTabLabels(itL10n, it, DateTime(2026, 8, 31)), ['OGGI', 'DOMANI', 'MER']);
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

  group('formatHours (N189)', () {
    test('sotto l\'ora mostra i minuti reali, mai "0 H"', () {
      expect(formatHours(25 / 60), '25 MIN');
      expect(formatHours(1 / 60), '1 MIN');
      expect(formatHours(0.99), '59 MIN');
    });

    test('fra 1 e 10 ore usa un decimale', () {
      expect(formatHours(1.8), '1.8 H');
      expect(formatHours(7.1833), '7.2 H');
      expect(formatHours(9.95), '9.9 H');
    });

    test('sopra le 10 ore arrotonda all\'intero', () {
      expect(formatHours(10.4), '10 H');
      expect(formatHours(31.2), '31 H');
    });

    test('zero resta "0 H" (nessuna sessione è uno stato dati legittimo)', () {
      expect(formatHours(0), '0 H');
    });

    test('valore non finito → segnaposto, mai un numero inventato', () {
      expect(formatHours(double.nan), '—');
      expect(formatHours(double.infinity), '—');
    });

    test('valore e unità separati combaciano con la stringa intera', () {
      expect('${formatHoursValue(25 / 60)} ${formatHoursUnit(25 / 60)}', formatHours(25 / 60));
      expect('${formatHoursValue(1.8)} ${formatHoursUnit(1.8)}', formatHours(1.8));
      expect('${formatHoursValue(31.2)} ${formatHoursUnit(31.2)}', formatHours(31.2));
    });
  });
}
