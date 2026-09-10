import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/community/leaderboard_providers.dart';
import 'package:kite/domain/community_models.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/ui/foundation/l10n_ext.dart';

void main() {
  final AppLocalizations it = lookupAppLocalizations(const Locale('it'));
  final AppLocalizations en = lookupAppLocalizations(const Locale('en'));

  group('ICU plurals have a real singular in both languages (N22)', () {
    test('spot members', () {
      expect(it.spotMembers(1), '1 MEMBRO');
      expect(it.spotMembers(840), '840 MEMBRI');
      expect(en.spotMembers(1), '1 MEMBER');
      expect(en.spotMembers(840), '840 MEMBERS');
    });
    test('history caption', () {
      // `hours` è già formattato con la sua unità (`formatHours`): sotto
      // l'ora la caption dice `45 MIN`, mai un `0 H` arrotondato (N189).
      expect(en.historyCaption(1, '2 H'), '1 SESSION · 2 H ON WATER');
      expect(en.historyCaption(214, '486 H'), '214 SESSIONS · 486 H ON WATER');
      expect(it.historyCaption(1, '2 H'), '1 SESSIONE · 2 H IN ACQUA');
      expect(en.historyCaption(1, '45 MIN'), '1 SESSION · 45 MIN ON WATER');
    });
    test('comments header', () {
      expect(en.postComments(1), '1 comment');
      expect(en.postComments(34), '34 comments');
      expect(it.postComments(1), '1 commento');
      expect(it.postComments(34), '34 commenti');
    });
    test('gear caption / leaderboard jumps / coach caption / session jumps', () {
      expect(en.gearCaption(1, '118 H'), '1 ITEM · 118 H TRACKED');
      expect(it.gearCaption(5, '118 H'), '5 ATTREZZI · 118 H TRACCIATE');
      expect(en.leaderboardJumps(1), '1 JUMP');
      expect(it.leaderboardJumps(12), '12 SALTI');
      expect(en.coachCaption(1, 1), '1 NEW INSIGHT FROM 1 SESSION');
      expect(en.coachCaption(3, 14), '3 NEW INSIGHTS FROM 14 SESSIONS');
      expect(en.sessionJumps(1), '1 JUMP');
      expect(it.sessionAllJumps(31), 'TUTTI I 31 SALTI');
      expect(it.sessionAllJumps(1), 'TUTTO 1 SALTO');
    });
    test('spot intelligence summary (E10.6)', () {
      expect(en.spotIntelligenceSummary(1, 1, 1), '1 rider · 1 public session · 1 in the last 30 days');
      expect(en.spotIntelligenceSummary(12, 88, 9), '12 riders · 88 public sessions · 9 in the last 30 days');
      expect(it.spotIntelligenceSummary(1, 1, 1), '1 rider · 1 sessione pubblica · 1 negli ultimi 30 giorni');
      expect(
        it.spotIntelligenceSummary(12, 88, 9),
        '12 rider · 88 sessioni pubbliche · 9 negli ultimi 30 giorni',
      );
    });
    test('history trend chart caption (E10.5)', () {
      expect(en.trendChartCaption('Max height', 1), 'Max height · last session');
      expect(en.trendChartCaption('Max height', 8), 'Max height · last 8');
      expect(it.trendChartCaption('Max altezza', 1), 'Max altezza · ultima sessione');
      expect(it.trendChartCaption('Max altezza', 8), 'Max altezza · ultime 8');
    });
  });

  group('enum labels come from the ARB, not enum.name (N29)', () {
    test('sport', () {
      expect(Sport.kite.label(en), 'KITE');
      expect(Sport.wing.label(it), 'WING');
    });
    test('leaderboard metric', () {
      expect(LeaderboardMetric.foilTime.label(en), 'FOIL TIME');
      expect(LeaderboardMetric.foilTime.label(it), 'TEMPO FOIL');
      expect(LeaderboardMetric.height.label(it), 'ALTEZZA');
    });
  });

  group('a11y labels are localized (N28)', () {
    test('back / more / send comment', () {
      expect(it.a11yBack, 'Indietro');
      expect(en.a11yBack, 'Back');
      expect(it.a11ySendComment, 'Invia commento');
      expect(it.a11ySendingComment, 'Invio in corso');
      expect(en.a11ySendingComment, 'Sending comment');
      expect(it.a11yJumpRow(2, '6.10'), 'Salto 2, 6.10 metri');
    });
  });

  // Fix round 1 (A47) — le frasi parlate della striscia forecast e della rosa
  // stavano hardcoded in italiano in `domain/weather_utils.dart`: con l'app in
  // inglese VoiceOver leggeva "Vento orario". Ora sono chiavi ARB e vivono
  // sull'estensione `KiteL10n`, come le altre label parlate.
  group('spoken weather summaries are localized (N272 + A47)', () {
    const List<HourlyForecast> hours = [
      HourlyForecast(hourLabel: '08:00', windKt: 12, isBestWindow: false),
      HourlyForecast(hourLabel: '09:00', windKt: 14, isBestWindow: true),
      HourlyForecast(hourLabel: '10:00', windKt: 16, isBestWindow: true),
    ];
    const List<HourlyForecast> oneHour = [
      HourlyForecast(hourLabel: '08:00', windKt: 12, isBestWindow: false),
    ];
    const List<HourlyForecast> oneKnot = [
      HourlyForecast(hourLabel: '08:00', windKt: 1, isBestWindow: false),
    ];

    test('elenca ogni ora e chiude con la finestra migliore', () {
      expect(
        it.hourlyWindSummary(hours),
        'Vento orario: 08:00 12 nodi, 09:00 14 nodi, 10:00 16 nodi. '
        'Finestra migliore 09:00–10:00.',
      );
      expect(
        en.hourlyWindSummary(hours),
        'Hourly wind: 08:00 12 knots, 09:00 14 knots, 10:00 16 knots. '
        'Best window 09:00–10:00.',
      );
    });

    test('senza finestra migliore si ferma alle ore, non ne inventa una', () {
      expect(it.hourlyWindSummary(oneHour), 'Vento orario: 08:00 12 nodi.');
      expect(en.hourlyWindSummary(oneHour), 'Hourly wind: 08:00 12 knots.');
    });

    test('il singolare del nodo è reale in entrambe le lingue', () {
      expect(it.hourlyWindSummary(oneKnot), 'Vento orario: 08:00 1 nodo.');
      expect(en.hourlyWindSummary(oneKnot), 'Hourly wind: 08:00 1 knot.');
    });

    test('senza ore dichiara il dato mancante (data honesty)', () {
      expect(
        it.hourlyWindSummary(const []),
        'Previsione oraria non disponibile.',
      );
      expect(en.hourlyWindSummary(const []), 'Hourly forecast unavailable.');
    });

    test('la rosa dice i gradi solo se la sorgente li ha', () {
      expect(it.windRoseSummary(dirLabel: 'SSE'), 'Vento da SSE.');
      expect(en.windRoseSummary(dirLabel: 'SSE'), 'Wind from SSE.');
      expect(
        it.windRoseSummary(dirLabel: 'SSE', dirDeg: 157),
        'Vento da SSE, 157 gradi.',
      );
      expect(
        en.windRoseSummary(dirLabel: 'SSE', dirDeg: 157),
        'Wind from SSE, 157 degrees.',
      );
    });
  });

  // La caption del dato stantio (A79) nasce già localizzata: sotto l'ora
  // conta i minuti, sopra passa alle ore intere, e il singolare dell'ora è
  // reale in entrambe le lingue.
  group('caption del forecast servito dalla cache (A79)', () {
    test('minuti sotto l\'ora, ore intere sopra', () {
      expect(it.staleWeatherCaption(42), 'DATO DI 42 MIN FA');
      expect(en.staleWeatherCaption(42), 'DATA FROM 42 MIN AGO');
      expect(it.staleWeatherCaption(59), 'DATO DI 59 MIN FA');
      expect(it.staleWeatherCaption(60), 'DATO DI 1 H FA');
      expect(en.staleWeatherCaption(60), 'DATA FROM 1 H AGO');
      expect(it.staleWeatherCaption(185), 'DATO DI 3 H FA');
      expect(en.staleWeatherCaption(185), 'DATA FROM 3 H AGO');
    });
  });

  group('delta chip a11y (N282) parla la lingua dell\'app (A47)', () {
    test('up / down', () {
      expect(it.a11yDeltaUp('1.2'), 'in aumento di 1.2');
      expect(en.a11yDeltaUp('1.2'), 'up by 1.2');
      expect(it.a11yDeltaDown('0.4'), 'in calo di 0.4');
      expect(en.a11yDeltaDown('0.4'), 'down by 0.4');
    });
  });
}
