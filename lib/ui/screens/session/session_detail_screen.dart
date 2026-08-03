/// STUB — S3 Session detail (ui-spec §3 3.1). Rewritten in place by the S3
/// screen-agent; class name + constructor signature below are frozen
/// (referenced by `router.dart`, route `/session/:id`).
library;

import 'package:flutter/material.dart';

import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';

final class SessionDetailScreen extends StatelessWidget {
  const SessionDetailScreen({super.key, required this.sessionId});

  final String sessionId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: MonoLabel(
          'SessionDetailScreen',
          color: context.kiteColors.textPrimary,
        ),
      ),
    );
  }
}
