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

import '../../../data/community/profile_repository.dart';
import '../tokens.dart';
import '../typography.dart';
import 'kite_context.dart';
import 'login_sheet.dart';
import 'mono_label.dart';

const List<(String, String)> _kReportReasons = [
  ('spam', 'Spam'),
  ('abuse', 'Comportamento offensivo'),
  ('fake_data', 'Dati falsi'),
  ('other', 'Altro'),
];

/// Opens the "⋯" sheet for [targetKind] (`'session'`/`'comment'`)
/// [targetId] authored by [targetUserId]. [onBlocked] fires after a
/// successful block — callers use it to refresh whatever list is currently
/// showing that user's content (contract: "dopo block → refresh feed").
Future<void> showReportOrBlockSheet(
  BuildContext context,
  WidgetRef ref, {
  required String targetKind,
  required String targetId,
  required String targetUserId,
  VoidCallback? onBlocked,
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
      onBlocked: onBlocked,
    ),
  );
}

class ReportBlockSheet extends ConsumerStatefulWidget {
  const ReportBlockSheet({
    super.key,
    required this.targetKind,
    required this.targetId,
    required this.targetUserId,
    this.onBlocked,
  });

  final String targetKind;
  final String targetId;
  final String targetUserId;
  final VoidCallback? onBlocked;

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
    if (_busy) return;
    final bool signedIn = await ensureSignedIn(context, ref);
    if (!signedIn || !mounted) return;
    setState(() => _busy = true);
    try {
      await reportAction(ref, targetKind: widget.targetKind, targetId: widget.targetId, reason: reason);
      if (mounted) Navigator.of(context).pop();
      _toast('Segnalazione inviata.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmBlock() async {
    if (_busy) return;
    final bool signedIn = await ensureSignedIn(context, ref);
    if (!signedIn || !mounted) return;
    final KiteColors colors = context.kiteColors;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: colors.bgRaised,
        title: Text('Blocca utente', style: KiteText.titleSm(color: colors.textPrimary)),
        content: Text(
          'Non vedrai più i suoi contenuti. Puoi sbloccarlo in seguito dalle impostazioni.',
          style: KiteText.body(color: colors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('Annulla', style: KiteText.body(color: colors.textTertiary)),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text('Blocca', style: KiteText.body(color: colors.alert)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await blockAction(ref, widget.targetUserId);
      widget.onBlocked?.call();
      if (mounted) Navigator.of(context).pop();
      _toast('Utente bloccato.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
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
                  MonoLabel('Azioni', color: colors.textTertiary),
                  const SizedBox(height: KiteSpacing.s3),
                  _SheetRow(
                    colors: colors,
                    label: 'Segnala',
                    onTap: () => setState(() => _mode = _Mode.reasons),
                  ),
                  _SheetRow(
                    colors: colors,
                    label: 'Blocca utente',
                    destructive: true,
                    onTap: _busy ? null : _confirmBlock,
                  ),
                ]
              : [
                  MonoLabel('Motivo della segnalazione', color: colors.textTertiary),
                  const SizedBox(height: KiteSpacing.s3),
                  for (final (String reason, String label) in _kReportReasons)
                    _SheetRow(
                      colors: colors,
                      label: label,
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
