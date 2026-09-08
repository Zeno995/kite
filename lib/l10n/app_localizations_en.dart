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
}
