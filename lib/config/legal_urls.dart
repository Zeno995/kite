/// Unico posto in cui vivono gli URL legali dell'app. Le pagine sono nel
/// repo (`docs/legal/`) e vengono servite staticamente: cambiare hosting
/// significa ricompilare con `--dart-define=KITE_LEGAL_BASE_URL=…`, mai
/// modificare un link sparso nella UI.
///
/// Il default punta a GitHub Pages servito dalla cartella `/docs` del repo
/// (`Settings → Pages → branch main, folder /docs`), che espone
/// `docs/legal/privacy.html` come `…/kite/legal/privacy.html`.
library;

abstract final class LegalUrls {
  static const String baseUrl = String.fromEnvironment(
    'KITE_LEGAL_BASE_URL',
    defaultValue: 'https://enzocorsiero.github.io/kite/legal',
  );

  /// Indirizzo del titolare, identico a quello stampato nelle pagine
  /// (`test/legal/legal_docs_test.dart` lo verifica). Sostituirlo qui e
  /// nelle tre pagine se si passa a un indirizzo dedicato.
  static const String supportEmail = 'corsiero.enzo@gmail.com';

  /// Data di ultimo aggiornamento dei testi, in ISO: compare in ogni pagina
  /// e nella riga "Privacy e termini" del Profilo (E9.5).
  static const String lastUpdated = '2026-09-05';

  static Uri get privacy => Uri.parse('$baseUrl/privacy.html');
  static Uri get terms => Uri.parse('$baseUrl/terms.html');
  static Uri get support => Uri.parse('$baseUrl/support.html');
}
