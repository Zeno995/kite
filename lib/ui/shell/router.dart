/// App-wide route table — go_router. `routerProvider` is the one thing
/// `main.dart` needs; every route builder below is otherwise self-contained.
///
/// Onboarding gate: [preferencesProvider]'s `onboardingDone` flag decides
/// whether a fresh navigation lands on `/onboarding` or inside the shell.
/// `redirect` re-reads the provider (`ref.read`, not `watch`) on every
/// navigation event, so it always sees the current on-disk value without
/// needing the router itself to be rebuilt/invalidated when onboarding
/// finishes — the onboarding flow just calls `context.go('/home')` once
/// it's written the preference.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/kite_log.dart';
import '../../data/providers.dart';
import '../screens/alerts/wind_alerts_screen.dart';
import '../screens/coach/coach_chat_screen.dart';
import '../screens/coach/coach_screen.dart';
import '../screens/feed/feed_screen.dart';
import '../screens/feed/post_detail_screen.dart';
import '../screens/feed/rider_search_screen.dart';
import '../screens/gear/gear_screen.dart';
import '../screens/history/history_screen.dart';
import '../screens/home/home_screen.dart';
import '../screens/leaderboard/leaderboard_screen.dart';
import '../screens/onboarding/onboarding_flow.dart';
import '../screens/paywall/paywall_screen.dart';
import '../screens/profile/blocked_users_screen.dart';
import '../screens/profile/follow_list_screen.dart';
import '../screens/profile/profile_screen.dart';
import '../screens/session/jump_replay_screen.dart';
import '../screens/session/session_detail_screen.dart';
import '../screens/spot/spot_screen.dart';
import 'app_shell.dart';
import 'route_error_screen.dart';

/// Route paths as constants — screens navigate via these instead of
/// hand-typed strings, so a typo becomes a compile error, not a silent
/// dead link. Frozen alongside the provider API: the 11 screen-agents build
/// against these.
abstract final class KiteRoutes {
  static const String onboarding = '/onboarding';
  static const String home = '/home';
  static const String history = '/history';
  static const String feed = '/feed';
  static const String coach = '/coach';
  static const String coachChat = '/coach/chat';
  static const String profile = '/profile';

  /// Lista utenti bloccati, con sblocco (A56).
  static const String blockedUsers = '/profile/blocked';
  static const String leaderboard = '/leaderboard';
  static const String gear = '/gear';

  /// Elenco degli alert vento (E10.8): si arriva dalle impostazioni del
  /// profilo, si crea un alert dalla pagina di uno spot.
  static const String alerts = '/alerts';
  static const String paywall = '/paywall';

  /// `id` — session id (`Sessions.id`).
  static String sessionDetail(String id) => '/session/$id';

  /// `id` — session id, `jumpIndex` — index into that session's
  /// `SessionMetrics.jumps`.
  static String jumpReplay(String id, int jumpIndex) =>
      '/session/$id/replay/$jumpIndex';

  /// `id` — mock spot id (`data/mock/mock_data.dart`'s `SpotInfo.id`).
  static String spot(String id) => '/spot/$id';

  /// `id` — mock post id (`data/mock/mock_data.dart`'s `FeedPost.id`).
  static String post(String id) => '/post/$id';

  /// Ricerca rider per nome/username (N53).
  static const String riderSearch = '/riders/search';

  /// Lista follower/following di [userId] (N53).
  static String followList(String userId, {required bool followers}) =>
      '/riders/$userId/${followers ? 'followers' : 'following'}';
}

final routerProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: KiteRoutes.home,
    // A108: ogni path non mappato (deep link corrotto, typo) atterra qui
    // con una via d'uscita reale invece dell'error screen di go_router.
    errorBuilder: (BuildContext context, GoRouterState state) {
      // Mai un errore inghiottito: prima della pagina utente resta una
      // traccia strutturata (tag `router`, con l'URI che ha fallito e
      // l'eccezione di go_router). Il sink Sentry di E0.8 la inoltra, così
      // un deep link corrotto in produzione è diagnosticabile.
      KiteLog.e(
        'router',
        'rotta non risolta: ${state.uri}',
        error: state.error ?? 'nessun match per ${state.uri}',
      );
      return KiteRouteErrorScreen(onHome: () => context.go(KiteRoutes.home));
    },
    redirect: (BuildContext context, GoRouterState state) {
      final bool onboardingDone = ref.read(preferencesProvider).onboardingDone;
      final bool goingToOnboarding =
          state.matchedLocation == KiteRoutes.onboarding;
      if (!onboardingDone && !goingToOnboarding) return KiteRoutes.onboarding;
      if (onboardingDone && goingToOnboarding) return KiteRoutes.home;
      return null;
    },
    routes: [
      GoRoute(
        path: KiteRoutes.onboarding,
        builder: (context, state) => const OnboardingFlow(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            AppShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: KiteRoutes.home,
                builder: (context, state) => const HomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: KiteRoutes.history,
                builder: (context, state) => const HistoryScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: KiteRoutes.feed,
                builder: (context, state) => const FeedScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: KiteRoutes.coach,
                builder: (context, state) => const CoachScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: KiteRoutes.profile,
                builder: (context, state) => const ProfileScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/session/:id',
        builder: (context, state) =>
            SessionDetailScreen(sessionId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/session/:id/replay/:jumpIndex',
        builder: (context, state) => JumpReplayScreen(
          sessionId: state.pathParameters['id']!,
          // `-1` → JumpReplayScreen mostra già "Jump not found." per un
          // indice fuori range (nessun crash su parametro non numerico).
          jumpIndex: int.tryParse(state.pathParameters['jumpIndex'] ?? '') ?? -1,
        ),
      ),
      GoRoute(
        path: '/spot/:id',
        builder: (context, state) =>
            SpotScreen(spotId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/post/:id',
        builder: (context, state) =>
            PostDetailScreen(postId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: KiteRoutes.blockedUsers,
        builder: (context, state) => const BlockedUsersScreen(),
      ),
      // `/riders/search` PRIMA di `/riders/:id/:kind`: altrimenti `search`
      // finirebbe per essere letto come un id.
      GoRoute(
        path: KiteRoutes.riderSearch,
        builder: (context, state) => const RiderSearchScreen(),
      ),
      GoRoute(
        path: '/riders/:id/:kind',
        builder: (context, state) => FollowListScreen(
          userId: state.pathParameters['id']!,
          followers: state.pathParameters['kind'] == 'followers',
        ),
      ),
      GoRoute(
        path: KiteRoutes.leaderboard,
        builder: (context, state) => const LeaderboardScreen(),
      ),
      GoRoute(
        path: KiteRoutes.gear,
        builder: (context, state) => const GearScreen(),
      ),
      GoRoute(
        path: KiteRoutes.alerts,
        builder: (context, state) => const WindAlertsScreen(),
      ),
      // Not one of the tab branches — reached from the Coach screen's
      // "ASK THE COACH" CTA (ui-spec 8.1 → 8.2), so it's a pushed route
      // like the others rather than a 6th tab.
      GoRoute(
        path: KiteRoutes.coachChat,
        builder: (context, state) => const CoachChatScreen(),
      ),
      GoRoute(
        path: KiteRoutes.paywall,
        pageBuilder: (context, state) =>
            const MaterialPage(fullscreenDialog: true, child: PaywallScreen()),
      ),
    ],
  );
});
