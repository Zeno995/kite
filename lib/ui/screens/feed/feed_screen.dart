/// STUB — S6 Community feed (ui-spec §3 5.1). Rewritten in place by the S6
/// screen-agent; class name below is frozen (referenced by `router.dart`).
library;

import 'package:flutter/material.dart';

import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';

final class FeedScreen extends StatelessWidget {
  const FeedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: MonoLabel('FeedScreen', color: context.kiteColors.textPrimary),
      ),
    );
  }
}
