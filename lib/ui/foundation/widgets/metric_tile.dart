/// Metric tile — ui-spec §2, design-system mockup "05 · METRIC TILE · 3
/// SIZES". 3 variants, all `r-2` radius, 1px hairline border, 12px padding,
/// min-height 64. Rule: **value → delta → label**, label always mono.
library;

import 'package:flutter/material.dart';

import '../tokens.dart';
import '../typography.dart';
import 'delta_chip.dart';
import 'mono_label.dart';

/// Internal-only: which of the 3 anatomies (ui-spec §2) to render. Public
/// (not `_`-prefixed) purely to satisfy `library_private_types_in_public_api`
/// — [MetricTile]'s only supported construction path is still its 3 named
/// factories below, not this enum or the private default constructor.
enum MetricTileVariant { plain, delta, progress }

class MetricTile extends StatelessWidget {
  const MetricTile._({
    super.key,
    required this.variant,
    required this.colors,
    required this.value,
    required this.label,
    this.unit,
    this.background,
    this.deltaValue,
    this.deltaDirection,
    this.fraction,
    this.progress,
  });

  final MetricTileVariant variant;
  final KiteColors colors;
  final String value;
  final String label;
  final String? unit;

  /// Tile fill. The design-system swatch (§2) renders every tile against
  /// `bg.ink` regardless of what it sits on, but most screens lay these
  /// tiles directly on the screen background already — defaulting to
  /// transparent avoids double-stacking a second background layer when a
  /// screen nests a tile grid inside a [KiteCard]. Pass `colors.bgInk`
  /// explicitly to match the swatch exactly.
  final Color? background;

  final String? deltaValue;
  final DeltaDirection? deltaDirection;
  final String? fraction;

  /// 0..1.
  final double? progress;

  /// Variant 1 — value over label. e.g. `42:10` / `FOIL TIME · 71%`.
  factory MetricTile.plain({
    Key? key,
    required KiteColors colors,
    required String value,
    required String label,
    Color? background,
  }) => MetricTile._(
    key: key,
    variant: MetricTileVariant.plain,
    colors: colors,
    value: value,
    label: label,
    background: background,
  );

  /// Variant 2 — value with inline unit suffix (left) + delta chip (bottom
  /// right). e.g. `27.4` `KT` / `▲ 1.2`.
  factory MetricTile.delta({
    Key? key,
    required KiteColors colors,
    required String value,
    String? unit,
    required String label,
    required String deltaValue,
    required DeltaDirection deltaDirection,
    Color? background,
  }) => MetricTile._(
    key: key,
    variant: MetricTileVariant.delta,
    colors: colors,
    value: value,
    unit: unit,
    label: label,
    deltaValue: deltaValue,
    deltaDirection: deltaDirection,
    background: background,
  );

  /// Variant 3 — value + fraction (`86% · 12/14`) + 3px progress bar
  /// (`measure` fill on `bg.raised` track) + label.
  factory MetricTile.progress({
    Key? key,
    required KiteColors colors,
    required String value,
    String? unit,
    required String fraction,
    required double progress,
    required String label,
    Color? background,
  }) => MetricTile._(
    key: key,
    variant: MetricTileVariant.progress,
    colors: colors,
    value: value,
    unit: unit,
    fraction: fraction,
    progress: progress.clamp(0, 1).toDouble(),
    label: label,
    background: background,
  );

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: background,
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: switch (variant) {
        MetricTileVariant.plain => _buildPlain(),
        MetricTileVariant.delta => _buildDelta(),
        MetricTileVariant.progress => _buildProgress(),
      },
    );
  }

  Widget _buildValueWithUnit() {
    return Text.rich(
      TextSpan(
        text: value,
        style: KiteText.metricMd(color: colors.textPrimary),
        children: [
          if (unit != null)
            TextSpan(
              text: unit,
              style: TextStyle(fontSize: 11, color: colors.textTertiary),
            ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  Widget _buildPlain() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value, style: KiteText.metricMd(color: colors.textPrimary)),
        const SizedBox(height: 5),
        MonoLabel(label, color: colors.textTertiary, uppercase: false),
      ],
    );
  }

  Widget _buildDelta() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        // Il tile è largo metà griglia: a 375pt (o con Dynamic Type) valore
        // e label devono stringersi accanto alla delta chip invece di
        // spingere la Row fuori dal riquadro.
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildValueWithUnit(),
              const SizedBox(height: 5),
              MonoLabel(
                label,
                uppercase: false,
                color: colors.textTertiary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        if (deltaValue != null && deltaDirection != null)
          DeltaChip(
            colors: colors,
            value: deltaValue!,
            direction: deltaDirection!,
          ),
      ],
    );
  }

  Widget _buildProgress() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(child: _buildValueWithUnit()),
            if (fraction != null)
              Text(
                fraction!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'IBMPlexMono',
                  fontSize: 9,
                  color: colors.textTertiary,
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        // N281 — la barra è una *ridondanza visiva* di numeri che il tile
        // scrive già come testo: il valore (`_buildValueWithUnit`, '86%'),
        // la frazione ('12/14') e la caption ('GYBES LANDED') sono tutti
        // nell'ordine di lettura. Etichettarla (`semanticsLabel: label`)
        // faceva annunciare due volte la caption e due volte il valore
        // ('86%' come testo, '86 per cento' come ruolo progressBar), che è
        // esattamente la doppia lettura N281. Nessun dato resta muto: la
        // barra esce dall'albero semantico, i suoi numeri no.
        ExcludeSemantics(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: SizedBox(
              height: 3,
              child: LinearProgressIndicator(
                value: progress ?? 0,
                backgroundColor: colors.bgRaised,
                valueColor: AlwaysStoppedAnimation<Color>(colors.measure),
              ),
            ),
          ),
        ),
        const SizedBox(height: 7),
        MonoLabel(label, color: colors.textTertiary, uppercase: false),
      ],
    );
  }
}
