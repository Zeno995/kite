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
}
