/// Sheet di conferma della cancellazione account (N140/N237). Tre stati:
/// conferma (richiede di digitare una parola esatta), in volo, esito.
/// Nessuna scorciatoia: il bottone distruttivo resta disabilitato finché la
/// parola non coincide, e l'esito riporta anche la revoca Apple fallita.
///
/// La sheet non si chiude da sola: niente tap sul barrier, niente swipe
/// (`isDismissible: false`, `enableDrag: false`) e `PopScope` che blocca il
/// back mentre la richiesta è in volo. Un'operazione irreversibile che dura
/// secondi non deve poter sparire da sotto le dita: se sparisse, l'account
/// verrebbe cancellato senza che l'utente veda l'esito — compresa
/// l'istruzione per revocare Apple a mano quando il server non ci riesce.
/// Le uscite sono esplicite: "Annulla" prima, "Chiudi" a esito mostrato.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/kite_log.dart';
import '../../../data/remote/account_deletion.dart';
import '../../../l10n/app_localizations.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/mono_label.dart';

/// `true` se l'account è stato cancellato (il chiamante chiude anche la
/// sheet account sottostante), `false` in ogni altro caso.
Future<bool> showDeleteAccountSheet(BuildContext context, KiteColors colors) async {
  final bool? deleted = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: colors.bgRaised,
    isScrollControlled: true,
    // Il drag chiama `Navigator.pop` diretto (BottomSheet.onClosing), quindi
    // `PopScope` da solo non lo ferma: l'unico modo di impedire la chiusura
    // durante la cancellazione è disattivare barrier e swipe qui.
    isDismissible: false,
    enableDrag: false,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) => DeleteAccountSheet(colors: colors),
  );
  return deleted ?? false;
}

class DeleteAccountSheet extends ConsumerStatefulWidget {
  const DeleteAccountSheet({super.key, required this.colors});

  final KiteColors colors;

  @override
  ConsumerState<DeleteAccountSheet> createState() => _DeleteAccountSheetState();
}

class _DeleteAccountSheetState extends ConsumerState<DeleteAccountSheet> {
  final TextEditingController _controller = TextEditingController();
  bool _busy = false;
  AccountDeletionFailure? _failure;
  AccountDeletionResult? _result;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool _confirmed(AppLocalizations l10n) =>
      _controller.text.trim().toUpperCase() == l10n.accountDeleteConfirmWord.toUpperCase();

  Future<void> _delete() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      final AccountDeletionResult result = await deleteAccountAction(ref);
      if (mounted) setState(() => _result = result);
    } on AccountDeletionException catch (e, st) {
      KiteLog.w('account', 'cancellazione account non riuscita (${e.failure})', error: e, stackTrace: st);
      if (mounted) setState(() => _failure = e.failure);
    } catch (e, st) {
      KiteLog.e('account', 'cancellazione account: errore inatteso', error: e, stackTrace: st);
      if (mounted) setState(() => _failure = AccountDeletionFailure.server);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _errorMessage(AppLocalizations l10n, AccountDeletionFailure failure) {
    switch (failure) {
      case AccountDeletionFailure.offline:
      case AccountDeletionFailure.network:
        return l10n.accountDeleteErrorOffline;
      case AccountDeletionFailure.unauthorized:
        return l10n.accountDeleteErrorSession;
      case AccountDeletionFailure.server:
        return l10n.accountDeleteErrorRetry;
    }
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = widget.colors;
    final AppLocalizations l10n = AppLocalizations.of(context);
    final AccountDeletionResult? result = _result;

    return PopScope(
      // Back di sistema (Android, predictive back): consentito finché non è
      // partito nulla, bloccato mentre la function sta lavorando.
      canPop: !_busy,
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            KiteSpacing.s5,
            KiteSpacing.s5,
            KiteSpacing.s5,
            KiteSpacing.s5 + MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: result == null
                ? _confirmView(colors, l10n)
                : _doneView(colors, l10n, result),
          ),
        ),
      ),
    );
  }

  List<Widget> _confirmView(KiteColors colors, AppLocalizations l10n) {
    final AccountDeletionFailure? failure = _failure;
    return [
      Text(l10n.accountDeleteTitle, style: KiteText.titleSm(color: colors.textPrimary)),
      const SizedBox(height: KiteSpacing.s3),
      Text(l10n.accountDeleteBody, style: KiteText.body(color: colors.textSecondary)),
      const SizedBox(height: KiteSpacing.s3),
      Text(l10n.accountDeleteKeepsLocal, style: KiteText.note(color: colors.textMuted)),
      const SizedBox(height: KiteSpacing.s5),
      MonoLabel(l10n.accountDeleteConfirmPrompt(l10n.accountDeleteConfirmWord), color: colors.textMuted),
      const SizedBox(height: 6),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          border: Border.all(color: colors.hairline),
          borderRadius: BorderRadius.circular(KiteRadii.r2),
        ),
        child: TextField(
          key: const ValueKey('delete-account-confirm-field'),
          controller: _controller,
          enabled: !_busy,
          autocorrect: false,
          textCapitalization: TextCapitalization.characters,
          onChanged: (_) => setState(() {}),
          style: TextStyle(fontFamily: 'IBMPlexMono', fontSize: 13.5, color: colors.textPrimary),
          decoration: const InputDecoration(
            isDense: true,
            contentPadding: EdgeInsets.symmetric(vertical: 13),
            border: InputBorder.none,
          ),
        ),
      ),
      if (failure != null) ...[
        const SizedBox(height: KiteSpacing.s3),
        Text(_errorMessage(l10n, failure), style: KiteText.note(color: colors.alert)),
      ],
      const SizedBox(height: KiteSpacing.s5),
      KitePrimaryButton(
        key: const ValueKey('delete-account-confirm-button'),
        colors: colors,
        label: _busy ? l10n.accountDeleteBusy : l10n.accountDeleteButton,
        onPressed: (_busy || !_confirmed(l10n)) ? null : _delete,
      ),
      const SizedBox(height: KiteSpacing.s3),
      // L'unica uscita prima della conferma, visto che barrier e swipe sono
      // disattivati; disabilitata mentre la richiesta è in volo.
      KiteOutlineButton(
        key: const ValueKey('delete-account-cancel-button'),
        colors: colors,
        label: l10n.commonCancel,
        onPressed: _busy ? null : () => Navigator.of(context).pop(false),
      ),
    ];
  }

  List<Widget> _doneView(KiteColors colors, AppLocalizations l10n, AccountDeletionResult result) {
    return [
      Text(l10n.accountDeleteDone, style: KiteText.titleSm(color: colors.textPrimary)),
      const SizedBox(height: KiteSpacing.s3),
      Text(l10n.accountDeleteDoneBody, style: KiteText.body(color: colors.textSecondary)),
      if (!result.appleRevoked) ...[
        const SizedBox(height: KiteSpacing.s3),
        Text(l10n.accountDeleteAppleNotRevoked, style: KiteText.note(color: colors.alert)),
      ],
      const SizedBox(height: KiteSpacing.s5),
      KitePrimaryButton(
        key: const ValueKey('delete-account-close-button'),
        colors: colors,
        label: l10n.accountDeleteClose,
        onPressed: () => Navigator.of(context).pop(true),
      ),
    ];
  }
}
