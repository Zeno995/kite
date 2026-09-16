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

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/community/spot_repository.dart';
import '../../../domain/community_models.dart';
import '../../../l10n/app_localizations.dart';
import '../../foundation/icons.dart';
import '../../foundation/l10n_ext.dart';
import '../../foundation/tokens.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/login_sheet.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../foundation/widgets/spot_picker_sheet.dart';
import '../../foundation/widgets/spot_search_status.dart';
import '../spot/propose_spot_sheet.dart';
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
  /// The debounced query — only this (never the raw field text) drives
  /// [spotSearchProvider], so a fast typist never fires a request per
  /// keystroke. Il debounce vive in [SpotSearchField], condiviso con la
  /// sheet: qui arriva solo la query già ripulita.
  String _query = '';

  /// Lo spot appena proposto da questo step (review finale I3). Dopo una
  /// proposta riuscita si invalida `spotSearchProvider(_query)`, ma se
  /// l'utente aveva cercato con un refuso ("stagnne") la ricerca su quella
  /// stessa query continua a non trovare nulla anche dopo l'invalidazione —
  /// `results` resta vuota per sempre. Senza questo campo `canSetHome`
  /// sarebbe rimasto falso e la CTA AVANTI spenta nonostante la proposta
  /// fosse andata a buon fine: l'utente restava bloccato. Il percorso dalla
  /// sheet (`spot_picker_sheet.dart`) non ha questo problema perché ritorna
  /// direttamente lo spot creato, senza dipendere dai risultati di ricerca.
  SpotInfo? _proposedSpot;

  /// A69 — la selezione decade *subito*, prima del debounce: fra il tasto
  /// premuto e i nuovi risultati la CTA non deve mai promettere di salvare
  /// uno spot che non è più a schermo. Lo stesso vale per uno spot appena
  /// proposto (I3): ricominciare a digitare lo fa decadere come qualunque
  /// altra selezione.
  void _onTyping() {
    if (widget.selectedSpotId != null) widget.onSelect(null);
    if (_proposedSpot != null) setState(() => _proposedSpot = null);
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
    final SpotSearchStatus status = spotSearchStatus(
      offline: offline,
      query: _query,
      results: resultsAsync,
    );
    final String statusMessage = l10n.spotSearchMessage(status);
    final bool failed = status == SpotSearchStatus.error;

    // A69, seconda barriera: anche se il parent conservasse un id vecchio, la
    // CTA promette di salvare solo uno spot effettivamente visibile — o,
    // dopo I3, uno spot appena proposto da questo stesso step: quello è
    // "visibile" quanto un risultato di ricerca, solo che la vecchia query
    // (magari un refuso) non lo trova più.
    final bool canSetHome =
        widget.selectedSpotId != null &&
        (results.any((SpotInfo s) => s.id == widget.selectedSpotId) ||
            _proposedSpot?.id == widget.selectedSpotId);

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
          // Stesso campo della sheet (E4.17): il confine e il placeholder
          // restano le tinte storiche dell'onboarding — deduplicare non
          // doveva cambiare a vista lo step.
          SpotSearchField(
            colors: widget.colors,
            borderColor: widget.colors.hairline,
            placeholderColor: widget.colors.textTertiary,
            onTyping: _onTyping,
            onQueryChanged: (String query) => setState(() => _query = query),
          ),
          const SizedBox(height: KiteSpacing.s6 - 2),
          if (statusMessage.isNotEmpty) ...[
            Text(
              statusMessage,
              style: TextStyle(
                fontFamily: 'IBMPlexMono',
                fontWeight: FontWeight.w400,
                fontSize: 11,
                color: widget.colors.textTertiary,
              ),
            ),
            // Stesso RIPROVA della sheet (spot_picker_sheet.dart): la family
            // è keyed sulla query, quindi invalidare quella istanza rifà
            // solo la richiesta fallita — mai un vicolo cieco su un errore
            // di rete.
            if (failed) ...[
              const SizedBox(height: KiteSpacing.s3),
              KiteOutlineButton(
                key: const ValueKey('spot-picker-retry'),
                colors: widget.colors,
                label: l10n.commonRetry,
                onPressed: () => ref.invalidate(spotSearchProvider(_query)),
              ),
            ],
            // Proporre si offre SOLO su "nessun risultato" — stessa guardia
            // della sheet: su un errore di rete la lista è vuota per un
            // motivo che non ha nulla a che vedere con l'esistenza dello
            // spot, e proporre qui produrrebbe duplicati a raffica (audit 9).
            if (status == SpotSearchStatus.noResults) ...[
              const SizedBox(height: KiteSpacing.s3),
              KiteOutlineButton(
                key: const ValueKey('spot-picker-propose'),
                colors: widget.colors,
                label: l10n.spotProposeCta(_query),
                onPressed: () async {
                  // Stesso gate `ensureSignedIn` della sheet: la proposta è
                  // un insert che pretende `auth.uid()`, un guest qui
                  // finirebbe altrimenti in un 42501 muto.
                  if (!await ensureSignedIn(context, ref) || !context.mounted) return;
                  final SpotInfo? created = await showProposeSpotSheet(
                    context,
                    ref,
                    initialName: _query,
                  );
                  if (created != null && context.mounted) {
                    // La ricerca corrente non vede ancora il nuovo spot
                    // (stessa query, risultato già risolto): invalidarla lo
                    // fa comparire in lista prima di selezionarlo, così
                    // `canSetHome` lo trova davvero fra i risultati (A69).
                    // Non basta però se la query era un refuso ("stagnne"
                    // per "Lo Stagnone"): la ricerca su quella stringa non
                    // troverà mai il nome corretto nemmeno dopo
                    // l'invalidazione. `_proposedSpot` è la via d'uscita
                    // (I3): rende lo spot selezionabile a prescindere da
                    // cosa dice la ricerca.
                    ref.invalidate(spotSearchProvider(_query));
                    setState(() => _proposedSpot = created);
                    widget.onSelect(created.id);
                  }
                },
              ),
            ],
          ] else ...[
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
