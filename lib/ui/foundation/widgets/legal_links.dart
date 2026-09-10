/// Link legali e supporto: l'unico posto da cui l'app apre un URL esterno.
///
/// [urlOpenerProvider] è il seam: in produzione è `url_launcher`, nei test è
/// una funzione che registra gli URI (nessun canale di piattaforma in un
/// widget test). Se l'apertura fallisce lo diciamo mostrando l'URL, così
/// l'utente può copiarlo — mai un tap che non fa niente.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../config/legal_urls.dart';
import '../../../core/kite_log.dart';
import '../../../data/support_providers.dart';
import '../../../l10n/app_localizations.dart';
import '../tokens.dart';
import '../typography.dart';
import 'kite_buttons.dart';
import 'kite_context.dart';
import 'mono_label.dart';

typedef UrlOpener = Future<bool> Function(Uri url);

Future<bool> _launchExternal(Uri url) =>
    launchUrl(url, mode: LaunchMode.externalApplication);

final urlOpenerProvider = Provider<UrlOpener>((ref) => _launchExternal);

/// `mailto:` con oggetto e corpo percent-encoded. Costruito a mano e non con
/// `Uri(queryParameters: …)`: quello codifica gli spazi come `+`, che Mail
/// mostra letteralmente dentro il testo.
Uri buildSupportMailto({
  required String email,
  required String subject,
  required String body,
}) {
  return Uri.parse(
    'mailto:$email'
    '?subject=${Uri.encodeComponent(subject)}'
    '&body=${Uri.encodeComponent(body)}',
  );
}

Future<void> openExternal(BuildContext context, WidgetRef ref, Uri url) async {
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  final AppLocalizations l10n = AppLocalizations.of(context);
  final KiteColors colors = context.kiteColors;
  bool ok = false;
  try {
    ok = await ref.read(urlOpenerProvider)(url);
  } catch (e, st) {
    KiteLog.w('legal', 'apertura di $url non riuscita', error: e, stackTrace: st);
  }
  if (ok) return;
  messenger
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: Text(
          l10n.legalOpenFailed(url.toString()),
          style: KiteText.note(color: colors.textPrimary),
        ),
        backgroundColor: colors.bgRaised,
      ),
    );
}

/// Riga "Informativa · Termini" riusata dalla sheet del Profilo e dalla
/// login sheet (E9.6). Non renderizza nulla se i documenti non sono
/// pubblicati in questa build.
class LegalLinksRow extends ConsumerWidget {
  const LegalLinksRow({super.key, required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!LegalUrls.published) return const SizedBox.shrink();
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Wrap(
      spacing: KiteSpacing.s4,
      runSpacing: KiteSpacing.s2,
      children: [
        _LegalLink(
          key: const ValueKey('legal-link-privacy'),
          colors: colors,
          label: l10n.legalPrivacyLink,
          url: LegalUrls.privacy,
        ),
        _LegalLink(
          key: const ValueKey('legal-link-terms'),
          colors: colors,
          label: l10n.legalTermsLink,
          url: LegalUrls.terms,
        ),
      ],
    );
  }
}

class _LegalLink extends ConsumerWidget {
  const _LegalLink({super.key, required this.colors, required this.label, required this.url});

  final KiteColors colors;
  final String label;
  final Uri url;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Semantics(
      button: true,
      link: true,
      label: label,
      child: InkWell(
        onTap: () => openExternal(context, ref, url),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          alignment: Alignment.centerLeft,
          child: Text(
            label,
            style: KiteText.body(color: colors.textPrimary).copyWith(
              decoration: TextDecoration.underline,
              decorationColor: colors.hairlineStrong,
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showLegalSheet(BuildContext context, KiteColors colors) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: colors.bgRaised,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) {
      final AppLocalizations l10n = AppLocalizations.of(sheetContext);
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(KiteSpacing.s5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.legalSheetTitle, style: KiteText.titleSm(color: colors.textPrimary)),
              const SizedBox(height: KiteSpacing.s3),
              Text(
                l10n.legalUpdated(LegalUrls.lastUpdated),
                style: KiteText.note(color: colors.textTertiary),
              ),
              const SizedBox(height: KiteSpacing.s4),
              if (LegalUrls.published)
                LegalLinksRow(colors: colors)
              else
                Text(
                  l10n.legalUnavailable(LegalUrls.supportEmail),
                  style: KiteText.body(color: colors.textSecondary),
                ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> showSupportSheet(BuildContext context, KiteColors colors) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: colors.bgRaised,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) => _SupportSheet(colors: colors),
  );
}

class _SupportSheet extends ConsumerWidget {
  const _SupportSheet({required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    // `—` finché la diagnostica non è pronta (o se fallisce): mai un numero
    // di sessioni in coda inventato.
    final String diagnostics = ref.watch(supportDiagnosticsProvider).when(
          data: (String value) => value,
          loading: () => '—',
          error: (Object e, StackTrace st) {
            KiteLog.w('legal', 'diagnostica di supporto non disponibile', error: e, stackTrace: st);
            return '—';
          },
        );
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(KiteSpacing.s5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.supportSheetTitle, style: KiteText.titleSm(color: colors.textPrimary)),
            const SizedBox(height: KiteSpacing.s3),
            Text(
              l10n.supportReplyPolicy(LegalUrls.supportEmail),
              style: KiteText.body(color: colors.textSecondary),
            ),
            const SizedBox(height: KiteSpacing.s4),
            MonoLabel(l10n.supportDiagnosticsLabel, color: colors.textTertiary),
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                border: Border.all(color: colors.hairlineSubtle),
                borderRadius: BorderRadius.circular(KiteRadii.r2),
              ),
              child: Text(
                diagnostics,
                style: TextStyle(fontFamily: 'IBMPlexMono', fontSize: 10.5, height: 1.5, color: colors.textSecondary),
              ),
            ),
            const SizedBox(height: KiteSpacing.s4),
            KitePrimaryButton(
              key: const ValueKey('support-email-button'),
              colors: colors,
              label: l10n.supportEmailButton,
              onPressed: () => openExternal(
                context,
                ref,
                buildSupportMailto(
                  email: LegalUrls.supportEmail,
                  subject: l10n.supportMailSubject,
                  body: '\n\n---\n$diagnostics',
                ),
              ),
            ),
            if (LegalUrls.published) ...[
              const SizedBox(height: KiteSpacing.s3),
              _LegalLink(
                key: const ValueKey('support-faq-link'),
                colors: colors,
                label: l10n.supportFaqLink,
                url: LegalUrls.support,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
