/// STUB — S5 History (ui-spec §3 4.1). Rewritten in place by the S5
/// screen-agent; class name below is frozen (referenced by `router.dart`).
library;

import 'package:flutter/material.dart';

import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';

final class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: MonoLabel(
          'HistoryScreen',
          color: context.kiteColors.textPrimary,
        ),
      ),
    );
  }
}
