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
  String get loginAppleUnavailable =>
      'Sign in with Apple isn\'t available on this device. Sign in from your iPhone, or use another provider.';

  @override
  String get loginGoogleButton => 'Sign in with Google';

  @override
  String get loginGoogleUnavailable =>
      'Sign in with Google isn\'t available on this device. Try another sign-in option, or sign in from another device.';

  @override
  String get loginNoProviderAvailable =>
      'No sign-in provider is available on this device. Sign in from your iPhone to publish and follow.';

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

  @override
  String onboardingStepCaption(int current, int total) {
    return 'STEP $current OF $total';
  }

  @override
  String a11yStepProgress(int current, int total) {
    return 'Step $current of $total';
  }

  @override
  String get onboardingSkipCaption => 'SKIP';

  @override
  String get onboardingContinue => 'Continue';

  @override
  String get onboardingSportTitle => 'What do you ride?';

  @override
  String get onboardingSportSubtitle =>
      'This sets which metrics we record. You can change it before any session.';

  @override
  String get onboardingSportWing => 'Wingfoil';

  @override
  String get onboardingSportWingCaption =>
      'FOIL TIME · PUMP RATE · TACKS · VMG';

  @override
  String get onboardingSportKite => 'Kitesurf';

  @override
  String get onboardingSportKiteCaption => 'JUMP HEIGHT · AIRTIME · SPEED';

  @override
  String get onboardingSportBoth => 'Both';

  @override
  String get onboardingSportBothCaption => 'PICK PER SESSION ON THE WATCH';

  @override
  String get onboardingSportBothCaptionNoWatch => 'PICK PER SESSION';

  @override
  String get onboardingSportFootnote =>
      'Works with Apple Watch alone.\nNo extra sensor to buy.';

  @override
  String get onboardingSportFootnoteNoWatch =>
      'Sessions are recorded by the Kite app on Apple Watch.\nThis phone shows them, with the feed and the forecast.';

  @override
  String get onboardingLevelTitle => 'Where are you now?';

  @override
  String get onboardingLevelSubtitle =>
      'Only used to calibrate Coach advice. It never gates a metric.';

  @override
  String get onboardingLevelLearning => 'Learning';

  @override
  String get onboardingLevelLearningCaption =>
      'Still working on consistent riding upwind';

  @override
  String get onboardingLevelIntermediate => 'Intermediate';

  @override
  String get onboardingLevelIntermediateCaption =>
      'Riding both ways, jumping or foiling, chasing numbers';

  @override
  String get onboardingLevelAdvanced => 'Advanced';

  @override
  String get onboardingLevelAdvancedCaption =>
      'Tricks, high jumps, racing, coaching others';

  @override
  String get onboardingLevelNote =>
      'We never gate a metric behind level. This only shapes what Coach says to you.';

  @override
  String get onboardingSpotTitle => 'Your home spot';

  @override
  String get onboardingSpotSubtitle =>
      'Pinned to your dashboard with the wind forecast and the best window today.';

  @override
  String get onboardingSpotSetHome => 'Set as home spot';

  @override
  String get onboardingSpotContinueWithout => 'Continue without one';

  @override
  String get onboardingPermissionsTitle =>
      'Two permissions, asked on the Watch';

  @override
  String get onboardingPermissionsTitleNoWatch => 'Nothing to allow here';

  @override
  String get onboardingPermissionsNameHint => 'Your name (optional)';

  @override
  String get onboardingPermissionsLocationTitle => 'Location';

  @override
  String get onboardingPermissionsLocationBody =>
      'The Watch asks for it at your first session start. It records your track on the Watch itself — the phone can stay in the van.';

  @override
  String get onboardingPermissionsHealthTitle => 'Apple Health';

  @override
  String get onboardingPermissionsHealthBody =>
      'Required: every session runs as a Health workout, which is what keeps GPS alive in the background. Heart rate and calories are saved to Health. The Watch asks at your first session.';

  @override
  String get onboardingPermissionsNoWatchCardTitle =>
      'This phone doesn\'t record';

  @override
  String get onboardingPermissionsNoWatchCardBody =>
      'No location, no health data, nothing asked. Sessions come from the Kite app on Apple Watch. What works here: the feed, the leaderboards, your spot\'s forecast and your gear.';

  @override
  String get onboardingPermissionsFinish => 'Start riding';

  @override
  String get onboardingReliabilityNote =>
      'Sessions record on-device and sync later. Airplane mode, dead phone, no signal — you don\'t lose a session.';

  @override
  String get spotPickerTitle => 'Pick a spot';

  @override
  String get spotSearchHint => 'Search spots by name';

  @override
  String get spotSearchResultsCaption => 'RESULTS';

  @override
  String get spotSearchOffline => 'You need a connection to search for a spot.';

  @override
  String get spotSearchEmptyPrompt => 'Search for a spot by name.';

  @override
  String get spotSearchSearching => 'Searching…';

  @override
  String get spotSearchNoResults => 'No spot found.';

  @override
  String get spotSearchError => 'Search failed. Try again.';

  @override
  String spotProposeCta(String query) {
    return 'Suggest \"$query\"';
  }

  @override
  String get spotProposeTitle => 'Suggest a spot';

  @override
  String get spotProposeNameLabel => 'Spot name';

  @override
  String get spotProposeWhereLabel => 'Where it is';

  @override
  String get spotProposeConfirm => 'Suggest';

  @override
  String spotProposeDuplicateQuestion(String name, String km) {
    return 'Did you mean $name, $km km away?';
  }

  @override
  String get spotProposeDuplicateUse => 'Yes, that\'s it';

  @override
  String get spotProposeDuplicateNone => 'No, it\'s a different place';

  @override
  String get spotProposePendingBadge => 'AWAITING APPROVAL';

  @override
  String spotProposeRejectedBadge(String reason) {
    return 'NOT APPROVED — $reason';
  }

  @override
  String get spotProposeSent =>
      'Suggestion sent. The spot is already yours to use; everyone will see it once approved.';

  @override
  String get spotProposeError => 'Couldn\'t send the suggestion. Try again.';

  @override
  String get spotProposeGeocodeError => 'Place lookup failed. Try again.';

  @override
  String get spotProposeGeocodeEmpty => 'No place found with that name.';

  @override
  String get spotProposeSignInRequired => 'Sign in to suggest a spot.';

  @override
  String get spotProposeLimitReached =>
      'You already have 5 suggestions pending. Wait for them to be reviewed.';

  @override
  String get spotProposeCheckNameOrLimit =>
      'Suggestion not accepted. Check the name, or you may already have 5 pending.';

  @override
  String get spotSessionUnknownTitle => 'Spot not recognised';

  @override
  String get spotSessionUnknownCta => 'Name this place';

  @override
  String homeGreeting(String name) {
    return 'Wind\'s up, $name';
  }

  @override
  String homeGreetingCalm(String name) {
    return 'Hi, $name';
  }

  @override
  String get homeSetSpotCta => 'Set your home spot';

  @override
  String get homeSpotCaption => 'HOME SPOT';

  @override
  String get homeWeatherUnavailable => 'Weather unavailable';

  @override
  String get homeWeatherLoading => 'Loading…';

  @override
  String get homeSpotErrorNote => 'Spot data didn’t load — pull to retry.';

  @override
  String homeGustCaption(int gust, String dir) {
    return 'GUST $gust · $dir';
  }

  @override
  String get homeForecastSourceCaption => 'OPEN-METEO FORECAST';

  @override
  String homeBestWindowCaption(String from, String to) {
    return 'BEST WINDOW $from–$to';
  }

  @override
  String get homeNoWindowTodayCaption => 'NO USABLE WINDOW TODAY';

  @override
  String get homeFullForecastLink => 'FULL FORECAST ›';

  @override
  String get homeLastSessionCaption => 'LAST SESSION';

  @override
  String homeAllSessionsLink(int n) {
    return 'ALL $n ›';
  }

  @override
  String get errorSessionsUnavailable =>
      'Sessions unavailable — try reopening the app';

  @override
  String get homeThirtyDaysCaption => '30 DAYS';

  @override
  String get homeTrendsLink => 'TRENDS ›';

  @override
  String get homeEmptyWatchNotPaired =>
      'Kite records from your Apple Watch — pair one to start tracking';

  @override
  String get homeEmptyWatchUnsupported =>
      'Kite records from an Apple Watch — this device can\'t pair with one';

  @override
  String get homeEmptyWatchAppNotInstalled =>
      'Install Kite on your wrist: Watch app on your iPhone → Kite → Install';

  @override
  String get homeEmptyWatchReady =>
      'Start a session from your wrist — it lands here when you stop';

  @override
  String get sessionsEmptyNone =>
      'No sessions yet — your first ride will land here';

  @override
  String get homeEmptyNoSessionSource =>
      'No tracking on this device — sessions are recorded by the Kite app on Apple Watch. Feed, leaderboards and forecast work here.';

  @override
  String get historyEmptyNoSessionSource =>
      'Nothing to show — sessions are recorded by the Kite app on Apple Watch, and this device can\'t record them.';

  @override
  String get sessionNoJumpsCaption => 'NO JUMPS';

  @override
  String sessionPbCaption(String unit) {
    return '$unit · PB';
  }

  @override
  String sessionMetaCaption(String spot, String duration, String jumps) {
    return '$spot · $duration · $jumps';
  }

  @override
  String get metricFoilCaption => 'FOIL';

  @override
  String get metricAirtimeSecondsCaption => 'AIRTIME S';

  @override
  String get metricSessionsCaption => 'SESSIONS';

  @override
  String get metricOnWaterCaption => 'ON WATER';

  @override
  String get historyTitle => 'History';

  @override
  String get historyPeriodMonthCaption => 'MONTH';

  @override
  String get historyPeriodSeasonCaption => 'SEASON';

  @override
  String get historyPeriodAllTimeCaption => 'ALL TIME';

  @override
  String get historyNoSessionsInPeriod => 'No sessions in this period';

  @override
  String get historyDeleteSwipeCaption => 'DELETE';

  @override
  String historyPbBadge(String value) {
    return 'PB $value';
  }

  @override
  String historyPbBadgeWithDelta(String delta, String value) {
    return '$delta · PB $value';
  }

  @override
  String get sessionUnnamedSpot => 'Unnamed spot';

  @override
  String get metricAvgFoilTimeCaption => 'AVG FOIL TIME';

  @override
  String get metricPumpPerMinAvgCaption => 'PUMP / MIN AVG';

  @override
  String sessionSportDurationCaption(String sport, String duration) {
    return '$sport · $duration';
  }

  @override
  String get a11yFilter => 'Filter';

  @override
  String get a11yNoJumps => 'no jump';

  @override
  String get a11yPersonalBest => 'personal best';

  @override
  String get sessionErrorLoad => 'Could not load this session.';

  @override
  String get sessionNotFound => 'Session not found.';

  @override
  String get sessionNewPbCaption => 'NEW PB';

  @override
  String sessionNewPbDeltaCaption(String delta) {
    return 'NEW PB +$delta M';
  }

  @override
  String sessionDateCaption(
    String date,
    String from,
    String to,
    String duration,
  ) {
    return '$date · $from–$to · $duration';
  }

  @override
  String get sessionCaption => 'SESSION';

  @override
  String sessionOrdinalCaption(int n) {
    return 'SESSION $n';
  }

  @override
  String sessionWindNotAppliedNote(int deg, String dir, int kt) {
    return 'Wind $deg° ($dir) $kt kt logged for this session, but not applied to its turns: turns are counted, not classified.';
  }

  @override
  String get sessionWindUnknownNote =>
      'Wind unknown for this session: turns are counted, not classified.';

  @override
  String sessionWindForecastNote(int deg) {
    return 'Wind $deg° from the spot forecast at session time.';
  }

  @override
  String sessionWindForecastAxisNote(int deg) {
    return 'Wind $deg° — spot forecast, refined with this session\'s sailing axis.';
  }

  @override
  String metricTopSpeedCaption(String unit) {
    return 'TOP SPEED $unit';
  }

  @override
  String metricFoilTimeRatioCaption(int pct) {
    return 'FOIL TIME · $pct%';
  }

  @override
  String get metricFoilTimeUnknownCaption => 'FOIL TIME · —';

  @override
  String get metricPumpPerMinCaption => 'PUMP / MIN';

  @override
  String get metricGybesLandedCaption => 'GYBES LANDED';

  @override
  String get metricTurnsLandedCaption => 'TURNS LANDED';

  @override
  String get metricJumpsCaption => 'JUMPS';

  @override
  String metricAvgHeightCaption(String unit) {
    return 'AVG HEIGHT $unit';
  }

  @override
  String get metricCleanLandingsCaption => 'CLEAN LANDINGS';

  @override
  String metricHeightUnitCaption(String unit) {
    return 'HEIGHT $unit';
  }

  @override
  String get metricLandingCaption => 'LANDING';

  @override
  String get metricUpwindVmgCaption => 'UPWIND VMG KT';

  @override
  String get metricUpwindAngleCaption => 'UPWIND ANGLE °';

  @override
  String get conditionWindCaption => 'WIND';

  @override
  String get conditionGustCaption => 'GUST';

  @override
  String get conditionDirCaption => 'DIR';

  @override
  String get conditionAirCaption => 'AIR';

  @override
  String get sessionNoGpsTrack => 'No GPS track';

  @override
  String sessionMapPillCaption(String distance, String jumps) {
    return '$distance · $jumps ▲';
  }

  @override
  String get mapModeSpeedCaption => 'SPEED';

  @override
  String get mapModeFoilCaption => 'FOIL';

  @override
  String sessionBestJumpCaption(int index, String time) {
    return 'BEST JUMP · #$index · $time';
  }

  @override
  String get sessionReplayCta => '▶ REPLAY';

  @override
  String get sessionNoJumps => 'No jumps this session';

  @override
  String sessionJumpsWithoutHeight(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n jumps · height not measured',
      one: '1 jump · height not measured',
    );
    return '$_temp0';
  }

  @override
  String get sessionEnableMotionFitness =>
      'Enable Motion & Fitness on the watch to measure height';

  @override
  String get visibilityPrivate => 'Private';

  @override
  String get visibilityFollowers => 'Followers';

  @override
  String get visibilityPublic => 'Public';

  @override
  String get visibilityPrivateCaption => 'PRIVATE';

  @override
  String get visibilityFollowersCaption => 'FOLLOWERS';

  @override
  String get visibilityPublicCaption => 'PUBLIC';

  @override
  String get visibilityPrivateNote =>
      'Private: only you. It shows up neither in the feed nor in the leaderboard.';

  @override
  String get visibilityFollowersNote =>
      'Followers: the riders who follow you can see it.';

  @override
  String get visibilityPublicNote =>
      'Public: everyone can see it and it counts for the spot leaderboard.';

  @override
  String get sessionVisibilityChangeFailed => 'Couldn’t change it. Try again.';

  @override
  String get sessionPublishFailed => 'Publishing failed. Try again.';

  @override
  String get sessionUnpublishCta => 'Remove from the community';

  @override
  String get sessionUnpublishBody =>
      'The session disappears from the feed, the leaderboard and your public profile. It stays on your phone and you can publish it again.';

  @override
  String get commonRemove => 'Remove';

  @override
  String get sessionUnpublishFailed => 'Removal failed. Try again.';

  @override
  String get sessionDiaryCaption => 'DIARY';

  @override
  String get sessionDiaryFeelingCaption => 'FEELING';

  @override
  String a11yFeeling(int n) {
    return 'Feeling $n';
  }

  @override
  String get sessionDiaryNotesCaption => 'NOTES';

  @override
  String get sessionDiaryNotesHint => 'Conditions, what worked, what didn\'t…';

  @override
  String get sessionDiaryGearCaption => 'GEAR';

  @override
  String get sessionDiaryNoGear =>
      'No gear in the quiver — add it from Profile → Gear / Quiver.';

  @override
  String get sessionDiarySaving => 'Saving…';

  @override
  String get sessionDiarySave => 'Save diary';

  @override
  String gearNameSize(String name, String size) {
    return '$name $size';
  }

  @override
  String get sessionShareCaption => 'SHARE';

  @override
  String get sessionPublishing => 'Publishing…';

  @override
  String get sessionPublishCta => 'Publish session';

  @override
  String get sessionRemoving => 'Removing…';

  @override
  String get syncStatusFailedCaption => 'PUBLISHING FAILED';

  @override
  String get syncStatusQueuedCaption => 'QUEUED…';

  @override
  String get syncStatusPublishedCaption => 'PUBLISHED';

  @override
  String get commonRetryCaption => 'RETRY';

  @override
  String get sessionDiscardToLocalCaption => 'BACK TO LOCAL';

  @override
  String get sessionEditTrack => 'Edit track';

  @override
  String get sessionEditTrackPublishedNote =>
      'Remove it from the community first';

  @override
  String get sessionEditTrackUnavailableNote =>
      'Not available for this session';

  @override
  String get sessionExport => 'Export GPX + JSON';

  @override
  String get sessionExportFailed => 'Export failed. Try again.';

  @override
  String get sessionDelete => 'Delete session';

  @override
  String get sessionDeleteBody =>
      'Derived metrics and PBs will be recomputed. This can\'t be undone.';

  @override
  String get sessionDeleteBodyPublished =>
      'It will be removed from the community too. Derived metrics and PBs will be recomputed. This can\'t be undone.';

  @override
  String get commonDelete => 'Delete';

  @override
  String get sessionDeleteFailed => 'Delete failed. Try again.';

  @override
  String get trackEditPublishedError =>
      'Session published: remove it from the community before editing it.';

  @override
  String get trackEditFailed => 'Edit failed. Try again.';

  @override
  String get trackEditUnavailable =>
      'Editing unavailable: this session was imported before the app kept the full recording.';

  @override
  String get trackEditSubtitle =>
      'Trim the drive over or the wait on the beach: metrics and jumps are recomputed on the chosen range only.';

  @override
  String get trackEditApplying => 'Recomputing…';

  @override
  String get trackEditApply => 'Apply';

  @override
  String get jumpReplayErrorLoad => 'Could not load this jump.';

  @override
  String get jumpNotFound => 'Jump not found.';

  @override
  String get a11yClose => 'Close';

  @override
  String get a11yShare => 'Share';

  @override
  String get a11yPlay => 'Play';

  @override
  String get a11yPause => 'Pause';

  @override
  String a11yScrubValue(String elapsed, String total) {
    return '$elapsed s of $total s';
  }

  @override
  String jumpReplayCounterCaption(int current, int total) {
    return 'JUMP $current OF $total';
  }

  @override
  String get jumpReplayMetresCaption => 'METRES';

  @override
  String jumpReplayPreviousBestCaption(String value) {
    return '$value PREVIOUS BEST';
  }

  @override
  String get jumpReplayPopCaption => 'POP';

  @override
  String get jumpReplayLandCaption => 'LAND';

  @override
  String jumpReplayApexCaption(String seconds) {
    return 'APEX $seconds S';
  }

  @override
  String get jumpReplayPlayCta => '▶ PLAY';

  @override
  String get jumpReplayPauseCta => '❚❚ PAUSE';

  @override
  String get metricPopSpeedCaption => 'POP SPEED KT';

  @override
  String get metricImpactCaption => 'IMPACT';

  @override
  String get gearTitle => 'Quiver';

  @override
  String get gearCategoryAllCaption => 'ALL';

  @override
  String get gearCategoryWingsCaption => 'WINGS';

  @override
  String get gearCategoryKitesCaption => 'KITES';

  @override
  String get gearCategoryBoardsCaption => 'BOARDS';

  @override
  String get gearCategoryFoilsCaption => 'FOILS';

  @override
  String get gearKindWingCaption => 'WING';

  @override
  String get gearKindKiteCaption => 'KITE';

  @override
  String get gearKindBoardCaption => 'BOARD';

  @override
  String get gearKindFoilCaption => 'FOIL';

  @override
  String get gearMostUsedWingCaption => 'MOST USED WING';

  @override
  String get gearMostUsedKiteCaption => 'MOST USED KITE';

  @override
  String get gearMostUsedBoardCaption => 'MOST USED BOARD';

  @override
  String get gearMostUsedFoilCaption => 'MOST USED FOIL';

  @override
  String get gearErrorUnavailable => 'Quiver unavailable — reopen the app';

  @override
  String get gearEmptyCategory => 'No gear in this category';

  @override
  String get gearEmpty => 'No gear yet — add your quiver';

  @override
  String get gearAddCta => '+ Add gear';

  @override
  String get a11yAddGear => 'Add gear';

  @override
  String a11yEditGear(String name) {
    return 'Edit $name';
  }

  @override
  String a11yGearRow(String name, String caption) {
    return '$name, $caption';
  }

  @override
  String get metricTimeCaption => 'TIME';

  @override
  String get metricBestHeightCaption => 'BEST HEIGHT';

  @override
  String get gearSessionsPerMonthCaption => 'SESSIONS PER MONTH';

  @override
  String gearRowCaption(int n, String hours) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n SESSIONS',
      one: '1 SESSION',
    );
    return '$_temp0 · $hours';
  }

  @override
  String gearInsightPbSentence(String value, String name) {
    return 'Your PB ($value m) came on the $name.';
  }

  @override
  String gearInsightUnderused(
    String pb,
    String name,
    String sessions,
    int total,
  ) {
    return '$pb The $name is under-used — $sessions of $total.';
  }

  @override
  String get gearInsightPreviewCaption => 'INSIGHT · PREVIEW';

  @override
  String get gearNameRequired => 'Give it a name.';

  @override
  String get gearDeleteFailed => 'Could not delete. Try again.';

  @override
  String gearDeleteTitle(String name) {
    return 'Delete $name?';
  }

  @override
  String get gearDeleteBody =>
      'It leaves your quiver and every session that used it, published ones included. Those sessions keep all their own data.';

  @override
  String get gearAddTitle => 'Add gear';

  @override
  String get gearEditTitle => 'Edit gear';

  @override
  String get gearNameLabel => 'Name';

  @override
  String get gearNameHint => 'Duotone Slick';

  @override
  String get gearSizeLabel => 'Size';

  @override
  String get gearSaving => 'Saving…';

  @override
  String get gearSave => 'Save';

  @override
  String get gearDeleteCta => 'Delete gear';

  @override
  String gearMostUsedOtherCaption(String kind) {
    return 'MOST USED $kind';
  }

  @override
  String get coachTitle => 'Coach';

  @override
  String get coachPreviewBanner => 'PREVIEW · COACH COMING SOON';

  @override
  String get coachProBadge => 'PRO';

  @override
  String get coachDetectedPatternCaption => 'PATTERN SPOTTED';

  @override
  String get coachSeeTheClipsCta => 'SEE THE CLIPS';

  @override
  String get coachDismissCta => 'DISMISS';

  @override
  String get coachProgressionCaption => 'PROGRESSION · 30 DAYS';

  @override
  String get coachNextMilestoneCaption => 'NEXT MILESTONE';

  @override
  String coachMilestoneNowCaption(String value) {
    return '$value M NOW';
  }

  @override
  String coachMilestoneTargetCaption(String value) {
    return '$value M TARGET';
  }

  @override
  String get coachAskCta => 'Ask the Coach';

  @override
  String get coachChatThinking => 'THE COACH IS READING…';

  @override
  String coachChatReadingCaption(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'READING YOUR LAST $n SESSIONS',
      one: 'READING YOUR LAST SESSION',
    );
    return '$_temp0';
  }

  @override
  String get coachChatFoilPer15Caption => 'FOIL TIME PER 15 MIN';

  @override
  String get coachChatHint => 'Ask about a session…';

  @override
  String get coachAnswerCaption => 'COACH';

  @override
  String coachHeaderSessionsCaption(int sessions) {
    String _temp0 = intl.Intl.pluralLogic(
      sessions,
      locale: localeName,
      other: '$sessions SESSIONS (30 DAYS)',
      one: '1 SESSION (30 DAYS)',
    );
    return '$_temp0';
  }

  @override
  String coachHeaderInsightsCaption(int insights, int sessions) {
    String _temp0 = intl.Intl.pluralLogic(
      insights,
      locale: localeName,
      other: '$insights INSIGHTS',
      one: '1 INSIGHT',
    );
    String _temp1 = intl.Intl.pluralLogic(
      sessions,
      locale: localeName,
      other: '$sessions SESSIONS (30 DAYS)',
      one: '1 SESSION (30 DAYS)',
    );
    return '$_temp0 · $_temp1';
  }

  @override
  String get coachStateOffline => 'The Coach needs a connection.';

  @override
  String get coachStateSignedOut =>
      'Sign in to let the Coach read your sessions.';

  @override
  String get coachStatePremium => 'The Coach is part of Kite Pro.';

  @override
  String get coachStateConsent =>
      'The Coach analyses your metrics with an external model. It needs your explicit consent.';

  @override
  String get coachStateEmpty => 'No insights for the last 30 days.';

  @override
  String get coachStateError =>
      'The Coach isn\'t answering. Try again shortly.';

  @override
  String get coachStateQuota => 'You\'ve reached today\'s request limit.';

  @override
  String coachStateNotEnough(int min, int have) {
    return 'You need at least $min sessions in the last 30 days. You have $have.';
  }

  @override
  String get coachSignInCta => 'SIGN IN';

  @override
  String get coachPaywallCta => 'DISCOVER KITE PRO';

  @override
  String get coachConsentCta => 'TURN ON THE COACH';

  @override
  String get coachConsentEyebrow => 'COACH · CONSENT';

  @override
  String get coachConsentDismissCta => 'NOT NOW';

  @override
  String get coachConsentRevokeHint =>
      'You can withdraw your consent any time from Profile → Coach.';

  @override
  String get coachDisclosureTitle => 'The Coach uses an external provider';

  @override
  String get coachDisclosureBody =>
      'To generate insights, Kite sends your metrics to DeepSeek, a provider with servers in China. Only numbers leave your phone — sessions, jump height, speed, foil time, pump, average wind — plus a random id that is not your account.';

  @override
  String get coachDisclosureNever =>
      'Name, email, username, location, spot name, GPS track and photos never leave.';

  @override
  String get coachDisclosureShort =>
      'The Coach sends DeepSeek (China) pseudonymised metrics only: never your name, email or precise location. You can withdraw consent from your profile.';

  @override
  String get coachPromptProgress => 'How am I progressing over the last month?';

  @override
  String get coachPromptWeakness => 'What is my most obvious weak point?';

  @override
  String get coachPromptNextSession => 'What should I try in my next session?';

  @override
  String get coachChatEmpty => 'Ask something about your sessions.';

  @override
  String get a11ySendMessage => 'Send';

  @override
  String get paywallHeadline =>
      'Pro is for riders who want the why, not just the what.';

  @override
  String get paywallSubhead => 'Four things raw numbers can\'t give you.';

  @override
  String get paywallFreeTitle => 'Tracking stays free. Forever.';

  @override
  String paywallFreeFeaturesSentence(String features) {
    return '$features No trial, no limits, no card.';
  }

  @override
  String get paywallFeatureJumps => 'Jumps';

  @override
  String get paywallFeatureHeight => 'Height';

  @override
  String get paywallFeatureAirtime => 'Airtime';

  @override
  String get paywallFeatureFoilTime => 'Foil time';

  @override
  String get paywallFeatureSpeed => 'Speed';

  @override
  String get paywallFeatureFullHistory => 'Full history';

  @override
  String get paywallBenefitCoachTitle => 'AI Coach';

  @override
  String get paywallBenefitCoachBody =>
      'Patterns and progression pulled from your own sessions.';

  @override
  String get paywallBenefitTrendsTitle => 'Deep trends';

  @override
  String get paywallBenefitTrendsBody =>
      'Season-long charts beyond the free 30-day window.';

  @override
  String get paywallBenefitSpotTitle => 'Spot intelligence';

  @override
  String get paywallBenefitSpotBody =>
      'Best periods at your spots, from your history and the community.';

  @override
  String get paywallBenefitExportTitle => 'GPX export';

  @override
  String get paywallBenefitExportBody =>
      'Take any track with you, in the format every tool reads.';

  @override
  String get paywallMonthlyCaption => 'MONTHLY';

  @override
  String paywallYearlyCaption(int pct) {
    return 'YEARLY · −$pct%';
  }

  @override
  String get paywallYearlyPlainCaption => 'YEARLY';

  @override
  String get paywallGoProCta => 'Go Pro';

  @override
  String get paywallRestoreCta => 'Restore purchases';

  @override
  String get paywallRetryCta => 'Try again';

  @override
  String get paywallLoadingPrices => 'Loading prices…';

  @override
  String get paywallActiveTitle => 'You’re on Kite Pro.';

  @override
  String get paywallManageCta => 'Manage subscription';

  @override
  String get paywallRenewalDisclosure =>
      'Auto-renewing subscription. It renews unless you cancel at least 24 h before the end of the period. Manage or cancel in the App Store.';

  @override
  String get paywallTermsLink => 'Terms';

  @override
  String get paywallPrivacyLink => 'Privacy';

  @override
  String paywallLegalFallback(String email) {
    return 'Terms and privacy: $email';
  }

  @override
  String get paywallStoreUnsupported =>
      'In-app purchases are not available on this device.';

  @override
  String get paywallStoreDisabled =>
      'In-app purchases are turned off on this device. Check Screen Time restrictions, then try again.';

  @override
  String get paywallPricesUnavailable =>
      'Prices are not available right now. Try again in a moment.';

  @override
  String get paywallEntitlementUnknown =>
      'We could not check your subscription. If you already have Kite Pro, tap Restore purchases.';

  @override
  String get paywallStatusBuying => 'Opening the App Store…';

  @override
  String get paywallStatusPending =>
      'Waiting for approval. Nothing has been charged yet.';

  @override
  String get paywallStatusVerifying => 'Confirming your purchase…';

  @override
  String get paywallStatusRestoring => 'Looking for previous purchases…';

  @override
  String get paywallFailureStoreUnavailable =>
      'The App Store is not available on this device.';

  @override
  String get paywallFailureNotSignedIn =>
      'Sign in first: your subscription is tied to your Kite account.';

  @override
  String get paywallFailureStoreError =>
      'The App Store could not complete the purchase.';

  @override
  String get paywallFailureNetwork =>
      'No connection. Nothing is lost: we finish the purchase as soon as you are back online.';

  @override
  String get paywallFailureInvalidTransaction =>
      'We could not confirm this purchase with Apple.';

  @override
  String get paywallFailureUnknownProduct =>
      'We cannot confirm this subscription yet. It will be confirmed automatically.';

  @override
  String get paywallFailureAlreadyLinked =>
      'This subscription is already linked to another Kite account.';

  @override
  String get paywallFailureServer =>
      'We could not reach Kite. The purchase will be confirmed automatically.';

  @override
  String get paywallFailureNotActive =>
      'That subscription is no longer active.';

  @override
  String get paywallFailureNothingToRestore =>
      'No purchase to restore on this Apple ID.';

  @override
  String get paywallFailureUnknown => 'Something went wrong.';

  @override
  String get spotOffline => 'You need a connection for this spot.';

  @override
  String get spotNotFound => 'Spot not found.';

  @override
  String get spotLoadError => 'Could not load the spot.';

  @override
  String get spotWeatherError => 'Weather didn\'t load — pull to retry.';

  @override
  String get spotHomeCaption => 'HOME SPOT';

  @override
  String get spotCaption => 'SPOT';

  @override
  String get spotSavedCaption => '★ SAVED';

  @override
  String get spotForecastNowCaption => 'FORECAST NOW';

  @override
  String spotWindDetailCaption(int gust) {
    return 'GUST $gust';
  }

  @override
  String spotTideCaption(String value) {
    return '$value M TIDE';
  }

  @override
  String get spotForecastProvenance => 'Open-Meteo model · not a live station';

  @override
  String spotDayKtCaption(String day) {
    return '$day · KT';
  }

  @override
  String get spotGroupLoadError => 'Group didn\'t load.';

  @override
  String get spotJoinFailed => 'Couldn\'t join the group. Try again.';

  @override
  String get spotLeaveFailed => 'Couldn\'t leave the group. Try again.';

  @override
  String get spotJoinCaption => 'JOIN';

  @override
  String get spotLeaveCaption => 'LEAVE';

  @override
  String get spotTodayCaption => 'TODAY AT THIS SPOT';

  @override
  String get spotAllSessionsLink => 'ALL ›';

  @override
  String get a11yAllSessions => 'All sessions';

  @override
  String spotSessionMetaCaption(String sport, String foilTime) {
    return '$sport · $foilTime FOIL';
  }

  @override
  String get feedTitle => 'Feed';

  @override
  String get feedEmpty =>
      'The feed is empty — follow other riders or publish a session';

  @override
  String get feedOffline =>
      'You need a connection for the feed — tracking stays free offline.';

  @override
  String get feedLoadError => 'Could not load the feed.';

  @override
  String get feedRefreshError => 'Refresh failed. Try again.';

  @override
  String get feedLoadMoreError => 'Could not load more posts. Try again.';

  @override
  String get feedReactionError => 'Could not update the reaction. Try again.';

  @override
  String get feedNoHomeSpot => 'Set a home spot in Profile to filter by spot.';

  @override
  String get feedFilterAllCaption => 'ALL';

  @override
  String get feedFilterSpotCaption => 'SPOT';

  @override
  String get feedFilterFollowingCaption => 'FOLLOWING';

  @override
  String get feedLoadingMore => 'Loading…';

  @override
  String get feedLoadMore => 'Load more';

  @override
  String get feedGoToSessions => 'Go to sessions';

  @override
  String get feedLeaderboardsLink => 'LEADERBOARDS ›';

  @override
  String get a11yLeaderboards => 'Leaderboards';

  @override
  String get a11ySearchRiders => 'Search riders';

  @override
  String a11yOpenPost(String name) {
    return 'Open $name\'s post';
  }

  @override
  String a11yOpenProfileOf(String name) {
    return '$name — open profile';
  }

  @override
  String feedPostMetaCaption(String spot, String timeAgo) {
    return '$spot · $timeAgo';
  }

  @override
  String get metricMaxHeightUnitCaption => 'M MAX';

  @override
  String get metricKtTopCaption => 'KT TOP';

  @override
  String get metricPumpPerMinShortCaption => 'PUMP/MIN';

  @override
  String get feedSpotRecordCaption => 'M · SPOT RECORD';

  @override
  String feedSendItCaption(String glyph, int count) {
    return '$glyph $count';
  }

  @override
  String a11ySendIt(int count) {
    return 'Send it, $count';
  }

  @override
  String a11ySendItDone(int count) {
    return 'Send it, $count, already sent';
  }

  @override
  String feedCommentsCaption(int count) {
    return '◻ $count';
  }

  @override
  String a11yBusySuffix(String label) {
    return '$label, sending';
  }

  @override
  String get riderSearchTitle => 'Search riders';

  @override
  String get riderSearchHint => 'Name or @username';

  @override
  String get riderSearchOffline => 'You need a connection to search riders.';

  @override
  String get riderSearchEmptyPrompt => 'Search a rider by name or username.';

  @override
  String get riderSearchError => 'Search failed. Try again.';

  @override
  String get riderSearchNoResults => 'No rider found.';

  @override
  String riderUsernameHandle(String username) {
    return '@$username';
  }

  @override
  String get postOffline =>
      'You need a connection for this post — tracking stays free offline.';

  @override
  String get postLoadError => 'Could not load the post.';

  @override
  String get postNotFound => 'Post not found.';

  @override
  String get postCommentError => 'Could not send the comment. Try again.';

  @override
  String get postCommentsUnavailable => 'Comments unavailable.';

  @override
  String get postOlderCommentsError =>
      'Older comments didn\'t load. Try again.';

  @override
  String get postOlderCommentsCaption => 'OLDER COMMENTS';

  @override
  String get postSpotRecordCaption => 'SPOT RECORD · HEIGHT';

  @override
  String get postBestJumpCaption => 'BEST JUMP · HEIGHT';

  @override
  String postAirtimeCaption(String seconds) {
    return '$seconds S AIRTIME';
  }

  @override
  String get postOpenSession => 'Open the session';

  @override
  String get metricRidingCaption => 'RIDING';

  @override
  String postSentItCta(int count) {
    return '▲ sent it · $count';
  }

  @override
  String postSendItCta(int count) {
    return '△ send it · $count';
  }

  @override
  String a11ySentIt(int count) {
    return 'Sent it, $count';
  }

  @override
  String get postAuthorBadge => 'AUTHOR';

  @override
  String get postComposerHint => 'Add a comment…';

  @override
  String get leaderboardTitle => 'Leaderboards';

  @override
  String get leaderboardFootnote => 'Public sessions only · refreshed hourly';

  @override
  String get leaderboardOffline => 'You need a connection for the leaderboard.';

  @override
  String get leaderboardError => 'Leaderboard unavailable. Try again.';

  @override
  String get leaderboardEmpty => 'No published session for this period.';

  @override
  String get leaderboardNoRank =>
      'You\'re not in the leaderboard yet. Publish a public session to get in.';

  @override
  String get leaderboardSignedOut => 'Sign in to see where you rank.';

  @override
  String get leaderboardMySessions => 'My sessions';

  @override
  String get leaderboardScopeSheetTitle => 'LEADERBOARD OF';

  @override
  String get leaderboardScopeAllSpots => 'All spots';

  @override
  String get leaderboardScopeHomeSpot => 'My home spot';

  @override
  String get leaderboardScopeSearch => 'Search a spot…';

  @override
  String get leaderboardChangeScopeLink => 'CHANGE ›';

  @override
  String get a11yChangeLeaderboardScope => 'Change the leaderboard scope';

  @override
  String get leaderboardPeriodWeekCaption => 'WEEK';

  @override
  String get leaderboardPeriodMonthCaption => 'MONTH';

  @override
  String get leaderboardPeriodAllCaption => 'ALL';

  @override
  String leaderboardMetaCaption(String sport, String jumps) {
    return '$sport · $jumps';
  }

  @override
  String get profileFootnote => 'Sessions are stored on this device.';

  @override
  String profileVersionFootnote(String version, String note) {
    return '$version · $note';
  }

  @override
  String get sportBothCaption => 'WING + KITE';

  @override
  String get levelCaptionLearning => 'LEARNING';

  @override
  String get levelCaptionIntermediate => 'INTERMEDIATE';

  @override
  String get levelCaptionAdvanced => 'ADVANCED';

  @override
  String get visibilityPrivateShort => 'Only you';

  @override
  String get visibilityFollowersShort => 'The riders who follow you';

  @override
  String get visibilityPublicShort => 'Everyone, even without an account';

  @override
  String get unitsMetric => 'Metres · knots';

  @override
  String get unitsImperial => 'Feet · mph';

  @override
  String get unitsMetricCaption => 'METRES · KNOTS';

  @override
  String get unitsImperialCaption => 'FEET · MPH';

  @override
  String get profileNoHomeSpot => 'No home spot';

  @override
  String get profileHomeSpotError =>
      'Home spot didn\'t load — check your connection.';

  @override
  String get profileToleranceSheetTitle => 'Measurement & tolerance';

  @override
  String get profileSettingsCaption => 'SETTINGS';

  @override
  String get a11ySettings => 'Settings';

  @override
  String profileIdentityCaption(String sport, String level, String spot) {
    return '$sport · $level · $spot';
  }

  @override
  String get profileAccountLinked => 'Account linked';

  @override
  String get profileGuestCaption => 'GUEST';

  @override
  String get profileCommunityLinked => 'Community connected';

  @override
  String get profileSignInExplainer =>
      'Sign in to publish and follow other riders';

  @override
  String get profileSignOutFailed => 'Sign-out failed. Try again.';

  @override
  String get profileAccountSheetTitle => 'Account';

  @override
  String get profileSignOutExplainer =>
      'Recorded sessions and the ones queued for publishing stay on the phone: they will be published with the next account that signs in.';

  @override
  String get profileSignOut => 'Sign out';

  @override
  String get profileSigningOut => 'Signing out…';

  @override
  String get profileUnavailable => 'Profile unavailable';

  @override
  String get profilePickUsername => 'Pick a username';

  @override
  String profileFollowersCount(String count) {
    return '$count followers';
  }

  @override
  String profileFollowingCount(String count) {
    return '$count following';
  }

  @override
  String get a11yProfileLoading => 'Profile loading';

  @override
  String get profileEditTitle => 'Edit profile';

  @override
  String get profileEditLink => 'EDIT ›';

  @override
  String get errorAvatarUpload => 'Avatar upload failed. Try again.';

  @override
  String get profileRemoveAvatar => 'Remove photo';

  @override
  String get errorAvatarRemove => 'Avatar removal failed. Try again.';

  @override
  String get errorSaveFailed => 'Save failed. Try again.';

  @override
  String get a11yChangeAvatar => 'Change avatar';

  @override
  String get profileNameLabel => 'Name';

  @override
  String get profileUsernameLabel => 'Username';

  @override
  String get profileSaving => 'Saving…';

  @override
  String get profileSave => 'Save';

  @override
  String metricBestHeightUnitCaption(String unit) {
    return 'BEST HEIGHT $unit';
  }

  @override
  String get metricBestAirtimeCaption => 'BEST AIRTIME S';

  @override
  String get profileSettingsSport => 'Sport';

  @override
  String get profileSportSheetTitle => 'SPORT';

  @override
  String get profileSettingsLevel => 'Level';

  @override
  String get profileLevelSheetTitle => 'LEVEL';

  @override
  String get profileSettingsHomeSpot => 'Home spot';

  @override
  String get profileHomeSpotSubtitle =>
      'Pinned on Home, default scope for the leaderboard';

  @override
  String get profileHomeSpotNotSetCaption => 'NOT SET';

  @override
  String get profileSettingsPrivacy => 'Session privacy';

  @override
  String get profilePrivacySubtitle => 'Proposed when you publish a session';

  @override
  String get profilePrivacySheetTitle => 'SESSION PRIVACY';

  @override
  String get profileSettingsUnits => 'Units';

  @override
  String get profileUnitsSheetTitle => 'UNITS';

  @override
  String get profileSettingsTolerance => 'Measurement & tolerance';

  @override
  String get profileToleranceSubtitle => 'How we compute height and airtime';

  @override
  String get profileSettingsExport => 'Export my data';

  @override
  String get profileExportSubtitle =>
      'Every session as GPX + JSON, plus your profile';

  @override
  String get profileExportTrailingCaption => 'GPX · JSON';

  @override
  String get profileSettingsBlocked => 'Blocked users';

  @override
  String get profileSettingsGear => 'Gear / Quiver';

  @override
  String get profileExportFailed => 'Export failed. Try again.';

  @override
  String get profileExportingTitle => 'Exporting your data';

  @override
  String get profileExportingSubtitle =>
      'GPX + JSON per session, plus your profile';

  @override
  String profileTrailingWithChevron(String text) {
    return '$text ›';
  }

  @override
  String get profileSettingsWatch => 'Watch app';

  @override
  String get watchPairedCaption => 'PAIRED';

  @override
  String get watchNotPairedCaption => 'NOT PAIRED';

  @override
  String get watchAppNotInstalledCaption => 'APP NOT INSTALLED';

  @override
  String get watchHelpReady =>
      'Your Apple Watch is paired and the Kite watch app is installed. Sessions land here automatically after you stop a recording.';

  @override
  String get watchHelpNotPaired =>
      'No Apple Watch is paired with this iPhone. Pair one in the Watch app on your iPhone, then install Kite from its App Store tab.';

  @override
  String get watchHelpAppNotInstalled =>
      'The Kite watch app is not installed. Open the Watch app on your iPhone, scroll to Available Apps and install Kite.';

  @override
  String get watchHelpUnsupported =>
      'This device cannot pair with an Apple Watch. Recording requires an Apple Watch.';

  @override
  String get watchHelpUnknown =>
      'Watch status is not available yet. Reopen the app with your Apple Watch nearby.';

  @override
  String get subscriptionActiveCaption => 'ACTIVE';

  @override
  String get subscriptionNotActiveCaption => 'NOT ACTIVE';

  @override
  String a11ySubscription(String plan, String status) {
    return '$plan, $status';
  }

  @override
  String get followListFollowersTitle => 'Followers';

  @override
  String get followListFollowingTitle => 'Following';

  @override
  String get followListLoadError => 'Could not load the list.';

  @override
  String get followListEmpty => 'Nobody, for now.';

  @override
  String get followListLoadMore => 'Load more';

  @override
  String get followListLoadingMore => 'Loading…';

  @override
  String get followListLoadMoreError =>
      'Could not load more riders. Try again.';

  @override
  String get blockedUsersTitle => 'Blocked users';

  @override
  String get blockedUsersEmpty => 'No blocked user.';

  @override
  String get blockedUnblock => 'Unblock';

  @override
  String get blockedUnblockFailed => 'Unblock failed. Try again.';

  @override
  String get miniProfileUnavailable => 'Profile unavailable.';

  @override
  String get miniProfileBlockedNote => 'Not available';

  @override
  String get miniProfileUpdateFailed => 'Update failed. Try again.';

  @override
  String get miniProfileFollowersCaption => 'FOLLOWERS';

  @override
  String get miniProfileFollowingCaption => 'FOLLOWING';

  @override
  String get miniProfileBlockedCaption => 'BLOCKED USER';

  @override
  String get miniProfileFollowCaption => 'FOLLOW';

  @override
  String get miniProfileFollowingButtonCaption => 'FOLLOWING';

  @override
  String get reportReasonSpam => 'Spam';

  @override
  String get reportReasonAbuse => 'Abusive behaviour';

  @override
  String get reportReasonFakeData => 'Fake data';

  @override
  String get reportReasonOther => 'Other';

  @override
  String get reportFailed => 'Report failed. Try again.';

  @override
  String get blockFailed => 'Block failed. Try again.';

  @override
  String get reportSent => 'Report sent.';

  @override
  String get blockUserTitle => 'Block user';

  @override
  String get blockUserBody =>
      'You won\'t see their content any more. You can unblock them later from Profile → Blocked users.';

  @override
  String get commonBlock => 'Block';

  @override
  String get userBlocked => 'User blocked.';

  @override
  String get reportBlockActionsCaption => 'ACTIONS';

  @override
  String get reportUser => 'Report';

  @override
  String get reportReasonCaption => 'REPORT REASON';

  @override
  String get routeNotFound => 'Page not found.';

  @override
  String get routeGoHome => 'Home';

  @override
  String postCommentsCaption(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n COMMENTS',
      one: '1 COMMENT',
    );
    return '$_temp0';
  }

  @override
  String get toleranceNoteHeadline =>
      'MEASUREMENT NOTE — always on screen, never hidden:';

  @override
  String toleranceNoteBody(int gpsHz, int imuHz, int windowS) {
    return 'Watch GPS at about $gpsHz Hz + IMU at $imuHz Hz, aggregated into $windowS s windows. Heights, airtimes and speeds are estimates from these samples: tolerance is not published yet — it will be measured against reference sessions before it appears here.';
  }

  @override
  String toleranceNoteInline(int gpsHz, int imuHz) {
    return 'Watch GPS ~$gpsHz Hz + IMU $imuHz Hz. Tolerance not yet measured.';
  }

  @override
  String get jumpArcNoteDecorative =>
      'Stylised arc from measured height and airtime — not a sensor trace. Shaded band is decorative, not a measurement band — tolerance not yet measured.';

  @override
  String jumpArcNoteTolerance(String tolerance) {
    return 'Stylised arc from measured height and airtime — not a sensor trace. Shaded band = $tolerance m tolerance.';
  }

  @override
  String get coachPrivacyNote =>
      'Coach only reads your own session data and gear. It never sees other riders\' private sessions.';

  @override
  String a11yDeltaUp(String value) {
    return 'up by $value';
  }

  @override
  String a11yDeltaDown(String value) {
    return 'down by $value';
  }

  @override
  String weatherStaleMinutesCaption(int n) {
    return 'DATA FROM $n MIN AGO';
  }

  @override
  String weatherStaleHoursCaption(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'DATA FROM $n H AGO',
      one: 'DATA FROM 1 H AGO',
    );
    return '$_temp0';
  }

  @override
  String get a11yHourlyWindUnavailable => 'Hourly forecast unavailable.';

  @override
  String a11yHourlyWindHour(String hour, int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n knots',
      one: '1 knot',
    );
    return '$hour $_temp0';
  }

  @override
  String a11yHourlyWind(String hours) {
    return 'Hourly wind: $hours.';
  }

  @override
  String a11yHourlyWindWithBest(String hours, String from, String to) {
    return 'Hourly wind: $hours. Best window $from–$to.';
  }

  @override
  String a11yWindFrom(String dir) {
    return 'Wind from $dir.';
  }

  @override
  String a11yWindFromDegrees(String dir, int deg) {
    return 'Wind from $dir, $deg degrees.';
  }

  @override
  String get accountDeleteRow => 'Delete account';

  @override
  String get accountDeleteTitle => 'Delete account';

  @override
  String get accountDeleteBody =>
      'This removes your profile, published sessions, tracks, profile picture, comments and reactions from our servers, and revokes Sign in with Apple. It cannot be undone.';

  @override
  String get accountDeleteKeepsLocal =>
      'The sessions recorded on this iPhone stay on this iPhone.';

  @override
  String get accountDeleteConfirmWord => 'DELETE';

  @override
  String accountDeleteConfirmPrompt(String word) {
    return 'Type $word to confirm';
  }

  @override
  String get accountDeleteButton => 'Delete my account';

  @override
  String get accountDeleteBusy => 'Deleting…';

  @override
  String get accountDeleteDone => 'Account deleted.';

  @override
  String get accountDeleteDoneBody =>
      'Your account and everything published with it are gone from our servers. You can keep recording sessions without an account.';

  @override
  String get accountDeleteAppleNotRevoked =>
      'We could not revoke Sign in with Apple. Remove Kite yourself in Settings › your name › Sign in with Apple.';

  @override
  String get accountDeleteErrorOffline =>
      'You need a connection to delete your account. Nothing was deleted.';

  @override
  String get accountDeleteErrorSession =>
      'Your session has expired. Sign in again, then retry.';

  @override
  String get accountDeleteErrorRetry =>
      'Deletion failed. Nothing was deleted — please try again.';

  @override
  String get accountDeleteClose => 'Close';

  @override
  String get profileLegalRow => 'Privacy & terms';

  @override
  String get profileSupportRow => 'Help & support';

  @override
  String get profileSupportSubtitle =>
      'Write to us — we reply within 5 working days';

  @override
  String get syncStatusTitle => 'Sync';

  @override
  String get syncStatusSubtitle =>
      'Changes that have not reached the server yet';

  @override
  String syncStatusPendingCaption(int n) {
    return '$n OUTSTANDING';
  }

  @override
  String get syncStatusIntro =>
      'These operations have not reached the server yet. They stay queued and are retried on their own.';

  @override
  String get syncStatusEmpty => 'Nothing is left in the queue.';

  @override
  String get syncStatusSheetQueuedCaption => 'QUEUED';

  @override
  String get syncStatusSheetStoppedCaption => 'STOPPED PUBLICATIONS';

  @override
  String get syncStatusRetryNow => 'Retry now';

  @override
  String get syncStatusRetrying => 'Retrying…';

  @override
  String syncStatusConsequence(String consequence) {
    return 'Until it goes through: $consequence.';
  }

  @override
  String get syncStatusRetryAuthPaused =>
      'Could not retry: your session has expired. Sign in again and the queue restarts on its own.';

  @override
  String get syncStatusRetryBusy =>
      'A sync was already running. Nothing was retried — try again in a moment.';

  @override
  String get syncStatusRetryFailed => 'Retry could not run. Try again.';

  @override
  String get syncStatusNeverTried => 'Queued, no failed attempt.';

  @override
  String syncStatusFailedPublish(String date) {
    return 'Publishing failed — $date';
  }

  @override
  String get legalSheetTitle => 'Privacy & terms';

  @override
  String legalUpdated(String date) {
    return 'Last updated $date';
  }

  @override
  String get legalPrivacyLink => 'Privacy policy';

  @override
  String get legalTermsLink => 'Terms of service';

  @override
  String legalUnavailable(String email) {
    return 'The documents are not published in this build. Write to $email and we will send them to you.';
  }

  @override
  String legalOpenFailed(String url) {
    return 'Could not open $url';
  }

  @override
  String get supportSheetTitle => 'Help & support';

  @override
  String supportReplyPolicy(String email) {
    return 'Write to $email. We reply within 5 working days.';
  }

  @override
  String get supportDiagnosticsLabel => 'Sent with your message';

  @override
  String get supportEmailButton => 'Write to support';

  @override
  String get supportFaqLink => 'Common issues';

  @override
  String get supportMailSubject => 'Kite — support';

  @override
  String get loginConsentLabel =>
      'I am at least 16 and I accept the privacy policy and the terms.';

  @override
  String get loginConsentRequired => 'Tick the box to sign in.';

  @override
  String get loginSharePublicTitle => 'What other riders will see';

  @override
  String loginShareName(String name) {
    return 'Name: $name';
  }

  @override
  String loginShareHomeSpot(String spot) {
    return 'Home spot: $spot';
  }

  @override
  String get loginShareSportLevel => 'Sport and level';

  @override
  String get loginShareNotSet => 'not set';

  @override
  String get loginShareToggleLabel => 'Publish them on my profile';

  @override
  String get trendMetricHeightChip => 'HEIGHT';

  @override
  String get trendMetricAirtimeChip => 'AIRTIME';

  @override
  String get trendMetricSpeedChip => 'SPEED';

  @override
  String get trendMetricFoilChip => 'FOIL %';

  @override
  String get trendMetricPumpChip => 'PUMP';

  @override
  String get trendMetricGybeChip => 'GYBE';

  @override
  String get trendMetricHeightTitle => 'Max height';

  @override
  String get trendMetricAirtimeTitle => 'Max airtime';

  @override
  String get trendMetricSpeedTitle => 'Top speed';

  @override
  String get trendMetricFoilTitle => 'Foil time';

  @override
  String get trendMetricPumpTitle => 'Pumps per minute';

  @override
  String get trendMetricGybeTitle => 'Gybes landed';

  @override
  String trendChartCaption(String title, int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'last $n',
      one: 'last session',
    );
    return '$title · $_temp0';
  }

  @override
  String get trendNoDataForMetric => 'No data for this metric in this period';

  @override
  String trendLockedChip(String label) {
    return '$label ✦';
  }

  @override
  String trendLockedChipA11y(String label) {
    return '$label — Kite Pro';
  }

  @override
  String get trendProLabel => 'KITE PRO';

  @override
  String get trendUpsellTitle => 'Deep trends with Kite Pro';

  @override
  String get trendUpsellBody =>
      'Airtime, speed, foil, pump and gybes over time, your best at every spot and the story of your records.';

  @override
  String get trendSpotBreakdownTitle => 'Best by spot';

  @override
  String get trendPbTimelineTitle => 'Your PBs over time';

  @override
  String get trendPbTimelineCaption => 'ALL TIME, NOT JUST THIS PERIOD';

  @override
  String get spotIntelligenceWhenCaption => 'WHEN PEOPLE GO OUT HERE';

  @override
  String get spotIntelligenceBestWindowLabel => 'Busiest time slot';

  @override
  String get spotIntelligenceBestMonthLabel => 'Busiest month';

  @override
  String get spotIntelligenceRecordsCaption => 'SPOT RECORDS';

  @override
  String get spotIntelligenceRecordJumpLabel => 'Highest jump (m)';

  @override
  String get spotIntelligenceRecordSpeedLabel => 'Top speed (kt)';

  @override
  String get spotIntelligenceSuppressed =>
      'Too few public riders here for anonymous stats.';

  @override
  String spotIntelligenceSummary(int riders, int sessions, int last30) {
    String _temp0 = intl.Intl.pluralLogic(
      riders,
      locale: localeName,
      other: '$riders riders',
      one: '1 rider',
    );
    String _temp1 = intl.Intl.pluralLogic(
      sessions,
      locale: localeName,
      other: '$sessions public sessions',
      one: '1 public session',
    );
    String _temp2 = intl.Intl.pluralLogic(
      last30,
      locale: localeName,
      other: '$last30 in the last 30 days',
      one: '1 in the last 30 days',
    );
    return '$_temp0 · $_temp1 · $_temp2';
  }

  @override
  String get spotProLabel => 'KITE PRO';

  @override
  String get spotIntelligenceUpsellTitle => 'Spot intelligence with Kite Pro';

  @override
  String get spotIntelligenceUpsellBody =>
      'The hours and the month people actually go out here, and the spot\'s own records.';

  @override
  String get windAlertsTitle => 'Wind alerts';

  @override
  String get windAlertsSubtitle => 'When the wind picks up at your spots';

  @override
  String get windAlertsEmpty => 'No alerts yet. Create one from a spot page.';

  @override
  String windAlertRowCaption(int minKn, String dirs) {
    return 'FROM $minKn KT · $dirs';
  }

  @override
  String get windAlertAllDirections => 'ALL DIRECTIONS';

  @override
  String get windAlertDeleteCta => 'DELETE';

  @override
  String get windAlertDeleteError =>
      'The alert could not be deleted. Try again.';

  @override
  String get a11yDeleteWindAlert => 'Delete alert';

  @override
  String get windAlertRowLabel => 'Tell me when it\'s windy';

  @override
  String windAlertSheetTitle(String spot) {
    return 'Alert me at $spot';
  }

  @override
  String get windAlertSheetExplainer =>
      'One notification when the forecast gives at least two hours above your threshold, and at most one every 6 hours. Never between 10pm and 7am.';

  @override
  String get windAlertThresholdCaption => 'THRESHOLD';

  @override
  String get windAlertDirectionsCaption => 'DIRECTIONS (EMPTY = ALL)';

  @override
  String get windAlertActivateCta => 'Turn on';

  @override
  String get windAlertActivatingCta => 'Turning on…';

  @override
  String get windAlertDeactivateCta => 'Turn off';

  @override
  String get windAlertSaveError => 'The alert could not be saved. Try again.';

  @override
  String get windAlertDeactivateError =>
      'The alert could not be turned off. Try again.';

  @override
  String windAlertOnCaption(int minKn) {
    return 'FROM $minKn KT';
  }

  @override
  String get windAlertOffCaption => 'TURN ON';

  @override
  String get pushDenied =>
      'Notifications are turned off for Kite in iOS Settings.';

  @override
  String get pushUnsupported =>
      'Notifications are not available on this device.';

  @override
  String get a11yIncreaseThreshold => 'Increase threshold';

  @override
  String get a11yDecreaseThreshold => 'Decrease threshold';
}
