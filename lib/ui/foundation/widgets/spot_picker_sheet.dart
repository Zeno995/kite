/// Sheet di ricerca spot — stessa ricerca debounced di
/// `onboarding/step3_home_spot.dart`, estratta perché ora la usano anche
/// Profilo (riga "Home spot") e Home (CTA "Set your home spot"), oltre alla
/// Leaderboard.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/community/spot_repository.dart';
import '../../../domain/community_models.dart';
import '../../../l10n/app_localizations.dart';
import '../icons.dart';
import '../l10n_ext.dart';
import '../tokens.dart';
import '../typography.dart';
import 'kite_buttons.dart';
import 'kite_context.dart';
import 'mono_label.dart';
import 'spot_search_status.dart';

/// Ritorna lo spot scelto o `null` (chiusa senza scelta / offline).
///
/// [ref] non serve al corpo — [SpotPickerSheet] è un `ConsumerStatefulWidget`
/// e legge i provider dal proprio. Resta nella firma perché è quella che i
/// chiamanti dell'epic (Profilo, Home, Leaderboard) condividono e perché
/// rende esplicito al call site che questa sheet richiede uno `ProviderScope`
/// nell'albero da cui viene aperta.
Future<SpotInfo?> showSpotPickerSheet(BuildContext context, WidgetRef ref) {
  return showModalBottomSheet<SpotInfo>(
    context: context,
    backgroundColor: context.kiteColors.bgRaised,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) => const SpotPickerSheet(),
  );
}

class SpotPickerSheet extends ConsumerStatefulWidget {
  const SpotPickerSheet({super.key});

  @override
  ConsumerState<SpotPickerSheet> createState() => _SpotPickerSheetState();
}

class _SpotPickerSheetState extends ConsumerState<SpotPickerSheet> {
  final TextEditingController _controller = TextEditingController();
  Timer? _debounce;
  String _query = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(kSpotSearchDebounce, () {
      if (mounted) setState(() => _query = value.trim());
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final KiteColors colors = context.kiteColors;
    final bool offline = ref.watch(spotRepositoryProvider) == null;
    final AsyncValue<List<SpotInfo>> results = (_query.isEmpty || offline)
        ? const AsyncValue.data(<SpotInfo>[])
        : ref.watch(spotSearchProvider(_query));
    final List<SpotInfo> spots = results.valueOrNull ?? const [];
    // Scala di stato condivisa con l'onboarding: include il ramo d'errore,
    // che questa sheet — nata come copia — aveva perso, così una query mai
    // arrivata al server diceva "Nessuno spot trovato." (audit 9).
    final SpotSearchStatus status = spotSearchStatus(
      offline: offline,
      query: _query,
      results: results,
    );
    final String statusMessage = l10n.spotSearchMessage(status);
    final bool failed = status == SpotSearchStatus.error;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          KiteSpacing.s5,
          KiteSpacing.s5,
          KiteSpacing.s5,
          KiteSpacing.s5 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.spotPickerTitle,
              style: KiteText.titleSm(color: colors.textPrimary),
            ),
            const SizedBox(height: KiteSpacing.s4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                // Campo di ricerca: confine di controllo (WCAG 1.4.11, ≥3:1).
                border: Border.all(color: colors.hairlineStrong),
                borderRadius: BorderRadius.circular(KiteRadii.r2),
              ),
              child: Row(
                children: [
                  KiteIcon.search(color: colors.textMuted, size: 18),
                  const SizedBox(width: KiteSpacing.s3),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      autofocus: true,
                      onChanged: _onChanged,
                      style: TextStyle(
                        fontFamily: 'Archivo',
                        fontSize: 13.5,
                        color: colors.textPrimary,
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        hintText: l10n.spotSearchHint,
                        hintStyle: TextStyle(
                          fontFamily: 'Archivo',
                          fontSize: 13.5,
                          color: colors.textMuted,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: KiteSpacing.s4),
            if (statusMessage.isNotEmpty) ...[
              Text(statusMessage, style: KiteText.note(color: colors.textMuted)),
              // Un errore non lascia l'utente in un vicolo cieco: la family è
              // keyed sulla query, quindi invalidare quella istanza rifà solo
              // la richiesta fallita, senza toccare il testo digitato.
              if (failed) ...[
                const SizedBox(height: KiteSpacing.s3),
                KiteOutlineButton(
                  key: const ValueKey('spot-picker-retry'),
                  colors: colors,
                  label: l10n.commonRetry,
                  onPressed: () => ref.invalidate(spotSearchProvider(_query)),
                ),
              ],
            ] else ...[
              MonoLabel(
                l10n.spotSearchResultsCaption,
                color: colors.textMuted,
                uppercase: false,
              ),
              const SizedBox(height: KiteSpacing.s2),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final SpotInfo spot in spots)
                      Semantics(
                        button: true,
                        label: spot.name,
                        child: InkWell(
                          onTap: () => Navigator.of(context).pop(spot),
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 48),
                            alignment: Alignment.centerLeft,
                            child: Row(
                              children: [
                                KiteIcon.spot(
                                  color: colors.textMuted,
                                  size: 18,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        spot.name,
                                        style: KiteText.body(
                                          color: colors.textPrimary,
                                        ),
                                      ),
                                      Text(
                                        spot.cityRegion.toUpperCase(),
                                        style: KiteText.note(
                                          color: colors.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
