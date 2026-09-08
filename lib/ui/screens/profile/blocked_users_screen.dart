/// Lista utenti bloccati con sblocco (A56) — il dialogo di blocco
/// (`report_block_sheet.dart`) prometteva uno sblocco "dalle impostazioni"
/// che non esisteva; questa schermata è quel posto.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/kite_log.dart';
import '../../../data/community/feed_providers.dart' show unblockUserAndRefreshFeed;
import '../../../data/community/profile_repository.dart';
import '../../../l10n/app_localizations.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/back_chevron.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../shell/router.dart';

final class BlockedUsersScreen extends ConsumerStatefulWidget {
  const BlockedUsersScreen({super.key});

  @override
  ConsumerState<BlockedUsersScreen> createState() => _BlockedUsersScreenState();
}

class _BlockedUsersScreenState extends ConsumerState<BlockedUsersScreen> {
  final Set<String> _busy = {};

  Future<void> _unblock(String id) async {
    setState(() => _busy.add(id));
    try {
      await unblockUserAndRefreshFeed(ref, id);
    } catch (e, st) {
      KiteLog.w('block', 'sblocco di $id fallito', error: e, stackTrace: st);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
            AppLocalizations.of(context).blockedUnblockFailed,
            style: KiteText.note(color: context.kiteColors.textPrimary),
          ),
          backgroundColor: context.kiteColors.bgRaised,
        ));
      }
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final KiteColors colors = context.kiteColors;
    final AsyncValue<List<Profile>> blocked = ref.watch(blockedProfilesProvider);
    return Scaffold(
      backgroundColor: colors.bgInk,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(KiteSpacing.s5, KiteSpacing.s3, KiteSpacing.s5, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                BackChevron(colors: colors, onTap: () => context.canPop() ? context.pop() : context.go(KiteRoutes.profile)),
                const SizedBox(width: 4),
                Text(l10n.blockedUsersTitle, style: KiteText.titleLg(color: colors.textPrimary)),
              ]),
              const SizedBox(height: KiteSpacing.s5),
              Expanded(
                child: blocked.when(
                  loading: () => Center(child: CircularProgressIndicator(color: colors.signal)),
                  error: (Object e, StackTrace st) => Column(children: [
                    Text(l10n.followListLoadError, style: KiteText.note(color: colors.textTertiary)),
                    const SizedBox(height: KiteSpacing.s3),
                    KiteOutlineButton(colors: colors, label: l10n.commonRetry, onPressed: () => ref.invalidate(blockedProfilesProvider)),
                  ]),
                  data: (List<Profile> list) => list.isEmpty
                      ? Text(l10n.blockedUsersEmpty, style: KiteText.note(color: colors.textTertiary))
                      : ListView.separated(
                          itemCount: list.length,
                          separatorBuilder: (_, _) => const SizedBox(height: KiteSpacing.s2),
                          itemBuilder: (BuildContext context, int i) {
                            final Profile p = list[i];
                            return Container(
                              key: ValueKey('blocked-row-${p.id}'),
                              constraints: const BoxConstraints(minHeight: 48),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(border: Border.all(color: colors.hairline), borderRadius: BorderRadius.circular(KiteRadii.r2)),
                              child: Row(children: [
                                Expanded(child: Text(p.displayLabel, style: KiteText.body(color: colors.textPrimary))),
                                TextButton(
                                  key: ValueKey('blocked-unblock-${p.id}'),
                                  onPressed: _busy.contains(p.id) ? null : () => _unblock(p.id),
                                  child: Text(l10n.blockedUnblock, style: KiteText.body(color: colors.signal)),
                                ),
                              ]),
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
