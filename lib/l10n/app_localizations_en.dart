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
}
