/// Sheet "Avvisami quando c'è vento" (E10.8). Salvare un alert è anche il
/// momento in cui si chiede il permesso di sistema per le notifiche: prima
/// non c'è nulla da consegnare, quindi non c'è ragione di chiederlo (ed è
/// esattamente il motivo per cui E4.16 ha tolto il toggle decorativo
/// dall'onboarding).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/kite_log.dart';
import '../../../data/alerts/wind_alert_repository.dart';
import '../../../data/push/push_repository.dart';
import '../../../data/remote/supabase_providers.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/login_sheet.dart';
import '../../foundation/widgets/mono_label.dart';

const List<String> kWindAlertDirections = [
  'N', 'NNE', 'NE', 'ENE', 'E', 'ESE', 'SE', 'SSE',
  'S', 'SSW', 'SW', 'WSW', 'W', 'WNW', 'NW', 'NNW',
];

/// Copy della riga d'accesso su S8 (`spot_screen.dart`) e del titolo dello
/// sheet: una sola definizione, così le due superfici non divergono.
const String kWindAlertRowLabel = 'Avvisami quando c\'è vento';

const String _kThresholdLabel = 'SOGLIA';
const String _kDirectionsLabel = 'DIREZIONI (VUOTO = TUTTE)';
const String _kActivateLabel = 'Attiva';
const String _kActivatingLabel = 'Attivo…';
const String _kDeactivateLabel = 'Disattiva';

const String kPushDeniedText = 'Le notifiche sono disattivate per Kite in Impostazioni iOS.';
const String kPushUnsupportedText = 'Le notifiche non sono disponibili su questo dispositivo.';
const String kWindAlertSaveErrorText = 'Non è stato possibile salvare l\'alert. Riprova.';
const String kWindAlertDeleteErrorText = 'Non è stato possibile disattivare l\'alert. Riprova.';

/// `true` = un alert è stato salvato.
Future<bool> showWindAlertSheet(
  BuildContext context,
  WidgetRef ref, {
  required String spotId,
  required String spotName,
}) async {
  final bool signedIn = await ensureSignedIn(context, ref);
  if (!signedIn || !context.mounted) return false;
  final bool? saved = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: context.kiteColors.bgRaised,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) => _WindAlertSheet(spotId: spotId, spotName: spotName),
  );
  return saved ?? false;
}

class _WindAlertSheet extends ConsumerStatefulWidget {
  const _WindAlertSheet({required this.spotId, required this.spotName});

  final String spotId;
  final String spotName;

  @override
  ConsumerState<_WindAlertSheet> createState() => _WindAlertSheetState();
}

class _WindAlertSheetState extends ConsumerState<_WindAlertSheet> {
  int _minKn = kWindAlertDefaultMinKn;
  Set<String> _dirs = {};
  bool _busy = false;
  String? _error;
  bool _seeded = false;

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    final WindAlert? existing = ref.watch(windAlertForSpotProvider(widget.spotId)).valueOrNull;
    if (!_seeded && existing != null) {
      _seeded = true;
      _minKn = existing.minKn;
      _dirs = existing.dirs.toSet();
    }

