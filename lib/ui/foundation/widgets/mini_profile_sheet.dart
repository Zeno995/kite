/// Mini profile bottom sheet (T12) — opened from an avatar tap in the feed
/// (`feed_screen.dart`'s card header, `post_detail_screen.dart`'s header):
/// avatar, username, follower/following counts, a Follow/Following button,
/// and a "⋯" into [showReportOrBlockSheet] (report/block that profile).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/kite_log.dart';
import '../../../data/community/feed_providers.dart' show blockUserAndRefreshFeed, blockedUserIdsProvider;
import '../../../data/community/profile_repository.dart';
import '../../../data/remote/supabase_providers.dart';
import '../../../l10n/app_localizations.dart';
import '../../shell/router.dart';
import '../icons.dart';
import '../tokens.dart';
import '../typography.dart';
import 'kite_avatar.dart';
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
            AppLocalizations.of(context).miniProfileUnavailable,
            style: KiteText.note(color: colors.textMuted),
          ),
          data: (MiniProfileData? data) {
            if (data == null) {
              return Text(
                AppLocalizations.of(context).miniProfileUnavailable,
                style: KiteText.note(color: colors.textMuted),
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
    final AppLocalizations l10n = AppLocalizations.of(context);
    if (_toggling) return;
    final bool signedIn = await ensureSignedIn(context, ref);
    if (!signedIn || !mounted) return;
    setState(() => _toggling = true);
    try {
      await toggleFollowAction(ref, widget.userId, currentlyFollowing: widget.data.isFollowing);
    } on ProfileBlockedException catch (e, st) {
      // A26: fra i due utenti c'è un blocco (in una direzione o nell'altra).
      // Riprovare non serve a nulla e il messaggio non deve rivelare chi ha
      // bloccato chi (N121).
      KiteLog.w('follow', 'follow rifiutata: blocco fra i due utenti', error: e, stackTrace: st);
      _toast(l10n.miniProfileBlockedNote);
    } catch (e, st) {
      // Fix round 1, Important 3 — was silently swallowed before: the
      // button would just sit there un-updated with no explanation.
      KiteLog.w('follow', 'toggle follow fallito su ${widget.userId}', error: e, stackTrace: st);
      _toast(l10n.miniProfileUpdateFailed);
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

  void _openFollowList(BuildContext context, {required bool followers}) {
    final GoRouter router = GoRouter.of(context);
    Navigator.of(context).pop();
    unawaited(router.push(KiteRoutes.followList(widget.userId, followers: followers)));
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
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
            KiteAvatar(colors: colors, avatarUrl: profile.avatarUrl, name: profile.displayLabel, size: 56),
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
                      l10n.riderUsernameHandle(profile.username!),
                      style: TextStyle(
                        fontFamily: 'IBMPlexMono',
                        fontWeight: FontWeight.w400,
                        fontSize: 10.5,
                        color: colors.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (!isSelf)
              Semantics(
                button: true,
                label: l10n.a11yMore,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _handleMore,
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: Center(child: KiteIcon.more(color: colors.textMuted, size: 18)),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: KiteSpacing.s4),
        Row(
          children: [
            // N53: i contatori aprono la lista corrispondente. La sheet si
            // chiude prima della push (resterebbe sopra la nuova rotta), e
            // il router va risolto adesso: dopo il pop questo context è
            // smontato.
            _CountCell(
              colors: colors,
              value: widget.data.counts.followers,
              label: l10n.miniProfileFollowersCaption,
              onTap: () => _openFollowList(context, followers: true),
            ),
            const SizedBox(width: 24),
            _CountCell(
              colors: colors,
              value: widget.data.counts.following,
              label: l10n.miniProfileFollowingCaption,
              onTap: () => _openFollowList(context, followers: false),
            ),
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
                child: MonoLabel(
                  l10n.miniProfileBlockedCaption,
                  color: colors.textMuted,
                  uppercase: false,
                ),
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
                  widget.data.isFollowing
                      ? l10n.miniProfileFollowingButtonCaption
                      : l10n.miniProfileFollowCaption,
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

class _CountCell extends StatelessWidget {
  const _CountCell({required this.colors, required this.value, required this.label, required this.onTap});

  final KiteColors colors;
  final int value;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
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
              MonoLabel(label, color: colors.textMuted, uppercase: false),
            ],
          ),
        ),
      ),
    );
  }
}
