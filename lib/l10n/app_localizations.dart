import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_it.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('it'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Kite'**
  String get appTitle;

  /// Natural-case name of the Home tab, read by the screen reader. The glyphs on screen come from tabHomeCaption.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get tabHome;

  /// Caption form of the Home tab label, already uppercase (ui-spec §1.4): the tab bar renders it verbatim, no toUpperCase() in code.
  ///
  /// In en, this message translates to:
  /// **'HOME'**
  String get tabHomeCaption;

  /// No description provided for @tabStats.
  ///
  /// In en, this message translates to:
  /// **'Stats'**
  String get tabStats;

  /// No description provided for @tabStatsCaption.
  ///
  /// In en, this message translates to:
  /// **'STATS'**
  String get tabStatsCaption;

  /// No description provided for @tabFeed.
  ///
  /// In en, this message translates to:
  /// **'Feed'**
  String get tabFeed;

  /// No description provided for @tabFeedCaption.
  ///
  /// In en, this message translates to:
  /// **'FEED'**
  String get tabFeedCaption;

  /// No description provided for @tabCoach.
  ///
  /// In en, this message translates to:
  /// **'Coach'**
  String get tabCoach;

  /// No description provided for @tabCoachCaption.
  ///
  /// In en, this message translates to:
  /// **'COACH'**
  String get tabCoachCaption;

  /// No description provided for @tabYou.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get tabYou;

  /// No description provided for @tabYouCaption.
  ///
  /// In en, this message translates to:
  /// **'YOU'**
  String get tabYouCaption;

  /// No description provided for @loginTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get loginTitle;

  /// No description provided for @loginExplainer.
  ///
  /// In en, this message translates to:
  /// **'You need an account to publish and follow other riders — tracking stays free'**
  String get loginExplainer;

  /// No description provided for @loginOfflineExplainer.
  ///
  /// In en, this message translates to:
  /// **'Sign-in unavailable: this build was compiled without a backend. Tracking stays free.'**
  String get loginOfflineExplainer;

  /// Whole SnackBar sentence after a failed sign-in — the invitation to retry is part of the message, never concatenated in code.
  ///
  /// In en, this message translates to:
  /// **'Sign-in failed. Try again.'**
  String get loginRetryMessage;

  /// Whole SnackBar sentence after a failed write of a preference — the invitation to retry is part of the message, never concatenated in code.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t save. Try again.'**
  String get errorSaveFailedRetry;

  /// No description provided for @profileSettingsLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get profileSettingsLanguage;

  /// Title of the language picker sheet, caption style: already uppercase, rendered verbatim.
  ///
  /// In en, this message translates to:
  /// **'LANGUAGE'**
  String get languageSheetTitle;

  /// No description provided for @languageSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get languageSystem;

  /// Trailing value of the Language settings row when no override is set, caption style: already uppercase, rendered verbatim.
  ///
  /// In en, this message translates to:
  /// **'SYSTEM'**
  String get languageSystemCaption;

  /// No description provided for @languageItalian.
  ///
  /// In en, this message translates to:
  /// **'Italiano'**
  String get languageItalian;

  /// No description provided for @languageItalianCaption.
  ///
  /// In en, this message translates to:
  /// **'ITALIANO'**
  String get languageItalianCaption;

  /// No description provided for @languageEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageEnglish;

  /// No description provided for @languageEnglishCaption.
  ///
  /// In en, this message translates to:
  /// **'ENGLISH'**
  String get languageEnglishCaption;

  /// Button label, not a sentence: never concatenated into a longer message.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get commonCancel;

  /// Button label, not a sentence: never concatenated into a longer message (see loginRetryMessage / errorSaveFailedRetry).
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get commonRetry;

  /// Feed/comment timestamp caption, less than a minute old: already uppercase mono, rendered verbatim.
  ///
  /// In en, this message translates to:
  /// **'NOW'**
  String get timeAgoNow;

  /// Feed/comment timestamp caption, minutes bucket. Caption style: already uppercase.
  ///
  /// In en, this message translates to:
  /// **'{n}M AGO'**
  String timeAgoMinutes(int n);

  /// Feed/comment timestamp caption, hours bucket.
  ///
  /// In en, this message translates to:
  /// **'{n}H AGO'**
  String timeAgoHours(int n);

  /// Feed/comment timestamp caption, days bucket (under a week).
  ///
  /// In en, this message translates to:
  /// **'{n}D AGO'**
  String timeAgoDays(int n);

  /// Feed/comment timestamp caption, weeks bucket (a week and older).
  ///
  /// In en, this message translates to:
  /// **'{n}W AGO'**
  String timeAgoWeeks(int n);

  /// Home last-session badge, caption style: already uppercase.
  ///
  /// In en, this message translates to:
  /// **'TODAY'**
  String get relativeDayToday;

  /// No description provided for @relativeDayYesterday.
  ///
  /// In en, this message translates to:
  /// **'YESTERDAY'**
  String get relativeDayYesterday;

  /// Home last-session badge, two days and older.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 DAY AGO} other{{n} DAYS AGO}}'**
  String relativeDayDaysAgo(int n);

  /// No description provided for @errorCommentLength.
  ///
  /// In en, this message translates to:
  /// **'Comments must be 1 to 500 characters.'**
  String get errorCommentLength;

  /// No description provided for @errorCommentModerated.
  ///
  /// In en, this message translates to:
  /// **'That language isn’t allowed.'**
  String get errorCommentModerated;

  /// No description provided for @errorUsernameFormat.
  ///
  /// In en, this message translates to:
  /// **'Invalid username — 3-20 characters, lowercase letters, digits, underscore.'**
  String get errorUsernameFormat;

  /// No description provided for @errorUsernameTaken.
  ///
  /// In en, this message translates to:
  /// **'Username already taken'**
  String get errorUsernameTaken;

  /// No description provided for @errorUsernameRejected.
  ///
  /// In en, this message translates to:
  /// **'Not allowed'**
  String get errorUsernameRejected;

  /// No description provided for @errorDisplayNameLength.
  ///
  /// In en, this message translates to:
  /// **'The name must be 1 to 40 characters.'**
  String get errorDisplayNameLength;

  /// No description provided for @errorInvalidImage.
  ///
  /// In en, this message translates to:
  /// **'Invalid image.'**
  String get errorInvalidImage;

  /// No description provided for @errorImageTooLarge.
  ///
  /// In en, this message translates to:
  /// **'Image too large — pick a smaller one.'**
  String get errorImageTooLarge;

  /// No description provided for @errorInvalidReport.
  ///
  /// In en, this message translates to:
  /// **'Invalid report.'**
  String get errorInvalidReport;

  /// No description provided for @errorNoIdentityToken.
  ///
  /// In en, this message translates to:
  /// **'Apple didn’t return an identity token.'**
  String get errorNoIdentityToken;

  /// No description provided for @errorNotAuthenticated.
  ///
  /// In en, this message translates to:
  /// **'Not signed in.'**
  String get errorNotAuthenticated;

  /// No description provided for @errorUnauthorized.
  ///
  /// In en, this message translates to:
  /// **'Session expired — sign in again.'**
  String get errorUnauthorized;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'it'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'it':
      return AppLocalizationsIt();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
