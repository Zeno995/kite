/// Chips, filter rows, and the segmented control — ui-spec §2 "Chips &
/// filters" / "Segmented control".
library;

import 'package:flutter/material.dart';

import '../tokens.dart';

/// A single filter/selection chip — `r-1`, `8px 11px` padding, mono
/// 600/500 9.5px +.1em. [label] arriva già in forma caption dall'ARB
/// (E7.5): il chip non applica alcun `toUpperCase()`. Active = filled `text.primary` bg /
/// `bg.ink` text. Inactive = outline, `text.secondary` text.
class KiteChip extends StatelessWidget {
  const KiteChip({
    super.key,
    required this.colors,
    required this.label,
    required this.selected,
    this.onTap,
    this.semanticsLabel,
  });

  final KiteColors colors;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  /// Nome accessibile diverso da [label], per i soli chip il cui testo
  /// disegnato contiene un simbolo che non si pronuncia (il marcatore Kite
  /// Pro delle metriche premium in History, E10.5). `null` = si legge
  /// [label], che resta il caso normale.
  final String? semanticsLabel;

  /// ui-spec §1.5: "min tap target 48×48". Il chip resta disegnato ~28px
  /// alto (ui-spec §2); a crescere è solo l'area toccabile attorno.
  static const double minTapTarget = 48;

  @override
  Widget build(BuildContext context) {
    final Color background = selected ? colors.textPrimary : Colors.transparent;
    final Color foreground = selected ? colors.bgInk : colors.textSecondary;
    return Semantics(
      button: true,
      selected: selected,
      // Una sola forma, quella dell'ARB (E7.5): il chip disegna [label]
      // verbatim e il lettore di schermo legge la stessa stringa — nessun
      // `toUpperCase()` su testo localizzato, nessun doppio annuncio. Fa
      // eccezione [semanticsLabel], per i chip con un simbolo nel testo.
      label: semanticsLabel ?? label,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(KiteRadii.r1),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: minTapTarget),
          // `widthFactor: 1` — nel Wrap di KiteFilterRow il chip deve
          // mantenere la propria larghezza intrinseca, non espandersi.
          child: Center(
            widthFactor: 1,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(KiteRadii.r1),
                // Control boundary (fix round 1, N292 review): a selectable
                // chip's own border is a control, not a decorative divider —
                // [hairlineStrong], not [hairline] (WCAG 1.4.11, ≥3:1). The
                // mockup's literal inactive-chip border
                // (`rgba(255,255,255,.18)`) predates the WCAG re-tune and no
                // longer guides this choice.
                border: selected
                    ? null
                    : Border.all(color: colors.hairlineStrong),
              ),
              child: Text(
                label,
                style: TextStyle(
                  fontFamily: 'IBMPlexMono',
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  fontSize: 9.5,
                  letterSpacing: 0.1 * 9.5,
                  color: foreground,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A wrapping row of [KiteChip]s with single-selection — the metric-filter
/// chip row pattern (HEIGHT/AIRTIME/SPEED/PUMP on Leaderboard, SPOT/FOLLOWING
/// on Feed, ...).
class KiteFilterRow extends StatelessWidget {
  const KiteFilterRow({
    super.key,
    required this.colors,
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
    this.spacing = 6,
  });

  final KiteColors colors;
  final List<String> labels;
  final int? selectedIndex;
  final ValueChanged<int> onChanged;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: spacing,
      runSpacing: spacing,
      children: [
        for (int i = 0; i < labels.length; i++)
          KiteChip(
            colors: colors,
            label: labels[i],
            selected: i == selectedIndex,
            onTap: () => onChanged(i),
          ),
      ],
    );
  }
}

/// Segmented control — 48px tall, `1px solid rgba(255,255,255,.16)` outer
/// border, `r-1`, equal-width segments divided by hairlines. Active segment
/// filled `bg.raised` + 600 weight; inactive 500 weight `text.secondary`.
/// Used for WEEK/MONTH/SEASON, MONTH/SEASON/ALL TIME, TODAY/TUE/WED, ...
class KiteSegmentedControl extends StatelessWidget {
  const KiteSegmentedControl({
    super.key,
    required this.colors,
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
  });

  final KiteColors colors;
  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 48,
      decoration: BoxDecoration(
        // Confine del controllo (WCAG 1.4.11, ≥3:1): il bordo esterno è
        // l'unico segno che delimita il segmented control, quindi
        // [KiteColors.hairlineStrong]. I divisori *interni* fra i segmenti
        // restano [KiteColors.hairline]: sono decorativi, il segmento attivo
        // è già identificato dal riempimento `bgRaised` + peso 600.
        border: Border.all(color: colors.hairlineStrong),
        borderRadius: BorderRadius.circular(KiteRadii.r1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          for (int i = 0; i < labels.length; i++)
            Expanded(
              child: _Segment(
                colors: colors,
                label: labels[i],
                active: i == selectedIndex,
                showLeftDivider: i > 0,
                onTap: () => onChanged(i),
              ),
            ),
        ],
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    required this.colors,
    required this.label,
    required this.active,
    required this.showLeftDivider,
    required this.onTap,
  });

  final KiteColors colors;
  final String label;
  final bool active;
  final bool showLeftDivider;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: active,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? colors.bgRaised : Colors.transparent,
            border: showLeftDivider
                ? Border(left: BorderSide(color: colors.hairline))
                : null,
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontWeight: active ? FontWeight.w600 : FontWeight.w500,
              fontSize: 10,
              letterSpacing: 0.1 * 10,
              color: active ? colors.textPrimary : colors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
