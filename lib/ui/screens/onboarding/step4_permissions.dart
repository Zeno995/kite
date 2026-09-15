/// 1.4 Permissions — "reason before ask", riscritto per dire il vero
/// (A70/N242): su iOS l'app iPhone non chiede alcun permesso di sistema. Le
/// due autorizzazioni reali (CoreLocation when-in-use e HealthKit workout)
/// vengono richieste dall'app Watch al primo Start (ios/KiteWatch/
/// AppModel.swift `start`). HealthKit non è opzionale: la HKWorkoutSession è
/// ciò che mantiene attivo il GPS in background sul Watch. Nessuna card
/// Notifications: non esiste infrastruttura push (arriva con gli alert
/// vento, E10). Niente toggle: un interruttore che non comanda nulla è una
/// consent UI decorativa.
///
/// Dove [hasWatch] è `false` (N214) non si chiede nulla: non c'è Watch, non
/// c'è CoreLocation, non c'è HealthKit. Una sola card spiega cosa funziona
/// comunque (feed, classifiche, previsioni, attrezzatura) invece delle due
/// card di permesso.
library;

import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../foundation/icons.dart';
import '../../foundation/tokens.dart';
import '../../foundation/widgets/kite_buttons.dart';
import 'onboarding_common.dart';

class PermissionsStep extends StatelessWidget {
  const PermissionsStep({
    super.key,
    required this.colors,
    required this.hasWatch,
    required this.displayName,
    required this.onDisplayNameChanged,
    required this.onFinish,
    required this.onBack,
  });

  final KiteColors colors;

  /// `false` dove non esiste una sorgente di sessioni (N209/N214): la copy
  /// non può promettere un Apple Watch che l'utente non userà.
  final bool hasWatch;

  /// T12 — `KitePreferences.displayName`, synced to `profiles` on first
  /// login. Empty stays empty (never forced) — the display-name gap
  /// documented elsewhere in this codebase (`profile_screen.dart`'s own
  /// library doc comment) is now optionally closable right here.
  final String displayName;
  final ValueChanged<String> onDisplayNameChanged;
  final VoidCallback onFinish;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return OnboardingScaffold(
      colors: colors,
      step: 4,
      onBack: onBack,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            hasWatch ? l10n.onboardingPermissionsTitle : l10n.onboardingPermissionsTitleNoWatch,
            style: onboardingH1(color: colors.textPrimary),
          ),
          const SizedBox(height: KiteSpacing.s6),
          _NameField(colors: colors, value: displayName, onChanged: onDisplayNameChanged),
          const SizedBox(height: KiteSpacing.s6),
          if (hasWatch) ...<Widget>[
            _PermissionCard(
              colors: colors,
              icon: KiteIcon.gpsLock(color: colors.ok, size: 22),
              title: l10n.onboardingPermissionsLocationTitle,
              body: l10n.onboardingPermissionsLocationBody,
            ),
            const SizedBox(height: KiteSpacing.s3),
            _PermissionCard(
              colors: colors,
              icon: OnboardingIcons.heart(color: colors.alert, size: 22),
              title: l10n.onboardingPermissionsHealthTitle,
              body: l10n.onboardingPermissionsHealthBody,
            ),
            const SizedBox(height: KiteSpacing.s6 + 2),
            OnboardingReliabilityNote(colors: colors),
          ] else
            _PermissionCard(
              colors: colors,
              icon: KiteIcon.community(color: colors.measure, size: 22),
              title: l10n.onboardingPermissionsNoWatchCardTitle,
              body: l10n.onboardingPermissionsNoWatchCardBody,
            ),
        ],
      ),
      footer: KitePrimaryButton(colors: colors, label: l10n.onboardingPermissionsFinish, onPressed: onFinish),
    );
  }
}

/// Info card: icona + titolo + spiegazione. Nessun toggle (vedi doc di
/// libreria).
class _PermissionCard extends StatelessWidget {
  const _PermissionCard({required this.colors, required this.icon, required this.title, required this.body});

  final KiteColors colors;
  final Widget icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(border: Border.all(color: colors.hairline), borderRadius: BorderRadius.circular(KiteRadii.r2)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            SizedBox(width: 22, height: 22, child: icon),
            const SizedBox(width: KiteSpacing.s3),
            Expanded(child: Text(title, style: TextStyle(fontFamily: 'Archivo', fontWeight: FontWeight.w600, fontSize: 15, color: colors.textPrimary))),
          ]),
          const SizedBox(height: 10),
          Text(body, style: TextStyle(fontFamily: 'Archivo', fontWeight: FontWeight.w400, fontSize: 12, height: 1.5, color: colors.textSecondary)),
        ],
      ),
    );
  }
}

/// T12 — free-text display name (`KitePreferences.displayName`), optional
/// (empty stays empty, never blocks `Start riding`). Same bordered-
/// container language `step3_home_spot.dart`'s `_SearchField` uses, minus
/// the leading icon (nothing in `icons.dart`'s frozen set fits "name"). A
/// `StatefulWidget` owning its own controller (initialized once from
/// [value], disposed on teardown) — same reasoning
/// `step3_home_spot.dart`'s `_HomeSpotStepState` gives for its own
/// `TextEditingController`, avoiding a fresh throwaway controller (and the
/// cursor/leak issues that comes with) on every rebuild.
class _NameField extends StatefulWidget {
  const _NameField({required this.colors, required this.value, required this.onChanged});

  final KiteColors colors;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  State<_NameField> createState() => _NameFieldState();
}

class _NameFieldState extends State<_NameField> {
  late final TextEditingController _controller = TextEditingController(text: widget.value);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = widget.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: TextField(
        controller: _controller,
        onChanged: widget.onChanged,
        style: TextStyle(
          fontFamily: 'Archivo',
          fontWeight: FontWeight.w400,
          fontSize: 13.5,
          color: colors.textPrimary,
        ),
        decoration: InputDecoration(
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
          border: InputBorder.none,
          hintText: AppLocalizations.of(context).onboardingPermissionsNameHint,
          hintStyle: TextStyle(
            fontFamily: 'Archivo',
            fontWeight: FontWeight.w400,
            fontSize: 13.5,
            color: colors.textTertiary,
          ),
        ),
      ),
    );
  }
}
