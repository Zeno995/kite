/// STUB — S7 Leaderboard (ui-spec §3 6.1). Rewritten in place by the S7
/// screen-agent; class name below is frozen (referenced by `router.dart`).
library;

import 'package:flutter/material.dart';

import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';

final class LeaderboardScreen extends StatelessWidget {
  const LeaderboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: MonoLabel(
          'LeaderboardScreen',
          color: context.kiteColors.textPrimary,
        ),
      ),
    );
  }
}
