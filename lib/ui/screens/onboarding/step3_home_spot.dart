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
/// promises to "set" a home spot once there is one to set.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/community/spot_repository.dart';
import '../../../domain/community_models.dart';
import '../../foundation/icons.dart';
import '../../foundation/tokens.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/mono_label.dart';
import 'onboarding_common.dart';

const Duration _kSearchDebounce = Duration(milliseconds: 300);

const String _kOfflineMessage = 'Serve una connessione per cercare uno spot.';
const String _kEmptyPromptMessage = 'Cerca uno spot per nome.';
const String _kNoResultsMessage = 'Nessuno spot trovato.';

/// Distinto da [_kNoResultsMessage]: la query non è mai arrivata a buon fine
/// — dire "Nessuno spot trovato." in quel caso sarebbe una bugia sui dati
/// (audit 9).
const String _kSearchErrorMessage = 'Ricerca non riuscita. Riprova.';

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

  /// `null` — nothing picked yet — keeps "SET AS HOME SPOT" disabled; the
  /// user proceeds via SKIP instead.
  final String? selectedSpotId;
  final ValueChanged<String> onSelect;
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
    _debounce?.cancel();
    _debounce = Timer(_kSearchDebounce, () {
      if (mounted) setState(() => _query = value.trim());
    });
  }

  @override
  Widget build(BuildContext context) {
    // `spotRepositoryProvider` (not `supabaseClientProvider` directly) —
    // same reasoning `feed_providers.dart`/`post_detail_screen.dart`
    // document: widget tests force the "online" state via a single
    // repository override, no real `SupabaseClient` needed.
    final bool offline = ref.watch(spotRepositoryProvider) == null;
    final AsyncValue<List<SpotInfo>> resultsAsync = (_query.isEmpty || offline)
        ? const AsyncValue.data(<SpotInfo>[])
        : ref.watch(spotSearchProvider(_query));
    final List<SpotInfo> results = resultsAsync.valueOrNull ?? const [];

    // Ordine deliberato: l'errore vince su "nessun risultato" — dire "Nessuno
    // spot trovato." quando la query non è mai arrivata al server è una
    // bugia sui dati (audit 9).
    final String statusMessage = offline
        ? _kOfflineMessage
        : _query.isEmpty
        ? _kEmptyPromptMessage
        : resultsAsync.hasError
        ? _kSearchErrorMessage
        : (results.isEmpty && !resultsAsync.isLoading)
        ? _kNoResultsMessage
        : '';

    return OnboardingScaffold(
      colors: widget.colors,
      step: 3,
      onBack: widget.onBack,
      onSkip: widget.onSkip,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Your home spot', style: onboardingH1(color: widget.colors.textPrimary)),
          const SizedBox(height: KiteSpacing.s3),
          Text(
            'Pinned to your dashboard with live wind and the best window today.',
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
            MonoLabel('Results', color: widget.colors.textTertiary),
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
        label: widget.selectedSpotId == null ? 'Continue without one' : 'Set as home spot',
        onPressed: widget.selectedSpotId == null ? widget.onSkip : widget.onContinue,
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
                hintText: 'Search spots by name',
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
