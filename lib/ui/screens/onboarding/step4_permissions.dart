/// 1.4 Permissions (ui-spec §3 1.4) — "reason before ask": plain-language
/// justification before the (real, native-layer) iOS permission prompts.
/// This screen only records the user's stated intent; it never calls a
/// platform permission API itself. No SKIP here — matches the mockup, which
/// draws no skip affordance on this screen (unlike 1.2/1.3).
library;

import 'package:flutter/material.dart';

import '../../foundation/icons.dart';
import '../../foundation/tokens.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/kite_toggle.dart';
import 'onboarding_common.dart';

class PermissionsStep extends StatelessWidget {
  const PermissionsStep({
    super.key,
    required this.colors,
    required this.displayName,
    required this.onDisplayNameChanged,
    required this.locationOn,
    required this.notificationsOn,
    required this.healthOn,
    required this.onNotificationsChanged,
    required this.onHealthChanged,
    required this.onFinish,
    required this.onBack,
  });

  final KiteColors colors;

  /// T12 — `KitePreferences.displayName`, synced to `profiles` on first
  /// login. Empty stays empty (never forced) — the display-name gap
  /// documented elsewhere in this codebase (`profile_screen.dart`'s own
  /// library doc comment) is now optionally closable right here.
  final String displayName;
  final ValueChanged<String> onDisplayNameChanged;
  final bool locationOn;
  final bool notificationsOn;
  final bool healthOn;
  final ValueChanged<bool> onNotificationsChanged;
  final ValueChanged<bool> onHealthChanged;
  final VoidCallback onFinish;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return OnboardingScaffold(
      colors: colors,
      step: 4,
      onBack: onBack,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Three permissions, three reasons',
            style: onboardingH1(color: colors.textPrimary),
          ),
          const SizedBox(height: KiteSpacing.s6),
          _NameField(
            colors: colors,
            value: displayName,
            onChanged: onDisplayNameChanged,
          ),
          const SizedBox(height: KiteSpacing.s6),
          _PermissionCard(
            colors: colors,
            icon: KiteIcon.gpsLock(color: colors.ok, size: 22),
            title: 'Location — always',
            body:
                'So a session started on the Watch keeps recording when '
                'your phone is in the van. Required for reliability.',
            value: locationOn,
            // Required for reliability (mockup justification copy) — not
            // user-toggleable, unlike the two optional permissions below.
            onChanged: null,
          ),
          const SizedBox(height: KiteSpacing.s3),
          _PermissionCard(
            colors: colors,
            icon: OnboardingIcons.bell(color: colors.measure, size: 22),
            title: 'Notifications',
            body:
                'Wind alerts for your spot and nothing else. No streak '
                'nagging, no "your friends are riding".',
            value: notificationsOn,
            onChanged: onNotificationsChanged,
          ),
          const SizedBox(height: KiteSpacing.s3),
          _PermissionCard(
            colors: colors,
            icon: OnboardingIcons.heart(color: colors.alert, size: 22),
            title: 'Apple Health',
            body:
                'Optional. Writes sessions as workouts and reads heart '
                'rate. Everything works without it.',
            value: healthOn,
            onChanged: onHealthChanged,
          ),
          const SizedBox(height: KiteSpacing.s6 + 2),
          OnboardingReliabilityNote(colors: colors),
        ],
      ),
      footer: KitePrimaryButton(
        colors: colors,
        label: 'Start riding',
        onPressed: onFinish,
      ),
    );
  }
}

class _PermissionCard extends StatelessWidget {
  const _PermissionCard({
    required this.colors,
    required this.icon,
    required this.title,
    required this.body,
    required this.value,
    required this.onChanged,
  });

  final KiteColors colors;
  final Widget icon;
  final String title;
  final String body;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(width: 22, height: 22, child: icon),
              const SizedBox(width: KiteSpacing.s3),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontFamily: 'Archivo',
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              KiteToggle(colors: colors, value: value, onChanged: onChanged),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            body,
            style: TextStyle(
              fontFamily: 'Archivo',
              fontWeight: FontWeight.w400,
              fontSize: 12,
              height: 1.5,
              color: colors.textSecondary,
            ),
          ),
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
          hintText: 'Your name (optional)',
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
