/// 1.3 Home spot (ui-spec §3 1.3) — "nearby first, typing last resort".
/// Skippable. The search field is purely visual (disabled-looking, no real
/// search — spot directory search isn't implemented); selecting one of the
/// nearby rows just highlights it, "SET AS HOME SPOT" is the one primary
/// action that both picks the spot and advances.
library;

import 'package:flutter/material.dart';

import '../../../data/mock/mock_data.dart';
import '../../foundation/icons.dart';
import '../../foundation/tokens.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/mono_label.dart';
import 'onboarding_common.dart';

class HomeSpotStep extends StatelessWidget {
  const HomeSpotStep({
    super.key,
    required this.colors,
    required this.spots,
    required this.selectedSpotId,
    required this.onSelect,
    required this.onContinue,
    required this.onSkip,
    required this.onBack,
  });

  final KiteColors colors;

  /// From `nearbySpotsProvider` (`lib/data/mock/mock_providers.dart`) —
  /// already the exact spec sample rows (Lo Stagnone/Punta San
  /// Teodoro/Torre Sibiliana), so this screen doesn't hand-roll any spot
  /// data of its own.
  final List<SpotInfo> spots;
  final String selectedSpotId;
  final ValueChanged<String> onSelect;
  final VoidCallback onContinue;
  final VoidCallback onSkip;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return OnboardingScaffold(
      colors: colors,
      step: 3,
      onBack: onBack,
      onSkip: onSkip,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Your home spot',
            style: onboardingH1(color: colors.textPrimary),
          ),
          const SizedBox(height: KiteSpacing.s3),
          Text(
            'Pinned to your dashboard with live wind and the best window '
            'today.',
            style: onboardingBody(color: colors.textMuted),
          ),
          const SizedBox(height: KiteSpacing.s6),
          _SearchFieldVisual(colors: colors),
          const SizedBox(height: KiteSpacing.s6 - 2),
          MonoLabel('Near you', color: colors.textTertiary),
          const SizedBox(height: KiteSpacing.s3),
          for (int i = 0; i < spots.length; i++) ...[
            _SpotRow(
              colors: colors,
              spot: spots[i],
              selected: spots[i].id == selectedSpotId,
              onTap: () => onSelect(spots[i].id),
            ),
            if (i < spots.length - 1) const SizedBox(height: KiteSpacing.s2 + 1),
          ],
        ],
      ),
      footer: KitePrimaryButton(
        colors: colors,
        label: 'Set as home spot',
        onPressed: onContinue,
      ),
    );
  }
}

class _SearchFieldVisual extends StatelessWidget {
  const _SearchFieldVisual({required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Row(
        children: [
          KiteIcon.search(color: colors.textTertiary, size: 18),
          const SizedBox(width: KiteSpacing.s3),
          Text(
            'Search 12,400 spots',
            style: TextStyle(
              fontFamily: 'Archivo',
              fontWeight: FontWeight.w400,
              fontSize: 13.5,
              color: colors.textTertiary,
            ),
          ),
        ],
      ),
    );
  }
}

class _SpotRow extends StatelessWidget {
  const _SpotRow({
    required this.colors,
    required this.spot,
    required this.selected,
    required this.onTap,
  });

  final KiteColors colors;
  final SpotInfo spot;
  final bool selected;
  final VoidCallback onTap;

  String get _distanceLabel {
    final double? km = spot.distanceKm;
    if (km == null) return '—';
    return km == km.roundToDouble()
        ? '${km.round()} KM'
        : '${km.toStringAsFixed(1)} KM';
  }

  @override
  Widget build(BuildContext context) {
    final int windKt = spot.liveWindKt ?? 0;
    final bool isLowWind = windKt < 10;
    final Color ktColor = selected
        ? colors.signal
        : (isLowWind ? colors.textTertiary : colors.textPrimary);

    return OnboardingSelectableCard(
      colors: colors,
      selected: selected,
      accentColor: colors.signal,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      child: Row(
        children: [
          KiteIcon.spot(
            color: selected ? colors.signal : colors.textTertiary,
            size: 20,
          ),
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
                  '${spot.cityRegion.toUpperCase()} · $_distanceLabel · '
                  '${spot.riderCount ?? 0} RIDERS',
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
          const SizedBox(width: KiteSpacing.s2),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '$windKt',
                style: TextStyle(
                  fontFamily: 'IBMPlexMono',
                  fontWeight: FontWeight.w600,
                  fontSize: 17,
                  color: ktColor,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'KT NOW',
                style: TextStyle(
                  fontFamily: 'IBMPlexMono',
                  fontWeight: FontWeight.w400,
                  fontSize: 8.5,
                  color: colors.textTertiary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
