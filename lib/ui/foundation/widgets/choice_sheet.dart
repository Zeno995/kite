/// Sheet di scelta singola riusata dalle righe settings (sport, livello,
/// privacy, unità). Ritorna il `value` scelto o `null` se chiusa.
library;

import 'package:flutter/material.dart';

import '../tokens.dart';
import '../typography.dart';
import 'kite_context.dart';
import 'mono_label.dart';

class ChoiceOption {
  const ChoiceOption(this.value, this.label, {this.caption, this.key});

  final String value;
  final String label;
  final String? caption;

  /// Chiave del nodo di scelta, per i test che tappano una riga precisa
  /// invece della sua copy (che è localizzata, e cambia con la lingua).
  final Key? key;
}

Future<String?> showChoiceSheet(
  BuildContext context, {
  required String title,
  required List<ChoiceOption> options,
  required String? selected,
}) {
  final KiteColors colors = context.kiteColors;
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: colors.bgRaised,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(KiteSpacing.s5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MonoLabel(title, color: colors.textMuted),
            const SizedBox(height: KiteSpacing.s3),
            for (final ChoiceOption option in options)
              Semantics(
                key: option.key,
                button: true,
                selected: option.value == selected,
                label: option.label,
                child: InkWell(
                  onTap: () => Navigator.of(sheetContext).pop(option.value),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    alignment: Alignment.centerLeft,
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                option.label,
                                style: KiteText.body(color: colors.textPrimary),
                              ),
                              if (option.caption != null)
                                Text(
                                  option.caption!,
                                  style: KiteText.note(
                                    color: colors.textMuted,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (option.value == selected)
                          Text('✓', style: KiteText.body(color: colors.signal)),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
