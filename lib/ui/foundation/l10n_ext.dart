import '../../data/community/feed_repository.dart';
import '../../data/community/leaderboard_providers.dart';
import '../../data/community/profile_repository.dart';
import '../../data/remote/auth_repository.dart';
import '../../data/sync/sync_api.dart';
import '../../data/trends_providers.dart';
import '../../domain/community_models.dart';
import '../../domain/sport.dart';
import '../../l10n/app_localizations.dart';
import 'widgets/spot_search_status.dart';

/// Formatting/mapping helpers that need localized copy but no widget
/// context beyond [AppLocalizations] (E7.3). Screens call
/// `AppLocalizations.of(context).timeAgo(...)`.
extension KiteL10n on AppLocalizations {
  /// `NOW` / `45M AGO` / `2H AGO` / `3D AGO` / `2W AGO` — feed cards and
  /// comments; recomputed at every build from the model's timestamp.
  String timeAgo(DateTime from, DateTime now) {
    final Duration diff = now.difference(from);
    if (diff.inMinutes < 1) return timeAgoNow;
    if (diff.inMinutes < 60) return timeAgoMinutes(diff.inMinutes);
    if (diff.inHours < 24) return timeAgoHours(diff.inHours);
    if (diff.inDays < 7) return timeAgoDays(diff.inDays);
    return timeAgoWeeks(diff.inDays ~/ 7);
  }

  /// `TODAY` / `YESTERDAY` / `4 DAYS AGO` — Home last-session badge.
  String relativeDay(DateTime day, DateTime now) {
    final DateTime a = DateTime(day.year, day.month, day.day);
    final DateTime b = DateTime(now.year, now.month, now.day);
    final int days = b.difference(a).inDays;
    if (days <= 0) return relativeDayToday;
    if (days == 1) return relativeDayYesterday;
    return relativeDayDaysAgo(days);
  }

  /// `2H04` — locale-independent mono token (ui-spec §1.3), kept here so
  /// every screen shares one implementation.
  String duration(int seconds) {
    final int h = seconds ~/ 3600;
    final int m = (seconds % 3600) ~/ 60;
    return '${h}H${m.toString().padLeft(2, '0')}';
  }

  /// Level id (`KitePreferences.level`, wire value) → natural-case label.
  /// Uno `switch`, mai una mappa const di stringhe: le label sono copy e
  /// stanno nell'ARB, gli id sono contratto (E7.5).
  String levelLabel(String id) => switch (id) {
    'learning' => onboardingLevelLearning,
    'intermediate' => onboardingLevelIntermediate,
    'advanced' => onboardingLevelAdvanced,
    _ => id,
  };

  /// La riga di spiegazione sotto la label di livello (onboarding 1.2).
  String levelDescription(String id) => switch (id) {
    'learning' => onboardingLevelLearningCaption,
    'intermediate' => onboardingLevelIntermediateCaption,
    'advanced' => onboardingLevelAdvancedCaption,
    _ => '',
  };

  /// Messaggio da mostrare al posto della lista dei risultati, `''` quando
  /// la lista va mostrata.
  String spotSearchMessage(SpotSearchStatus status) => switch (status) {
    SpotSearchStatus.offline => spotSearchOffline,
    SpotSearchStatus.emptyPrompt => spotSearchEmptyPrompt,
    SpotSearchStatus.searching => spotSearchSearching,
    SpotSearchStatus.error => spotSearchError,
    SpotSearchStatus.noResults => spotSearchNoResults,
    SpotSearchStatus.ready => '',
  };

  /// Gear kind (`GearItems.kind`, wire value) → chip caption. Un `kind`
  /// vuoto — possibile solo su una riga locale malformata, la colonna Drift
  /// non ha CHECK — resta `'—'`, e un kind sconosciuto si mostra com'è.
  String gearKindCaption(String kind) => switch (kind) {
    'wing' => gearKindWingCaption,
    'kite' => gearKindKiteCaption,
    'board' => gearKindBoardCaption,
    'foil' => gearKindFoilCaption,
    '' => '—',
    _ => kind.toUpperCase(),
  };

