/// Lista follower / following di un rider (N53) — i due contatori del
/// profilo e della mini-sheet erano numeri senza destinazione: questa è la
/// schermata che aprono. Ogni riga apre la [showMiniProfileSheet].
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../data/community/profile_repository.dart';
import '../../../l10n/app_localizations.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/back_chevron.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mini_profile_sheet.dart';
import '../../shell/router.dart';
import '../feed/rider_search_screen.dart' show RiderRow;

final class FollowListScreen extends ConsumerWidget {
  const FollowListScreen({super.key, required this.userId, required this.followers});

  final String userId;

  /// `true` → chi segue [userId]; `false` → chi [userId] segue.
  final bool followers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final KiteColors colors = context.kiteColors;
    final FutureProviderFamily<List<Profile>, String> family =
        followers ? followersProvider : followingProvider;
    final AsyncValue<List<Profile>> list = ref.watch(family(userId));
    return Scaffold(
      backgroundColor: colors.bgInk,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(KiteSpacing.s5, KiteSpacing.s3, KiteSpacing.s5, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                BackChevron(
                  colors: colors,
                  onTap: () => context.canPop() ? context.pop() : context.go(KiteRoutes.profile),
                ),
                const SizedBox(width: 4),
                Text(
                  followers
                      ? l10n.followListFollowersTitle
                      : l10n.followListFollowingTitle,
                  style: KiteText.titleLg(color: colors.textPrimary),
                ),
              ]),
              const SizedBox(height: KiteSpacing.s5),
              Expanded(
                child: list.when(
                  loading: () => Center(child: CircularProgressIndicator(color: colors.signal)),
                  error: (Object e, StackTrace st) => Column(children: [
                    Text(l10n.followListLoadError, style: KiteText.note(color: colors.textTertiary)),
                    const SizedBox(height: KiteSpacing.s3),
                    KiteOutlineButton(
                      colors: colors,
                      label: l10n.commonRetry,
                      onPressed: () => ref.invalidate(family(userId)),
                    ),
                  ]),
                  data: (List<Profile> riders) => riders.isEmpty
                      ? Text(l10n.followListEmpty, style: KiteText.note(color: colors.textTertiary))
                      : ListView.separated(
                          itemCount: riders.length,
                          separatorBuilder: (_, _) => const SizedBox(height: KiteSpacing.s2),
                          itemBuilder: (BuildContext context, int i) => RiderRow(
                            colors: colors,
                            profile: riders[i],
                            onTap: () => showMiniProfileSheet(context, ref, userId: riders[i].id),
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
