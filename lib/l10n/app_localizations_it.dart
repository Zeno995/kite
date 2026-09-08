// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Italian (`it`).
class AppLocalizationsIt extends AppLocalizations {
  AppLocalizationsIt([String locale = 'it']) : super(locale);

  @override
  String get appTitle => 'Kite';

  @override
  String get tabHome => 'Home';

  @override
  String get tabHomeCaption => 'HOME';

  @override
  String get tabStats => 'Stat';

  @override
  String get tabStatsCaption => 'STAT';

  @override
  String get tabFeed => 'Feed';

  @override
  String get tabFeedCaption => 'FEED';

  @override
  String get tabCoach => 'Coach';

  @override
  String get tabCoachCaption => 'COACH';

  @override
  String get tabYou => 'Tu';

  @override
  String get tabYouCaption => 'TU';

  @override
  String get loginTitle => 'Accedi';

  @override
  String get loginExplainer =>
      'Serve un account per pubblicare e seguire altri rider — il tracking resta libero';

  @override
  String get loginOfflineExplainer =>
      'Accesso non disponibile: questa build è stata compilata senza backend. Il tracking resta libero.';

  @override
  String get loginRetryMessage => 'Accesso non riuscito. Riprova.';

  @override
  String get errorSaveFailedRetry => 'Salvataggio non riuscito. Riprova.';

  @override
  String get profileSettingsLanguage => 'Lingua';

  @override
  String get languageSheetTitle => 'LINGUA';

  @override
  String get languageSystem => 'Sistema';

  @override
  String get languageSystemCaption => 'SISTEMA';

  @override
  String get languageItalian => 'Italiano';

  @override
  String get languageItalianCaption => 'ITALIANO';

  @override
  String get languageEnglish => 'English';

  @override
  String get languageEnglishCaption => 'ENGLISH';

  @override
  String get commonCancel => 'Annulla';

  @override
  String get commonRetry => 'Riprova';

  @override
  String get timeAgoNow => 'ORA';

  @override
  String timeAgoMinutes(int n) {
    return '$n MIN FA';
  }

  @override
  String timeAgoHours(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n ORE FA',
      one: '1 ORA FA',
    );
    return '$_temp0';
  }

  @override
  String timeAgoDays(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n GIORNI FA',
      one: '1 GIORNO FA',
    );
    return '$_temp0';
  }

  @override
  String timeAgoWeeks(int n) {
    return '$n SETT FA';
  }

  @override
  String get relativeDayToday => 'OGGI';

  @override
  String get relativeDayYesterday => 'IERI';

  @override
  String relativeDayDaysAgo(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n GIORNI FA',
      one: '1 GIORNO FA',
    );
    return '$_temp0';
  }

  @override
  String get errorCommentLength =>
      'Il commento deve avere tra 1 e 500 caratteri.';

  @override
  String get errorCommentModerated => 'Linguaggio non consentito.';

  @override
  String get errorUsernameFormat =>
      'Nome utente non valido — 3-20 caratteri, minuscole/numeri/underscore.';

  @override
  String get errorUsernameTaken => 'Nome già in uso';

  @override
  String get errorUsernameRejected => 'Non consentito';

  @override
  String get errorDisplayNameLength =>
      'Il nome deve avere tra 1 e 40 caratteri.';

  @override
  String get errorInvalidImage => 'Immagine non valida.';

  @override
  String get errorImageTooLarge =>
      'Immagine troppo grande — scegline una più piccola.';

  @override
  String get errorInvalidReport => 'Segnalazione non valida.';

  @override
  String get errorNoIdentityToken =>
      'Apple non ha restituito un identity token.';

  @override
  String get errorNotAuthenticated => 'Non autenticato.';

  @override
  String get errorUnauthorized => 'Sessione scaduta — accedi di nuovo.';

  @override
  String spotMembers(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n MEMBRI',
      one: '1 MEMBRO',
    );
    return '$_temp0';
  }

  @override
  String get spotMembersUnknown => '— MEMBRI';

  @override
  String get spotDayToday => 'OGGI';

  @override
  String get spotDayTomorrow => 'DOMANI';

  @override
  String historyCaption(int n, String hours) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n SESSIONI',
      one: '1 SESSIONE',
    );
    return '$_temp0 · $hours IN ACQUA';
  }

  @override
  String get historyCaptionUnknown => '— SESSIONI · — H IN ACQUA';

  @override
  String postComments(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n commenti',
      one: '1 commento',
    );
    return '$_temp0';
  }

  @override
  String gearCaption(int n, String hours) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n ATTREZZI',
      one: '1 ATTREZZO',
    );
    return '$_temp0 · $hours TRACCIATE';
  }

  @override
  String get gearCaptionUnknown => '— ATTREZZI · — H TRACCIATE';

  @override
  String gearUnderusedSessions(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n sessioni',
      one: '1 sessione',
    );
    return '$_temp0';
  }

  @override
  String leaderboardJumps(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n SALTI',
      one: '1 SALTO',
    );
    return '$_temp0';
  }

  @override
  String coachCaption(int insights, int sessions) {
    String _temp0 = intl.Intl.pluralLogic(
      insights,
      locale: localeName,
      other: '$insights NUOVI INSIGHT',
      one: '1 NUOVO INSIGHT',
    );
    String _temp1 = intl.Intl.pluralLogic(
      sessions,
      locale: localeName,
      other: '$sessions SESSIONI',
      one: '1 SESSIONE',
    );
    return '$_temp0 DA $_temp1';
  }

  @override
  String sessionJumps(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n SALTI',
      one: '1 SALTO',
    );
    return '$_temp0';
  }

  @override
  String sessionAllJumps(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'TUTTI I $n SALTI',
      one: 'TUTTO 1 SALTO',
    );
    return '$_temp0';
  }

  @override
  String get sportKite => 'KITE';

  @override
  String get sportWing => 'WING';

  @override
  String get metricHeight => 'ALTEZZA';

  @override
  String get metricAirtime => 'AIRTIME';

  @override
  String get metricSpeed => 'VELOCITÀ';

  @override
  String get metricDistance => 'DISTANZA';

  @override
  String get metricFoilTime => 'TEMPO FOIL';

  @override
  String get a11yBack => 'Indietro';

  @override
  String get a11yMore => 'Altro';

  @override
  String get a11yProfile => 'Profilo';

  @override
  String get a11ySendComment => 'Invia commento';

  @override
  String get a11ySendingComment => 'Invio in corso';

  @override
  String get a11yStepBack => 'Indietro di un passo';

  @override
  String get a11yStepForward => 'Avanti di un passo';

  @override
  String get a11yScrubReplay => 'Scorri il replay del salto';

  @override
  String a11yLastSession(String spot) {
    return 'Ultima sessione — $spot';
  }

  @override
  String a11yJumpRow(int rank, String metres) {
    return 'Salto $rank, $metres metri';
  }
}
