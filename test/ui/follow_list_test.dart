import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/data/community/profile_repository.dart';
import 'package:kite/ui/screens/profile/follow_list_screen.dart';

import '../data/profile_repository_test.dart' show FakeProfileApi;
import '../support/pump_localized.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

void main() {
  testWidgets('followers list renders the embedded profiles', (tester) async {
    final FakeProfileApi api = FakeProfileApi();
    api.profiles['u1'] = {'id': 'u1', 'username': 'marco', 'display_name': 'Marco Fadda'};
    api.follows.add(('u1', 'me'));
    await tester.pumpWidget(ProviderScope(
      overrides: [profileRepositoryProvider.overrideWithValue(ProfileRepository(api))],
      child: localizedHome(home: const FollowListScreen(userId: 'me', followers: true)),
    ));
    await tester.pumpAndSettle();
    expect(find.text(_en.followListFollowersTitle), findsOneWidget);
    expect(find.text('Marco Fadda'), findsOneWidget);
  });
}
