/// STUB — S11 Paywall (ui-spec §3 11.1). Rewritten in place by the S11
/// screen-agent; class name below is frozen (referenced by `router.dart`,
/// pushed as a fullscreen-dialog route).
library;

import 'package:flutter/material.dart';

import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';

final class PaywallScreen extends StatelessWidget {
  const PaywallScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: MonoLabel(
          'PaywallScreen',
          color: context.kiteColors.textPrimary,
        ),
      ),
    );
  }
}
