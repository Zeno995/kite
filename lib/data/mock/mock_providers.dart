// MOCK fase 2/3 — dati finti, nessun backend
//
// Espone `mock_data.dart` come provider Riverpod — la stessa forma con cui
// le schermate consumano i dati REAL (`session_providers.dart`), così uno
// screen-agent non deve sapere se un dato è reale o mock, solo quale
// provider guardare. Tutti sincroni: nessuna latenza di rete da simulare,
// i dati sono const.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'mock_data.dart';

// ── 2.1 Home / 7.1 Spot — meteo ────────────────────────────────────────────

final windNowProvider = Provider<WindNow>((ref) => mockHomeWindNow);

final hourlyForecastProvider = Provider<List<HourlyForecast>>(
  (ref) => mockHourlyForecast,
);

/// Spot completo per id (`/spot/:id`) — `null` se l'id non è nella
/// directory mock. Onboarding 1.3 e Home secondary tiles leggono invece
/// [mockNearbySpots]/[homeSpotInfoProvider] direttamente: non hanno bisogno
/// di un lookup per id.
final spotInfoProvider = Provider.family<SpotInfo?, String>(
  (ref, id) => mockSpotsById[id],
);

/// Spot di casa (Home hero card, Spot 7.1 default) — sempre Lo Stagnone nel
/// campione mock.
final homeSpotInfoProvider = Provider<SpotInfo>((ref) => mockSpotLoStagnone);

final nearbySpotsProvider = Provider<List<SpotInfo>>((ref) => mockNearbySpots);

// ── 5.1/5.2 Feed ────────────────────────────────────────────────────────────

final feedPostsProvider = Provider<List<FeedPost>>((ref) => mockFeedPosts);

final feedPresenceProvider = Provider<({int riderCount, String spotName})>(
  (ref) => mockFeedPresence,
);

/// Un singolo post per id (`/post/:id`) — `null` se non esiste tra i post
/// mock.
final feedPostProvider = Provider.family<FeedPost?, String>((ref, id) {
  for (final post in mockFeedPosts) {
    if (post.id == id) return post;
  }
  return null;
});

/// Commenti di un post — la spec ha campioni solo per il post di Sofia
/// (5.2); qualunque altro id restituisce lista vuota invece di riusare gli
/// stessi commenti fuori contesto.
final postCommentsProvider = Provider.family<List<Comment>, String>(
  (ref, postId) => postId == mockFeedPostSofia.id ? mockPostComments : const [],
);

// ── 6.1 Leaderboard ─────────────────────────────────────────────────────────

final leaderboardEntriesProvider = Provider<List<LeaderboardEntry>>(
  (ref) => mockLeaderboardEntries,
);

final leaderboardFootnoteProvider = Provider<String>(
  (ref) => mockLeaderboardFootnote,
);

// ── 8.1/8.2 Coach ────────────────────────────────────────────────────────────

final coachInsightsProvider = Provider<List<CoachInsight>>(
  (ref) => mockCoachInsights,
);

final coachInsightsSessionCountProvider = Provider<int>(
  (ref) => mockCoachInsightsSessionCount,
);

final coachChatProvider = Provider<List<CoachMessage>>((ref) => mockCoachChat);

final coachChatSessionCountProvider = Provider<int>(
  (ref) => mockCoachChatSessionCount,
);

final coachSuggestedRepliesProvider = Provider<List<String>>(
  (ref) => mockCoachSuggestedReplies,
);

final coachPrivacyNoteProvider = Provider<String>(
  (ref) => mockCoachPrivacyNote,
);

// ── 10.1 Profile / 11.1 Paywall ─────────────────────────────────────────────

final subscriptionStatusProvider = Provider<SubscriptionStatus>(
  (ref) => mockSubscriptionStatus,
);

final paywallBenefitsProvider = Provider<List<PaywallBenefit>>(
  (ref) => mockPaywallBenefits,
);

final paywallPricingProvider = Provider<PaywallPricing>(
  (ref) => mockPaywallPricing,
);

final paywallFreeFeaturesProvider = Provider<List<String>>(
  (ref) => mockPaywallFreeFeatures,
);
