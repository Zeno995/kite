/// STUB — S2 Home (ui-spec §3 2.1). Rewritten in place by the S2
/// screen-agent; class name below is frozen (referenced by `router.dart`).
library;

import 'package:flutter/material.dart';

import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';

final class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: MonoLabel('HomeScreen', color: context.kiteColors.textPrimary),
      ),
    );
  }
}
