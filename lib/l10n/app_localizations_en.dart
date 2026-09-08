// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Kite';

  @override
  String get tabHome => 'Home';

  @override
  String get tabHomeCaption => 'HOME';

  @override
  String get tabStats => 'Stats';

  @override
  String get tabStatsCaption => 'STATS';

  @override
  String get tabFeed => 'Feed';

  @override
  String get tabFeedCaption => 'FEED';

  @override
  String get tabCoach => 'Coach';

  @override
  String get tabCoachCaption => 'COACH';

  @override
  String get tabYou => 'You';

  @override
  String get tabYouCaption => 'YOU';

  @override
  String get loginTitle => 'Sign in';

  @override
  String get loginExplainer =>
      'You need an account to publish and follow other riders — tracking stays free';

  @override
  String get loginOfflineExplainer =>
      'Sign-in unavailable: this build was compiled without a backend. Tracking stays free.';

  @override
  String get loginRetryMessage => 'Sign-in failed. Try again.';

  @override
  String get errorSaveFailedRetry => 'Couldn’t save. Try again.';

  @override
  String get profileSettingsLanguage => 'Language';

  @override
  String get languageSheetTitle => 'LANGUAGE';

  @override
  String get languageSystem => 'System';

  @override
  String get languageSystemCaption => 'SYSTEM';

  @override
  String get languageItalian => 'Italiano';

  @override
  String get languageItalianCaption => 'ITALIANO';

  @override
  String get languageEnglish => 'English';

  @override
  String get languageEnglishCaption => 'ENGLISH';

  @override
  String get commonCancel => 'Cancel';

  @override
  String get commonRetry => 'Retry';

  @override
  String get timeAgoNow => 'NOW';

  @override
  String timeAgoMinutes(int n) {
    return '${n}M AGO';
  }

  @override
  String timeAgoHours(int n) {
    return '${n}H AGO';
  }

  @override
  String timeAgoDays(int n) {
    return '${n}D AGO';
  }

  @override
  String timeAgoWeeks(int n) {
    return '${n}W AGO';
  }

  @override
  String get relativeDayToday => 'TODAY';

  @override
  String get relativeDayYesterday => 'YESTERDAY';

  @override
  String relativeDayDaysAgo(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n DAYS AGO',
      one: '1 DAY AGO',
    );
    return '$_temp0';
  }

  @override
  String get errorCommentLength => 'Comments must be 1 to 500 characters.';

  @override
  String get errorCommentModerated => 'That language isn’t allowed.';

  @override
  String get errorUsernameFormat =>
      'Invalid username — 3-20 characters, lowercase letters, digits, underscore.';

  @override
  String get errorUsernameTaken => 'Username already taken';

  @override
  String get errorUsernameRejected => 'Not allowed';

  @override
  String get errorDisplayNameLength => 'The name must be 1 to 40 characters.';

  @override
  String get errorInvalidImage => 'Invalid image.';

  @override
  String get errorImageTooLarge => 'Image too large — pick a smaller one.';

  @override
  String get errorInvalidReport => 'Invalid report.';

  @override
  String get errorNoIdentityToken => 'Apple didn’t return an identity token.';

  @override
  String get errorNotAuthenticated => 'Not signed in.';

  @override
  String get errorUnauthorized => 'Session expired — sign in again.';

  @override
  String spotMembers(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n MEMBERS',
      one: '1 MEMBER',
    );
    return '$_temp0';
  }

  @override
  String get spotMembersUnknown => '— MEMBERS';

  @override
  String get spotDayToday => 'TODAY';

  @override
  String get spotDayTomorrow => 'TOMORROW';

  @override
  String historyCaption(int n, String hours) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n SESSIONS',
      one: '1 SESSION',
    );
    return '$_temp0 · $hours ON WATER';
  }

  @override
  String get historyCaptionUnknown => '— SESSIONS · — H ON WATER';

  @override
  String postComments(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n comments',
      one: '1 comment',
    );
    return '$_temp0';
  }

  @override
  String gearCaption(int n, String hours) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n ITEMS',
      one: '1 ITEM',
    );
    return '$_temp0 · $hours TRACKED';
  }

  @override
  String get gearCaptionUnknown => '— ITEMS · — H TRACKED';

  @override
  String gearUnderusedSessions(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n sessions',
      one: '1 session',
    );
    return '$_temp0';
  }

  @override
  String leaderboardJumps(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n JUMPS',
      one: '1 JUMP',
    );
    return '$_temp0';
  }

  @override
  String coachCaption(int insights, int sessions) {
    String _temp0 = intl.Intl.pluralLogic(
      insights,
      locale: localeName,
      other: '$insights NEW INSIGHTS',
      one: '1 NEW INSIGHT',
    );
    String _temp1 = intl.Intl.pluralLogic(
      sessions,
      locale: localeName,
      other: '$sessions SESSIONS',
      one: '1 SESSION',
    );
    return '$_temp0 FROM $_temp1';
  }

  @override
  String sessionJumps(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n JUMPS',
      one: '1 JUMP',
    );
    return '$_temp0';
  }

  @override
  String sessionAllJumps(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'ALL $n JUMPS',
      one: 'ALL 1 JUMP',
    );
    return '$_temp0';
  }

  @override
  String get sportKite => 'KITE';

  @override
  String get sportWing => 'WING';

  @override
  String get metricHeight => 'HEIGHT';

  @override
  String get metricAirtime => 'AIRTIME';

  @override
  String get metricSpeed => 'SPEED';

  @override
  String get metricDistance => 'DISTANCE';

  @override
  String get metricFoilTime => 'FOIL TIME';

  @override
  String get a11yBack => 'Back';

  @override
  String get a11yMore => 'More';

  @override
  String get a11yProfile => 'Profile';

  @override
  String get a11ySendComment => 'Send comment';

  @override
  String get a11ySendingComment => 'Sending comment';

  @override
  String get a11yStepBack => 'Step back';

  @override
  String get a11yStepForward => 'Step forward';

  @override
  String get a11yScrubReplay => 'Scrub jump replay';

  @override
  String a11yLastSession(String spot) {
    return 'Last session — $spot';
  }

  @override
  String a11yJumpRow(int rank, String metres) {
    return 'Jump $rank, $metres metres';
  }
}
