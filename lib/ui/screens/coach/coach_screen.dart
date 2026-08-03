/// STUB — S9 Coach insight cards (ui-spec §3 8.1). Rewritten in place by
/// the S9 screen-agent; class name below is frozen (referenced by
/// `router.dart`).
library;

import 'package:flutter/material.dart';

import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';

final class CoachScreen extends StatelessWidget {
  const CoachScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: MonoLabel('CoachScreen', color: context.kiteColors.textPrimary),
      ),
    );
  }
}
