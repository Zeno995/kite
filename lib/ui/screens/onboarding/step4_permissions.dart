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
    required this.locationOn,
    required this.notificationsOn,
    required this.healthOn,
    required this.onNotificationsChanged,
    required this.onHealthChanged,
    required this.onFinish,
    required this.onBack,
  });

  final KiteColors colors;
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
          const SizedBox(height: KiteSpacing.s8 - 4),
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
