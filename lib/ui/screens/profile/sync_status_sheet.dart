/// E4.18 — l'unico posto che risponde a "c'è qualcosa che non è ancora
/// passato al server?".
///
/// Fino a qui lo stato c'era ma non si vedeva: le tre operazioni che il
/// worker *parcheggia* invece di buttare via (`delete_gear`,
/// `delete_session_remote`, `update_session_meta`, vedi `sync_service.dart`)
/// restano in coda con il loro `last_error` e riprovano una volta al giorno,
/// senza dirlo a nessuno; le sessioni in dead-letter lo dicono solo dentro il
/// loro dettaglio (E1.6), cioè solo a chi le riapre.
///
/// Data honesty: la riga in Impostazioni esiste **solo** se c'è davvero
/// qualcosa in sospeso — niente "0 in attesa" travestito da conferma — e ogni
/// motivo è quello del worker, verbatim, mai un "errore generico".
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/kite_log.dart';
import '../../../data/remote/supabase_providers.dart';
import '../../../data/sync/sync_service.dart';
import '../../../l10n/app_localizations.dart';
import '../../foundation/format.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../shell/router.dart';

/// Stato della coda, reattivo. A backend non configurato
/// ([syncServiceProvider] `null`) non esiste nessun worker che possa aver
/// accodato qualcosa: lo stato è vuoto, non sconosciuto.
final AutoDisposeStreamProvider<SyncQueueStatus> syncQueueStatusProvider =
    StreamProvider.autoDispose<SyncQueueStatus>((ref) {
      final SyncService? sync = ref.watch(syncServiceProvider);
      if (sync == null) {
        return Stream<SyncQueueStatus>.value(SyncQueueStatus.empty);
      }
      return sync.watchQueueStatus();
    });

/// Lo stato leggibile adesso: finché la prima lettura non è arrivata — e se
/// fallisce — la superficie tace invece di affermare che va tutto bene.
SyncQueueStatus syncQueueStatusOf(WidgetRef ref) =>
    ref.watch(syncQueueStatusProvider).when(
      data: (SyncQueueStatus status) => status,
      loading: () => SyncQueueStatus.empty,
      error: (Object e, StackTrace st) {
        KiteLog.w(
          'sync',
          'stato della coda non leggibile',
          error: e,
          stackTrace: st,
        );
        return SyncQueueStatus.empty;
      },
    );

Future<void> showSyncStatusSheet(BuildContext context, KiteColors colors) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: colors.bgRaised,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) => _SyncStatusSheet(colors: colors),
  );
}

/// Perché "Riprova adesso" non ha provato niente. Nessuna voce per il caso
/// riuscito: lì non c'è nessun avviso da dare, la coda aggiornata parla da sé.
enum _RetryNotice { authPaused, busy, failed }

class _SyncStatusSheet extends ConsumerStatefulWidget {
  const _SyncStatusSheet({required this.colors});

  final KiteColors colors;

  @override
  ConsumerState<_SyncStatusSheet> createState() => _SyncStatusSheetState();
}

class _SyncStatusSheetState extends ConsumerState<_SyncStatusSheet> {
  bool _retrying = false;

  /// Perché l'ultimo "Riprova adesso" non ha provato niente, `null` se ha
  /// drenato (o se non è ancora stato premuto). Fix round 1, rilievo 2: senza
  /// questo il bottone passava a "Riprovo…" e tornava com'era anche quando
  /// nessun tentativo era partito.
  _RetryNotice? _notice;

  /// "Riprova adesso": `markDueNow` + `drainOnce` dentro [SyncService], mai
  /// una seconda scrittura remota da qui. Un fallimento non va perso —
  /// l'entry resta in coda col motivo nuovo, che questa stessa sheet rilegge
  /// dallo stream.
  ///
  /// Quando il drain non parte affatto ([SyncRetryOutcome.authPaused], il
  /// caso che *produce* la maggior parte delle entry ferme, o
  /// [SyncRetryOutcome.busy]) la sheet lo dice: le righe restano com'erano
  /// perché nessuno le ha toccate, non perché il tentativo è fallito. Il
  /// bottone resta premibile — lo stato d'errore ha sempre il suo retry.
  Future<void> _retryNow() async {
    final SyncService? sync = ref.read(syncServiceProvider);
    if (sync == null) return;
    setState(() {
      _retrying = true;
      _notice = null;
    });
    _RetryNotice? notice;
    try {
      final SyncRetryOutcome outcome = await sync.retryQueuedNow();
      notice = switch (outcome) {
        SyncRetryOutcome.drained => null,
        SyncRetryOutcome.authPaused => _RetryNotice.authPaused,
        SyncRetryOutcome.busy => _RetryNotice.busy,
      };
    } catch (e, st) {
      KiteLog.w('sync', 'riprova della coda fallita', error: e, stackTrace: st);
      notice = _RetryNotice.failed;
    } finally {
      if (mounted) {
        setState(() {
          _retrying = false;
          _notice = notice;
        });
      }
    }
  }

  String _noticeText(AppLocalizations l10n, _RetryNotice notice) =>
      switch (notice) {
        _RetryNotice.authPaused => l10n.syncStatusRetryAuthPaused,
        _RetryNotice.busy => l10n.syncStatusRetryBusy,
        _RetryNotice.failed => l10n.syncStatusRetryFailed,
      };

