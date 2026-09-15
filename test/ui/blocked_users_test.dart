import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/data/community/profile_repository.dart';
import 'package:kite/data/remote/auth_repository.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:kite/ui/screens/profile/blocked_users_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/profile_repository_test.dart' show FakeProfileApi;
import '../support/pump_localized.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

class _FakeAuthClient implements AuthClient {
  _FakeAuthClient(this._user);
  final User _user;
  @override
  User? get currentUser => _user;
  @override
  Stream<AuthState> get onAuthStateChange => Stream.value(
    AuthState(AuthChangeEvent.signedIn, Session(accessToken: 't', tokenType: 'bearer', user: _user)));
  @override
  Future<AuthResponse> signInWithIdToken({required OAuthProvider provider, required String idToken, String? accessToken, String? nonce}) =>
      throw UnimplementedError();
  @override
  Future<void> signOut() async {}
}

User _user(String id) => User(id: id, appMetadata: const {}, userMetadata: const {}, aud: 'authenticated', createdAt: '2026-08-04T00:00:00.000Z');

void main() {
  testWidgets('lists blocked riders; Sblocca removes the row', (tester) async {
    final FakeProfileApi api = FakeProfileApi();
    api.profiles['u2'] = {'id': 'u2', 'username': 'sofia', 'display_name': 'Sofia Marino'};
    api.profiles['u3'] = {'id': 'u3', 'username': 'kim', 'display_name': null};
    api.blocks.addAll({('me', 'u2'), ('me', 'u3')});

    await tester.pumpWidget(ProviderScope(
      overrides: [
        profileRepositoryProvider.overrideWithValue(ProfileRepository(api)),
        authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(_FakeAuthClient(_user('me')))),
      ],
      child: localizedHome(home: const BlockedUsersScreen()),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Sofia Marino'), findsOneWidget);
    expect(find.text('kim'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('blocked-unblock-u2')));
    await tester.pumpAndSettle();

    expect(api.callLog, contains('unblock:me:u2'));
    expect(find.text('Sofia Marino'), findsNothing);
    expect(find.text('kim'), findsOneWidget);
  });

  testWidgets('empty list shows the honest empty state', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        profileRepositoryProvider.overrideWithValue(ProfileRepository(FakeProfileApi())),
        authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(_FakeAuthClient(_user('me')))),
      ],
      child: localizedHome(home: const BlockedUsersScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text(_en.blockedUsersEmpty), findsOneWidget);
  });
}
