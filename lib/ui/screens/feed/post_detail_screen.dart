/// STUB — S6 Post detail (ui-spec §3 5.2). Rewritten in place by the S6
/// screen-agent; class name + constructor signature below are frozen
/// (referenced by `router.dart`, route `/post/:id`).
library;

import 'package:flutter/material.dart';

import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';

final class PostDetailScreen extends StatelessWidget {
  const PostDetailScreen({super.key, required this.postId});

  final String postId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: MonoLabel(
          'PostDetailScreen',
          color: context.kiteColors.textPrimary,
        ),
      ),
    );
  }
}