  void _openSession(String sessionId) {
    Navigator.of(context).pop();
    unawaited(context.push(KiteRoutes.sessionDetail(sessionId)));
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = widget.colors;
    final AppLocalizations l10n = AppLocalizations.of(context);
    final SyncQueueStatus status = syncQueueStatusOf(ref);
    final Locale locale = Localizations.localeOf(context);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(KiteSpacing.s5),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.syncStatusTitle,
                style: KiteText.titleSm(color: colors.textPrimary),
              ),
              const SizedBox(height: KiteSpacing.s3),
              Text(
                status.isEmpty ? l10n.syncStatusEmpty : l10n.syncStatusIntro,
                style: KiteText.body(color: colors.textSecondary),
              ),
              if (status.pending.isNotEmpty) ...[
                const SizedBox(height: KiteSpacing.s4),
                MonoLabel(
                  l10n.syncStatusSheetQueuedCaption,
                  color: colors.textMuted,
                ),
                for (final PendingSyncOp op in status.pending)
                  _PendingTile(
                    key: ValueKey('sync-pending-${op.id}'),
                    colors: colors,
                    op: op,
                  ),
                const SizedBox(height: KiteSpacing.s4),
                KitePrimaryButton(
                  key: const ValueKey('sync-retry-now'),
                  colors: colors,
                  label: _retrying
                      ? l10n.syncStatusRetrying
                      : l10n.syncStatusRetryNow,
                  onPressed: _retrying ? null : () => unawaited(_retryNow()),
                ),
                if (_notice != null) ...[
                  const SizedBox(height: KiteSpacing.s3),
                  Text(
                    key: const ValueKey('sync-retry-notice'),
                    _noticeText(l10n, _notice!),
                    style: KiteText.note(color: colors.alert),
                  ),
                ],
              ],
              if (status.failedSessions.isNotEmpty) ...[
                const SizedBox(height: KiteSpacing.s4),
                MonoLabel(
                  l10n.syncStatusSheetStoppedCaption,
                  color: colors.textMuted,
                ),
                for (final FailedPublish failed in status.failedSessions)
                  _FailedTile(
                    key: ValueKey('sync-failed-${failed.sessionId}'),
                    colors: colors,
                    failed: failed,
                    locale: locale,
                    onTap: () => _openSession(failed.sessionId),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Una operazione ancora in coda. Tre righe al massimo, tutte fattuali:
/// che cosa è, che cosa resta storto finché non passa, perché l'ultimo
/// tentativo non è riuscito. Nessun tap: da qui non c'è niente da aprire, il
/// riprova è uno solo per tutta la coda.
class _PendingTile extends StatelessWidget {
  const _PendingTile({super.key, required this.colors, required this.op});

  final KiteColors colors;
  final PendingSyncOp op;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Container(
      margin: const EdgeInsets.only(top: KiteSpacing.s3),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairlineSubtle),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // `op.label` e `op.consequence` arrivano dal worker
          // (`sync_service.dart`), unica fonte di quelle due frasi: restano
          // in italiano anche in inglese finché E7 non le porta nell'ARB —
          // meglio di una seconda copia della mappa dei `kind` qui.
          Text(op.label, style: KiteText.body(color: colors.textPrimary)),
          if (op.consequence != null) ...[
            const SizedBox(height: 6),
            Text(
              l10n.syncStatusConsequence(op.consequence!),
              style: KiteText.note(color: colors.textSecondary),
            ),
          ],
          const SizedBox(height: 6),
          if (op.lastError == null)
            Text(
              l10n.syncStatusNeverTried,
              style: KiteText.note(color: colors.textMuted),
            )
          else
            Text(
              op.lastError!,
              style: TextStyle(
                fontFamily: 'IBMPlexMono',
                fontSize: 10.5,
                height: 1.5,
                color: colors.alert,
              ),
            ),
        ],
      ),
    );
  }
}

/// Una pubblicazione in dead-letter. Qui non c'è niente da ritentare in
/// blocco — riprovare o riportare a locale è una scelta per sessione, e vive
/// nel suo dettaglio (E1.6): la riga ci porta.
class _FailedTile extends StatelessWidget {
  const _FailedTile({
    super.key,
    required this.colors,
    required this.failed,
    required this.locale,
    required this.onTap,
  });

  final KiteColors colors;
  final FailedPublish failed;
  final Locale locale;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final String title = AppLocalizations.of(context).syncStatusFailedPublish(
      KiteFormat.dayMonth(locale, failed.startedAt),
    );
    return Semantics(
      button: true,
      label: title,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.only(top: KiteSpacing.s3),
          padding: const EdgeInsets.all(12),
          constraints: const BoxConstraints(minHeight: 48),
          decoration: BoxDecoration(
            border: Border.all(color: colors.hairlineSubtle),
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
                      title,
                      style: KiteText.body(color: colors.textPrimary),
                    ),
                    const SizedBox(height: 6),
                    // `—` quando la riga non porta un motivo: mai una causa
                    // inventata al posto di quella che non è stata scritta.
                    Text(
                      failed.error ?? '—',
                      style: TextStyle(
                        fontFamily: 'IBMPlexMono',
                        fontSize: 10.5,
                        height: 1.5,
                        color: colors.alert,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '›',
                style: TextStyle(
                  fontFamily: 'Archivo',
                  fontSize: 13,
                  color: colors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
