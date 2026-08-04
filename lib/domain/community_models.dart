/// Community feed domain models (ui-spec §3 5.1/5.2) — promoted out of
/// `data/mock/mock_data.dart` (T10) so both the mock sample screens (e.g.
/// `SpotInfo.todaySessions`, which reuses [FeedPost]'s shape for its "TODAY
/// AT THIS SPOT" mini list) and the real Supabase-backed feed
/// (`data/community/feed_repository.dart`) share one definition instead of
/// two copies drifting apart. Field lists/types/required-ness are frozen
/// exactly as they were in the mock file — nothing about either class's
/// shape changed, only its location.
library;

import 'sport.dart';

/// A single feed post — one published session, shown either as a card in
/// the feed list (5.1) or expanded in post detail (5.2). A field a given
/// post doesn't have (e.g. a kite session has no [foilTimeS]) stays `null`
/// rather than a fabricated value (data-honesty rule, global-constraints.md)
/// — every screen already renders `null` as `—`.
class FeedPost {
  const FeedPost({
    required this.id,
    required this.authorName,
    required this.sport,
    required this.spotName,
    required this.timeAgoLabel,
    required this.isSpotRecord,
    required this.sendItCount,
    required this.commentCount,
    this.heightM,
    this.airtimeS,
    this.foilTimeS,
    this.topSpeedKt,
    this.pumpPerMin,
    this.jumpsCount,
    this.ridingTimeLabel,
    this.captionIt,
  });

  final String id;
  final String authorName;
  final Sport sport;
  final String spotName;
  final String timeAgoLabel;

  /// Selects the feed card's inline "hero jump card" variant (ui-spec §2
  /// "Feed card") instead of the 4-metric grid. Real posts (T10) never set
  /// this `true` — spot-record detection has no backend yet, so it would be
  /// a fabricated signal; only the mock sample data (Sofia's card) uses it.
  final bool isSpotRecord;

  final double? heightM;
  final double? airtimeS;
  final int? foilTimeS;
  final double? topSpeedKt;
  final int? pumpPerMin;
  final int? jumpsCount;
  final String? ridingTimeLabel;
  final String? captionIt;
  final int sendItCount;
  final int commentCount;

  /// `31:02` from [foilTimeS] — mm:ss, no screen re-implements this.
  String? get foilTimeLabel {
    final int? seconds = foilTimeS;
    if (seconds == null) return null;
    final int m = seconds ~/ 60;
    final int s = seconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}

/// A single comment under a post (5.2).
class Comment {
  const Comment({
    required this.id,
    required this.authorName,
    required this.isAuthor,
    required this.timeAgoLabel,
    required this.bodyText,
  });

  final String id;
  final String authorName;

  /// `AUTHOR` badge — the comment is from the post's own author.
  final bool isAuthor;
  final String timeAgoLabel;
  final String bodyText;
}
