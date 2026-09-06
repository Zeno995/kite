/// Mini profile bottom sheet (T12) — opened from an avatar tap in the feed
/// (`feed_screen.dart`'s card header, `post_detail_screen.dart`'s header):
/// avatar, username, follower/following counts, a Follow/Following button,
/// and a "⋯" into [showReportOrBlockSheet] (report/block that profile).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/kite_log.dart';
import '../../../data/community/feed_providers.dart' show blockUserAndRefreshFeed, blockedUserIdsProvider;
import '../../../data/community/profile_repository.dart';
import '../../../data/remote/supabase_providers.dart';
import '../icons.dart';
import '../tokens.dart';
import '../typography.dart';
import 'kite_context.dart';
import 'login_sheet.dart';
import 'mono_label.dart';
import 'report_block_sheet.dart';

/// Opens the mini profile sheet for [userId]. No-op UI-wise if the profile
/// can't be resolved (offline/not found) — the sheet itself shows the
/// honest "not available" message rather than refusing to open.
Future<void> showMiniProfileSheet(BuildContext context, WidgetRef ref, {required String userId}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: context.kiteColors.bgRaised,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) => MiniProfileSheet(userId: userId),
  );
}

class MiniProfileSheet extends ConsumerWidget {
  const MiniProfileSheet({super.key, required this.userId});

  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final KiteColors colors = context.kiteColors;
    final AsyncValue<MiniProfileData?> async = ref.watch(miniProfileProvider(userId));

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(KiteSpacing.s5),
        child: async.when(
          loading: () => const SizedBox(
            height: 120,
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (Object error, StackTrace stack) => Text(
            'Profilo non disponibile.',
            style: KiteText.note(color: colors.textTertiary),
          ),
          data: (MiniProfileData? data) {
            if (data == null) {
              return Text(
                'Profilo non disponibile.',
                style: KiteText.note(color: colors.textTertiary),
              );
            }
            return _MiniProfileBody(colors: colors, userId: userId, data: data);
          },
        ),
      ),
    );
  }
}

class _MiniProfileBody extends ConsumerStatefulWidget {
  const _MiniProfileBody({required this.colors, required this.userId, required this.data});

  final KiteColors colors;
  final String userId;
  final MiniProfileData data;

  @override
  ConsumerState<_MiniProfileBody> createState() => _MiniProfileBodyState();
}

class _MiniProfileBodyState extends ConsumerState<_MiniProfileBody> {
  bool _toggling = false;

  void _toast(String text) {
    if (!mounted) return;
    final KiteColors colors = context.kiteColors;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(text, style: KiteText.note(color: colors.textPrimary)),
          backgroundColor: colors.bgRaised,
        ),
      );
  }

  Future<void> _handleFollowTap() async {
    if (_toggling) return;
    final bool signedIn = await ensureSignedIn(context, ref);
    if (!signedIn || !mounted) return;
    setState(() => _toggling = true);
    try {
      await toggleFollowAction(ref, widget.userId, currentlyFollowing: widget.data.isFollowing);
    } on ProfileBlockedException {
      // La RLS rifiuta il follow verso chi ho bloccato: è un no permanente,
      // non un "riprova" (N121).
      _toast('Hai bloccato questo rider: sbloccalo per seguirlo di nuovo.');
    } catch (e, st) {
      // Fix round 1, Important 3 — was silently swallowed before: the
      // button would just sit there un-updated with no explanation.
      KiteLog.w('follow', 'toggle follow fallito su ${widget.userId}', error: e, stackTrace: st);
      _toast('Aggiornamento non riuscito. Riprova.');
    } finally {
      if (mounted) setState(() => _toggling = false);
    }
  }

  Future<void> _handleMore() async {
    final String? me = ref.read(authUserProvider).valueOrNull?.id;
    if (me == widget.userId) return;
    await showReportOrBlockSheet(
      context,
      ref,
      targetKind: 'profile',
      targetId: widget.userId,
      targetUserId: widget.userId,
      // Fix round 1, Critical 1 — this was the most common block path
      // (avatar tap → mini profile → ⋯ → Blocca) and previously had *no*
      // refresh wired at all (`onBlocked` was left unset), so a block from
      // here never took visible effect until the app restarted. Every
      // block must go through this one centralized function — see its own
      // doc comment.
      onBlock: () => blockUserAndRefreshFeed(ref, widget.userId),
    );
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = widget.colors;
    final Profile profile = widget.data.profile;
    final String? me = ref.watch(authUserProvider).valueOrNull?.id;
    final bool isSelf = me == widget.userId;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _Avatar(colors: colors, avatarUrl: profile.avatarUrl),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    profile.displayLabel,
                    style: TextStyle(
                      fontFamily: 'Archivo',
                      fontWeight: FontWeight.w700,
                      fontSize: 17,
                      color: colors.textPrimary,
                    ),
                  ),
                  if (profile.username != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      '@${profile.username}',
                      style: TextStyle(
                        fontFamily: 'IBMPlexMono',
                        fontWeight: FontWeight.w400,
                        fontSize: 10.5,
                        color: colors.textTertiary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (!isSelf)
              Semantics(
                button: true,
                label: 'More',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _handleMore,
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: Center(child: KiteIcon.more(color: colors.textTertiary, size: 18)),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: KiteSpacing.s4),
        Row(
          children: [
            _CountCell(colors: colors, value: widget.data.counts.followers, label: 'Follower'),
            const SizedBox(width: 24),
            _CountCell(colors: colors, value: widget.data.counts.following, label: 'Following'),
          ],
        ),
        if (!isSelf) ...[
          const SizedBox(height: KiteSpacing.s4),
          // Un utente bloccato non è seguibile (la RLS lo rifiuta): il bottone
          // sparisce invece di offrire un'azione che non può riuscire (N121).
          if (ref.watch(blockedUserIdsProvider).valueOrNull?.contains(widget.userId) ?? false)
            SizedBox(
              width: double.infinity,
              height: 48,
              child: Center(
                child: MonoLabel('Utente bloccato', color: colors.textTertiary),
              ),
            )
          else
            SizedBox(
              width: double.infinity,
              height: 48,
              child: OutlinedButton(
                onPressed: _toggling ? null : _handleFollowTap,
                style: OutlinedButton.styleFrom(
                  side: BorderSide(
                    color: widget.data.isFollowing ? colors.hairlineStrong : colors.signal,
                  ),
                  foregroundColor: widget.data.isFollowing ? colors.textPrimary : colors.signal,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(KiteRadii.r1)),
                ),
                child: Text(
                  KiteText.uppercase(widget.data.isFollowing ? 'Following' : 'Follow'),
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontWeight: FontWeight.w600,
                    fontSize: 11,
                    letterSpacing: 0.14 * 11,
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.colors, required this.avatarUrl});

  final KiteColors colors;
  final String? avatarUrl;

  @override
  Widget build(BuildContext context) {
    final String? url = avatarUrl;
    return ClipOval(
      child: Container(
        width: 56,
        height: 56,
        color: colors.bgRaised,
        child: url == null
            ? null
            : Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stack) => const SizedBox.shrink(),
              ),
      ),
    );
  }
}

class _CountCell extends StatelessWidget {
  const _CountCell({required this.colors, required this.value, required this.label});

  final KiteColors colors;
  final int value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$value',
          style: TextStyle(
            fontFamily: 'IBMPlexMono',
            fontWeight: FontWeight.w600,
            fontSize: 16,
            color: colors.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        MonoLabel(label, color: colors.textTertiary),
      ],
    );
  }
}
