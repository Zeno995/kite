/// Report/block bottom sheet (T12) — the "⋯" action on a feed post or
/// comment. Two entries: "Segnala" (opens the 4 reason chips — spam/abuse/
/// fake_data/other, `reports.reason`'s own CHECK, T4) and "Blocca utente"
/// (confirm dialog, then `blocked_users` insert). Shared across
/// `feed_screen.dart`/`post_detail_screen.dart` and the mini profile sheet
/// rather than duplicated per screen — same "shared UI lives in
/// foundation/widgets" convention `login_sheet.dart` already established.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/kite_log.dart';
import '../../../data/community/profile_repository.dart' show reportAction;
import '../../../l10n/app_localizations.dart';
import '../tokens.dart';
import '../typography.dart';
import 'kite_context.dart';
import 'login_sheet.dart';
import 'mono_label.dart';

/// Motivi ammessi dal server (`_kValidReasons` in `profile_repository.dart`):
/// valori wire, non copy. La label esce dall'ARB (E7.5).
const List<String> _kReportReasons = ['spam', 'abuse', 'fake_data', 'other'];

String _reasonLabel(AppLocalizations l10n, String reason) => switch (reason) {
  'spam' => l10n.reportReasonSpam,
  'abuse' => l10n.reportReasonAbuse,
  'fake_data' => l10n.reportReasonFakeData,
  'other' => l10n.reportReasonOther,
  _ => reason,
};

/// Opens the "⋯" sheet for [targetKind] (`'session'`/`'comment'`)
/// [targetId] authored by [targetUserId]. [onBlock] performs the block
/// itself — **required**, not optional: this sheet has no built-in idea of
/// "block", it only calls whatever [onBlock] does. Every caller must pass
/// `feed_providers.dart`'s `blockUserAndRefreshFeed` (never
/// `profile_repository.dart`'s bare `blockAction`), which both performs the
/// remote block *and* refreshes every cache the block affects (contract:
/// "dopo block → refresh feed") — see that function's own doc comment (fix
/// round 1, Critical 1: a missing/incomplete refresh here is exactly the bug
/// that shipped in the first pass, discovered via the mini profile sheet's
/// block path having no refresh wired at all).
Future<void> showReportOrBlockSheet(
  BuildContext context,
  WidgetRef ref, {
  required String targetKind,
  required String targetId,
  required String targetUserId,
  required Future<void> Function() onBlock,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: context.kiteColors.bgRaised,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) => ReportBlockSheet(
      targetKind: targetKind,
      targetId: targetId,
      targetUserId: targetUserId,
      onBlock: onBlock,
    ),
  );
}

class ReportBlockSheet extends ConsumerStatefulWidget {
  const ReportBlockSheet({
    super.key,
    required this.targetKind,
    required this.targetId,
    required this.targetUserId,
    required this.onBlock,
  });

  final String targetKind;
  final String targetId;
  final String targetUserId;
  final Future<void> Function() onBlock;

  @override
  ConsumerState<ReportBlockSheet> createState() => _ReportBlockSheetState();
}

enum _Mode { menu, reasons }

class _ReportBlockSheetState extends ConsumerState<ReportBlockSheet> {
  _Mode _mode = _Mode.menu;
  bool _busy = false;

  void _toast(String text) {
    if (!mounted) return;
    final KiteColors colors = context.kiteColors;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(text, style: KiteText.note(color: colors.textPrimary)),
          backgroundColor: colors.bgRaised,
        ),
      );
  }

  Future<void> _submitReport(String reason) async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    if (_busy) return;
    final bool signedIn = await ensureSignedIn(context, ref);
    if (!signedIn || !mounted) return;
    setState(() => _busy = true);
    try {
      await reportAction(ref, targetKind: widget.targetKind, targetId: widget.targetId, reason: reason);
      if (mounted) Navigator.of(context).pop();
      _toast(l10n.reportSent);
    } catch (e, st) {
      // Fix round 1, Important 3 — no silent failure: a network/RLS error
      // here used to leave the sheet just... sitting there with no
      // feedback, same class of bug as the other unguarded mutations this
      // round fixes (`login_sheet.dart`'s `_showRetry` is the established
      // pattern this mirrors, minus the retry action — resubmitting is just
      // tapping the same reason chip again).
      KiteLog.w('report', 'invio segnalazione fallito', error: e, stackTrace: st);
      if (mounted) _toast(l10n.reportFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmBlock() async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    if (_busy) return;
    final bool signedIn = await ensureSignedIn(context, ref);
    if (!signedIn || !mounted) return;
    final KiteColors colors = context.kiteColors;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: colors.bgRaised,
        title: Text(l10n.blockUserTitle, style: KiteText.titleSm(color: colors.textPrimary)),
        content: Text(
          l10n.blockUserBody,
          style: KiteText.body(color: colors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.commonCancel, style: KiteText.body(color: colors.textMuted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.commonBlock, style: KiteText.body(color: colors.alert)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.onBlock();
      if (mounted) Navigator.of(context).pop();
      _toast(l10n.userBlocked);
    } catch (e, st) {
      // Fix round 1, Important 3 — same reasoning as `_submitReport`'s
      // identical catch.
      KiteLog.w('block', 'blocco utente fallito', error: e, stackTrace: st);
      if (mounted) _toast(l10n.blockFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final KiteColors colors = context.kiteColors;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          KiteSpacing.s5,
          KiteSpacing.s5,
          KiteSpacing.s5,
          KiteSpacing.s5,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: _mode == _Mode.menu
              ? [
                  MonoLabel(
                    l10n.reportBlockActionsCaption,
                    color: colors.textMuted,
                    uppercase: false,
                  ),
                  const SizedBox(height: KiteSpacing.s3),
                  _SheetRow(
                    colors: colors,
                    label: l10n.reportUser,
                    onTap: () => setState(() => _mode = _Mode.reasons),
                  ),
                  _SheetRow(
                    colors: colors,
                    label: l10n.blockUserTitle,
                    destructive: true,
                    onTap: _busy ? null : _confirmBlock,
                  ),
                ]
              : [
                  MonoLabel(
                    l10n.reportReasonCaption,
                    color: colors.textMuted,
                    uppercase: false,
                  ),
                  const SizedBox(height: KiteSpacing.s3),
                  for (final String reason in _kReportReasons)
                    _SheetRow(
                      colors: colors,
                      label: _reasonLabel(l10n, reason),
                      onTap: _busy ? null : () => _submitReport(reason),
                    ),
                ],
        ),
      ),
    );
  }
}

class _SheetRow extends StatelessWidget {
  const _SheetRow({
    required this.colors,
    required this.label,
    required this.onTap,
    this.destructive = false,
  });

  final KiteColors colors;
  final String label;
  final VoidCallback? onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          alignment: Alignment.centerLeft,
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'Archivo',
              fontWeight: FontWeight.w500,
              fontSize: 13.5,
              color: destructive ? colors.alert : colors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}
