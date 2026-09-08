/// Ricerca rider per nome o username (N53) — prima non esisteva alcun modo
/// di trovare qualcuno da seguire: il feed poteva solo mostrare chi già si
/// seguiva. Aperta dall'icona lente nell'header del Feed; ogni riga apre la
/// [showMiniProfileSheet], che è dove vive il bottone Follow.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../data/community/profile_repository.dart';
import '../../../l10n/app_localizations.dart';
import '../../foundation/icons.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/back_chevron.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mini_profile_sheet.dart';
import '../../shell/router.dart';

final class RiderSearchScreen extends ConsumerStatefulWidget {
  const RiderSearchScreen({super.key});

  @override
  ConsumerState<RiderSearchScreen> createState() => _RiderSearchScreenState();
}

class _RiderSearchScreenState extends ConsumerState<RiderSearchScreen> {
  final TextEditingController _controller = TextEditingController();
  Timer? _debounce;
  String _query = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  /// Stessa struttura debounced dello `SpotPickerSheet`: una query per
  /// pausa di digitazione, non una per tasto.
  void _onChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _query = v.trim());
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final KiteColors colors = context.kiteColors;
    final bool offline = ref.watch(profileRepositoryProvider) == null;
    final AsyncValue<List<Profile>> results = (_query.length < 2 || offline)
        ? const AsyncValue.data(<Profile>[])
        : ref.watch(profileSearchProvider(_query));
    final List<Profile> riders = results.valueOrNull ?? const [];
    final String status = offline
        ? l10n.riderSearchOffline
        : _query.length < 2
        ? l10n.riderSearchEmptyPrompt
        : results.hasError
        ? l10n.riderSearchError
        : (riders.isEmpty && !results.isLoading)
        ? l10n.riderSearchNoResults
        : '';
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
                  onTap: () => context.canPop() ? context.pop() : context.go(KiteRoutes.feed),
                ),
                const SizedBox(width: 4),
                Text(l10n.riderSearchTitle, style: KiteText.titleLg(color: colors.textPrimary)),
              ]),
              const SizedBox(height: KiteSpacing.s4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  // Campo di ricerca: confine di un controllo interattivo
                  // (WCAG 1.4.11, ≥3:1) → `hairlineStrong`, non `hairline`.
                  border: Border.all(color: colors.hairlineStrong),
                  borderRadius: BorderRadius.circular(KiteRadii.r2),
                ),
                child: Row(children: [
                  KiteIcon.search(color: colors.textTertiary, size: 18),
                  const SizedBox(width: KiteSpacing.s3),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('rider-search-field'),
                      controller: _controller,
                      autofocus: true,
                      onChanged: _onChanged,
                      style: TextStyle(fontFamily: 'Archivo', fontSize: 13.5, color: colors.textPrimary),
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        hintText: l10n.riderSearchHint,
                        hintStyle: TextStyle(
                          fontFamily: 'Archivo',
                          fontSize: 13.5,
                          color: colors.textTertiary,
                        ),
                      ),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: KiteSpacing.s4),
              if (status.isNotEmpty)
                Text(status, style: KiteText.note(color: colors.textTertiary))
              else
                Expanded(
                  child: ListView.separated(
                    itemCount: riders.length,
                    separatorBuilder: (_, _) => const SizedBox(height: KiteSpacing.s2),
                    itemBuilder: (BuildContext context, int i) => RiderRow(
                      colors: colors,
                      profile: riders[i],
                      onTap: () => showMiniProfileSheet(context, ref, userId: riders[i].id),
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

/// Riga rider condivisa con FollowListScreen: avatar iniziale, nome, @username.
class RiderRow extends StatelessWidget {
  const RiderRow({super.key, required this.colors, required this.profile, required this.onTap});

  final KiteColors colors;
  final Profile profile;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: profile.displayLabel,
      child: InkWell(
        key: ValueKey('rider-row-${profile.id}'),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            border: Border.all(color: colors.hairline),
            borderRadius: BorderRadius.circular(KiteRadii.r2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(profile.displayLabel, style: KiteText.body(color: colors.textPrimary)),
              if (profile.username != null)
                Text(
                  AppLocalizations.of(
                    context,
                  ).riderUsernameHandle(profile.username!),
                  style: KiteText.note(color: colors.textTertiary),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