  /// Caption della card in evidenza del quiver. Quattro chiavi e non un
  /// placeholder: in italiano il genere cambia con il tipo di attrezzo
  /// («TAVOLA PIÙ USATA», «FOIL PIÙ USATO»).
  String gearMostUsedCaption(String kind) => switch (kind) {
    'wing' => gearMostUsedWingCaption,
    'kite' => gearMostUsedKiteCaption,
    'board' => gearMostUsedBoardCaption,
    'foil' => gearMostUsedFoilCaption,
    _ => gearMostUsedOtherCaption(gearKindCaption(kind)),
  };

  /// Caption (mono maiuscolo) del livello, per il trailing della riga
  /// Impostazioni → Livello.
  String levelCaption(String id) => switch (id) {
    'learning' => levelCaptionLearning,
    'intermediate' => levelCaptionIntermediate,
    'advanced' => levelCaptionAdvanced,
    _ => id.toUpperCase(),
  };

  /// Caption dello sport scelto in onboarding (`KitePreferences.sport`:
  /// `'kite'`/`'wing'`/`'both'`, wire values).
  String sportPrefCaption(String? sport) => switch (sport) {
    'both' => sportBothCaption,
    'kite' => sportKite,
    _ => sportWing,
  };

  /// Etichetta naturale della privacy di default (foglio di scelta).
  String visibilityLabel(String value) => switch (value) {
    'private' => visibilityPrivate,
    'followers' => visibilityFollowers,
    'public' => visibilityPublic,
    _ => value,
  };

  /// Caption (mono maiuscolo) della stessa privacy, per il trailing.
  String visibilityCaption(String value) => switch (value) {
    'private' => visibilityPrivateCaption,
    'followers' => visibilityFollowersCaption,
    'public' => visibilityPublicCaption,
    _ => value.toUpperCase(),
  };

  /// Riga sotto ogni opzione del foglio privacy: chi vede cosa.
  String visibilityShort(String value) => switch (value) {
    'private' => visibilityPrivateShort,
    'followers' => visibilityFollowersShort,
    'public' => visibilityPublicShort,
    _ => '',
  };

  /// `KitePreferences.units` — `'metric'` (default) o `'imperial'`.
  String unitsLabel(String units) =>
      units == 'imperial' ? unitsImperial : unitsMetric;

  String unitsCaption(String units) =>
      units == 'imperial' ? unitsImperialCaption : unitsMetricCaption;

  String feedError(FeedErrorCode code) => switch (code) {
    FeedErrorCode.commentLength => errorCommentLength,
    FeedErrorCode.moderated => errorCommentModerated,
  };

  String profileError(ProfileErrorCode code) => switch (code) {
    ProfileErrorCode.usernameFormat => errorUsernameFormat,
    ProfileErrorCode.usernameTaken => errorUsernameTaken,
    ProfileErrorCode.usernameRejected => errorUsernameRejected,
    ProfileErrorCode.displayNameLength => errorDisplayNameLength,
    ProfileErrorCode.invalidImage => errorInvalidImage,
    ProfileErrorCode.imageTooLarge => errorImageTooLarge,
    ProfileErrorCode.invalidReport => errorInvalidReport,
  };

  String authError(AuthErrorCode code) => switch (code) {
    AuthErrorCode.noIdentityToken => errorNoIdentityToken,
  };

  String syncError(SyncErrorCode code) => switch (code) {
    SyncErrorCode.notAuthenticated => errorNotAuthenticated,
    SyncErrorCode.unauthorized => errorUnauthorized,
  };

  /// Riassunto parlato della striscia oraria (N272) — la previsione è una
  /// feature Must e a VoiceOver arrivava solo come barre mute. Elenca ogni
  /// ora e chiude con la finestra migliore quando esiste; con zero ore lo
  /// dichiara invece di inventare un intervallo (data honesty).
  ///
  /// Fix round 1 (A47): stava in `domain/weather_utils.dart` con la frase
  /// italiana hardcoded, pronunciata in italiano anche con l'app in
  /// inglese. Vive qui come le altre label parlate — la sua unica ragione
  /// d'essere è produrre copy.
  String hourlyWindSummary(List<HourlyForecast> hours) {
    if (hours.isEmpty) return a11yHourlyWindUnavailable;
    final String body = [
      for (final HourlyForecast h in hours)
        a11yHourlyWindHour(h.hourLabel, h.windKt),
    ].join(', ');
    final List<HourlyForecast> best = [
      for (final HourlyForecast h in hours)
        if (h.isBestWindow) h,
    ];
    if (best.isEmpty) return a11yHourlyWind(body);
    return a11yHourlyWindWithBest(
      body,
      best.first.hourLabel,
      best.last.hourLabel,
    );
  }

