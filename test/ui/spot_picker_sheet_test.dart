/// Task 10 — aggancio del pulsante "Proponi" nella sheet e nell'onboarding.
/// Il ramo che conta di più è il secondo: proporre su un errore di rete
/// produrrebbe duplicati a raffica di spot che esistono già (audit 9).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/community/spot_repository.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/ui/foundation/tokens.dart';
import 'package:kite/ui/foundation/widgets/spot_picker_sheet.dart';
import 'package:kite/ui/foundation/widgets/spot_search_status.dart' show kSpotSearchDebounce;
import 'package:kite/ui/screens/onboarding/step3_home_spot.dart';

import '../support/pump_localized.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

/// Stesso stile di `_FakeSpotApi` in `test/ui/onboarding_test.dart` —
/// duplicata qui perché ogni file di widget test di questo repo tiene i suoi
/// fake, nessun fixture condiviso per `SpotApi`.
class _FakeSpotApi implements SpotApi {
  final List<Map<String, dynamic>> rows = [];

  @override
  Future<List<Map<String, dynamic>>> searchByName(String query, {int limit = 20}) async {
    final String needle = query.toLowerCase();
    return [
      for (final row in rows)
        if ((row['name'] as String).toLowerCase().contains(needle)) row,
    ];
  }

  @override
  Future<Map<String, dynamic>?> fetchById(String id) async {
    for (final row in rows) {
      if (row['id'] == id) return row;
    }
    return null;
  }

  @override
  Future<List<Map<String, dynamic>>> nearby({
    required double lat,
    required double lon,
    double deltaDeg = 0.25,
    int limit = 20,
  }) async => const [];
}

class _ThrowingSpotApi implements SpotApi {
  @override
  Future<List<Map<String, dynamic>>> searchByName(String query, {int limit = 20}) async =>
      throw StateError('rete assente');

  @override
  Future<Map<String, dynamic>?> fetchById(String id) async => throw StateError('rete assente');

  @override
  Future<List<Map<String, dynamic>>> nearby({
    required double lat,
    required double lon,
    double deltaDeg = 0.25,
    int limit = 20,
  }) async => throw StateError('rete assente');
}

/// Digita [query] nel campo, aspetta il debounce (300ms) e lascia risolvere
/// la ricerca.
Future<void> _search(WidgetTester tester, String query) async {
  await tester.enterText(find.byType(TextField), query);
  await tester.pump(kSpotSearchDebounce + const Duration(milliseconds: 10));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('lo stato "nessun risultato" offre di proporre la query', (
    WidgetTester tester,
  ) async {
    final _FakeSpotApi spotApi = _FakeSpotApi();

    await pumpLocalized(
      tester,
      home: const Scaffold(body: SpotPickerSheet()),
      overrides: [spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi))],
    );

    await _search(tester, 'stagnone');

    expect(find.byKey(const ValueKey('spot-picker-propose')), findsOneWidget);
    // KiteOutlineButton maiuscola la label a render time (stesso schema di
    // ogni altro CTA di questo widget test).
    expect(find.text(_en.spotProposeCta('stagnone').toUpperCase()), findsOneWidget);
  });

  testWidgets('lo stato di errore NON offre di proporre', (WidgetTester tester) async {
    final _ThrowingSpotApi spotApi = _ThrowingSpotApi();

    await pumpLocalized(
      tester,
      home: const Scaffold(body: SpotPickerSheet()),
      overrides: [spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi))],
    );

    await _search(tester, 'stagnone');

    // RIPROVA sì: è il ramo d'errore. Proporre no: la lista è vuota per un
    // motivo che non ha nulla a che vedere con l'esistenza dello spot, e
    // proporre qui produrrebbe duplicati a raffica di spot che esistono
    // già (audit 9).
    expect(find.byKey(const ValueKey('spot-picker-retry')), findsOneWidget);
    expect(find.byKey(const ValueKey('spot-picker-propose')), findsNothing);
  });

  testWidgets('uno spot proprio in attesa mostra l etichetta', (WidgetTester tester) async {
    final _FakeSpotApi spotApi = _FakeSpotApi()
      ..rows.add({
        'id': 'mio-pending-1',
        'name': 'Spiaggia Mia',
        'lat': 37.86,
        'lon': 12.46,
        'country': 'IT',
        'status': 'pending',
      });

    await pumpLocalized(
      tester,
      home: const Scaffold(body: SpotPickerSheet()),
      overrides: [spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi))],
    );

    await _search(tester, 'spiaggia');

    expect(find.text(_en.spotProposePendingBadge), findsOneWidget);
  });

  // Fix round 1, minor 4 — senza questo test, sostituire
  // `spot.rejectedReason ?? '—'` con una stringa fissa lasciava l'intera
  // suite verde: la spec §7.4 pretende il VERO motivo (altrimenti l'utente
  // ripropone lo stesso spot identico la settimana dopo), quindi la stringa
  // usata qui deve essere riconoscibile e diversa dal placeholder '—'.
  testWidgets('uno spot rifiutato mostra il motivo reale, non un segnaposto', (
    WidgetTester tester,
  ) async {
    final _FakeSpotApi spotApi = _FakeSpotApi()
      ..rows.add({
        'id': 'mio-rejected-1',
        'name': 'Spiaggia No',
        'lat': 37.86,
        'lon': 12.46,
        'country': 'IT',
        'status': 'rejected',
        'rejected_reason': 'nome duplicato di uno spot già esistente',
      });

    await pumpLocalized(
      tester,
      home: const Scaffold(body: SpotPickerSheet()),
      overrides: [spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi))],
    );

    await _search(tester, 'spiaggia');

    expect(
      find.text(_en.spotProposeRejectedBadge('nome duplicato di uno spot già esistente')),
      findsOneWidget,
    );
  });

  testWidgets('onboarding step 3 ha il pulsante RIPROVA sul ramo d errore', (
    WidgetTester tester,
  ) async {
    final _ThrowingSpotApi spotApi = _ThrowingSpotApi();

    await pumpLocalized(
      tester,
      home: HomeSpotStep(
        colors: KiteColors.dark,
        selectedSpotId: null,
        onSelect: (_) {},
        onContinue: () {},
        onSkip: () {},
        onBack: () {},
      ),
      overrides: [spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi))],
    );

    await _search(tester, 'stagnone');

    expect(find.byKey(const ValueKey('spot-picker-retry')), findsOneWidget);
  });

  // Fix round 1, rilievo 3 — speculare a "lo stato di errore NON offre di
  // proporre" (sheet) ma per l'onboarding: prima di questo test, mutando
  // `step3_home_spot.dart` per riesporre "Proponi" anche sul ramo d'errore
  // (`status == SpotSearchStatus.noResults` → `... || failed`), l'intera
  // suite restava verde. Stessa guardia, stessa superficie di rischio.
  testWidgets('onboarding step 3: il ramo d errore NON offre di proporre', (
    WidgetTester tester,
  ) async {
    final _ThrowingSpotApi spotApi = _ThrowingSpotApi();

    await pumpLocalized(
      tester,
      home: HomeSpotStep(
        colors: KiteColors.dark,
        selectedSpotId: null,
        onSelect: (_) {},
        onContinue: () {},
        onSkip: () {},
        onBack: () {},
      ),
      overrides: [spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi))],
    );

    await _search(tester, 'stagnone');

    expect(find.byKey(const ValueKey('spot-picker-retry')), findsOneWidget);
    expect(find.byKey(const ValueKey('spot-picker-propose')), findsNothing);
  });
}
