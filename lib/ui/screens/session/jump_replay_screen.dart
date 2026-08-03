/// STUB — S4 Jump replay (ui-spec §3 3.2). Rewritten in place by the S4
/// screen-agent; class name + constructor signature below are frozen
/// (referenced by `router.dart`, route `/session/:id/replay/:jumpIndex`).
library;

import 'package:flutter/material.dart';

import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';

final class JumpReplayScreen extends StatelessWidget {
  const JumpReplayScreen({
    super.key,
    required this.sessionId,
    required this.jumpIndex,
  });

  final String sessionId;
  final int jumpIndex;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: MonoLabel(
          'JumpReplayScreen',
          color: context.kiteColors.textPrimary,
        ),
      ),
    );
  }
}
