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
    // Una pagina non piena: nessun "Carica altri" da mostrare.
    expect(find.text(_en.followListLoadMore.toUpperCase()), findsNothing);
  });

  testWidgets('oltre la pagina la lista non si taglia in silenzio: "Carica altri" la continua', (
    tester,
  ) async {
    // Un rider con più follower di una pagina: prima del fix ne vedeva
    // esattamente [kFollowListPageSize] e nessun segnale, accanto a un
    // contatore che li annunciava tutti (fix round 1, rilievo 1).
    final FakeProfileApi api = FakeProfileApi();
    for (int i = 0; i <= kFollowListPageSize; i++) {
      final String id = 'u${i.toString().padLeft(3, '0')}';
      api.profiles[id] = {'id': id, 'username': 'rider$i', 'display_name': 'Rider $i'};
      api.follows.add((id, 'me'));
    }
    await tester.pumpWidget(ProviderScope(
      overrides: [profileRepositoryProvider.overrideWithValue(ProfileRepository(api))],
      child: localizedHome(home: const FollowListScreen(userId: 'me', followers: true)),
    ));
    await tester.pumpAndSettle();

    // Il più recente è in cima (ordine `followed_at` decrescente).
    expect(find.text('Rider $kFollowListPageSize'), findsOneWidget);

    // `KiteOutlineButton` disegna l'etichetta in maiuscolo.
    final Finder loadMore = find.text(_en.followListLoadMore.toUpperCase());
    await tester.scrollUntilVisible(loadMore, 300, scrollable: find.byType(Scrollable).first);
    expect(loadMore, findsOneWidget);
    await tester.tap(loadMore);
    await tester.pumpAndSettle();

    // La 51ª riga esiste ed è raggiungibile; il bottone sparisce perché la
    // lista è finita davvero, non perché il client ha smesso di chiedere.
    expect(find.text(_en.followListLoadMore.toUpperCase()), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Rider 0'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Rider 0'), findsOneWidget);
    // Due chiamate: la seconda col cursore composito della prima.
    expect(
      api.callLog.where((String c) => c.startsWith('fetchFollowers')).toList(),
      ['fetchFollowers:me:$kFollowListPageSize:-', 'fetchFollowers:me:$kFollowListPageSize:u001'],
    );
  });
}
