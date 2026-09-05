/// Unica schermata di una build release compilata senza backend (A46). Non è
/// una schermata di prodotto: non ha navigazione, non ha retry — l'unica
/// azione possibile è ricompilare. Copy in italiano hardcoded di proposito:
/// la vede solo chi distribuisce la build, mai un utente App Store (E7 non
/// la localizza).
library;

import 'package:flutter/material.dart';

import '../foundation/theme.dart';
import '../foundation/tokens.dart';
import '../foundation/typography.dart';
import '../foundation/widgets/kite_context.dart';

class MisconfiguredBuildApp extends StatelessWidget {
  const MisconfiguredBuildApp({super.key});

  static const String title = 'Build non configurata';
  static const String body =
      'Questa build è stata compilata senza SUPABASE_URL e SUPABASE_ANON_KEY: '
      'login, feed, meteo e sync non possono funzionare. Non è un problema di rete.\n\n'
      'Ricompila con scripts/deploy_adhoc.sh oppure con '
      'flutter build ipa --release --dart-define-from-file=.env.app '
      '(mai Product > Archive da Xcode senza prima rigenerare Generated.xcconfig).';

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Kite',
      theme: kiteLightTheme,
      darkTheme: kiteDarkTheme,
      themeMode: ThemeMode.system,
      home: Builder(
        builder: (BuildContext context) {
          final KiteColors colors = context.kiteColors;
          return Scaffold(
            backgroundColor: colors.bgInk,
            body: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(KiteSpacing.s5),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(title, style: KiteText.titleSm(color: colors.textPrimary)),
                    const SizedBox(height: KiteSpacing.s3),
                    Text(body, style: KiteText.body(color: colors.textSecondary)),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