  /// Caption di un forecast servito dalla cache del server perché Open-Meteo
  /// non rispondeva (A79): dire da quanto è vecchio è l'unica presentazione
  /// onesta di un dato stantio (regola "data honesty"). Sotto l'ora si contano
  /// i minuti, poi si passa alle ore intere — mai un'età più precisa di
  /// quanto serva a decidere se fidarsi.
  String staleWeatherCaption(int minutes) => minutes < 60
      ? weatherStaleMinutesCaption(minutes)
      : weatherStaleHoursCaption(minutes ~/ 60);

  /// Riassunto parlato della rosa dei venti (N272). I gradi compaiono solo
  /// se la sorgente li ha ([WindNow.dirDeg] è `null` su Home).
  String windRoseSummary({required String dirLabel, int? dirDeg}) =>
      dirDeg == null
      ? a11yWindFrom(dirLabel)
      : a11yWindFromDegrees(dirLabel, dirDeg);
}

extension SportL10n on Sport {
  /// `KITE`/`WING` from the ARB — never `name.toUpperCase()`: enum names
  /// are wire values (`Sport.fromName`), not copy.
  String label(AppLocalizations l10n) => switch (this) {
    Sport.kite => l10n.sportKite,
    Sport.wing => l10n.sportWing,
  };
}

extension LeaderboardPeriodL10n on LeaderboardPeriod {
  /// Caption del segmento periodo. Come [LeaderboardMetricL10n.label]:
  /// `wire` è il contratto col server, la label è copy.
  String label(AppLocalizations l10n) => switch (this) {
    LeaderboardPeriod.week => l10n.leaderboardPeriodWeekCaption,
    LeaderboardPeriod.month => l10n.leaderboardPeriodMonthCaption,
    LeaderboardPeriod.all => l10n.leaderboardPeriodAllCaption,
  };
}

extension LeaderboardMetricL10n on LeaderboardMetric {
  /// Chip label of the leaderboard metric row. Lives here and not on the
  /// enum for the same reason as [SportL10n.label]: `wire` is the server
  /// contract, the label is copy.
  String label(AppLocalizations l10n) => switch (this) {
    LeaderboardMetric.height => l10n.metricHeight,
    LeaderboardMetric.airtime => l10n.metricAirtime,
    LeaderboardMetric.speed => l10n.metricSpeed,
    LeaderboardMetric.distance => l10n.metricDistance,
    LeaderboardMetric.foilTime => l10n.metricFoilTime,
  };
}

extension TrendMetricL10n on TrendMetric {
  /// Etichetta della chip metrica in History (E10.5), già maiuscola. Vive
  /// qui e non su `TrendMetricX` (`data/trends_providers.dart`) per la
  /// stessa ragione di [SportL10n.label]: l'enum è contratto, la label è
  /// copy e sta nell'ARB.
  String chipLabel(AppLocalizations l10n) => switch (this) {
    TrendMetric.maxHeight => l10n.trendMetricHeightChip,
    TrendMetric.airtime => l10n.trendMetricAirtimeChip,
    TrendMetric.topSpeed => l10n.trendMetricSpeedChip,
    TrendMetric.foilPct => l10n.trendMetricFoilChip,
    TrendMetric.pumpPerMin => l10n.trendMetricPumpChip,
    TrendMetric.gybeSuccess => l10n.trendMetricGybeChip,
  };

  /// Titolo della card grafico, in caso naturale.
  String title(AppLocalizations l10n) => switch (this) {
    TrendMetric.maxHeight => l10n.trendMetricHeightTitle,
    TrendMetric.airtime => l10n.trendMetricAirtimeTitle,
    TrendMetric.topSpeed => l10n.trendMetricSpeedTitle,
    TrendMetric.foilPct => l10n.trendMetricFoilTitle,
    TrendMetric.pumpPerMin => l10n.trendMetricPumpTitle,
    TrendMetric.gybeSuccess => l10n.trendMetricGybeTitle,
  };
}