    return SingleChildScrollView(
      child: Padding(
        padding: EdgeInsets.only(
          left: KiteSpacing.s5,
          right: KiteSpacing.s5,
          top: KiteSpacing.s5,
          bottom: MediaQuery.of(context).viewInsets.bottom + KiteSpacing.s5,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Avvisami a ${widget.spotName}',
              style: KiteText.titleLg(color: colors.textPrimary),
            ),
            const SizedBox(height: 8),
            Text(
              'Una notifica quando la previsione dà almeno due ore sopra la tua soglia, al massimo una ogni 6 ore. Mai fra le 22 e le 7.',
              style: KiteText.note(color: colors.textMuted),
            ),
            const SizedBox(height: KiteSpacing.s5),
            MonoLabel(_kThresholdLabel, color: colors.textMuted),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _StepperButton(
                  key: const ValueKey('wind-alert-minus'),
                  colors: colors,
                  label: '−',
                  onTap: _minKn <= kWindAlertMinKn ? null : () => setState(() => _minKn--),
                ),
                Text(
                  '$_minKn KT',
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontWeight: FontWeight.w600,
                    fontSize: 22,
                    color: colors.signal,
                  ),
                ),
                _StepperButton(
                  key: const ValueKey('wind-alert-plus'),
                  colors: colors,
                  label: '+',
                  onTap: _minKn >= kWindAlertMaxKn ? null : () => setState(() => _minKn++),
                ),
              ],
            ),
            const SizedBox(height: KiteSpacing.s5),
            MonoLabel(_kDirectionsLabel, color: colors.textMuted),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final String dir in kWindAlertDirections)
                  _DirChip(
                    colors: colors,
                    label: dir,
                    selected: _dirs.contains(dir),
                    onTap: () => setState(() {
                      if (!_dirs.remove(dir)) _dirs.add(dir);
                    }),
                  ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: KiteSpacing.s4),
              Text(_error!, style: KiteText.note(color: colors.alert)),
            ],
            const SizedBox(height: KiteSpacing.s5),
            KitePrimaryButton(
              colors: colors,
              label: _busy ? _kActivatingLabel : _kActivateLabel,
              onPressed: _busy ? null : _save,
            ),
            if (existing?.id != null) ...[
              const SizedBox(height: KiteSpacing.s3),
              KiteOutlineButton(
                colors: colors,
                label: _kDeactivateLabel,
                onPressed: _busy ? null : () => _delete(existing!.id!),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // `enablePushAction` non lancia mai: distingue i quattro esiti, e ogni
      // ramo diverso da `registered` lascia la soglia non salvata — un alert
      // senza canale di consegna sarebbe una promessa non mantenuta.
      final PushEnableResult result = await enablePushAction(ref);
      if (!mounted) return;
      switch (result.outcome) {
        case PushEnableOutcome.unavailable:
          setState(() => _error = kPushUnsupportedText);
          return;
        case PushEnableOutcome.denied:
          setState(() => _error = kPushDeniedText);
          return;
        case PushEnableOutcome.failed:
          setState(() => _error = kWindAlertSaveErrorText);
          return;
        case PushEnableOutcome.registered:
          break;
      }
      final String? userId = ref.read(authUserProvider).valueOrNull?.id;
      if (userId == null) {
        // `ensureSignedIn` e' passato ma la sessione non c'e' piu': dirlo,
        // non chiudere lo sheet fingendo di aver salvato.
        setState(() => _error = kWindAlertSaveErrorText);
        return;
      }
      await saveWindAlertAction(
        ref,
        WindAlert(
          id: null,
          userId: userId,
          spotId: widget.spotId,
          spotName: widget.spotName,
          minKn: _minKn,
          maxKn: null,
          dirs: _dirs.toList()..sort(),
          quietFrom: 22,
          quietTo: 7,
          enabled: true,
          lastNotifiedAt: null,
        ),
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e, st) {
      KiteLog.w('alerts', 'salvataggio wind alert fallito', error: e, stackTrace: st);
      if (mounted) setState(() => _error = kWindAlertSaveErrorText);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(String id) async {
    setState(() => _busy = true);
    try {
      await deleteWindAlertAction(ref, id);
      if (mounted) Navigator.of(context).pop(false);
    } catch (e, st) {
      KiteLog.w('alerts', 'cancellazione wind alert fallita', error: e, stackTrace: st);
      if (mounted) setState(() => _error = kWindAlertDeleteErrorText);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

class _StepperButton extends StatelessWidget {
  const _StepperButton({super.key, required this.colors, required this.label, required this.onTap});

  final KiteColors colors;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label == '+' ? 'Aumenta soglia' : 'Diminuisci soglia',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          width: 56,
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border.all(color: colors.hairlineStrong),
            borderRadius: BorderRadius.circular(KiteRadii.r1),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontWeight: FontWeight.w600,
              fontSize: 18,
              color: onTap == null ? colors.textMuted : colors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

class _DirChip extends StatelessWidget {
  const _DirChip({
    required this.colors,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final KiteColors colors;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: selected ? colors.bgSurface : Colors.transparent,
            border: Border.all(color: selected ? colors.signal : colors.hairline),
            borderRadius: BorderRadius.circular(KiteRadii.r1),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontWeight: FontWeight.w600,
              fontSize: 9.5,
              color: selected ? colors.signal : colors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
