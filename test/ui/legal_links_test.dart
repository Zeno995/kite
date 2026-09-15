import 'package:flutter_test/flutter_test.dart';
import 'package:kite/config/legal_urls.dart';
import 'package:kite/ui/foundation/widgets/legal_links.dart';

void main() {
  group('buildSupportMailto', () {
    test('produce un mailto con oggetto e corpo percent-encoded', () {
      final Uri uri = buildSupportMailto(
        email: 'support@example.com',
        subject: 'Kite — supporto',
        body: 'Ciao,\nnon vedo la sessione di ieri.\n\n---\nKite v1.0.0 (3)',
      );
      expect(uri.scheme, 'mailto');
      expect(uri.path, 'support@example.com');
      // Uri.decodeComponent riporta esattamente ciò che l'utente vedrà
      // aprendo Mail: nessun `+` al posto degli spazi, nessun a-capo perso.
      expect(uri.queryParameters['subject'], 'Kite — supporto');
      expect(uri.queryParameters['body'], contains('non vedo la sessione di ieri.'));
      expect(uri.queryParameters['body'], contains('Kite v1.0.0 (3)'));
      expect(uri.toString(), isNot(contains(' ')));
      expect(uri.toString(), isNot(contains('+')));
    });

    test('il default punta all indirizzo pubblicato nelle pagine legali', () {
      final Uri uri = buildSupportMailto(
        email: LegalUrls.supportEmail,
        subject: 'x',
        body: 'y',
      );
      expect(uri.path, LegalUrls.supportEmail);
    });
  });

  test('LegalUrls.published è vero quando c è una base url', () {
    expect(LegalUrls.published, LegalUrls.baseUrl.isNotEmpty);
  });
}
