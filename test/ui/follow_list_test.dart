import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/community/profile_repository.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/screens/profile/follow_list_screen.dart';

import '../data/profile_repository_test.dart' show FakeProfileApi;

void main() {
  testWidgets('followers list renders the embedded profiles', (tester) async {
    final FakeProfileApi api = FakeProfileApi();
    api.profiles['u1'] = {'id': 'u1', 'username': 'marco', 'display_name': 'Marco Fadda'};
    api.follows.add(('u1', 'me'));
    await tester.pumpWidget(ProviderScope(
      overrides: [profileRepositoryProvider.overrideWithValue(ProfileRepository(api))],
      child: MaterialApp(theme: kiteDarkTheme, home: const FollowListScreen(userId: 'me', followers: true)),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Follower'), findsOneWidget);
    expect(find.text('Marco Fadda'), findsOneWidget);
  });
}
