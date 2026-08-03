/// STUB — S1 Onboarding (ui-spec §3 1.1-1.4). Rewritten in place by the S1
/// screen-agent; class name below is frozen (referenced by `router.dart`).
library;

import 'package:flutter/material.dart';

import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';

final class OnboardingFlow extends StatelessWidget {
  const OnboardingFlow({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: MonoLabel(
          'OnboardingFlow',
          color: context.kiteColors.textPrimary,
        ),
      ),
    );
  }
}
