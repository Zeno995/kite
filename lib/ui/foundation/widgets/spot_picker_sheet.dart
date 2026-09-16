/// Sheet di ricerca spot — la usano Profilo (riga "Home spot"), Home (CTA
/// "Set your home spot") e Leaderboard.
///
/// Qui vive anche [SpotSearchField], il campo di ricerca condiviso con
/// l'onboarding step 3 (`onboarding/step3_home_spot.dart`): la sheet è nata
/// copiando quel campo e la copia è divergita subito (E4.17). Con la scala
/// di stato in `spot_search_status.dart`, di duplicato non resta che la riga
/// risultato, che sulle due superfici è deliberatamente diversa — card
/// selezionabile nell'onboarding, riga da 48 pt che chiude la sheet qui.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/community/spot_repository.dart';
import '../../../domain/community_models.dart';
import '../../../l10n/app_localizations.dart';
import '../../screens/spot/propose_spot_sheet.dart';
import '../icons.dart';
import '../l10n_ext.dart';
import '../tokens.dart';
import '../typography.dart';
import 'kite_buttons.dart';
import 'kite_context.dart';
import 'login_sheet.dart';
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
  /// Il campo (e con lui il debounce) è [SpotSearchField]: qui resta solo la
  /// query già ripulita, che è l'unica cosa di cui la sheet ha bisogno.
  String _query = '';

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
            // Campo di ricerca: confine di controllo a `hairlineStrong`
            // (WCAG 1.4.11, ≥3:1) — il default di [SpotSearchField].
            SpotSearchField(
              colors: colors,
              autofocus: true,
              onQueryChanged: (String query) => setState(() => _query = query),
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
              // Proporre si offre SOLO su "nessun risultato": su un errore di
              // rete la lista è vuota per un motivo che non ha nulla a che
              // vedere con l'esistenza dello spot, e invitare a proporre
              // produrrebbe duplicati a raffica (audit 9).
              if (status == SpotSearchStatus.noResults) ...[
                const SizedBox(height: KiteSpacing.s3),
                KiteOutlineButton(
                  key: const ValueKey('spot-picker-propose'),
                  colors: colors,
                  label: l10n.spotProposeCta(_query),
                  onPressed: () async {
                    // L'insert diretto pretende `auth.uid()` (WITH CHECK
                    // della policy `spots_propose`): da guest lo stesso
                    // gate di ogni altra mutazione community del repo.
                    if (!await ensureSignedIn(context, ref) || !context.mounted) return;
                    final SpotInfo? created =
                        await showProposeSpotSheet(context, ref, initialName: _query);
                    if (created != null && context.mounted) {
                      Navigator.of(context).pop(created);
                    }
                  },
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
                                      // N274: dentro una sheet bgRaised il
                                      // tier è textMuted, mai textTertiary —
                                      // qui sotto contrasto (tokens_test.dart).
                                      if (spot.isPending)
                                        Text(
                                          l10n.spotProposePendingBadge,
                                          style: KiteText.note(color: colors.textMuted),
                                        ),
                                      // Spec §7.4: il motivo del rifiuto va
                                      // mostrato, altrimenti l'utente
                                      // ripropone lo stesso spot.
                                      if (spot.isRejected)
                                        Text(
                                          l10n.spotProposeRejectedBadge(
                                            spot.rejectedReason ?? '—',
                                          ),
                                          style: KiteText.note(color: colors.textMuted),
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

/// Campo di ricerca spot — uno solo in tutta l'app: lo montano questa sheet
/// (Profilo, Home, Leaderboard) e l'onboarding step 3, che fino a E4.17 ne
/// teneva una copia privata (`_SearchField`) con il proprio `Timer`. Il
/// debounce vive qui insieme al campo: chi lo monta riceve la query già
/// ripulita, mai una battuta, e nessuno può più sbagliarne la pausa da una
/// parte sola.
class SpotSearchField extends StatefulWidget {
  const SpotSearchField({
    super.key,
    required this.colors,
    required this.onQueryChanged,
    this.onTyping,
    this.autofocus = false,
    this.borderColor,
    this.placeholderColor,
  });

  final KiteColors colors;

  /// La query trimmata, emessa una volta per pausa di [kSpotSearchDebounce].
  final ValueChanged<String> onQueryChanged;

  /// Ogni battuta, *prima* del debounce: l'onboarding ci fa decadere la
  /// selezione corrente (A69) nell'istante in cui la query cambia, senza
  /// aspettare i nuovi risultati.
  final VoidCallback? onTyping;

  final bool autofocus;

  /// Confine del campo. Default [KiteColors.hairlineStrong]: è un controllo
  /// interattivo (WCAG 1.4.11, ≥3:1). L'onboarding passa
  /// [KiteColors.hairline] — la tinta che aveva prima — perché E4.17 è un
  /// refactor e non deve cambiare a vista lo step.
  final Color? borderColor;

  /// Icona e placeholder. Default [KiteColors.textMuted]; l'onboarding passa
  /// [KiteColors.textTertiary], stesso motivo.
  final Color? placeholderColor;

  @override
  State<SpotSearchField> createState() => _SpotSearchFieldState();
}

class _SpotSearchFieldState extends State<SpotSearchField> {
  final TextEditingController _controller = TextEditingController();
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    widget.onTyping?.call();
    _debounce?.cancel();
    _debounce = Timer(kSpotSearchDebounce, () {
      if (mounted) widget.onQueryChanged(value.trim());
    });
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = widget.colors;
    final Color placeholder = widget.placeholderColor ?? colors.textMuted;
    const TextStyle fieldText = TextStyle(
      fontFamily: 'Archivo',
      fontWeight: FontWeight.w400,
      fontSize: 13.5,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        border: Border.all(color: widget.borderColor ?? colors.hairlineStrong),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Row(
        children: [
          KiteIcon.search(color: placeholder, size: 18),
          const SizedBox(width: KiteSpacing.s3),
          Expanded(
            child: TextField(
              controller: _controller,
              autofocus: widget.autofocus,
              onChanged: _onChanged,
              style: fieldText.copyWith(color: colors.textPrimary),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: AppLocalizations.of(context).spotSearchHint,
                hintStyle: fieldText.copyWith(color: placeholder),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
