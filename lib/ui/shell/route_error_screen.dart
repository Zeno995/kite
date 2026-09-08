/// Pagina d'errore del router (A108). Sostituisce l'error screen di default
/// di go_router, il cui unico bottone naviga su `/` — rotta che in questa
/// app non esiste (`KiteRoutes` parte da `/home`): l'utente restava bloccato.
library;

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../foundation/tokens.dart';
import '../foundation/typography.dart';
import '../foundation/widgets/kite_buttons.dart';
import '../foundation/widgets/kite_context.dart';

class KiteRouteErrorScreen extends StatelessWidget {
  const KiteRouteErrorScreen({super.key, required this.onHome});

  final VoidCallback onHome;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final KiteColors colors = context.kiteColors;
    return Scaffold(
      backgroundColor: colors.bgInk,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(KiteSpacing.s5),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.routeNotFound,
                textAlign: TextAlign.center,
                style: KiteText.body(color: colors.textSecondary),
              ),
              const SizedBox(height: KiteSpacing.s5),
              KiteOutlineButton(colors: colors, label: l10n.routeGoHome, onPressed: onHome),
            ],
          ),
        ),
      ),
    );
  }
}
