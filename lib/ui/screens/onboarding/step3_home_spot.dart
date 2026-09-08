/// 1.3 Home spot (ui-spec §3 1.3) — "nearby first, typing last resort" in
/// the original mockup; as of T11 there is no "nearby" list at all (no
/// geolocation dependency in this task, see `spot_repository.dart`'s own
/// doc comment — that arrives with the field test phase) so the search
/// field is the *only* path: real `ilike` search on `spots.name`, debounced
/// 300ms. Skippable — a rider can finish onboarding with no home spot set
/// at all. The primary button never goes dead: with no result selected
/// (nothing typed yet, no matches, or offline with no backend configured)
/// it reads "Continue without one" and moves on, so the step can't look
/// blocked to someone who never notices the SKIP in the corner. It only
/// promises to "set" a home spot once there is one to set — e "una" vuol
/// dire una fra i risultati a schermo: la selezione appartiene alla query
/// che l'ha prodotta e decade appena l'utente ricomincia a digitare (A69).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/community/spot_repository.dart';
import '../../../domain/community_models.dart';
import '../../../l10n/app_localizations.dart';
import '../../foundation/icons.dart';
import '../../foundation/l10n_ext.dart';
import '../../foundation/tokens.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../foundation/widgets/spot_search_status.dart';
import 'onboarding_common.dart';

class HomeSpotStep extends ConsumerStatefulWidget {
  const HomeSpotStep({
    super.key,
    required this.colors,
    required this.selectedSpotId,
    required this.onSelect,
    required this.onContinue,
    required this.onSkip,
    required this.onBack,
  });

  final KiteColors colors;

  /// `null` — nulla di selezionato: né appena aperto lo step, né dopo che
  /// l'utente ha cambiato ricerca (A69: una selezione non sopravvive alla
  /// query che l'ha prodotta). Con `null` la CTA legge "Continue without
  /// one" e prosegue senza salvare.
  final String? selectedSpotId;
  final ValueChanged<String?> onSelect;
  final VoidCallback onContinue;
  final VoidCallback onSkip;
  final VoidCallback onBack;

  @override
  ConsumerState<HomeSpotStep> createState() => _HomeSpotStepState();
}

class _HomeSpotStepState extends ConsumerState<HomeSpotStep> {
  final TextEditingController _controller = TextEditingController();
  Timer? _debounce;

  /// The debounced query — only this (never the raw controller text) drives
  /// [spotSearchProvider], so a fast typist never fires a request per
  /// keystroke.
  String _query = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    // A69 — la selezione decade *subito*, prima del debounce: fra il tasto
    // premuto e i nuovi risultati la CTA non deve mai promettere di salvare
    // uno spot che non è più a schermo.
    if (widget.selectedSpotId != null) widget.onSelect(null);
    _debounce?.cancel();
    _debounce = Timer(kSpotSearchDebounce, () {
      if (mounted) setState(() => _query = value.trim());
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    // `spotRepositoryProvider` (not `supabaseClientProvider` directly) —
    // same reasoning `feed_providers.dart`/`post_detail_screen.dart`
    // document: widget tests force the "online" state via a single
    // repository override, no real `SupabaseClient` needed.
    final bool offline = ref.watch(spotRepositoryProvider) == null;
    final AsyncValue<List<SpotInfo>> resultsAsync = (_query.isEmpty || offline)
        ? const AsyncValue.data(<SpotInfo>[])
        : ref.watch(spotSearchProvider(_query));
    final List<SpotInfo> results = resultsAsync.valueOrNull ?? const [];

    // Ordine e testi stanno in `spot_search_status.dart`, condivisi con
    // `SpotPickerSheet`: erano duplicati qui e la copia ha perso il ramo
    // d'errore (audit 9 riaperto in review).
    final String statusMessage = l10n.spotSearchMessage(
      spotSearchStatus(
        offline: offline,
        query: _query,
        results: resultsAsync,
      ),
    );

    // A69, seconda barriera: anche se il parent conservasse un id vecchio, la
    // CTA promette di salvare solo uno spot effettivamente visibile.
    final bool canSetHome =
        widget.selectedSpotId != null &&
        results.any((SpotInfo s) => s.id == widget.selectedSpotId);

    return OnboardingScaffold(
      colors: widget.colors,
      step: 3,
      onBack: widget.onBack,
      onSkip: widget.onSkip,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.onboardingSpotTitle, style: onboardingH1(color: widget.colors.textPrimary)),
          const SizedBox(height: KiteSpacing.s3),
          Text(
            l10n.onboardingSpotSubtitle,
            style: onboardingBody(color: widget.colors.textMuted),
          ),
          const SizedBox(height: KiteSpacing.s6),
          _SearchField(colors: widget.colors, controller: _controller, onChanged: _onChanged),
          const SizedBox(height: KiteSpacing.s6 - 2),
          if (statusMessage.isNotEmpty)
            Text(
              statusMessage,
              style: TextStyle(
                fontFamily: 'IBMPlexMono',
                fontWeight: FontWeight.w400,
                fontSize: 11,
                color: widget.colors.textTertiary,
              ),
            )
          else ...[
            MonoLabel(
              l10n.spotSearchResultsCaption,
              color: widget.colors.textTertiary,
              uppercase: false,
            ),
            const SizedBox(height: KiteSpacing.s3),
            for (int i = 0; i < results.length; i++) ...[
              _SpotRow(
                colors: widget.colors,
                spot: results[i],
                selected: results[i].id == widget.selectedSpotId,
                onTap: () => widget.onSelect(results[i].id),
              ),
              if (i < results.length - 1) const SizedBox(height: KiteSpacing.s2 + 1),
            ],
          ],
        ],
      ),
      footer: KitePrimaryButton(
        colors: widget.colors,
        label: canSetHome
            ? l10n.onboardingSpotSetHome
            : l10n.onboardingSpotContinueWithout,
        // Senza uno spot visibile la CTA prosegue *scartando* (onSkip azzera
        // la selezione nel parent), non salva silenziosamente.
        onPressed: canSetHome ? widget.onContinue : widget.onSkip,
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.colors, required this.controller, required this.onChanged});

  final KiteColors colors;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Row(
        children: [
          KiteIcon.search(color: colors.textTertiary, size: 18),
          const SizedBox(width: KiteSpacing.s3),
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: onChanged,
              style: TextStyle(
                fontFamily: 'Archivo',
                fontWeight: FontWeight.w400,
                fontSize: 13.5,
                color: colors.textPrimary,
              ),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: AppLocalizations.of(context).spotSearchHint,
                hintStyle: TextStyle(
                  fontFamily: 'Archivo',
                  fontWeight: FontWeight.w400,
                  fontSize: 13.5,
                  color: colors.textTertiary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SpotRow extends StatelessWidget {
  const _SpotRow({required this.colors, required this.spot, required this.selected, required this.onTap});

  final KiteColors colors;
  final SpotInfo spot;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return OnboardingSelectableCard(
      colors: colors,
      selected: selected,
      accentColor: colors.signal,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      child: Row(
        children: [
          KiteIcon.spot(color: selected ? colors.signal : colors.textTertiary, size: 20),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  spot.name,
                  style: TextStyle(
                    fontFamily: 'Archivo',
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  spot.cityRegion.toUpperCase(),
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontWeight: FontWeight.w400,
                    fontSize: 10,
                    color: selected ? colors.textMuted : colors.textTertiary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
