/// Lista follower / following di un rider (N53) — i due contatori del
/// profilo e della mini-sheet erano numeri senza destinazione: questa è la
/// schermata che aprono. Ogni riga apre la [showMiniProfileSheet].
///
/// La lista è paginata (E8.5b, fix round 1): il server consegna una pagina
/// alla volta e la schermata mostra "Carica altri" finché ne restano. Senza,
/// un rider con più follower della pagina vedeva la lista tagliata in
/// silenzio accanto a un contatore che li annunciava tutti — di nuovo un
/// numero che mente.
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

final class FollowListScreen extends ConsumerStatefulWidget {
  const FollowListScreen({super.key, required this.userId, required this.followers});

  final String userId;

  /// `true` → chi segue [userId]; `false` → chi [userId] segue.
  final bool followers;

  @override
  ConsumerState<FollowListScreen> createState() => _FollowListScreenState();
}

class _FollowListScreenState extends ConsumerState<FollowListScreen> {
  /// Vero mentre il tap su "Carica altri" è in volo: il bottone si disabilita
  /// e cambia etichetta, invece di restare cliccabile a vuoto.
  bool _loadingMore = false;

  FollowListArg get _arg =>
      FollowListArg(userId: widget.userId, followers: widget.followers);

  Future<void> _handleLoadMore() async {
    if (_loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      final Object? error = await ref.read(followListProvider(_arg).notifier).loadMore();
      if (error != null && mounted) {
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context).followListLoadMoreError,
                style: KiteText.note(color: context.kiteColors.textPrimary),
              ),
              backgroundColor: context.kiteColors.bgRaised,
            ),
          );
      }
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final KiteColors colors = context.kiteColors;
    final AsyncValue<FollowListState> list = ref.watch(followListProvider(_arg));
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
                  widget.followers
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
                      onPressed: () => ref.invalidate(followListProvider(_arg)),
                    ),
                  ]),
                  data: (FollowListState state) => state.riders.isEmpty && !state.hasMore
                      ? Text(l10n.followListEmpty, style: KiteText.note(color: colors.textTertiary))
                      : ListView.separated(
                          // +1 per il bottone "Carica altri", che vive dentro
                          // la lista: fuori resterebbe visibile anche quando
                          // non c'è altro da caricare.
                          itemCount: state.riders.length + (state.hasMore ? 1 : 0),
                          separatorBuilder: (_, _) => const SizedBox(height: KiteSpacing.s2),
                          itemBuilder: (BuildContext context, int i) {
                            if (i == state.riders.length) {
                              return Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: KiteOutlineButton(
                                  colors: colors,
                                  label: _loadingMore
                                      ? l10n.followListLoadingMore
                                      : l10n.followListLoadMore,
                                  onPressed: _loadingMore ? null : _handleLoadMore,
                                ),
                              );
                            }
                            return RiderRow(
                              colors: colors,
                              profile: state.riders[i],
                              onTap: () => showMiniProfileSheet(
                                context,
                                ref,
                                userId: state.riders[i].id,
                              ),
                            );
                          },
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
