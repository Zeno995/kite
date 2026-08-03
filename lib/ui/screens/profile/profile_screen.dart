/// STUB — S11 Profile & settings (ui-spec §3 10.1). Rewritten in place by
/// the S11 screen-agent; class name below is frozen (referenced by
/// `router.dart`).
library;

import 'package:flutter/material.dart';

import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';

final class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: MonoLabel(
          'ProfileScreen',
          color: context.kiteColors.textPrimary,
        ),
      ),
    );
  }
}
