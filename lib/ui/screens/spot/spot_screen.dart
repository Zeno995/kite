/// STUB — S8 Spot page (ui-spec §3 7.1). Rewritten in place by the S8
/// screen-agent; class name + constructor signature below are frozen
/// (referenced by `router.dart`, route `/spot/:id`).
library;

import 'package:flutter/material.dart';

import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';

final class SpotScreen extends StatelessWidget {
  const SpotScreen({super.key, required this.spotId});

  final String spotId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: MonoLabel('SpotScreen', color: context.kiteColors.textPrimary),
      ),
    );
  }
}
