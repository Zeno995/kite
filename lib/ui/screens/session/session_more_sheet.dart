library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/kite_log.dart';
import '../../../data/session_delete_action.dart';
import '../../../l10n/app_localizations.dart';
import '../../../export/session_export.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../shell/router.dart';
import 'track_edit_sheet.dart';

Future<void> showSessionMoreSheet(
  BuildContext context,
  WidgetRef ref, {
  required String sessionId,
  required bool published,
  required bool hasRaw,
}) {
  final AppLocalizations l10n = AppLocalizations.of(context);
  final KiteColors colors = context.kiteColors;
  return showModalBottomSheet<void>(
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
            MonoLabel(
              l10n.sessionCaption,
              color: colors.textMuted,
              uppercase: false,
            ),
            const SizedBox(height: KiteSpacing.s3),
            SessionSheetRow(
              rowKey: const ValueKey('session-edit-track-row'),
              colors: colors,
              label: l10n.sessionEditTrack,
              subtitle: published
                  ? l10n.sessionEditTrackPublishedNote
                  : (hasRaw ? null : l10n.sessionEditTrackUnavailableNote),
              onTap: (published || !hasRaw)
                  ? null
                  : () async {
                      Navigator.of(sheetContext).pop();
                      await showTrackEditSheet(context, ref, sessionId: sessionId);
                    },
            ),
            SessionSheetRow(
              rowKey: const ValueKey('session-export-row'),
              colors: colors,
              label: l10n.sessionExport,
              onTap: () async {
                Navigator.of(sheetContext).pop();
                try {
                  await exportSessionAction(ref, sessionId);
                } catch (e, st) {
                  KiteLog.w(
                    'session',
                    'exportSessionAction($sessionId) fallita',
                    error: e,
                    stackTrace: st,
                  );
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text(l10n.sessionExportFailed, style: KiteText.note(color: colors.textPrimary)),
                      backgroundColor: colors.bgRaised,
                    ));
                  }
                }
              },
            ),
            SessionSheetRow(
              rowKey: const ValueKey('session-delete-row'),
              colors: colors,
              label: l10n.sessionDelete,
              destructive: true,
              onTap: () async {
                Navigator.of(sheetContext).pop();
                await confirmAndDeleteSession(context, ref, sessionId: sessionId, published: published);
              },
            ),
          ],
        ),
      ),
    ),
  );
}

Future<bool> confirmAndDeleteSession(
  BuildContext context,
  WidgetRef ref, {
  required String sessionId,
  required bool published,
  bool leaveScreen = true,
}) async {
  final AppLocalizations l10n = AppLocalizations.of(context);
  final KiteColors colors = context.kiteColors;
  final bool? ok = await showDialog<bool>(
    context: context,
    builder: (BuildContext d) => AlertDialog(
      backgroundColor: colors.bgRaised,
      title: Text(l10n.sessionDelete, style: KiteText.titleSm(color: colors.textPrimary)),
      content: Text(
        published ? l10n.sessionDeleteBodyPublished : l10n.sessionDeleteBody,
        style: KiteText.body(color: colors.textSecondary),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(d).pop(false), child: Text(l10n.commonCancel, style: KiteText.body(color: colors.textMuted))),
        TextButton(onPressed: () => Navigator.of(d).pop(true), child: Text(l10n.commonDelete, style: KiteText.body(color: colors.alert))),
      ],
    ),
  );
  if (ok != true || !context.mounted) return false;
  try {
    await deleteSessionAction(ref, sessionId);
  } catch (e, st) {
    KiteLog.w(
      'session',
      'deleteSessionAction($sessionId) fallita',
      error: e,
      stackTrace: st,
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(l10n.sessionDeleteFailed, style: KiteText.note(color: colors.textPrimary)),
        backgroundColor: colors.bgRaised,
      ));
    }
    return false;
  }
  if (leaveScreen && context.mounted) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(KiteRoutes.home);
    }
  }
  return true;
}

class SessionSheetRow extends StatelessWidget {
  const SessionSheetRow({
    super.key,
    required this.rowKey,
    required this.colors,
    required this.label,
    required this.onTap,
    this.subtitle,
    this.destructive = false,
  });

  final Key rowKey;
  final KiteColors colors;
  final String label;
  final String? subtitle;
  final VoidCallback? onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      child: InkWell(
        key: rowKey,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          alignment: Alignment.centerLeft,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: TextStyle(fontFamily: 'Archivo', fontWeight: FontWeight.w500, fontSize: 13.5,
                  color: onTap == null ? colors.textMuted : (destructive ? colors.alert : colors.textPrimary))),
              if (subtitle != null) Text(subtitle!, style: KiteText.note(color: colors.textMuted)),
            ],
          ),
        ),
      ),
    );
  }
}
