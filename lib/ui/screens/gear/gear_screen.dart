/// STUB — S10 Gear quiver (ui-spec §3 9.1). Rewritten in place by the S10
/// screen-agent; class name below is frozen (referenced by `router.dart`).
library;

import 'package:flutter/material.dart';

import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';

final class GearScreen extends StatelessWidget {
  const GearScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: MonoLabel('GearScreen', color: context.kiteColors.textPrimary),
      ),
    );
  }
}
