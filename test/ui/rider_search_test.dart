import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/data/community/profile_repository.dart';
import 'package:kite/ui/foundation/widgets/mini_profile_sheet.dart';
import 'package:kite/ui/screens/feed/rider_search_screen.dart';

import '../data/profile_repository_test.dart' show FakeProfileApi;
import '../support/pump_localized.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

void main() {
  testWidgets('typing searches (debounced) and rows open the mini profile', (tester) async {
    final FakeProfileApi api = FakeProfileApi();
    api.profiles['u1'] = {'id': 'u1', 'username': 'marco', 'display_name': 'Marco Fadda'};
    await tester.pumpWidget(ProviderScope(
      overrides: [profileRepositoryProvider.overrideWithValue(ProfileRepository(api))],
      child: localizedHome(home: const RiderSearchScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text(_en.riderSearchEmptyPrompt), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('rider-search-field')), 'mar');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(api.callLog.where((c) => c == 'searchProfiles:mar'), hasLength(1));
    expect(find.text('Marco Fadda'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('rider-row-u1')));
    await tester.pumpAndSettle();
    // La sheet è aperta sopra la lista, che mostra a sua volta lo stesso
    // "@marco": la verifica è ancorata alla sheet.
    expect(
      find.descendant(of: find.byType(MiniProfileSheet), matching: find.text('@marco')),
      findsOneWidget,
    );
  });
}
