import '../../data/community/feed_repository.dart';
import '../../data/community/leaderboard_providers.dart';
import '../../data/community/profile_repository.dart';
import '../../data/remote/auth_repository.dart';
import '../../data/sync/sync_api.dart';
import '../../domain/sport.dart';
import '../../l10n/app_localizations.dart';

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
}

extension SportL10n on Sport {
  /// `KITE`/`WING` from the ARB — never `name.toUpperCase()`: enum names
  /// are wire values (`Sport.fromName`), not copy.
  String label(AppLocalizations l10n) => switch (this) {
    Sport.kite => l10n.sportKite,
    Sport.wing => l10n.sportWing,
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
