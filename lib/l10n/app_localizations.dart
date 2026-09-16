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

  /// Shown instead of the Apple button where the Apple flow can't work (Android without a configured Services ID). A92.
  ///
  /// In en, this message translates to:
  /// **'Sign in with Apple isn\'t available on this device. Sign in from your iPhone, or use another provider.'**
  String get loginAppleUnavailable;

  /// Google sign-in button label. Wording fixed by Google Identity brand guidelines. N46.
  ///
  /// In en, this message translates to:
  /// **'Sign in with Google'**
  String get loginGoogleButton;

  /// Shown when the Google flow can't complete here: OAuth client ids missing, or the device has no working Google sign-in provider (Android without Play Services). Non-retryable, so no retry wording. N46.
  ///
  /// In en, this message translates to:
  /// **'Sign in with Google isn\'t available on this device. Try another sign-in option, or sign in from another device.'**
  String get loginGoogleUnavailable;

  /// Shown when neither Apple nor Google sign-in can work here. N46/A92.
  ///
  /// In en, this message translates to:
  /// **'No sign-in provider is available on this device. Sign in from your iPhone to publish and follow.'**
  String get loginNoProviderAvailable;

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

  /// Spot group card, member count. Caption style: already uppercase.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 MEMBER} other{{n} MEMBERS}}'**
  String spotMembers(int n);

  /// Spot group card while the count is unknown (loading or failed) — never a fabricated 0.
  ///
  /// In en, this message translates to:
  /// **'— MEMBERS'**
  String get spotMembersUnknown;

  /// Forecast day tab, bucket 0. Caption style: already uppercase.
  ///
  /// In en, this message translates to:
  /// **'TODAY'**
  String get spotDayToday;

  /// Forecast day tab, bucket 1. Caption style: already uppercase.
  ///
  /// In en, this message translates to:
  /// **'TOMORROW'**
  String get spotDayTomorrow;

  /// History header caption. {hours} arrives already formatted with its own unit (formatHours: '486 H', '45 MIN').
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 SESSION} other{{n} SESSIONS}} · {hours} ON WATER'**
  String historyCaption(int n, String hours);

  /// History header while the totals are unknown — never a fabricated 0.
  ///
  /// In en, this message translates to:
  /// **'— SESSIONS · — H ON WATER'**
  String get historyCaptionUnknown;

  /// Post detail, comments header (the server count, not the loaded page length).
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 comment} other{{n} comments}}'**
  String postComments(int n);

  /// Quiver header caption. {hours} arrives already formatted with its own unit (formatHours).
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 ITEM} other{{n} ITEMS}} · {hours} TRACKED'**
  String gearCaption(int n, String hours);

  /// Quiver header while the totals are unknown — never a fabricated 0.
  ///
  /// In en, this message translates to:
  /// **'— ITEMS · — H TRACKED'**
  String get gearCaptionUnknown;

  /// Session count inside the Quiver insight footnote, natural case.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 session} other{{n} sessions}}'**
  String gearUnderusedSessions(int n);

  /// Leaderboard row caption, jump count. Caption style: already uppercase.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 JUMP} other{{n} JUMPS}}'**
  String leaderboardJumps(int n);

  /// Coach header caption. Caption style: already uppercase.
  ///
  /// In en, this message translates to:
  /// **'{insights, plural, =1{1 NEW INSIGHT} other{{insights} NEW INSIGHTS}} FROM {sessions, plural, =1{1 SESSION} other{{sessions} SESSIONS}}'**
  String coachCaption(int insights, int sessions);

  /// Session/Home meta caption, jump count. Caption style: already uppercase.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 JUMP} other{{n} JUMPS}}'**
  String sessionJumps(int n);

  /// Session detail, the button that opens the full jump list. Caption style: already uppercase.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{ALL 1 JUMP} other{ALL {n} JUMPS}}'**
  String sessionAllJumps(int n);

  /// Sport badge. The enum name is a wire value (Sport.fromName), never copy.
  ///
  /// In en, this message translates to:
  /// **'KITE'**
  String get sportKite;

  /// No description provided for @sportWing.
  ///
  /// In en, this message translates to:
  /// **'WING'**
  String get sportWing;

  /// Leaderboard metric chip. Caption style: already uppercase.
  ///
  /// In en, this message translates to:
  /// **'HEIGHT'**
  String get metricHeight;

  /// No description provided for @metricAirtime.
  ///
  /// In en, this message translates to:
  /// **'AIRTIME'**
  String get metricAirtime;

  /// No description provided for @metricSpeed.
  ///
  /// In en, this message translates to:
  /// **'SPEED'**
  String get metricSpeed;

  /// No description provided for @metricDistance.
  ///
  /// In en, this message translates to:
  /// **'DISTANCE'**
  String get metricDistance;

  /// No description provided for @metricFoilTime.
  ///
  /// In en, this message translates to:
  /// **'FOIL TIME'**
  String get metricFoilTime;

  /// Screen-reader label of the back chevron. Natural case: it is spoken, not drawn.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get a11yBack;

  /// No description provided for @a11yMore.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get a11yMore;

  /// No description provided for @a11yProfile.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get a11yProfile;

  /// No description provided for @a11ySendComment.
  ///
  /// In en, this message translates to:
  /// **'Send comment'**
  String get a11ySendComment;

  /// Screen-reader label of the comment send button while the comment is in flight.
  ///
  /// In en, this message translates to:
  /// **'Sending comment'**
  String get a11ySendingComment;

  /// No description provided for @a11yStepBack.
  ///
  /// In en, this message translates to:
  /// **'Step back'**
  String get a11yStepBack;

  /// No description provided for @a11yStepForward.
  ///
  /// In en, this message translates to:
  /// **'Step forward'**
  String get a11yStepForward;

  /// No description provided for @a11yScrubReplay.
  ///
  /// In en, this message translates to:
  /// **'Scrub jump replay'**
  String get a11yScrubReplay;

  /// Screen-reader label of the Home last-session card.
  ///
  /// In en, this message translates to:
  /// **'Last session — {spot}'**
  String a11yLastSession(String spot);

  /// Screen-reader label of a jump row in Session Detail.
  ///
  /// In en, this message translates to:
  /// **'Jump {rank}, {metres} metres'**
  String a11yJumpRow(int rank, String metres);

  /// Onboarding step counter drawn on screen, caption style: already uppercase, rendered verbatim.
  ///
  /// In en, this message translates to:
  /// **'STEP {current} OF {total}'**
  String onboardingStepCaption(int current, int total);

  /// Screen-reader label of the onboarding step indicator bars. Natural case: it is spoken, not drawn.
  ///
  /// In en, this message translates to:
  /// **'Step {current} of {total}'**
  String a11yStepProgress(int current, int total);

  /// Onboarding skip link, caption style: already uppercase, rendered verbatim.
  ///
  /// In en, this message translates to:
  /// **'SKIP'**
  String get onboardingSkipCaption;

  /// No description provided for @onboardingContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get onboardingContinue;

  /// No description provided for @onboardingSportTitle.
  ///
  /// In en, this message translates to:
  /// **'What do you ride?'**
  String get onboardingSportTitle;

  /// No description provided for @onboardingSportSubtitle.
  ///
  /// In en, this message translates to:
  /// **'This sets which metrics we record. You can change it before any session.'**
  String get onboardingSportSubtitle;

  /// No description provided for @onboardingSportWing.
  ///
  /// In en, this message translates to:
  /// **'Wingfoil'**
  String get onboardingSportWing;

  /// Metrics recorded for wingfoil, caption style: already uppercase.
  ///
  /// In en, this message translates to:
  /// **'FOIL TIME · PUMP RATE · TACKS · VMG'**
  String get onboardingSportWingCaption;

  /// No description provided for @onboardingSportKite.
  ///
  /// In en, this message translates to:
  /// **'Kitesurf'**
  String get onboardingSportKite;

  /// No description provided for @onboardingSportKiteCaption.
  ///
  /// In en, this message translates to:
  /// **'JUMP HEIGHT · AIRTIME · SPEED'**
  String get onboardingSportKiteCaption;

  /// No description provided for @onboardingSportBoth.
  ///
  /// In en, this message translates to:
  /// **'Both'**
  String get onboardingSportBoth;

  /// No description provided for @onboardingSportBothCaption.
  ///
  /// In en, this message translates to:
  /// **'PICK PER SESSION ON THE WATCH'**
  String get onboardingSportBothCaption;

  /// Caption of the 'Both' sport card where there is no Apple Watch to pick on. N214.
  ///
  /// In en, this message translates to:
  /// **'PICK PER SESSION'**
  String get onboardingSportBothCaptionNoWatch;

  /// No description provided for @onboardingSportFootnote.
  ///
  /// In en, this message translates to:
  /// **'Works with Apple Watch alone.\nNo extra sensor to buy.'**
  String get onboardingSportFootnote;

  /// Step 1 footnote on platforms with no session source. N214.
  ///
  /// In en, this message translates to:
  /// **'Sessions are recorded by the Kite app on Apple Watch.\nThis phone shows them, with the feed and the forecast.'**
  String get onboardingSportFootnoteNoWatch;

  /// No description provided for @onboardingLevelTitle.
  ///
  /// In en, this message translates to:
  /// **'Where are you now?'**
  String get onboardingLevelTitle;

  /// No description provided for @onboardingLevelSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Only used to calibrate Coach advice. It never gates a metric.'**
  String get onboardingLevelSubtitle;

  /// No description provided for @onboardingLevelLearning.
  ///
  /// In en, this message translates to:
  /// **'Learning'**
  String get onboardingLevelLearning;

  /// No description provided for @onboardingLevelLearningCaption.
  ///
  /// In en, this message translates to:
  /// **'Still working on consistent riding upwind'**
  String get onboardingLevelLearningCaption;

  /// No description provided for @onboardingLevelIntermediate.
  ///
  /// In en, this message translates to:
  /// **'Intermediate'**
  String get onboardingLevelIntermediate;

  /// No description provided for @onboardingLevelIntermediateCaption.
  ///
  /// In en, this message translates to:
  /// **'Riding both ways, jumping or foiling, chasing numbers'**
  String get onboardingLevelIntermediateCaption;

  /// No description provided for @onboardingLevelAdvanced.
  ///
  /// In en, this message translates to:
  /// **'Advanced'**
  String get onboardingLevelAdvanced;

  /// No description provided for @onboardingLevelAdvancedCaption.
  ///
  /// In en, this message translates to:
  /// **'Tricks, high jumps, racing, coaching others'**
  String get onboardingLevelAdvancedCaption;

  /// No description provided for @onboardingLevelNote.
  ///
  /// In en, this message translates to:
  /// **'We never gate a metric behind level. This only shapes what Coach says to you.'**
  String get onboardingLevelNote;

  /// No description provided for @onboardingSpotTitle.
  ///
  /// In en, this message translates to:
  /// **'Your home spot'**
  String get onboardingSpotTitle;

  /// No description provided for @onboardingSpotSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Pinned to your dashboard with the wind forecast and the best window today.'**
  String get onboardingSpotSubtitle;

  /// No description provided for @onboardingSpotSetHome.
  ///
  /// In en, this message translates to:
  /// **'Set as home spot'**
  String get onboardingSpotSetHome;

  /// No description provided for @onboardingSpotContinueWithout.
  ///
  /// In en, this message translates to:
  /// **'Continue without one'**
  String get onboardingSpotContinueWithout;

  /// No description provided for @onboardingPermissionsTitle.
  ///
  /// In en, this message translates to:
  /// **'Two permissions, asked on the Watch'**
  String get onboardingPermissionsTitle;

  /// Step 4 heading on platforms that record nothing. N214.
  ///
  /// In en, this message translates to:
  /// **'Nothing to allow here'**
  String get onboardingPermissionsTitleNoWatch;

  /// No description provided for @onboardingPermissionsNameHint.
  ///
  /// In en, this message translates to:
  /// **'Your name (optional)'**
  String get onboardingPermissionsNameHint;

  /// No description provided for @onboardingPermissionsLocationTitle.
  ///
  /// In en, this message translates to:
  /// **'Location'**
  String get onboardingPermissionsLocationTitle;

  /// No description provided for @onboardingPermissionsLocationBody.
  ///
  /// In en, this message translates to:
  /// **'The Watch asks for it at your first session start. It records your track on the Watch itself — the phone can stay in the van.'**
  String get onboardingPermissionsLocationBody;

  /// No description provided for @onboardingPermissionsHealthTitle.
  ///
  /// In en, this message translates to:
  /// **'Apple Health'**
  String get onboardingPermissionsHealthTitle;

  /// No description provided for @onboardingPermissionsHealthBody.
  ///
  /// In en, this message translates to:
  /// **'Required: every session runs as a Health workout, which is what keeps GPS alive in the background. Heart rate and calories are saved to Health. The Watch asks at your first session.'**
  String get onboardingPermissionsHealthBody;

  /// Step 4 info card title on platforms with no session source. N214.
  ///
  /// In en, this message translates to:
  /// **'This phone doesn\'t record'**
  String get onboardingPermissionsNoWatchCardTitle;

  /// Step 4 info card body on platforms with no session source. N214.
  ///
  /// In en, this message translates to:
  /// **'No location, no health data, nothing asked. Sessions come from the Kite app on Apple Watch. What works here: the feed, the leaderboards, your spot\'s forecast and your gear.'**
  String get onboardingPermissionsNoWatchCardBody;

  /// No description provided for @onboardingPermissionsFinish.
  ///
  /// In en, this message translates to:
  /// **'Start riding'**
  String get onboardingPermissionsFinish;

  /// No description provided for @onboardingReliabilityNote.
  ///
  /// In en, this message translates to:
  /// **'Sessions record on-device and sync later. Airplane mode, dead phone, no signal — you don\'t lose a session.'**
  String get onboardingReliabilityNote;

  /// No description provided for @spotPickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Pick a spot'**
  String get spotPickerTitle;

  /// No description provided for @spotSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search spots by name'**
  String get spotSearchHint;

  /// Header above the spot search results, caption style: already uppercase.
  ///
  /// In en, this message translates to:
  /// **'RESULTS'**
  String get spotSearchResultsCaption;

  /// No description provided for @spotSearchOffline.
  ///
  /// In en, this message translates to:
  /// **'You need a connection to search for a spot.'**
  String get spotSearchOffline;

  /// No description provided for @spotSearchEmptyPrompt.
  ///
  /// In en, this message translates to:
  /// **'Search for a spot by name.'**
  String get spotSearchEmptyPrompt;

  /// No description provided for @spotSearchSearching.
  ///
  /// In en, this message translates to:
  /// **'Searching…'**
  String get spotSearchSearching;

  /// No description provided for @spotSearchNoResults.
  ///
  /// In en, this message translates to:
  /// **'No spot found.'**
  String get spotSearchNoResults;

  /// No description provided for @spotSearchError.
  ///
  /// In en, this message translates to:
  /// **'Search failed. Try again.'**
  String get spotSearchError;

  /// No description provided for @spotProposeCta.
  ///
  /// In en, this message translates to:
  /// **'Suggest \"{query}\"'**
  String spotProposeCta(String query);

  /// No description provided for @spotProposeTitle.
  ///
  /// In en, this message translates to:
  /// **'Suggest a spot'**
  String get spotProposeTitle;

  /// No description provided for @spotProposeNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Spot name'**
  String get spotProposeNameLabel;

  /// No description provided for @spotProposeWhereLabel.
  ///
  /// In en, this message translates to:
  /// **'Where it is'**
  String get spotProposeWhereLabel;

  /// No description provided for @spotProposeConfirm.
  ///
  /// In en, this message translates to:
  /// **'Suggest'**
  String get spotProposeConfirm;

  /// No description provided for @spotProposeDuplicateQuestion.
  ///
  /// In en, this message translates to:
  /// **'Did you mean {name}, {km} km away?'**
  String spotProposeDuplicateQuestion(String name, String km);

  /// No description provided for @spotProposeDuplicateUse.
  ///
  /// In en, this message translates to:
  /// **'Yes, that\'s it'**
  String get spotProposeDuplicateUse;

  /// No description provided for @spotProposeDuplicateNone.
  ///
  /// In en, this message translates to:
  /// **'No, it\'s a different place'**
  String get spotProposeDuplicateNone;

  /// No description provided for @spotProposePendingBadge.
  ///
  /// In en, this message translates to:
  /// **'AWAITING APPROVAL'**
  String get spotProposePendingBadge;

  /// No description provided for @spotProposeRejectedBadge.
  ///
  /// In en, this message translates to:
  /// **'NOT APPROVED — {reason}'**
  String spotProposeRejectedBadge(String reason);

  /// No description provided for @spotProposeSent.
  ///
  /// In en, this message translates to:
  /// **'Suggestion sent. The spot is already yours to use; everyone will see it once approved.'**
  String get spotProposeSent;

  /// No description provided for @spotProposeError.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t send the suggestion. Try again.'**
  String get spotProposeError;

  /// No description provided for @spotProposeGeocodeError.
  ///
  /// In en, this message translates to:
  /// **'Place lookup failed. Try again.'**
  String get spotProposeGeocodeError;

  /// No description provided for @spotProposeGeocodeEmpty.
  ///
  /// In en, this message translates to:
  /// **'No place found with that name.'**
  String get spotProposeGeocodeEmpty;

  /// No description provided for @spotProposeSignInRequired.
  ///
  /// In en, this message translates to:
  /// **'Sign in to suggest a spot.'**
  String get spotProposeSignInRequired;

  /// No description provided for @spotProposeLimitReached.
  ///
  /// In en, this message translates to:
  /// **'You already have 5 suggestions pending. Wait for them to be reviewed.'**
  String get spotProposeLimitReached;

  /// No description provided for @spotProposeCheckNameOrLimit.
  ///
  /// In en, this message translates to:
  /// **'Suggestion not accepted. Check the name, or you may already have 5 pending.'**
  String get spotProposeCheckNameOrLimit;

  /// No description provided for @spotSessionUnknownTitle.
  ///
  /// In en, this message translates to:
  /// **'Spot not recognised'**
  String get spotSessionUnknownTitle;

  /// No description provided for @spotSessionUnknownCta.
  ///
  /// In en, this message translates to:
  /// **'Name this place'**
  String get spotSessionUnknownCta;

  /// Home header greeting when the home-spot forecast is at or above kWindsUpMinKt.
  ///
  /// In en, this message translates to:
  /// **'Wind\'s up, {name}'**
  String homeGreeting(String name);

  /// Home header greeting with no forecast, or below the planing threshold — it asserts nothing about the wind (N182).
  ///
  /// In en, this message translates to:
  /// **'Hi, {name}'**
  String homeGreetingCalm(String name);

  /// No description provided for @homeSetSpotCta.
  ///
  /// In en, this message translates to:
  /// **'Set your home spot'**
  String get homeSetSpotCta;

  /// Caption above the home-spot hero card, already uppercase.
  ///
  /// In en, this message translates to:
  /// **'HOME SPOT'**
  String get homeSpotCaption;

  /// No description provided for @homeWeatherUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Weather unavailable'**
  String get homeWeatherUnavailable;

  /// No description provided for @homeWeatherLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading…'**
  String get homeWeatherLoading;

  /// No description provided for @homeSpotErrorNote.
  ///
  /// In en, this message translates to:
  /// **'Spot data didn’t load — pull to retry.'**
  String get homeSpotErrorNote;

  /// Wind detail next to the hero numeral, caption style: already uppercase.
  ///
  /// In en, this message translates to:
  /// **'GUST {gust} · {dir}'**
  String homeGustCaption(int gust, String dir);

  /// Provenance of the wind numbers, caption style: already uppercase.
  ///
  /// In en, this message translates to:
  /// **'OPEN-METEO FORECAST'**
  String get homeForecastSourceCaption;

  /// Best forecast window of the day, caption style: already uppercase. {from}/{to} are already-formatted hour labels.
  ///
  /// In en, this message translates to:
  /// **'BEST WINDOW {from}–{to}'**
  String homeBestWindowCaption(String from, String to);

  /// No description provided for @homeNoWindowTodayCaption.
  ///
  /// In en, this message translates to:
  /// **'NO USABLE WINDOW TODAY'**
  String get homeNoWindowTodayCaption;

  /// Trailing link of the hero card, caption style: already uppercase.
  ///
  /// In en, this message translates to:
  /// **'FULL FORECAST ›'**
  String get homeFullForecastLink;

  /// No description provided for @homeLastSessionCaption.
  ///
  /// In en, this message translates to:
  /// **'LAST SESSION'**
  String get homeLastSessionCaption;

  /// Trailing link of the Last session header, caption style: already uppercase.
  ///
  /// In en, this message translates to:
  /// **'ALL {n} ›'**
  String homeAllSessionsLink(int n);

  /// No description provided for @errorSessionsUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Sessions unavailable — try reopening the app'**
  String get errorSessionsUnavailable;

  /// No description provided for @homeThirtyDaysCaption.
  ///
  /// In en, this message translates to:
  /// **'30 DAYS'**
  String get homeThirtyDaysCaption;

  /// No description provided for @homeTrendsLink.
  ///
  /// In en, this message translates to:
  /// **'TRENDS ›'**
  String get homeTrendsLink;

  /// No description provided for @homeEmptyWatchNotPaired.
  ///
  /// In en, this message translates to:
  /// **'Kite records from your Apple Watch — pair one to start tracking'**
  String get homeEmptyWatchNotPaired;

  /// No description provided for @homeEmptyWatchUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Kite records from an Apple Watch — this device can\'t pair with one'**
  String get homeEmptyWatchUnsupported;

  /// No description provided for @homeEmptyWatchAppNotInstalled.
  ///
  /// In en, this message translates to:
  /// **'Install Kite on your wrist: Watch app on your iPhone → Kite → Install'**
  String get homeEmptyWatchAppNotInstalled;

  /// No description provided for @homeEmptyWatchReady.
  ///
  /// In en, this message translates to:
  /// **'Start a session from your wrist — it lands here when you stop'**
  String get homeEmptyWatchReady;

  /// No description provided for @sessionsEmptyNone.
  ///
  /// In en, this message translates to:
  /// **'No sessions yet — your first ride will land here'**
  String get sessionsEmptyNone;

  /// Home empty state on platforms with no session source (Android). N209.
  ///
  /// In en, this message translates to:
  /// **'No tracking on this device — sessions are recorded by the Kite app on Apple Watch. Feed, leaderboards and forecast work here.'**
  String get homeEmptyNoSessionSource;

  /// History empty state on platforms with no session source (Android). N209.
  ///
  /// In en, this message translates to:
  /// **'Nothing to show — sessions are recorded by the Kite app on Apple Watch, and this device can\'t record them.'**
  String get historyEmptyNoSessionSource;

  /// Unit caption under the height hero when the session has no jump at all — never a fabricated 0.
  ///
  /// In en, this message translates to:
  /// **'NO JUMPS'**
  String get sessionNoJumpsCaption;

  /// Unit caption under the height hero when the session holds the personal best. {unit} is the already-localized unit symbol.
  ///
  /// In en, this message translates to:
  /// **'{unit} · PB'**
  String sessionPbCaption(String unit);

  /// Meta line of a session card: spot, duration and the already-pluralized jump count.
  ///
  /// In en, this message translates to:
  /// **'{spot} · {duration} · {jumps}'**
  String sessionMetaCaption(String spot, String duration, String jumps);

  /// No description provided for @metricFoilCaption.
  ///
  /// In en, this message translates to:
  /// **'FOIL'**
  String get metricFoilCaption;

  /// Mini-stat caption of the best airtime in seconds, already uppercase.
  ///
  /// In en, this message translates to:
  /// **'AIRTIME S'**
  String get metricAirtimeSecondsCaption;

  /// No description provided for @metricSessionsCaption.
  ///
  /// In en, this message translates to:
  /// **'SESSIONS'**
  String get metricSessionsCaption;

  /// No description provided for @metricOnWaterCaption.
  ///
  /// In en, this message translates to:
  /// **'ON WATER'**
  String get metricOnWaterCaption;

  /// No description provided for @historyTitle.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get historyTitle;

  /// No description provided for @historyPeriodMonthCaption.
  ///
  /// In en, this message translates to:
  /// **'MONTH'**
  String get historyPeriodMonthCaption;

  /// No description provided for @historyPeriodSeasonCaption.
  ///
  /// In en, this message translates to:
  /// **'SEASON'**
  String get historyPeriodSeasonCaption;

  /// No description provided for @historyPeriodAllTimeCaption.
  ///
  /// In en, this message translates to:
  /// **'ALL TIME'**
  String get historyPeriodAllTimeCaption;

  /// No description provided for @historyNoSessionsInPeriod.
  ///
  /// In en, this message translates to:
  /// **'No sessions in this period'**
  String get historyNoSessionsInPeriod;

  /// Swipe-to-delete background of a history row, caption style: already uppercase.
  ///
  /// In en, this message translates to:
  /// **'DELETE'**
  String get historyDeleteSwipeCaption;

  /// All-time personal best badge on the chart card. {value} is already formatted with the rider's units.
  ///
  /// In en, this message translates to:
  /// **'PB {value}'**
  String historyPbBadge(String value);

  /// Same badge with the period-over-period delta in front ({delta} arrives signed and with its % sign).
  ///
  /// In en, this message translates to:
  /// **'{delta} · PB {value}'**
  String historyPbBadgeWithDelta(String delta, String value);

  /// No description provided for @sessionUnnamedSpot.
  ///
  /// In en, this message translates to:
  /// **'Unnamed spot'**
  String get sessionUnnamedSpot;

  /// No description provided for @metricAvgFoilTimeCaption.
  ///
  /// In en, this message translates to:
  /// **'AVG FOIL TIME'**
  String get metricAvgFoilTimeCaption;

  /// No description provided for @metricPumpPerMinAvgCaption.
  ///
  /// In en, this message translates to:
  /// **'PUMP / MIN AVG'**
  String get metricPumpPerMinAvgCaption;

  /// Meta line of a history row: sport badge and duration, both already formatted.
  ///
  /// In en, this message translates to:
  /// **'{sport} · {duration}'**
  String sessionSportDurationCaption(String sport, String duration);

  /// No description provided for @a11yFilter.
  ///
  /// In en, this message translates to:
  /// **'Filter'**
  String get a11yFilter;

  /// Spoken fragment inside a session row label when the session has no jump.
  ///
  /// In en, this message translates to:
  /// **'no jump'**
  String get a11yNoJumps;

  /// Spoken fragment inside a session row label when the session holds the all-time PB.
  ///
  /// In en, this message translates to:
  /// **'personal best'**
  String get a11yPersonalBest;

  /// No description provided for @sessionErrorLoad.
  ///
  /// In en, this message translates to:
  /// **'Could not load this session.'**
  String get sessionErrorLoad;

  /// No description provided for @sessionNotFound.
  ///
  /// In en, this message translates to:
  /// **'Session not found.'**
  String get sessionNotFound;

  /// No description provided for @sessionNewPbCaption.
  ///
  /// In en, this message translates to:
  /// **'NEW PB'**
  String get sessionNewPbCaption;

  /// PB badge with how much the previous best was beaten by, in metres.
  ///
  /// In en, this message translates to:
  /// **'NEW PB +{delta} M'**
  String sessionNewPbDeltaCaption(String delta);

  /// Session header subtitle: date, start–end time and duration, all already formatted.
  ///
  /// In en, this message translates to:
  /// **'{date} · {from}–{to} · {duration}'**
  String sessionDateCaption(
    String date,
    String from,
    String to,
    String duration,
  );

  /// No description provided for @sessionCaption.
  ///
  /// In en, this message translates to:
  /// **'SESSION'**
  String get sessionCaption;

  /// Session header eyebrow with the session's ordinal in the rider's history.
  ///
  /// In en, this message translates to:
  /// **'SESSION {n}'**
  String sessionOrdinalCaption(int n);

  /// No description provided for @sessionWindNotAppliedNote.
  ///
  /// In en, this message translates to:
  /// **'Wind {deg}° ({dir}) {kt} kt logged for this session, but not applied to its turns: turns are counted, not classified.'**
  String sessionWindNotAppliedNote(int deg, String dir, int kt);

  /// No description provided for @sessionWindUnknownNote.
  ///
  /// In en, this message translates to:
  /// **'Wind unknown for this session: turns are counted, not classified.'**
  String get sessionWindUnknownNote;

  /// No description provided for @sessionWindForecastNote.
  ///
  /// In en, this message translates to:
  /// **'Wind {deg}° from the spot forecast at session time.'**
  String sessionWindForecastNote(int deg);

  /// No description provided for @sessionWindForecastAxisNote.
  ///
  /// In en, this message translates to:
  /// **'Wind {deg}° — spot forecast, refined with this session\'s sailing axis.'**
  String sessionWindForecastAxisNote(int deg);

  /// Metric tile caption; {unit} is the rider's speed unit symbol (KT / MPH).
  ///
  /// In en, this message translates to:
  /// **'TOP SPEED {unit}'**
  String metricTopSpeedCaption(String unit);

  /// No description provided for @metricFoilTimeRatioCaption.
  ///
  /// In en, this message translates to:
  /// **'FOIL TIME · {pct}%'**
  String metricFoilTimeRatioCaption(int pct);

  /// Foil tile caption when the foil time was never measured — never a fabricated 0.
  ///
  /// In en, this message translates to:
  /// **'FOIL TIME · —'**
  String get metricFoilTimeUnknownCaption;

  /// No description provided for @metricPumpPerMinCaption.
  ///
  /// In en, this message translates to:
  /// **'PUMP / MIN'**
  String get metricPumpPerMinCaption;

  /// No description provided for @metricGybesLandedCaption.
  ///
  /// In en, this message translates to:
  /// **'GYBES LANDED'**
  String get metricGybesLandedCaption;

  /// Used instead of metricGybesLandedCaption when no wind is known, so the turns can't be classified (N222).
  ///
  /// In en, this message translates to:
  /// **'TURNS LANDED'**
  String get metricTurnsLandedCaption;

  /// No description provided for @metricJumpsCaption.
  ///
  /// In en, this message translates to:
  /// **'JUMPS'**
  String get metricJumpsCaption;

  /// No description provided for @metricAvgHeightCaption.
  ///
  /// In en, this message translates to:
  /// **'AVG HEIGHT {unit}'**
  String metricAvgHeightCaption(String unit);

  /// No description provided for @metricCleanLandingsCaption.
  ///
  /// In en, this message translates to:
  /// **'CLEAN LANDINGS'**
  String get metricCleanLandingsCaption;

  /// No description provided for @metricHeightUnitCaption.
  ///
  /// In en, this message translates to:
  /// **'HEIGHT {unit}'**
  String metricHeightUnitCaption(String unit);

  /// No description provided for @metricLandingCaption.
  ///
  /// In en, this message translates to:
  /// **'LANDING'**
  String get metricLandingCaption;

  /// No description provided for @metricUpwindVmgCaption.
  ///
  /// In en, this message translates to:
  /// **'UPWIND VMG KT'**
  String get metricUpwindVmgCaption;

  /// No description provided for @metricUpwindAngleCaption.
  ///
  /// In en, this message translates to:
  /// **'UPWIND ANGLE °'**
  String get metricUpwindAngleCaption;

  /// No description provided for @conditionWindCaption.
  ///
  /// In en, this message translates to:
  /// **'WIND'**
  String get conditionWindCaption;

  /// No description provided for @conditionGustCaption.
  ///
  /// In en, this message translates to:
  /// **'GUST'**
  String get conditionGustCaption;

  /// No description provided for @conditionDirCaption.
  ///
  /// In en, this message translates to:
  /// **'DIR'**
  String get conditionDirCaption;

  /// No description provided for @conditionAirCaption.
  ///
  /// In en, this message translates to:
  /// **'AIR'**
  String get conditionAirCaption;

  /// No description provided for @sessionNoGpsTrack.
  ///
  /// In en, this message translates to:
  /// **'No GPS track'**
  String get sessionNoGpsTrack;

  /// Map plate pill: distance and the already-pluralized jump count. The ▲ glyph is ui-spec §3 3.1's literal.
  ///
  /// In en, this message translates to:
  /// **'{distance} · {jumps} ▲'**
  String sessionMapPillCaption(String distance, String jumps);

  /// No description provided for @mapModeSpeedCaption.
  ///
  /// In en, this message translates to:
  /// **'SPEED'**
  String get mapModeSpeedCaption;

  /// No description provided for @mapModeFoilCaption.
  ///
  /// In en, this message translates to:
  /// **'FOIL'**
  String get mapModeFoilCaption;

  /// No description provided for @sessionBestJumpCaption.
  ///
  /// In en, this message translates to:
  /// **'BEST JUMP · #{index} · {time}'**
  String sessionBestJumpCaption(int index, String time);

  /// Hero jump card CTA, caption style: already uppercase.
  ///
  /// In en, this message translates to:
  /// **'▶ REPLAY'**
  String get sessionReplayCta;

  /// No description provided for @sessionNoJumps.
  ///
  /// In en, this message translates to:
  /// **'No jumps this session'**
  String get sessionNoJumps;

  /// Jumps really detected but with no measurable height (N317) — distinct from sessionNoJumps.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 jump · height not measured} other{{n} jumps · height not measured}}'**
  String sessionJumpsWithoutHeight(int n);

  /// No description provided for @sessionEnableMotionFitness.
  ///
  /// In en, this message translates to:
  /// **'Enable Motion & Fitness on the watch to measure height'**
  String get sessionEnableMotionFitness;

  /// No description provided for @visibilityPrivate.
  ///
  /// In en, this message translates to:
  /// **'Private'**
  String get visibilityPrivate;

  /// No description provided for @visibilityFollowers.
  ///
  /// In en, this message translates to:
  /// **'Followers'**
  String get visibilityFollowers;

  /// No description provided for @visibilityPublic.
  ///
  /// In en, this message translates to:
  /// **'Public'**
  String get visibilityPublic;

  /// No description provided for @visibilityPrivateCaption.
  ///
  /// In en, this message translates to:
  /// **'PRIVATE'**
  String get visibilityPrivateCaption;

  /// No description provided for @visibilityFollowersCaption.
  ///
  /// In en, this message translates to:
  /// **'FOLLOWERS'**
  String get visibilityFollowersCaption;

  /// No description provided for @visibilityPublicCaption.
  ///
  /// In en, this message translates to:
  /// **'PUBLIC'**
  String get visibilityPublicCaption;

  /// No description provided for @visibilityPrivateNote.
  ///
  /// In en, this message translates to:
  /// **'Private: only you. It shows up neither in the feed nor in the leaderboard.'**
  String get visibilityPrivateNote;

  /// No description provided for @visibilityFollowersNote.
  ///
  /// In en, this message translates to:
  /// **'Followers: the riders who follow you can see it.'**
  String get visibilityFollowersNote;

  /// No description provided for @visibilityPublicNote.
  ///
  /// In en, this message translates to:
  /// **'Public: everyone can see it and it counts for the spot leaderboard.'**
  String get visibilityPublicNote;

  /// No description provided for @sessionVisibilityChangeFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t change it. Try again.'**
  String get sessionVisibilityChangeFailed;

  /// No description provided for @sessionPublishFailed.
  ///
  /// In en, this message translates to:
  /// **'Publishing failed. Try again.'**
  String get sessionPublishFailed;

  /// No description provided for @sessionUnpublishCta.
  ///
  /// In en, this message translates to:
  /// **'Remove from the community'**
  String get sessionUnpublishCta;

  /// No description provided for @sessionUnpublishBody.
  ///
  /// In en, this message translates to:
  /// **'The session disappears from the feed, the leaderboard and your public profile. It stays on your phone and you can publish it again.'**
  String get sessionUnpublishBody;

  /// No description provided for @commonRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get commonRemove;

  /// No description provided for @sessionUnpublishFailed.
  ///
  /// In en, this message translates to:
  /// **'Removal failed. Try again.'**
  String get sessionUnpublishFailed;

  /// No description provided for @sessionDiaryCaption.
  ///
  /// In en, this message translates to:
  /// **'DIARY'**
  String get sessionDiaryCaption;

  /// No description provided for @sessionDiaryFeelingCaption.
  ///
  /// In en, this message translates to:
  /// **'FEELING'**
  String get sessionDiaryFeelingCaption;

  /// No description provided for @a11yFeeling.
  ///
  /// In en, this message translates to:
  /// **'Feeling {n}'**
  String a11yFeeling(int n);

  /// No description provided for @sessionDiaryNotesCaption.
  ///
  /// In en, this message translates to:
  /// **'NOTES'**
  String get sessionDiaryNotesCaption;

  /// No description provided for @sessionDiaryNotesHint.
  ///
  /// In en, this message translates to:
  /// **'Conditions, what worked, what didn\'t…'**
  String get sessionDiaryNotesHint;

  /// No description provided for @sessionDiaryGearCaption.
  ///
  /// In en, this message translates to:
  /// **'GEAR'**
  String get sessionDiaryGearCaption;

  /// No description provided for @sessionDiaryNoGear.
  ///
  /// In en, this message translates to:
  /// **'No gear in the quiver — add it from Profile → Gear / Quiver.'**
  String get sessionDiaryNoGear;

  /// No description provided for @sessionDiarySaving.
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get sessionDiarySaving;

  /// No description provided for @sessionDiarySave.
  ///
  /// In en, this message translates to:
  /// **'Save diary'**
  String get sessionDiarySave;

  /// A gear item written out: its name and its size label, both rider-entered data.
  ///
  /// In en, this message translates to:
  /// **'{name} {size}'**
  String gearNameSize(String name, String size);

  /// No description provided for @sessionShareCaption.
  ///
  /// In en, this message translates to:
  /// **'SHARE'**
  String get sessionShareCaption;

  /// No description provided for @sessionPublishing.
  ///
  /// In en, this message translates to:
  /// **'Publishing…'**
  String get sessionPublishing;

  /// No description provided for @sessionPublishCta.
  ///
  /// In en, this message translates to:
  /// **'Publish session'**
  String get sessionPublishCta;

  /// No description provided for @sessionRemoving.
  ///
  /// In en, this message translates to:
  /// **'Removing…'**
  String get sessionRemoving;

  /// No description provided for @syncStatusFailedCaption.
  ///
  /// In en, this message translates to:
  /// **'PUBLISHING FAILED'**
  String get syncStatusFailedCaption;

  /// No description provided for @syncStatusQueuedCaption.
  ///
  /// In en, this message translates to:
  /// **'QUEUED…'**
  String get syncStatusQueuedCaption;

  /// No description provided for @syncStatusPublishedCaption.
  ///
  /// In en, this message translates to:
  /// **'PUBLISHED'**
  String get syncStatusPublishedCaption;

  /// No description provided for @commonRetryCaption.
  ///
  /// In en, this message translates to:
  /// **'RETRY'**
  String get commonRetryCaption;

  /// No description provided for @sessionDiscardToLocalCaption.
  ///
  /// In en, this message translates to:
  /// **'BACK TO LOCAL'**
  String get sessionDiscardToLocalCaption;

  /// No description provided for @sessionEditTrack.
  ///
  /// In en, this message translates to:
  /// **'Edit track'**
  String get sessionEditTrack;

  /// No description provided for @sessionEditTrackPublishedNote.
  ///
  /// In en, this message translates to:
  /// **'Remove it from the community first'**
  String get sessionEditTrackPublishedNote;

  /// No description provided for @sessionEditTrackUnavailableNote.
  ///
  /// In en, this message translates to:
  /// **'Not available for this session'**
  String get sessionEditTrackUnavailableNote;

  /// No description provided for @sessionExport.
  ///
  /// In en, this message translates to:
  /// **'Export GPX + JSON'**
  String get sessionExport;

  /// No description provided for @sessionExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Export failed. Try again.'**
  String get sessionExportFailed;

  /// No description provided for @sessionDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete session'**
  String get sessionDelete;

  /// No description provided for @sessionDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'Derived metrics and PBs will be recomputed. This can\'t be undone.'**
  String get sessionDeleteBody;

  /// No description provided for @sessionDeleteBodyPublished.
  ///
  /// In en, this message translates to:
  /// **'It will be removed from the community too. Derived metrics and PBs will be recomputed. This can\'t be undone.'**
  String get sessionDeleteBodyPublished;

  /// No description provided for @commonDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get commonDelete;

  /// No description provided for @sessionDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Delete failed. Try again.'**
  String get sessionDeleteFailed;

  /// No description provided for @trackEditPublishedError.
  ///
  /// In en, this message translates to:
  /// **'Session published: remove it from the community before editing it.'**
  String get trackEditPublishedError;

  /// No description provided for @trackEditFailed.
  ///
  /// In en, this message translates to:
  /// **'Edit failed. Try again.'**
  String get trackEditFailed;

  /// No description provided for @trackEditUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Editing unavailable: this session was imported before the app kept the full recording.'**
  String get trackEditUnavailable;

  /// No description provided for @trackEditSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Trim the drive over or the wait on the beach: metrics and jumps are recomputed on the chosen range only.'**
  String get trackEditSubtitle;

  /// No description provided for @trackEditApplying.
  ///
  /// In en, this message translates to:
  /// **'Recomputing…'**
  String get trackEditApplying;

  /// No description provided for @trackEditApply.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get trackEditApply;

  /// No description provided for @jumpReplayErrorLoad.
  ///
  /// In en, this message translates to:
  /// **'Could not load this jump.'**
  String get jumpReplayErrorLoad;

  /// No description provided for @jumpNotFound.
  ///
  /// In en, this message translates to:
  /// **'Jump not found.'**
  String get jumpNotFound;

  /// No description provided for @a11yClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get a11yClose;

  /// No description provided for @a11yShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get a11yShare;

  /// No description provided for @a11yPlay.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get a11yPlay;

  /// No description provided for @a11yPause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get a11yPause;

  /// Spoken value of the jump replay scrub slider.
  ///
  /// In en, this message translates to:
  /// **'{elapsed} s of {total} s'**
  String a11yScrubValue(String elapsed, String total);

  /// No description provided for @jumpReplayCounterCaption.
  ///
  /// In en, this message translates to:
  /// **'JUMP {current} OF {total}'**
  String jumpReplayCounterCaption(int current, int total);

  /// No description provided for @jumpReplayMetresCaption.
  ///
  /// In en, this message translates to:
  /// **'METRES'**
  String get jumpReplayMetresCaption;

  /// No description provided for @jumpReplayPreviousBestCaption.
  ///
  /// In en, this message translates to:
  /// **'{value} PREVIOUS BEST'**
  String jumpReplayPreviousBestCaption(String value);

  /// No description provided for @jumpReplayPopCaption.
  ///
  /// In en, this message translates to:
  /// **'POP'**
  String get jumpReplayPopCaption;

  /// No description provided for @jumpReplayLandCaption.
  ///
  /// In en, this message translates to:
  /// **'LAND'**
  String get jumpReplayLandCaption;

  /// No description provided for @jumpReplayApexCaption.
  ///
  /// In en, this message translates to:
  /// **'APEX {seconds} S'**
  String jumpReplayApexCaption(String seconds);

  /// No description provided for @jumpReplayPlayCta.
  ///
  /// In en, this message translates to:
  /// **'▶ PLAY'**
  String get jumpReplayPlayCta;

  /// No description provided for @jumpReplayPauseCta.
  ///
  /// In en, this message translates to:
  /// **'❚❚ PAUSE'**
  String get jumpReplayPauseCta;

  /// No description provided for @metricPopSpeedCaption.
  ///
  /// In en, this message translates to:
  /// **'POP SPEED KT'**
  String get metricPopSpeedCaption;

  /// No description provided for @metricImpactCaption.
  ///
  /// In en, this message translates to:
  /// **'IMPACT'**
  String get metricImpactCaption;

  /// No description provided for @gearTitle.
  ///
  /// In en, this message translates to:
  /// **'Quiver'**
  String get gearTitle;

  /// No description provided for @gearCategoryAllCaption.
  ///
  /// In en, this message translates to:
  /// **'ALL'**
  String get gearCategoryAllCaption;

  /// No description provided for @gearCategoryWingsCaption.
  ///
  /// In en, this message translates to:
  /// **'WINGS'**
  String get gearCategoryWingsCaption;

  /// No description provided for @gearCategoryKitesCaption.
  ///
  /// In en, this message translates to:
  /// **'KITES'**
  String get gearCategoryKitesCaption;

  /// No description provided for @gearCategoryBoardsCaption.
  ///
  /// In en, this message translates to:
  /// **'BOARDS'**
  String get gearCategoryBoardsCaption;

  /// No description provided for @gearCategoryFoilsCaption.
  ///
  /// In en, this message translates to:
  /// **'FOILS'**
  String get gearCategoryFoilsCaption;

  /// Gear kind chip. The kind itself ('wing') is a wire value in GearItems.kind, never copy.
  ///
  /// In en, this message translates to:
  /// **'WING'**
  String get gearKindWingCaption;

  /// No description provided for @gearKindKiteCaption.
  ///
  /// In en, this message translates to:
  /// **'KITE'**
  String get gearKindKiteCaption;

  /// No description provided for @gearKindBoardCaption.
  ///
  /// In en, this message translates to:
  /// **'BOARD'**
  String get gearKindBoardCaption;

  /// No description provided for @gearKindFoilCaption.
  ///
  /// In en, this message translates to:
  /// **'FOIL'**
  String get gearKindFoilCaption;

  /// No description provided for @gearMostUsedWingCaption.
  ///
  /// In en, this message translates to:
  /// **'MOST USED WING'**
  String get gearMostUsedWingCaption;

  /// No description provided for @gearMostUsedKiteCaption.
  ///
  /// In en, this message translates to:
  /// **'MOST USED KITE'**
  String get gearMostUsedKiteCaption;

  /// No description provided for @gearMostUsedBoardCaption.
  ///
  /// In en, this message translates to:
  /// **'MOST USED BOARD'**
  String get gearMostUsedBoardCaption;

  /// No description provided for @gearMostUsedFoilCaption.
  ///
  /// In en, this message translates to:
  /// **'MOST USED FOIL'**
  String get gearMostUsedFoilCaption;

  /// No description provided for @gearErrorUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Quiver unavailable — reopen the app'**
  String get gearErrorUnavailable;

  /// No description provided for @gearEmptyCategory.
  ///
  /// In en, this message translates to:
  /// **'No gear in this category'**
  String get gearEmptyCategory;

  /// No description provided for @gearEmpty.
  ///
  /// In en, this message translates to:
  /// **'No gear yet — add your quiver'**
  String get gearEmpty;

  /// No description provided for @gearAddCta.
  ///
  /// In en, this message translates to:
  /// **'+ Add gear'**
  String get gearAddCta;

  /// No description provided for @a11yAddGear.
  ///
  /// In en, this message translates to:
  /// **'Add gear'**
  String get a11yAddGear;

  /// No description provided for @a11yEditGear.
  ///
  /// In en, this message translates to:
  /// **'Edit {name}'**
  String a11yEditGear(String name);

  /// Screen-reader label of a quiver row: the gear name plus its already-formatted usage caption.
  ///
  /// In en, this message translates to:
  /// **'{name}, {caption}'**
  String a11yGearRow(String name, String caption);

  /// No description provided for @metricTimeCaption.
  ///
  /// In en, this message translates to:
  /// **'TIME'**
  String get metricTimeCaption;

  /// No description provided for @metricBestHeightCaption.
  ///
  /// In en, this message translates to:
  /// **'BEST HEIGHT'**
  String get metricBestHeightCaption;

  /// No description provided for @gearSessionsPerMonthCaption.
  ///
  /// In en, this message translates to:
  /// **'SESSIONS PER MONTH'**
  String get gearSessionsPerMonthCaption;

  /// Quiver row caption: session count and tracked hours ({hours} already carries its own unit).
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 SESSION} other{{n} SESSIONS}} · {hours}'**
  String gearRowCaption(int n, String hours);

  /// No description provided for @gearInsightPbSentence.
  ///
  /// In en, this message translates to:
  /// **'Your PB ({value} m) came on the {name}.'**
  String gearInsightPbSentence(String value, String name);

  /// PB sentence followed by the under-used gear note. {sessions} is the already-pluralized session count.
  ///
  /// In en, this message translates to:
  /// **'{pb} The {name} is under-used — {sessions} of {total}.'**
  String gearInsightUnderused(
    String pb,
    String name,
    String sessions,
    int total,
  );

  /// Preview badge on the quiver insight — the copy is a heuristic, not a Coach answer.
  ///
  /// In en, this message translates to:
  /// **'INSIGHT · PREVIEW'**
  String get gearInsightPreviewCaption;

  /// No description provided for @gearNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Give it a name.'**
  String get gearNameRequired;

  /// No description provided for @gearDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not delete. Try again.'**
  String get gearDeleteFailed;

  /// No description provided for @gearDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete {name}?'**
  String gearDeleteTitle(String name);

  /// No description provided for @gearDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'It leaves your quiver and every session that used it, published ones included. Those sessions keep all their own data.'**
  String get gearDeleteBody;

  /// No description provided for @gearAddTitle.
  ///
  /// In en, this message translates to:
  /// **'Add gear'**
  String get gearAddTitle;

  /// No description provided for @gearEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit gear'**
  String get gearEditTitle;

  /// No description provided for @gearNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get gearNameLabel;

  /// Placeholder in the gear name field: an example of a real gear name.
  ///
  /// In en, this message translates to:
  /// **'Duotone Slick'**
  String get gearNameHint;

  /// No description provided for @gearSizeLabel.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get gearSizeLabel;

  /// No description provided for @gearSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get gearSaving;

  /// No description provided for @gearSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get gearSave;

  /// No description provided for @gearDeleteCta.
  ///
  /// In en, this message translates to:
  /// **'Delete gear'**
  String get gearDeleteCta;

  /// Fallback caption of the featured quiver card for a kind outside kGearKinds (a legacy or hand-written row). The Italian form avoids gender agreement, unknown for an unknown kind.
  ///
  /// In en, this message translates to:
  /// **'MOST USED {kind}'**
  String gearMostUsedOtherCaption(String kind);

  /// No description provided for @coachTitle.
  ///
  /// In en, this message translates to:
  /// **'Coach'**
  String get coachTitle;

  /// Self-identification banner over the Coach mock surfaces (global constraints: mock only behind a preview banner).
  ///
  /// In en, this message translates to:
  /// **'PREVIEW · COACH COMING SOON'**
  String get coachPreviewBanner;

  /// No description provided for @coachProBadge.
  ///
  /// In en, this message translates to:
  /// **'PRO'**
  String get coachProBadge;

  /// Mono caption over a Coach insight of kind `pattern`. Caption form, already uppercase. No session count: the card carries one insight, not a sample.
  ///
  /// In en, this message translates to:
  /// **'PATTERN SPOTTED'**
  String get coachDetectedPatternCaption;

  /// No description provided for @coachSeeTheClipsCta.
  ///
  /// In en, this message translates to:
  /// **'SEE THE CLIPS'**
  String get coachSeeTheClipsCta;

  /// No description provided for @coachDismissCta.
  ///
  /// In en, this message translates to:
  /// **'DISMISS'**
  String get coachDismissCta;

  /// No description provided for @coachProgressionCaption.
  ///
  /// In en, this message translates to:
  /// **'PROGRESSION · 30 DAYS'**
  String get coachProgressionCaption;

  /// No description provided for @coachNextMilestoneCaption.
  ///
  /// In en, this message translates to:
  /// **'NEXT MILESTONE'**
  String get coachNextMilestoneCaption;

  /// No description provided for @coachMilestoneNowCaption.
  ///
  /// In en, this message translates to:
  /// **'{value} M NOW'**
  String coachMilestoneNowCaption(String value);

  /// No description provided for @coachMilestoneTargetCaption.
  ///
  /// In en, this message translates to:
  /// **'{value} M TARGET'**
  String coachMilestoneTargetCaption(String value);

  /// No description provided for @coachAskCta.
  ///
  /// In en, this message translates to:
  /// **'Ask the Coach'**
  String get coachAskCta;

  /// Mono caption while an answer is in flight. Caption form, already uppercase.
  ///
  /// In en, this message translates to:
  /// **'THE COACH IS READING…'**
  String get coachChatThinking;

  /// No description provided for @coachChatReadingCaption.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{READING YOUR LAST SESSION} other{READING YOUR LAST {n} SESSIONS}}'**
  String coachChatReadingCaption(int n);

  /// No description provided for @coachChatFoilPer15Caption.
  ///
  /// In en, this message translates to:
  /// **'FOIL TIME PER 15 MIN'**
  String get coachChatFoilPer15Caption;

  /// No description provided for @coachChatHint.
  ///
  /// In en, this message translates to:
  /// **'Ask about a session…'**
  String get coachChatHint;

  /// Mono caption over a Coach insight of kind `answer` (a reply in the chat). Caption form, already uppercase.
  ///
  /// In en, this message translates to:
  /// **'COACH'**
  String get coachAnswerCaption;

  /// Coach header caption while the insights are still loading: it counts only what is already known, the sessions. Caption form, already uppercase.
  ///
  /// In en, this message translates to:
  /// **'{sessions, plural, =1{1 SESSION (30 DAYS)} other{{sessions} SESSIONS (30 DAYS)}}'**
  String coachHeaderSessionsCaption(int sessions);

  /// Coach header caption once the insights are in. Caption form, already uppercase.
  ///
  /// In en, this message translates to:
  /// **'{insights, plural, =1{1 INSIGHT} other{{insights} INSIGHTS}} · {sessions, plural, =1{1 SESSION (30 DAYS)} other{{sessions} SESSIONS (30 DAYS)}}'**
  String coachHeaderInsightsCaption(int insights, int sessions);

  /// Coach gate: no backend reachable. States the missing ingredient, never a sample insight.
  ///
  /// In en, this message translates to:
  /// **'The Coach needs a connection.'**
  String get coachStateOffline;

  /// No description provided for @coachStateSignedOut.
  ///
  /// In en, this message translates to:
  /// **'Sign in to let the Coach read your sessions.'**
  String get coachStateSignedOut;

  /// No description provided for @coachStatePremium.
  ///
  /// In en, this message translates to:
  /// **'The Coach is part of Kite Pro.'**
  String get coachStatePremium;

  /// No description provided for @coachStateConsent.
  ///
  /// In en, this message translates to:
  /// **'The Coach analyses your metrics with an external model. It needs your explicit consent.'**
  String get coachStateConsent;

  /// No description provided for @coachStateEmpty.
  ///
  /// In en, this message translates to:
  /// **'No insights for the last 30 days.'**
  String get coachStateEmpty;

  /// No description provided for @coachStateError.
  ///
  /// In en, this message translates to:
  /// **'The Coach isn\'t answering. Try again shortly.'**
  String get coachStateError;

  /// No description provided for @coachStateQuota.
  ///
  /// In en, this message translates to:
  /// **'You\'ve reached today\'s request limit.'**
  String get coachStateQuota;

  /// Coach gate: too few sessions to say anything true. Both numbers are real — the threshold and the count the rider actually has.
  ///
  /// In en, this message translates to:
  /// **'You need at least {min} sessions in the last 30 days. You have {have}.'**
  String coachStateNotEnough(int min, int have);

  /// Action on the signed-out Coach state card. Caption form, already uppercase.
  ///
  /// In en, this message translates to:
  /// **'SIGN IN'**
  String get coachSignInCta;

  /// No description provided for @coachPaywallCta.
  ///
  /// In en, this message translates to:
  /// **'DISCOVER KITE PRO'**
  String get coachPaywallCta;

  /// No description provided for @coachConsentCta.
  ///
  /// In en, this message translates to:
  /// **'TURN ON THE COACH'**
  String get coachConsentCta;

  /// No description provided for @coachConsentEyebrow.
  ///
  /// In en, this message translates to:
  /// **'COACH · CONSENT'**
  String get coachConsentEyebrow;

  /// No description provided for @coachConsentDismissCta.
  ///
  /// In en, this message translates to:
  /// **'NOT NOW'**
  String get coachConsentDismissCta;

  /// No description provided for @coachConsentRevokeHint.
  ///
  /// In en, this message translates to:
  /// **'You can withdraw your consent any time from Profile → Coach.'**
  String get coachConsentRevokeHint;

  /// Title of the GDPR consent sheet (art. 13(1)(f)/44: transfer outside the EU).
  ///
  /// In en, this message translates to:
  /// **'The Coach uses an external provider'**
  String get coachDisclosureTitle;

  /// No description provided for @coachDisclosureBody.
  ///
  /// In en, this message translates to:
  /// **'To generate insights, Kite sends your metrics to DeepSeek, a provider with servers in China. Only numbers leave your phone — sessions, jump height, speed, foil time, pump, average wind — plus a random id that is not your account.'**
  String get coachDisclosureBody;

  /// No description provided for @coachDisclosureNever.
  ///
  /// In en, this message translates to:
  /// **'Name, email, username, location, spot name, GPS track and photos never leave.'**
  String get coachDisclosureNever;

  /// Short footnote under the chat: the one wording that names the transfer of pseudonymised metrics to the model provider.
  ///
  /// In en, this message translates to:
  /// **'The Coach sends DeepSeek (China) pseudonymised metrics only: never your name, email or precise location. You can withdraw consent from your profile.'**
  String get coachDisclosureShort;

  /// Suggested chat prompt. It must not promise a feature that does not exist (no clips: Kite records no video).
  ///
  /// In en, this message translates to:
  /// **'How am I progressing over the last month?'**
  String get coachPromptProgress;

  /// No description provided for @coachPromptWeakness.
  ///
  /// In en, this message translates to:
  /// **'What is my most obvious weak point?'**
  String get coachPromptWeakness;

  /// No description provided for @coachPromptNextSession.
  ///
  /// In en, this message translates to:
  /// **'What should I try in my next session?'**
  String get coachPromptNextSession;

  /// Empty state of the Coach chat: the conversation is ephemeral, nothing is restored when the screen reopens.
  ///
  /// In en, this message translates to:
  /// **'Ask something about your sessions.'**
  String get coachChatEmpty;

  /// No description provided for @a11ySendMessage.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get a11ySendMessage;

  /// No description provided for @paywallHeadline.
  ///
  /// In en, this message translates to:
  /// **'Pro is for riders who want the why, not just the what.'**
  String get paywallHeadline;

  /// No description provided for @paywallSubhead.
  ///
  /// In en, this message translates to:
  /// **'Four things raw numbers can\'t give you.'**
  String get paywallSubhead;

  /// No description provided for @paywallFreeTitle.
  ///
  /// In en, this message translates to:
  /// **'Tracking stays free. Forever.'**
  String get paywallFreeTitle;

  /// Free-tier banner body. {features} is the sentence built from the paywallFeature* keys below, so it can never promise a feature that isn't free.
  ///
  /// In en, this message translates to:
  /// **'{features} No trial, no limits, no card.'**
  String paywallFreeFeaturesSentence(String features);

  /// No description provided for @paywallFeatureJumps.
  ///
  /// In en, this message translates to:
  /// **'Jumps'**
  String get paywallFeatureJumps;

  /// No description provided for @paywallFeatureHeight.
  ///
  /// In en, this message translates to:
  /// **'Height'**
  String get paywallFeatureHeight;

  /// No description provided for @paywallFeatureAirtime.
  ///
  /// In en, this message translates to:
  /// **'Airtime'**
  String get paywallFeatureAirtime;

  /// No description provided for @paywallFeatureFoilTime.
  ///
  /// In en, this message translates to:
  /// **'Foil time'**
  String get paywallFeatureFoilTime;

  /// No description provided for @paywallFeatureSpeed.
  ///
  /// In en, this message translates to:
  /// **'Speed'**
  String get paywallFeatureSpeed;

  /// No description provided for @paywallFeatureFullHistory.
  ///
  /// In en, this message translates to:
  /// **'Full history'**
  String get paywallFeatureFullHistory;

  /// No description provided for @paywallBenefitCoachTitle.
  ///
  /// In en, this message translates to:
  /// **'AI Coach'**
  String get paywallBenefitCoachTitle;

  /// No description provided for @paywallBenefitCoachBody.
  ///
  /// In en, this message translates to:
  /// **'Patterns and progression pulled from your own sessions.'**
  String get paywallBenefitCoachBody;

  /// No description provided for @paywallBenefitTrendsTitle.
  ///
  /// In en, this message translates to:
  /// **'Deep trends'**
  String get paywallBenefitTrendsTitle;

  /// No description provided for @paywallBenefitTrendsBody.
  ///
  /// In en, this message translates to:
  /// **'Season-long charts beyond the free 30-day window.'**
  String get paywallBenefitTrendsBody;

  /// No description provided for @paywallBenefitSpotTitle.
  ///
  /// In en, this message translates to:
  /// **'Spot intelligence'**
  String get paywallBenefitSpotTitle;

  /// No description provided for @paywallBenefitSpotBody.
  ///
  /// In en, this message translates to:
  /// **'Best periods at your spots, from your history and the community.'**
  String get paywallBenefitSpotBody;

  /// No description provided for @paywallBenefitExportTitle.
  ///
  /// In en, this message translates to:
  /// **'GPX export'**
  String get paywallBenefitExportTitle;

  /// No description provided for @paywallBenefitExportBody.
  ///
  /// In en, this message translates to:
  /// **'Take any track with you, in the format every tool reads.'**
  String get paywallBenefitExportBody;

  /// No description provided for @paywallMonthlyCaption.
  ///
  /// In en, this message translates to:
  /// **'MONTHLY'**
  String get paywallMonthlyCaption;

  /// No description provided for @paywallYearlyCaption.
  ///
  /// In en, this message translates to:
  /// **'YEARLY · −{pct}%'**
  String paywallYearlyCaption(int pct);

  /// Yearly plan caption when the saving cannot be computed from the store prices: no invented discount.
  ///
  /// In en, this message translates to:
  /// **'YEARLY'**
  String get paywallYearlyPlainCaption;

  /// No description provided for @paywallGoProCta.
  ///
  /// In en, this message translates to:
  /// **'Go Pro'**
  String get paywallGoProCta;

  /// No description provided for @paywallRestoreCta.
  ///
  /// In en, this message translates to:
  /// **'Restore purchases'**
  String get paywallRestoreCta;

  /// No description provided for @paywallRetryCta.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get paywallRetryCta;

  /// No description provided for @paywallLoadingPrices.
  ///
  /// In en, this message translates to:
  /// **'Loading prices…'**
  String get paywallLoadingPrices;

  /// No description provided for @paywallActiveTitle.
  ///
  /// In en, this message translates to:
  /// **'You’re on Kite Pro.'**
  String get paywallActiveTitle;

  /// No description provided for @paywallManageCta.
  ///
  /// In en, this message translates to:
  /// **'Manage subscription'**
  String get paywallManageCta;

  /// App Review 3.1.2: duration, auto-renewal and where to cancel, stated explicitly next to the price.
  ///
  /// In en, this message translates to:
  /// **'Auto-renewing subscription. It renews unless you cancel at least 24 h before the end of the period. Manage or cancel in the App Store.'**
  String get paywallRenewalDisclosure;

  /// No description provided for @paywallTermsLink.
  ///
  /// In en, this message translates to:
  /// **'Terms'**
  String get paywallTermsLink;

  /// No description provided for @paywallPrivacyLink.
  ///
  /// In en, this message translates to:
  /// **'Privacy'**
  String get paywallPrivacyLink;

  /// Shown instead of the two links when LegalUrls.published is false: an address that works beats two links that 404.
  ///
  /// In en, this message translates to:
  /// **'Terms and privacy: {email}'**
  String paywallLegalFallback(String email);

  /// No description provided for @paywallStoreUnsupported.
  ///
  /// In en, this message translates to:
  /// **'In-app purchases are not available on this device.'**
  String get paywallStoreUnsupported;

  /// No description provided for @paywallStoreDisabled.
  ///
  /// In en, this message translates to:
  /// **'In-app purchases are turned off on this device. Check Screen Time restrictions, then try again.'**
  String get paywallStoreDisabled;

  /// No description provided for @paywallPricesUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Prices are not available right now. Try again in a moment.'**
  String get paywallPricesUnavailable;

  /// has_premium() unreachable: the status is unknown, never a guessed NOT ACTIVE. Restore is the way back for someone who already pays.
  ///
  /// In en, this message translates to:
  /// **'We could not check your subscription. If you already have Kite Pro, tap Restore purchases.'**
  String get paywallEntitlementUnknown;

  /// No description provided for @paywallStatusBuying.
  ///
  /// In en, this message translates to:
  /// **'Opening the App Store…'**
  String get paywallStatusBuying;

  /// No description provided for @paywallStatusPending.
  ///
  /// In en, this message translates to:
  /// **'Waiting for approval. Nothing has been charged yet.'**
  String get paywallStatusPending;

  /// No description provided for @paywallStatusVerifying.
  ///
  /// In en, this message translates to:
  /// **'Confirming your purchase…'**
  String get paywallStatusVerifying;

  /// No description provided for @paywallStatusRestoring.
  ///
  /// In en, this message translates to:
  /// **'Looking for previous purchases…'**
  String get paywallStatusRestoring;

  /// No description provided for @paywallFailureStoreUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The App Store is not available on this device.'**
  String get paywallFailureStoreUnavailable;

  /// No description provided for @paywallFailureNotSignedIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in first: your subscription is tied to your Kite account.'**
  String get paywallFailureNotSignedIn;

  /// No description provided for @paywallFailureStoreError.
  ///
  /// In en, this message translates to:
  /// **'The App Store could not complete the purchase.'**
  String get paywallFailureStoreError;

  /// No description provided for @paywallFailureNetwork.
  ///
  /// In en, this message translates to:
  /// **'No connection. Nothing is lost: we finish the purchase as soon as you are back online.'**
  String get paywallFailureNetwork;

  /// No description provided for @paywallFailureInvalidTransaction.
  ///
  /// In en, this message translates to:
  /// **'We could not confirm this purchase with Apple.'**
  String get paywallFailureInvalidTransaction;

  /// No description provided for @paywallFailureUnknownProduct.
  ///
  /// In en, this message translates to:
  /// **'We cannot confirm this subscription yet. It will be confirmed automatically.'**
  String get paywallFailureUnknownProduct;

  /// No description provided for @paywallFailureAlreadyLinked.
  ///
  /// In en, this message translates to:
  /// **'This subscription is already linked to another Kite account.'**
  String get paywallFailureAlreadyLinked;

  /// No description provided for @paywallFailureServer.
  ///
  /// In en, this message translates to:
  /// **'We could not reach Kite. The purchase will be confirmed automatically.'**
  String get paywallFailureServer;

  /// No description provided for @paywallFailureNotActive.
  ///
  /// In en, this message translates to:
  /// **'That subscription is no longer active.'**
  String get paywallFailureNotActive;

  /// No description provided for @paywallFailureNothingToRestore.
  ///
  /// In en, this message translates to:
  /// **'No purchase to restore on this Apple ID.'**
  String get paywallFailureNothingToRestore;

  /// No description provided for @paywallFailureUnknown.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong.'**
  String get paywallFailureUnknown;

  /// No description provided for @spotOffline.
  ///
  /// In en, this message translates to:
  /// **'You need a connection for this spot.'**
  String get spotOffline;

  /// No description provided for @spotNotFound.
  ///
  /// In en, this message translates to:
  /// **'Spot not found.'**
  String get spotNotFound;

  /// No description provided for @spotLoadError.
  ///
  /// In en, this message translates to:
  /// **'Could not load the spot.'**
  String get spotLoadError;

  /// No description provided for @spotWeatherError.
  ///
  /// In en, this message translates to:
  /// **'Weather didn\'t load — pull to retry.'**
  String get spotWeatherError;

  /// No description provided for @spotHomeCaption.
  ///
  /// In en, this message translates to:
  /// **'HOME SPOT'**
  String get spotHomeCaption;

  /// No description provided for @spotCaption.
  ///
  /// In en, this message translates to:
  /// **'SPOT'**
  String get spotCaption;

  /// No description provided for @spotSavedCaption.
  ///
  /// In en, this message translates to:
  /// **'★ SAVED'**
  String get spotSavedCaption;

  /// No description provided for @spotForecastNowCaption.
  ///
  /// In en, this message translates to:
  /// **'FORECAST NOW'**
  String get spotForecastNowCaption;

  /// First fragment of the spot hero caption; the direction, temperature and tide fragments are appended with ' · '.
  ///
  /// In en, this message translates to:
  /// **'GUST {gust}'**
  String spotWindDetailCaption(int gust);

  /// No description provided for @spotTideCaption.
  ///
  /// In en, this message translates to:
  /// **'{value} M TIDE'**
  String spotTideCaption(String value);

  /// No description provided for @spotForecastProvenance.
  ///
  /// In en, this message translates to:
  /// **'Open-Meteo model · not a live station'**
  String get spotForecastProvenance;

  /// Header of the day forecast card: the selected day tab plus the unit of the bars.
  ///
  /// In en, this message translates to:
  /// **'{day} · KT'**
  String spotDayKtCaption(String day);

  /// Replaces the spot group card when the group read fails: the member count is unknown, so the card shows this line plus a RETRY button instead of a fake "0 MEMBERS / JOIN" (A27).
  ///
  /// In en, this message translates to:
  /// **'Group didn\'t load.'**
  String get spotGroupLoadError;

  /// No description provided for @spotJoinFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t join the group. Try again.'**
  String get spotJoinFailed;

  /// No description provided for @spotLeaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t leave the group. Try again.'**
  String get spotLeaveFailed;

  /// No description provided for @spotJoinCaption.
  ///
  /// In en, this message translates to:
  /// **'JOIN'**
  String get spotJoinCaption;

  /// No description provided for @spotLeaveCaption.
  ///
  /// In en, this message translates to:
  /// **'LEAVE'**
  String get spotLeaveCaption;

  /// No description provided for @spotTodayCaption.
  ///
  /// In en, this message translates to:
  /// **'TODAY AT THIS SPOT'**
  String get spotTodayCaption;

  /// No description provided for @spotAllSessionsLink.
  ///
  /// In en, this message translates to:
  /// **'ALL ›'**
  String get spotAllSessionsLink;

  /// No description provided for @a11yAllSessions.
  ///
  /// In en, this message translates to:
  /// **'All sessions'**
  String get a11yAllSessions;

  /// Meta line of a spot session row; {foilTime} is '—' when the session has no measured foil time.
  ///
  /// In en, this message translates to:
  /// **'{sport} · {foilTime} FOIL'**
  String spotSessionMetaCaption(String sport, String foilTime);

  /// No description provided for @feedTitle.
  ///
  /// In en, this message translates to:
  /// **'Feed'**
  String get feedTitle;

  /// No description provided for @feedEmpty.
  ///
  /// In en, this message translates to:
  /// **'The feed is empty — follow other riders or publish a session'**
  String get feedEmpty;

  /// No description provided for @feedOffline.
  ///
  /// In en, this message translates to:
  /// **'You need a connection for the feed — tracking stays free offline.'**
  String get feedOffline;

  /// No description provided for @feedLoadError.
  ///
  /// In en, this message translates to:
  /// **'Could not load the feed.'**
  String get feedLoadError;

  /// No description provided for @feedRefreshError.
  ///
  /// In en, this message translates to:
  /// **'Refresh failed. Try again.'**
  String get feedRefreshError;

  /// No description provided for @feedLoadMoreError.
  ///
  /// In en, this message translates to:
  /// **'Could not load more posts. Try again.'**
  String get feedLoadMoreError;

  /// No description provided for @feedReactionError.
  ///
  /// In en, this message translates to:
  /// **'Could not update the reaction. Try again.'**
  String get feedReactionError;

  /// No description provided for @feedNoHomeSpot.
  ///
  /// In en, this message translates to:
  /// **'Set a home spot in Profile to filter by spot.'**
  String get feedNoHomeSpot;

  /// No description provided for @feedFilterAllCaption.
  ///
  /// In en, this message translates to:
  /// **'ALL'**
  String get feedFilterAllCaption;

  /// No description provided for @feedFilterSpotCaption.
  ///
  /// In en, this message translates to:
  /// **'SPOT'**
  String get feedFilterSpotCaption;

  /// No description provided for @feedFilterFollowingCaption.
  ///
  /// In en, this message translates to:
  /// **'FOLLOWING'**
  String get feedFilterFollowingCaption;

  /// No description provided for @feedLoadingMore.
  ///
  /// In en, this message translates to:
  /// **'Loading…'**
  String get feedLoadingMore;

  /// No description provided for @feedLoadMore.
  ///
  /// In en, this message translates to:
  /// **'Load more'**
  String get feedLoadMore;

  /// No description provided for @feedGoToSessions.
  ///
  /// In en, this message translates to:
  /// **'Go to sessions'**
  String get feedGoToSessions;

  /// No description provided for @feedLeaderboardsLink.
  ///
  /// In en, this message translates to:
  /// **'LEADERBOARDS ›'**
  String get feedLeaderboardsLink;

  /// No description provided for @a11yLeaderboards.
  ///
  /// In en, this message translates to:
  /// **'Leaderboards'**
  String get a11yLeaderboards;

  /// No description provided for @a11ySearchRiders.
  ///
  /// In en, this message translates to:
  /// **'Search riders'**
  String get a11ySearchRiders;

  /// No description provided for @a11yOpenPost.
  ///
  /// In en, this message translates to:
  /// **'Open {name}\'s post'**
  String a11yOpenPost(String name);

  /// No description provided for @a11yOpenProfileOf.
  ///
  /// In en, this message translates to:
  /// **'{name} — open profile'**
  String a11yOpenProfileOf(String name);

  /// Feed card meta line: the spot name (uppercased data) and the already-formatted relative time.
  ///
  /// In en, this message translates to:
  /// **'{spot} · {timeAgo}'**
  String feedPostMetaCaption(String spot, String timeAgo);

  /// No description provided for @metricMaxHeightUnitCaption.
  ///
  /// In en, this message translates to:
  /// **'M MAX'**
  String get metricMaxHeightUnitCaption;

  /// No description provided for @metricKtTopCaption.
  ///
  /// In en, this message translates to:
  /// **'KT TOP'**
  String get metricKtTopCaption;

  /// No description provided for @metricPumpPerMinShortCaption.
  ///
  /// In en, this message translates to:
  /// **'PUMP/MIN'**
  String get metricPumpPerMinShortCaption;

  /// No description provided for @feedSpotRecordCaption.
  ///
  /// In en, this message translates to:
  /// **'M · SPOT RECORD'**
  String get feedSpotRecordCaption;

  /// Send-it action cell: the reaction glyph (▲ reacted, △ not) and the count. Glyphs, not words.
  ///
  /// In en, this message translates to:
  /// **'{glyph} {count}'**
  String feedSendItCaption(String glyph, int count);

  /// No description provided for @a11ySendIt.
  ///
  /// In en, this message translates to:
  /// **'Send it, {count}'**
  String a11ySendIt(int count);

  /// No description provided for @a11ySendItDone.
  ///
  /// In en, this message translates to:
  /// **'Send it, {count}, already sent'**
  String a11ySendItDone(int count);

  /// Comments action cell: the glyph and the count.
  ///
  /// In en, this message translates to:
  /// **'◻ {count}'**
  String feedCommentsCaption(int count);

  /// Screen-reader label of an action cell while its request is in flight.
  ///
  /// In en, this message translates to:
  /// **'{label}, sending'**
  String a11yBusySuffix(String label);

  /// No description provided for @riderSearchTitle.
  ///
  /// In en, this message translates to:
  /// **'Search riders'**
  String get riderSearchTitle;

  /// No description provided for @riderSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Name or @username'**
  String get riderSearchHint;

  /// No description provided for @riderSearchOffline.
  ///
  /// In en, this message translates to:
  /// **'You need a connection to search riders.'**
  String get riderSearchOffline;

  /// No description provided for @riderSearchEmptyPrompt.
  ///
  /// In en, this message translates to:
  /// **'Search a rider by name or username.'**
  String get riderSearchEmptyPrompt;

  /// No description provided for @riderSearchError.
  ///
  /// In en, this message translates to:
  /// **'Search failed. Try again.'**
  String get riderSearchError;

  /// No description provided for @riderSearchNoResults.
  ///
  /// In en, this message translates to:
  /// **'No rider found.'**
  String get riderSearchNoResults;

  /// A rider's username rendered as a handle.
  ///
  /// In en, this message translates to:
  /// **'@{username}'**
  String riderUsernameHandle(String username);

  /// No description provided for @postOffline.
  ///
  /// In en, this message translates to:
  /// **'You need a connection for this post — tracking stays free offline.'**
  String get postOffline;

  /// No description provided for @postLoadError.
  ///
  /// In en, this message translates to:
  /// **'Could not load the post.'**
  String get postLoadError;

  /// No description provided for @postNotFound.
  ///
  /// In en, this message translates to:
  /// **'Post not found.'**
  String get postNotFound;

  /// No description provided for @postCommentError.
  ///
  /// In en, this message translates to:
  /// **'Could not send the comment. Try again.'**
  String get postCommentError;

  /// No description provided for @postCommentsUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Comments unavailable.'**
  String get postCommentsUnavailable;

  /// No description provided for @postOlderCommentsError.
  ///
  /// In en, this message translates to:
  /// **'Older comments didn\'t load. Try again.'**
  String get postOlderCommentsError;

  /// No description provided for @postOlderCommentsCaption.
  ///
  /// In en, this message translates to:
  /// **'OLDER COMMENTS'**
  String get postOlderCommentsCaption;

  /// No description provided for @postSpotRecordCaption.
  ///
  /// In en, this message translates to:
  /// **'SPOT RECORD · HEIGHT'**
  String get postSpotRecordCaption;

  /// No description provided for @postBestJumpCaption.
  ///
  /// In en, this message translates to:
  /// **'BEST JUMP · HEIGHT'**
  String get postBestJumpCaption;

  /// No description provided for @postAirtimeCaption.
  ///
  /// In en, this message translates to:
  /// **'{seconds} S AIRTIME'**
  String postAirtimeCaption(String seconds);

  /// No description provided for @postOpenSession.
  ///
  /// In en, this message translates to:
  /// **'Open the session'**
  String get postOpenSession;

  /// No description provided for @metricRidingCaption.
  ///
  /// In en, this message translates to:
  /// **'RIDING'**
  String get metricRidingCaption;

  /// No description provided for @postSentItCta.
  ///
  /// In en, this message translates to:
  /// **'▲ sent it · {count}'**
  String postSentItCta(int count);

  /// No description provided for @postSendItCta.
  ///
  /// In en, this message translates to:
  /// **'△ send it · {count}'**
  String postSendItCta(int count);

  /// No description provided for @a11ySentIt.
  ///
  /// In en, this message translates to:
  /// **'Sent it, {count}'**
  String a11ySentIt(int count);

  /// Badge next to the post author's own comments.
  ///
  /// In en, this message translates to:
  /// **'AUTHOR'**
  String get postAuthorBadge;

  /// No description provided for @postComposerHint.
  ///
  /// In en, this message translates to:
  /// **'Add a comment…'**
  String get postComposerHint;

  /// No description provided for @leaderboardTitle.
  ///
  /// In en, this message translates to:
  /// **'Leaderboards'**
  String get leaderboardTitle;

  /// No description provided for @leaderboardFootnote.
  ///
  /// In en, this message translates to:
  /// **'Public sessions only · refreshed hourly'**
  String get leaderboardFootnote;

  /// No description provided for @leaderboardOffline.
  ///
  /// In en, this message translates to:
  /// **'You need a connection for the leaderboard.'**
  String get leaderboardOffline;

  /// No description provided for @leaderboardError.
  ///
  /// In en, this message translates to:
  /// **'Leaderboard unavailable. Try again.'**
  String get leaderboardError;

  /// No description provided for @leaderboardEmpty.
  ///
  /// In en, this message translates to:
  /// **'No published session for this period.'**
  String get leaderboardEmpty;

  /// No description provided for @leaderboardNoRank.
  ///
  /// In en, this message translates to:
  /// **'You\'re not in the leaderboard yet. Publish a public session to get in.'**
  String get leaderboardNoRank;

  /// No description provided for @leaderboardSignedOut.
  ///
  /// In en, this message translates to:
  /// **'Sign in to see where you rank.'**
  String get leaderboardSignedOut;

  /// No description provided for @leaderboardMySessions.
  ///
  /// In en, this message translates to:
  /// **'My sessions'**
  String get leaderboardMySessions;

  /// No description provided for @leaderboardScopeSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'LEADERBOARD OF'**
  String get leaderboardScopeSheetTitle;

  /// No description provided for @leaderboardScopeAllSpots.
  ///
  /// In en, this message translates to:
  /// **'All spots'**
  String get leaderboardScopeAllSpots;

  /// No description provided for @leaderboardScopeHomeSpot.
  ///
  /// In en, this message translates to:
  /// **'My home spot'**
  String get leaderboardScopeHomeSpot;

  /// No description provided for @leaderboardScopeSearch.
  ///
  /// In en, this message translates to:
  /// **'Search a spot…'**
  String get leaderboardScopeSearch;

  /// No description provided for @leaderboardChangeScopeLink.
  ///
  /// In en, this message translates to:
  /// **'CHANGE ›'**
  String get leaderboardChangeScopeLink;

  /// No description provided for @a11yChangeLeaderboardScope.
  ///
  /// In en, this message translates to:
  /// **'Change the leaderboard scope'**
  String get a11yChangeLeaderboardScope;

  /// No description provided for @leaderboardPeriodWeekCaption.
  ///
  /// In en, this message translates to:
  /// **'WEEK'**
  String get leaderboardPeriodWeekCaption;

  /// No description provided for @leaderboardPeriodMonthCaption.
  ///
  /// In en, this message translates to:
  /// **'MONTH'**
  String get leaderboardPeriodMonthCaption;

  /// No description provided for @leaderboardPeriodAllCaption.
  ///
  /// In en, this message translates to:
  /// **'ALL'**
  String get leaderboardPeriodAllCaption;

  /// Leaderboard row meta: sport badge plus the already-pluralized jump count.
  ///
  /// In en, this message translates to:
  /// **'{sport} · {jumps}'**
  String leaderboardMetaCaption(String sport, String jumps);

  /// No description provided for @profileFootnote.
  ///
  /// In en, this message translates to:
  /// **'Sessions are stored on this device.'**
  String get profileFootnote;

  /// Profile footer: app version and the storage note.
  ///
  /// In en, this message translates to:
  /// **'{version} · {note}'**
  String profileVersionFootnote(String version, String note);

  /// No description provided for @sportBothCaption.
  ///
  /// In en, this message translates to:
  /// **'WING + KITE'**
  String get sportBothCaption;

  /// No description provided for @levelCaptionLearning.
  ///
  /// In en, this message translates to:
  /// **'LEARNING'**
  String get levelCaptionLearning;

  /// No description provided for @levelCaptionIntermediate.
  ///
  /// In en, this message translates to:
  /// **'INTERMEDIATE'**
  String get levelCaptionIntermediate;

  /// No description provided for @levelCaptionAdvanced.
  ///
  /// In en, this message translates to:
  /// **'ADVANCED'**
  String get levelCaptionAdvanced;

  /// No description provided for @visibilityPrivateShort.
  ///
  /// In en, this message translates to:
  /// **'Only you'**
  String get visibilityPrivateShort;

  /// No description provided for @visibilityFollowersShort.
  ///
  /// In en, this message translates to:
  /// **'The riders who follow you'**
  String get visibilityFollowersShort;

  /// No description provided for @visibilityPublicShort.
  ///
  /// In en, this message translates to:
  /// **'Everyone, even without an account'**
  String get visibilityPublicShort;

  /// No description provided for @unitsMetric.
  ///
  /// In en, this message translates to:
  /// **'Metres · knots'**
  String get unitsMetric;

  /// No description provided for @unitsImperial.
  ///
  /// In en, this message translates to:
  /// **'Feet · mph'**
  String get unitsImperial;

  /// No description provided for @unitsMetricCaption.
  ///
  /// In en, this message translates to:
  /// **'METRES · KNOTS'**
  String get unitsMetricCaption;

  /// No description provided for @unitsImperialCaption.
  ///
  /// In en, this message translates to:
  /// **'FEET · MPH'**
  String get unitsImperialCaption;

  /// No description provided for @profileNoHomeSpot.
  ///
  /// In en, this message translates to:
  /// **'No home spot'**
  String get profileNoHomeSpot;

  /// No description provided for @profileHomeSpotError.
  ///
  /// In en, this message translates to:
  /// **'Home spot didn\'t load — check your connection.'**
  String get profileHomeSpotError;

  /// No description provided for @profileToleranceSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Measurement & tolerance'**
  String get profileToleranceSheetTitle;

  /// No description provided for @profileSettingsCaption.
  ///
  /// In en, this message translates to:
  /// **'SETTINGS'**
  String get profileSettingsCaption;

  /// No description provided for @a11ySettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get a11ySettings;

  /// Profile header caption: sport, level and home spot, all already in caption form.
  ///
  /// In en, this message translates to:
  /// **'{sport} · {level} · {spot}'**
  String profileIdentityCaption(String sport, String level, String spot);

  /// No description provided for @profileAccountLinked.
  ///
  /// In en, this message translates to:
  /// **'Account linked'**
  String get profileAccountLinked;

  /// No description provided for @profileGuestCaption.
  ///
  /// In en, this message translates to:
  /// **'GUEST'**
  String get profileGuestCaption;

  /// No description provided for @profileCommunityLinked.
  ///
  /// In en, this message translates to:
  /// **'Community connected'**
  String get profileCommunityLinked;

  /// No description provided for @profileSignInExplainer.
  ///
  /// In en, this message translates to:
  /// **'Sign in to publish and follow other riders'**
  String get profileSignInExplainer;

  /// No description provided for @profileSignOutFailed.
  ///
  /// In en, this message translates to:
  /// **'Sign-out failed. Try again.'**
  String get profileSignOutFailed;

  /// No description provided for @profileAccountSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get profileAccountSheetTitle;

  /// No description provided for @profileSignOutExplainer.
  ///
  /// In en, this message translates to:
  /// **'Recorded sessions and the ones queued for publishing stay on the phone: they will be published with the next account that signs in.'**
  String get profileSignOutExplainer;

  /// No description provided for @profileSignOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get profileSignOut;

  /// No description provided for @profileSigningOut.
  ///
  /// In en, this message translates to:
  /// **'Signing out…'**
  String get profileSigningOut;

  /// No description provided for @profileUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Profile unavailable'**
  String get profileUnavailable;

  /// No description provided for @profilePickUsername.
  ///
  /// In en, this message translates to:
  /// **'Pick a username'**
  String get profilePickUsername;

  /// Follower counter under the identity row. {count} is '—' while unknown — never a fabricated 0.
  ///
  /// In en, this message translates to:
  /// **'{count} followers'**
  String profileFollowersCount(String count);

  /// No description provided for @profileFollowingCount.
  ///
  /// In en, this message translates to:
  /// **'{count} following'**
  String profileFollowingCount(String count);

  /// No description provided for @a11yProfileLoading.
  ///
  /// In en, this message translates to:
  /// **'Profile loading'**
  String get a11yProfileLoading;

  /// No description provided for @profileEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit profile'**
  String get profileEditTitle;

  /// No description provided for @profileEditLink.
  ///
  /// In en, this message translates to:
  /// **'EDIT ›'**
  String get profileEditLink;

  /// No description provided for @errorAvatarUpload.
  ///
  /// In en, this message translates to:
  /// **'Avatar upload failed. Try again.'**
  String get errorAvatarUpload;

  /// No description provided for @profileRemoveAvatar.
  ///
  /// In en, this message translates to:
  /// **'Remove photo'**
  String get profileRemoveAvatar;

  /// No description provided for @errorAvatarRemove.
  ///
  /// In en, this message translates to:
  /// **'Avatar removal failed. Try again.'**
  String get errorAvatarRemove;

  /// No description provided for @errorSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Save failed. Try again.'**
  String get errorSaveFailed;

  /// No description provided for @a11yChangeAvatar.
  ///
  /// In en, this message translates to:
  /// **'Change avatar'**
  String get a11yChangeAvatar;

  /// No description provided for @profileNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get profileNameLabel;

  /// No description provided for @profileUsernameLabel.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get profileUsernameLabel;

  /// No description provided for @profileSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get profileSaving;

  /// No description provided for @profileSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get profileSave;

  /// No description provided for @metricBestHeightUnitCaption.
  ///
  /// In en, this message translates to:
  /// **'BEST HEIGHT {unit}'**
  String metricBestHeightUnitCaption(String unit);

  /// No description provided for @metricBestAirtimeCaption.
  ///
  /// In en, this message translates to:
  /// **'BEST AIRTIME S'**
  String get metricBestAirtimeCaption;

  /// No description provided for @profileSettingsSport.
  ///
  /// In en, this message translates to:
  /// **'Sport'**
  String get profileSettingsSport;

  /// No description provided for @profileSportSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'SPORT'**
  String get profileSportSheetTitle;

  /// No description provided for @profileSettingsLevel.
  ///
  /// In en, this message translates to:
  /// **'Level'**
  String get profileSettingsLevel;

  /// No description provided for @profileLevelSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'LEVEL'**
  String get profileLevelSheetTitle;

  /// No description provided for @profileSettingsHomeSpot.
  ///
  /// In en, this message translates to:
  /// **'Home spot'**
  String get profileSettingsHomeSpot;

  /// No description provided for @profileHomeSpotSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Pinned on Home, default scope for the leaderboard'**
  String get profileHomeSpotSubtitle;

  /// No description provided for @profileHomeSpotNotSetCaption.
  ///
  /// In en, this message translates to:
  /// **'NOT SET'**
  String get profileHomeSpotNotSetCaption;

  /// No description provided for @profileSettingsPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Session privacy'**
  String get profileSettingsPrivacy;

  /// No description provided for @profilePrivacySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Proposed when you publish a session'**
  String get profilePrivacySubtitle;

  /// No description provided for @profilePrivacySheetTitle.
  ///
  /// In en, this message translates to:
  /// **'SESSION PRIVACY'**
  String get profilePrivacySheetTitle;

  /// No description provided for @profileSettingsUnits.
  ///
  /// In en, this message translates to:
  /// **'Units'**
  String get profileSettingsUnits;

  /// No description provided for @profileUnitsSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'UNITS'**
  String get profileUnitsSheetTitle;

  /// No description provided for @profileSettingsTolerance.
  ///
  /// In en, this message translates to:
  /// **'Measurement & tolerance'**
  String get profileSettingsTolerance;

  /// No description provided for @profileToleranceSubtitle.
  ///
  /// In en, this message translates to:
  /// **'How we compute height and airtime'**
  String get profileToleranceSubtitle;

  /// No description provided for @profileSettingsExport.
  ///
  /// In en, this message translates to:
  /// **'Export my data'**
  String get profileSettingsExport;

  /// No description provided for @profileExportSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Every session as GPX + JSON, plus your profile'**
  String get profileExportSubtitle;

  /// No description provided for @profileExportTrailingCaption.
  ///
  /// In en, this message translates to:
  /// **'GPX · JSON'**
  String get profileExportTrailingCaption;

  /// No description provided for @profileSettingsBlocked.
  ///
  /// In en, this message translates to:
  /// **'Blocked users'**
  String get profileSettingsBlocked;

  /// No description provided for @profileSettingsGear.
  ///
  /// In en, this message translates to:
  /// **'Gear / Quiver'**
  String get profileSettingsGear;

  /// No description provided for @profileExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Export failed. Try again.'**
  String get profileExportFailed;

  /// No description provided for @profileExportingTitle.
  ///
  /// In en, this message translates to:
  /// **'Exporting your data'**
  String get profileExportingTitle;

  /// No description provided for @profileExportingSubtitle.
  ///
  /// In en, this message translates to:
  /// **'GPX + JSON per session, plus your profile'**
  String get profileExportingSubtitle;

  /// A settings row's trailing value followed by the chevron glyph.
  ///
  /// In en, this message translates to:
  /// **'{text} ›'**
  String profileTrailingWithChevron(String text);

  /// No description provided for @profileSettingsWatch.
  ///
  /// In en, this message translates to:
  /// **'Watch app'**
  String get profileSettingsWatch;

  /// No description provided for @watchPairedCaption.
  ///
  /// In en, this message translates to:
  /// **'PAIRED'**
  String get watchPairedCaption;

  /// No description provided for @watchNotPairedCaption.
  ///
  /// In en, this message translates to:
  /// **'NOT PAIRED'**
  String get watchNotPairedCaption;

  /// No description provided for @watchAppNotInstalledCaption.
  ///
  /// In en, this message translates to:
  /// **'APP NOT INSTALLED'**
  String get watchAppNotInstalledCaption;

  /// No description provided for @watchHelpReady.
  ///
  /// In en, this message translates to:
  /// **'Your Apple Watch is paired and the Kite watch app is installed. Sessions land here automatically after you stop a recording.'**
  String get watchHelpReady;

  /// No description provided for @watchHelpNotPaired.
  ///
  /// In en, this message translates to:
  /// **'No Apple Watch is paired with this iPhone. Pair one in the Watch app on your iPhone, then install Kite from its App Store tab.'**
  String get watchHelpNotPaired;

  /// No description provided for @watchHelpAppNotInstalled.
  ///
  /// In en, this message translates to:
  /// **'The Kite watch app is not installed. Open the Watch app on your iPhone, scroll to Available Apps and install Kite.'**
  String get watchHelpAppNotInstalled;

  /// No description provided for @watchHelpUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This device cannot pair with an Apple Watch. Recording requires an Apple Watch.'**
  String get watchHelpUnsupported;

  /// No description provided for @watchHelpUnknown.
  ///
  /// In en, this message translates to:
  /// **'Watch status is not available yet. Reopen the app with your Apple Watch nearby.'**
  String get watchHelpUnknown;

  /// No description provided for @subscriptionActiveCaption.
  ///
  /// In en, this message translates to:
  /// **'ACTIVE'**
  String get subscriptionActiveCaption;

  /// No description provided for @subscriptionNotActiveCaption.
  ///
  /// In en, this message translates to:
  /// **'NOT ACTIVE'**
  String get subscriptionNotActiveCaption;

  /// No description provided for @a11ySubscription.
  ///
  /// In en, this message translates to:
  /// **'{plan}, {status}'**
  String a11ySubscription(String plan, String status);

  /// No description provided for @followListFollowersTitle.
  ///
  /// In en, this message translates to:
  /// **'Followers'**
  String get followListFollowersTitle;

  /// No description provided for @followListFollowingTitle.
  ///
  /// In en, this message translates to:
  /// **'Following'**
  String get followListFollowingTitle;

  /// No description provided for @followListLoadError.
  ///
  /// In en, this message translates to:
  /// **'Could not load the list.'**
  String get followListLoadError;

  /// No description provided for @followListEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nobody, for now.'**
  String get followListEmpty;

  /// No description provided for @followListLoadMore.
  ///
  /// In en, this message translates to:
  /// **'Load more'**
  String get followListLoadMore;

  /// No description provided for @followListLoadingMore.
  ///
  /// In en, this message translates to:
  /// **'Loading…'**
  String get followListLoadingMore;

  /// No description provided for @followListLoadMoreError.
  ///
  /// In en, this message translates to:
  /// **'Could not load more riders. Try again.'**
  String get followListLoadMoreError;

  /// No description provided for @blockedUsersTitle.
  ///
  /// In en, this message translates to:
  /// **'Blocked users'**
  String get blockedUsersTitle;

  /// No description provided for @blockedUsersEmpty.
  ///
  /// In en, this message translates to:
  /// **'No blocked user.'**
  String get blockedUsersEmpty;

  /// No description provided for @blockedUnblock.
  ///
  /// In en, this message translates to:
  /// **'Unblock'**
  String get blockedUnblock;

  /// No description provided for @blockedUnblockFailed.
  ///
  /// In en, this message translates to:
  /// **'Unblock failed. Try again.'**
  String get blockedUnblockFailed;

  /// No description provided for @miniProfileUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Profile unavailable.'**
  String get miniProfileUnavailable;

  /// No description provided for @miniProfileBlockedNote.
  ///
  /// In en, this message translates to:
  /// **'Not available'**
  String get miniProfileBlockedNote;

  /// No description provided for @miniProfileUpdateFailed.
  ///
  /// In en, this message translates to:
  /// **'Update failed. Try again.'**
  String get miniProfileUpdateFailed;

  /// No description provided for @miniProfileFollowersCaption.
  ///
  /// In en, this message translates to:
  /// **'FOLLOWERS'**
  String get miniProfileFollowersCaption;

  /// No description provided for @miniProfileFollowingCaption.
  ///
  /// In en, this message translates to:
  /// **'FOLLOWING'**
  String get miniProfileFollowingCaption;

  /// No description provided for @miniProfileBlockedCaption.
  ///
  /// In en, this message translates to:
  /// **'BLOCKED USER'**
  String get miniProfileBlockedCaption;

  /// No description provided for @miniProfileFollowCaption.
  ///
  /// In en, this message translates to:
  /// **'FOLLOW'**
  String get miniProfileFollowCaption;

  /// No description provided for @miniProfileFollowingButtonCaption.
  ///
  /// In en, this message translates to:
  /// **'FOLLOWING'**
  String get miniProfileFollowingButtonCaption;

  /// No description provided for @reportReasonSpam.
  ///
  /// In en, this message translates to:
  /// **'Spam'**
  String get reportReasonSpam;

  /// No description provided for @reportReasonAbuse.
  ///
  /// In en, this message translates to:
  /// **'Abusive behaviour'**
  String get reportReasonAbuse;

  /// No description provided for @reportReasonFakeData.
  ///
  /// In en, this message translates to:
  /// **'Fake data'**
  String get reportReasonFakeData;

  /// No description provided for @reportReasonOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get reportReasonOther;

  /// No description provided for @reportFailed.
  ///
  /// In en, this message translates to:
  /// **'Report failed. Try again.'**
  String get reportFailed;

  /// No description provided for @blockFailed.
  ///
  /// In en, this message translates to:
  /// **'Block failed. Try again.'**
  String get blockFailed;

  /// No description provided for @reportSent.
  ///
  /// In en, this message translates to:
  /// **'Report sent.'**
  String get reportSent;

  /// No description provided for @blockUserTitle.
  ///
  /// In en, this message translates to:
  /// **'Block user'**
  String get blockUserTitle;

  /// No description provided for @blockUserBody.
  ///
  /// In en, this message translates to:
  /// **'You won\'t see their content any more. You can unblock them later from Profile → Blocked users.'**
  String get blockUserBody;

  /// No description provided for @commonBlock.
  ///
  /// In en, this message translates to:
  /// **'Block'**
  String get commonBlock;

  /// No description provided for @userBlocked.
  ///
  /// In en, this message translates to:
  /// **'User blocked.'**
  String get userBlocked;

  /// No description provided for @reportBlockActionsCaption.
  ///
  /// In en, this message translates to:
  /// **'ACTIONS'**
  String get reportBlockActionsCaption;

  /// No description provided for @reportUser.
  ///
  /// In en, this message translates to:
  /// **'Report'**
  String get reportUser;

  /// No description provided for @reportReasonCaption.
  ///
  /// In en, this message translates to:
  /// **'REPORT REASON'**
  String get reportReasonCaption;

  /// No description provided for @routeNotFound.
  ///
  /// In en, this message translates to:
  /// **'Page not found.'**
  String get routeNotFound;

  /// No description provided for @routeGoHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get routeGoHome;

  /// Header above the comment list, caption style: already uppercase. The natural-case form (postComments) is the one the screen reader speaks.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 COMMENT} other{{n} COMMENTS}}'**
  String postCommentsCaption(int n);

  /// Headline of the measurement footnote (ui-spec §2), caption style: already uppercase.
  ///
  /// In en, this message translates to:
  /// **'MEASUREMENT NOTE — always on screen, never hidden:'**
  String get toleranceNoteHeadline;

  /// Body of the measurement footnote. The three numbers come from domain/measurement_profile.dart, never from the mockup (N221).
  ///
  /// In en, this message translates to:
  /// **'Watch GPS at about {gpsHz} Hz + IMU at {imuHz} Hz, aggregated into {windowS} s windows. Heights, airtimes and speeds are estimates from these samples: tolerance is not published yet — it will be measured against reference sessions before it appears here.'**
  String toleranceNoteBody(int gpsHz, int imuHz, int windowS);

  /// No description provided for @toleranceNoteInline.
  ///
  /// In en, this message translates to:
  /// **'Watch GPS ~{gpsHz} Hz + IMU {imuHz} Hz. Tolerance not yet measured.'**
  String toleranceNoteInline(int gpsHz, int imuHz);

  /// No description provided for @jumpArcNoteDecorative.
  ///
  /// In en, this message translates to:
  /// **'Stylised arc from measured height and airtime — not a sensor trace. Shaded band is decorative, not a measurement band — tolerance not yet measured.'**
  String get jumpArcNoteDecorative;

  /// Same note once the field test (E13) has measured kJumpHeightToleranceM. {tolerance} arrives already carrying its plus-minus sign.
  ///
  /// In en, this message translates to:
  /// **'Stylised arc from measured height and airtime — not a sensor trace. Shaded band = {tolerance} m tolerance.'**
  String jumpArcNoteTolerance(String tolerance);

  /// No description provided for @coachPrivacyNote.
  ///
  /// In en, this message translates to:
  /// **'Coach only reads your own session data and gear. It never sees other riders\' private sessions.'**
  String get coachPrivacyNote;

  /// DeltaChip spoken label (N282): '▲ 1.2' read literally becomes 'black up-pointing triangle 1.2'. The direction is carried by the glyph and the colour only.
  ///
  /// In en, this message translates to:
  /// **'up by {value}'**
  String a11yDeltaUp(String value);

  /// DeltaChip spoken label for a downward delta.
  ///
  /// In en, this message translates to:
  /// **'down by {value}'**
  String a11yDeltaDown(String value);

  /// Caption appended to the Home/Spot wind line when the Edge Function served its own cache because Open-Meteo was down (A79): it says how old the forecast is instead of passing it off as current. Caption style: already uppercase.
  ///
  /// In en, this message translates to:
  /// **'DATA FROM {n} MIN AGO'**
  String weatherStaleMinutesCaption(int n);

  /// Same stale-forecast caption once the data is an hour old or more.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{DATA FROM 1 H AGO} other{DATA FROM {n} H AGO}}'**
  String weatherStaleHoursCaption(int n);

  /// Spoken summary of the hourly forecast strip (N272) when there is no hour to read: it says so instead of inventing a window (data honesty).
  ///
  /// In en, this message translates to:
  /// **'Hourly forecast unavailable.'**
  String get a11yHourlyWindUnavailable;

  /// One hour inside the spoken forecast summary: the hour label already formatted plus its wind speed.
  ///
  /// In en, this message translates to:
  /// **'{hour} {n, plural, =1{1 knot} other{{n} knots}}'**
  String a11yHourlyWindHour(String hour, int n);

  /// Spoken summary of the forecast strip without a best window. {hours} is the a11yHourlyWindHour fragments already joined.
  ///
  /// In en, this message translates to:
  /// **'Hourly wind: {hours}.'**
  String a11yHourlyWind(String hours);

  /// Same summary when the forecast has a best window, closed by its bounds.
  ///
  /// In en, this message translates to:
  /// **'Hourly wind: {hours}. Best window {from}–{to}.'**
  String a11yHourlyWindWithBest(String hours, String from, String to);

  /// Spoken summary of the wind rose (N272) when the source has no degrees (WindNow.dirDeg is null on Home).
  ///
  /// In en, this message translates to:
  /// **'Wind from {dir}.'**
  String a11yWindFrom(String dir);

  /// Spoken summary of the wind rose when the source carries degrees.
  ///
  /// In en, this message translates to:
  /// **'Wind from {dir}, {deg} degrees.'**
  String a11yWindFromDegrees(String dir, int deg);

  /// Destructive row in the account sheet
  ///
  /// In en, this message translates to:
  /// **'Delete account'**
  String get accountDeleteRow;

  /// Title of the delete-account confirmation sheet
  ///
  /// In en, this message translates to:
  /// **'Delete account'**
  String get accountDeleteTitle;

  /// What deleting the account removes
  ///
  /// In en, this message translates to:
  /// **'This removes your profile, published sessions, tracks, profile picture, comments and reactions from our servers, and revokes Sign in with Apple. It cannot be undone.'**
  String get accountDeleteBody;

  /// Reassurance: local sessions are not wiped
  ///
  /// In en, this message translates to:
  /// **'The sessions recorded on this iPhone stay on this iPhone.'**
  String get accountDeleteKeepsLocal;

  /// Word the user must type to confirm; uppercase, no spaces
  ///
  /// In en, this message translates to:
  /// **'DELETE'**
  String get accountDeleteConfirmWord;

  /// Label above the confirmation field
  ///
  /// In en, this message translates to:
  /// **'Type {word} to confirm'**
  String accountDeleteConfirmPrompt(String word);

  /// Destructive confirmation button
  ///
  /// In en, this message translates to:
  /// **'Delete my account'**
  String get accountDeleteButton;

  /// Label of the confirmation button while the request is in flight
  ///
  /// In en, this message translates to:
  /// **'Deleting…'**
  String get accountDeleteBusy;

  /// Title of the success state
  ///
  /// In en, this message translates to:
  /// **'Account deleted.'**
  String get accountDeleteDone;

  /// Body of the success state
  ///
  /// In en, this message translates to:
  /// **'Your account and everything published with it are gone from our servers. You can keep recording sessions without an account.'**
  String get accountDeleteDoneBody;

  /// Shown when the server reports appleRevoked: false
  ///
  /// In en, this message translates to:
  /// **'We could not revoke Sign in with Apple. Remove Kite yourself in Settings › your name › Sign in with Apple.'**
  String get accountDeleteAppleNotRevoked;

  /// Error: offline or transport failure
  ///
  /// In en, this message translates to:
  /// **'You need a connection to delete your account. Nothing was deleted.'**
  String get accountDeleteErrorOffline;

  /// Error: 401/403 from the Edge Function
  ///
  /// In en, this message translates to:
  /// **'Your session has expired. Sign in again, then retry.'**
  String get accountDeleteErrorSession;

  /// Error: the server did not delete the account
  ///
  /// In en, this message translates to:
  /// **'Deletion failed. Nothing was deleted — please try again.'**
  String get accountDeleteErrorRetry;

  /// Button that dismisses the success state
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get accountDeleteClose;

  /// Settings row opening the legal documents
  ///
  /// In en, this message translates to:
  /// **'Privacy & terms'**
  String get profileLegalRow;

  /// Settings row opening the support sheet
  ///
  /// In en, this message translates to:
  /// **'Help & support'**
  String get profileSupportRow;

  /// Subtitle of the support settings row
  ///
  /// In en, this message translates to:
  /// **'Write to us — we reply within 5 working days'**
  String get profileSupportSubtitle;

  /// Settings row and sheet title for the sync queue surface (E4.18)
  ///
  /// In en, this message translates to:
  /// **'Sync'**
  String get syncStatusTitle;

  /// Subtitle of the sync settings row
  ///
  /// In en, this message translates to:
  /// **'Changes that have not reached the server yet'**
  String get syncStatusSubtitle;

  /// Trailing caption of the sync settings row, already uppercase (ui-spec 1.4): how many operations have not reached the server. The row is hidden when the count would be zero.
  ///
  /// In en, this message translates to:
  /// **'{n} OUTSTANDING'**
  String syncStatusPendingCaption(int n);

  /// Sync sheet explainer shown when something is still queued
  ///
  /// In en, this message translates to:
  /// **'These operations have not reached the server yet. They stay queued and are retried on their own.'**
  String get syncStatusIntro;

  /// Sync sheet text once the queue has drained
  ///
  /// In en, this message translates to:
  /// **'Nothing is left in the queue.'**
  String get syncStatusEmpty;

  /// Sync sheet (E4.18) section label above the queued operations, already uppercase. Deliberately NOT syncStatusQueuedCaption: that one is the badge of a single session in Session Detail and must keep its own wording.
  ///
  /// In en, this message translates to:
  /// **'QUEUED'**
  String get syncStatusSheetQueuedCaption;

  /// Sync sheet (E4.18) section label above the sessions whose publication is in dead-letter, already uppercase. Plural on purpose: it heads a list, unlike the single-session syncStatusFailedCaption.
  ///
  /// In en, this message translates to:
  /// **'STOPPED PUBLICATIONS'**
  String get syncStatusSheetStoppedCaption;

  /// Button that makes every queued entry due now and runs one drain
  ///
  /// In en, this message translates to:
  /// **'Retry now'**
  String get syncStatusRetryNow;

  /// Label of the retry button while the drain is running
  ///
  /// In en, this message translates to:
  /// **'Retrying…'**
  String get syncStatusRetrying;

  /// What stays wrong until a queued operation succeeds. The phrase comes from the sync worker (data layer) and is still Italian in both locales until E7 moves it here.
  ///
  /// In en, this message translates to:
  /// **'Until it goes through: {consequence}.'**
  String syncStatusConsequence(String consequence);

  /// Shown after Retry now when the sync worker is paused on a 401 and no attempt was made at all
  ///
  /// In en, this message translates to:
  /// **'Could not retry: your session has expired. Sign in again and the queue restarts on its own.'**
  String get syncStatusRetryAuthPaused;

  /// Shown after Retry now when a drain was already in flight, so this tap changed nothing
  ///
  /// In en, this message translates to:
  /// **'A sync was already running. Nothing was retried — try again in a moment.'**
  String get syncStatusRetryBusy;

  /// Shown after Retry now when the drain itself threw
  ///
  /// In en, this message translates to:
  /// **'Retry could not run. Try again.'**
  String get syncStatusRetryFailed;

  /// Shown instead of an error for an entry that has never been attempted
  ///
  /// In en, this message translates to:
  /// **'Queued, no failed attempt.'**
  String get syncStatusNeverTried;

  /// Row for a session whose publication is in dead-letter; tapping it opens that session
  ///
  /// In en, this message translates to:
  /// **'Publishing failed — {date}'**
  String syncStatusFailedPublish(String date);

  /// Title of the legal sheet
  ///
  /// In en, this message translates to:
  /// **'Privacy & terms'**
  String get legalSheetTitle;

  /// Date the legal documents were last changed
  ///
  /// In en, this message translates to:
  /// **'Last updated {date}'**
  String legalUpdated(String date);

  /// Link to the privacy policy
  ///
  /// In en, this message translates to:
  /// **'Privacy policy'**
  String get legalPrivacyLink;

  /// Link to the terms of service
  ///
  /// In en, this message translates to:
  /// **'Terms of service'**
  String get legalTermsLink;

  /// Fallback when no legal base url was compiled in
  ///
  /// In en, this message translates to:
  /// **'The documents are not published in this build. Write to {email} and we will send them to you.'**
  String legalUnavailable(String email);

  /// Snackbar shown when the system refuses to open a link
  ///
  /// In en, this message translates to:
  /// **'Could not open {url}'**
  String legalOpenFailed(String url);

  /// Title of the support sheet
  ///
  /// In en, this message translates to:
  /// **'Help & support'**
  String get supportSheetTitle;

  /// Support contact and stated response time
  ///
  /// In en, this message translates to:
  /// **'Write to {email}. We reply within 5 working days.'**
  String supportReplyPolicy(String email);

  /// Label above the diagnostics block
  ///
  /// In en, this message translates to:
  /// **'Sent with your message'**
  String get supportDiagnosticsLabel;

  /// Opens the mail app with a prefilled message
  ///
  /// In en, this message translates to:
  /// **'Write to support'**
  String get supportEmailButton;

  /// Link to the support page
  ///
  /// In en, this message translates to:
  /// **'Common issues'**
  String get supportFaqLink;

  /// Subject line of the prefilled support e-mail
  ///
  /// In en, this message translates to:
  /// **'Kite — support'**
  String get supportMailSubject;

  /// Consent + minimum age checkbox in the login sheet
  ///
  /// In en, this message translates to:
  /// **'I am at least 16 and I accept the privacy policy and the terms.'**
  String get loginConsentLabel;

  /// Hint shown while the consent box is unticked
  ///
  /// In en, this message translates to:
  /// **'Tick the box to sign in.'**
  String get loginConsentRequired;

  /// Title of the block listing the profile fields pushed on first sign-in
  ///
  /// In en, this message translates to:
  /// **'What other riders will see'**
  String get loginSharePublicTitle;

  /// Display name that becomes public
  ///
  /// In en, this message translates to:
  /// **'Name: {name}'**
  String loginShareName(String name);

  /// Home spot that becomes public
  ///
  /// In en, this message translates to:
  /// **'Home spot: {spot}'**
  String loginShareHomeSpot(String spot);

  /// Third field that becomes public
  ///
  /// In en, this message translates to:
  /// **'Sport and level'**
  String get loginShareSportLevel;

  /// Placeholder when a field has no value yet
  ///
  /// In en, this message translates to:
  /// **'not set'**
  String get loginShareNotSet;

  /// Toggle that decides whether onboarding prefs are pushed to profiles
  ///
  /// In en, this message translates to:
  /// **'Publish them on my profile'**
  String get loginShareToggleLabel;

  /// Metric chip above the History trend chart, caption style: already uppercase.
  ///
  /// In en, this message translates to:
  /// **'HEIGHT'**
  String get trendMetricHeightChip;

  /// Metric chip above the History trend chart, caption style: already uppercase.
  ///
  /// In en, this message translates to:
  /// **'AIRTIME'**
  String get trendMetricAirtimeChip;

  /// Metric chip above the History trend chart, caption style: already uppercase.
  ///
  /// In en, this message translates to:
  /// **'SPEED'**
  String get trendMetricSpeedChip;

  /// Metric chip above the History trend chart, caption style: already uppercase.
  ///
  /// In en, this message translates to:
  /// **'FOIL %'**
  String get trendMetricFoilChip;

  /// Metric chip above the History trend chart, caption style: already uppercase.
  ///
  /// In en, this message translates to:
  /// **'PUMP'**
  String get trendMetricPumpChip;

  /// Metric chip above the History trend chart, caption style: already uppercase.
  ///
  /// In en, this message translates to:
  /// **'GYBE'**
  String get trendMetricGybeChip;

  /// Natural-case title of the max jump height trend.
  ///
  /// In en, this message translates to:
  /// **'Max height'**
  String get trendMetricHeightTitle;

  /// Natural-case title of the longest airtime trend.
  ///
  /// In en, this message translates to:
  /// **'Max airtime'**
  String get trendMetricAirtimeTitle;

  /// Natural-case title of the top speed trend.
  ///
  /// In en, this message translates to:
  /// **'Top speed'**
  String get trendMetricSpeedTitle;

  /// Natural-case title of the share-of-time-on-foil trend.
  ///
  /// In en, this message translates to:
  /// **'Foil time'**
  String get trendMetricFoilTitle;

  /// Natural-case title of the pumps-per-minute trend.
  ///
  /// In en, this message translates to:
  /// **'Pumps per minute'**
  String get trendMetricPumpTitle;

  /// Natural-case title of the gybe success-rate trend.
  ///
  /// In en, this message translates to:
  /// **'Gybes landed'**
  String get trendMetricGybeTitle;

  /// Header of the trend chart card: metric title + how many sessions are plotted.
  ///
  /// In en, this message translates to:
  /// **'{title} · {n, plural, =1{last session} other{last {n}}}'**
  String trendChartCaption(String title, int n);

  /// Shown instead of the chart when no session in the period has a value for the selected metric.
  ///
  /// In en, this message translates to:
  /// **'No data for this metric in this period'**
  String get trendNoDataForMetric;

  /// Premium metric chip for a free rider: the chip label plus the Kite Pro marker.
  ///
  /// In en, this message translates to:
  /// **'{label} ✦'**
  String trendLockedChip(String label);

  /// Accessible name of a locked metric chip: says out loud why it is locked.
  ///
  /// In en, this message translates to:
  /// **'{label} — Kite Pro'**
  String trendLockedChipA11y(String label);

  /// Mono label on the deep-trends upsell card, caption style: already uppercase.
  ///
  /// In en, this message translates to:
  /// **'KITE PRO'**
  String get trendProLabel;

  /// Title of the upsell card shown to a free rider under the History chart.
  ///
  /// In en, this message translates to:
  /// **'Deep trends with Kite Pro'**
  String get trendUpsellTitle;

  /// Body of the deep-trends upsell card: what the premium trends actually add.
  ///
  /// In en, this message translates to:
  /// **'Airtime, speed, foil, pump and gybes over time, your best at every spot and the story of your records.'**
  String get trendUpsellBody;

  /// Title of the premium per-spot breakdown card.
  ///
  /// In en, this message translates to:
  /// **'Best by spot'**
  String get trendSpotBreakdownTitle;

  /// Title of the premium personal-best timeline card.
  ///
  /// In en, this message translates to:
  /// **'Your PBs over time'**
  String get trendPbTimelineTitle;

  /// Caption under the PB timeline title: this card ignores the period segmented control, records are all-time. Already uppercase (mono caption).
  ///
  /// In en, this message translates to:
  /// **'ALL TIME, NOT JUST THIS PERIOD'**
  String get trendPbTimelineCaption;

  /// Mono caption of the premium spot-intelligence card: the hours and month people actually ride here, measured from public sessions. Never a forecast. Already uppercase.
  ///
  /// In en, this message translates to:
  /// **'WHEN PEOPLE GO OUT HERE'**
  String get spotIntelligenceWhenCaption;

  /// Label under the 3-hour window in which most public sessions at this spot start.
  ///
  /// In en, this message translates to:
  /// **'Busiest time slot'**
  String get spotIntelligenceBestWindowLabel;

  /// Label under the month with the most public sessions at this spot.
  ///
  /// In en, this message translates to:
  /// **'Busiest month'**
  String get spotIntelligenceBestMonthLabel;

  /// Mono caption above the spot's best jump and top speed. Already uppercase.
  ///
  /// In en, this message translates to:
  /// **'SPOT RECORDS'**
  String get spotIntelligenceRecordsCaption;

  /// Label under the highest jump ever recorded in a public session at this spot.
  ///
  /// In en, this message translates to:
  /// **'Highest jump (m)'**
  String get spotIntelligenceRecordJumpLabel;

  /// Label under the top speed ever recorded in a public session at this spot.
  ///
  /// In en, this message translates to:
  /// **'Top speed (kt)'**
  String get spotIntelligenceRecordSpeedLabel;

  /// Shown instead of the numbers when the server refuses to aggregate: under 5 distinct public riders an aggregate would identify individuals. Never zeros.
  ///
  /// In en, this message translates to:
  /// **'Too few public riders here for anonymous stats.'**
  String get spotIntelligenceSuppressed;

  /// Footnote of the spot-intelligence card: how much public data the numbers above are built on.
  ///
  /// In en, this message translates to:
  /// **'{riders, plural, =1{1 rider} other{{riders} riders}} · {sessions, plural, =1{1 public session} other{{sessions} public sessions}} · {last30, plural, =1{1 in the last 30 days} other{{last30} in the last 30 days}}'**
  String spotIntelligenceSummary(int riders, int sessions, int last30);

  /// Mono label on the spot-intelligence upsell card, caption style: already uppercase.
  ///
  /// In en, this message translates to:
  /// **'KITE PRO'**
  String get spotProLabel;

  /// Title of the upsell card shown to a free rider in place of the spot statistics.
  ///
  /// In en, this message translates to:
  /// **'Spot intelligence with Kite Pro'**
  String get spotIntelligenceUpsellTitle;

  /// Body of the spot-intelligence upsell card: what the premium section actually adds.
  ///
  /// In en, this message translates to:
  /// **'The hours and the month people actually go out here, and the spot\'s own records.'**
  String get spotIntelligenceUpsellBody;

  /// Title of the /alerts screen and label of the row that leads there from the profile: one definition for both surfaces.
  ///
  /// In en, this message translates to:
  /// **'Wind alerts'**
  String get windAlertsTitle;

  /// No description provided for @windAlertsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'When the wind picks up at your spots'**
  String get windAlertsSubtitle;

  /// No description provided for @windAlertsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No alerts yet. Create one from a spot page.'**
  String get windAlertsEmpty;

  /// Caption of a saved alert: threshold and the directions it watches. Caption form, already uppercase.
  ///
  /// In en, this message translates to:
  /// **'FROM {minKn} KT · {dirs}'**
  String windAlertRowCaption(int minKn, String dirs);

  /// The {dirs} part of windAlertRowCaption when the alert watches every direction.
  ///
  /// In en, this message translates to:
  /// **'ALL DIRECTIONS'**
  String get windAlertAllDirections;

  /// No description provided for @windAlertDeleteCta.
  ///
  /// In en, this message translates to:
  /// **'DELETE'**
  String get windAlertDeleteCta;

  /// No description provided for @windAlertDeleteError.
  ///
  /// In en, this message translates to:
  /// **'The alert could not be deleted. Try again.'**
  String get windAlertDeleteError;

  /// No description provided for @a11yDeleteWindAlert.
  ///
  /// In en, this message translates to:
  /// **'Delete alert'**
  String get a11yDeleteWindAlert;

  /// Row on the spot screen that opens the alert sheet, and its screen-reader label.
  ///
  /// In en, this message translates to:
  /// **'Tell me when it\'s windy'**
  String get windAlertRowLabel;

  /// No description provided for @windAlertSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Alert me at {spot}'**
  String windAlertSheetTitle(String spot);

  /// Exactly what the alert promises: the rate limit and the quiet hours are part of the promise, so they are part of the sentence.
  ///
  /// In en, this message translates to:
  /// **'One notification when the forecast gives at least two hours above your threshold, and at most one every 6 hours. Never between 10pm and 7am.'**
  String get windAlertSheetExplainer;

  /// No description provided for @windAlertThresholdCaption.
  ///
  /// In en, this message translates to:
  /// **'THRESHOLD'**
  String get windAlertThresholdCaption;

  /// No description provided for @windAlertDirectionsCaption.
  ///
  /// In en, this message translates to:
  /// **'DIRECTIONS (EMPTY = ALL)'**
  String get windAlertDirectionsCaption;

  /// No description provided for @windAlertActivateCta.
  ///
  /// In en, this message translates to:
  /// **'Turn on'**
  String get windAlertActivateCta;

  /// No description provided for @windAlertActivatingCta.
  ///
  /// In en, this message translates to:
  /// **'Turning on…'**
  String get windAlertActivatingCta;

  /// No description provided for @windAlertDeactivateCta.
  ///
  /// In en, this message translates to:
  /// **'Turn off'**
  String get windAlertDeactivateCta;

  /// No description provided for @windAlertSaveError.
  ///
  /// In en, this message translates to:
  /// **'The alert could not be saved. Try again.'**
  String get windAlertSaveError;

  /// Failure of the Turn off button inside the sheet: the alert is still on, so the wording says exactly that, not «deleted».
  ///
  /// In en, this message translates to:
  /// **'The alert could not be turned off. Try again.'**
  String get windAlertDeactivateError;

  /// Trailing caption of the spot row when an alert is already active. Caption form, already uppercase.
  ///
  /// In en, this message translates to:
  /// **'FROM {minKn} KT'**
  String windAlertOnCaption(int minKn);

  /// No description provided for @windAlertOffCaption.
  ///
  /// In en, this message translates to:
  /// **'TURN ON'**
  String get windAlertOffCaption;

  /// Shown instead of saving when the system permission was denied: an alert with no delivery channel would be a promise we cannot keep.
  ///
  /// In en, this message translates to:
  /// **'Notifications are turned off for Kite in iOS Settings.'**
  String get pushDenied;

  /// No description provided for @pushUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Notifications are not available on this device.'**
  String get pushUnsupported;

  /// No description provided for @a11yIncreaseThreshold.
  ///
  /// In en, this message translates to:
  /// **'Increase threshold'**
  String get a11yIncreaseThreshold;

  /// No description provided for @a11yDecreaseThreshold.
  ///
  /// In en, this message translates to:
  /// **'Decrease threshold'**
  String get a11yDecreaseThreshold;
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
