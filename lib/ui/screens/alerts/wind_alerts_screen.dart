/// Elenco degli alert vento attivi (route `/alerts`, E10.8). Si crea un
/// alert dalla pagina di uno spot: qui si vedono, si spengono e si
/// cancellano.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/kite_log.dart';
import '../../../data/alerts/wind_alert_repository.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/back_chevron.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../shell/router.dart';

/// Titolo della schermata e copy della riga che ci porta dalle impostazioni
/// del profilo: una sola definizione per le due superfici.
const String kWindAlertsTitle = 'Alert vento';
const String kWindAlertsSubtitle = 'Quando il vento sale ai tuoi spot';

const String _kEmptyText = 'Nessun alert. Aprine uno dalla pagina di uno spot.';
const String _kDeleteLabel = 'ELIMINA';
const String _kDeleteSemantics = 'Elimina alert';
const String _kDeleteErrorText = 'Non è stato possibile eliminare l\'alert. Riprova.';

final class WindAlertsScreen extends ConsumerWidget {
  const WindAlertsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final KiteColors colors = context.kiteColors;
    final List<WindAlert> alerts = ref.watch(windAlertsProvider).valueOrNull ?? const [];

    return Scaffold(
      backgroundColor: colors.bgInk,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(KiteSpacing.s5, KiteSpacing.s3, KiteSpacing.s5, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  BackChevron(
                    colors: colors,
                    onTap: () => context.canPop() ? context.pop() : context.go(KiteRoutes.profile),
                  ),
                  const SizedBox(width: 12),
                  Text(kWindAlertsTitle, style: KiteText.titleLg(color: colors.textPrimary)),
                ],
              ),
              const SizedBox(height: KiteSpacing.s5),
              if (alerts.isEmpty)
                Expanded(
                  child: Center(
                    child: Text(
                      _kEmptyText,
                      textAlign: TextAlign.center,
                      style: KiteText.note(color: colors.textTertiary),
                    ),
                  ),
                )
              else
                Expanded(
                  child: ListView.separated(
                    itemCount: alerts.length,
                    separatorBuilder: (_, _) => const SizedBox(height: KiteSpacing.s2),
                    itemBuilder: (BuildContext context, int i) =>
                        _AlertRow(colors: colors, alert: alerts[i]),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AlertRow extends ConsumerWidget {
  const _AlertRow({required this.colors, required this.alert});

  final KiteColors colors;
  final WindAlert alert;

  /// La cancellazione parte da un `onTap` sincrono: se fallisce nessuno
  /// raccoglierebbe l'errore e la riga resterebbe li' senza spiegazione.
  Future<void> _delete(BuildContext context, WidgetRef ref, String id) async {
    try {
      await deleteWindAlertAction(ref, id);
    } catch (e, st) {
      KiteLog.w('alerts', 'cancellazione wind alert fallita', error: e, stackTrace: st);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_kDeleteErrorText)),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String dirs = alert.dirs.isEmpty ? 'tutte le direzioni' : alert.dirs.join(' · ');
    final String caption = 'DA ${alert.minKn} KT · $dirs';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  alert.spotName,
                  style: TextStyle(
                    fontFamily: 'Archivo',
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                MonoLabel(caption.toUpperCase(), color: colors.textTertiary),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Semantics(
            button: true,
            label: _kDeleteSemantics,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: alert.id == null ? null : () => _delete(context, ref, alert.id!),
              child: Container(
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                alignment: Alignment.center,
                child: Text(
                  _kDeleteLabel,
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontWeight: FontWeight.w600,
                    fontSize: 9,
                    letterSpacing: 0.1 * 9,
                    color: colors.alert,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
