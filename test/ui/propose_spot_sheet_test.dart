import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/community/spot_proposal_repository.dart';
import 'package:kite/domain/community_models.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/foundation/widgets/spot_search_status.dart' show kSpotSearchDebounce;
import 'package:kite/ui/screens/spot/propose_spot_sheet.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

class _FakeProposalApi implements SpotProposalApi {
  _FakeProposalApi({this.nearbyRows = const <Map<String, dynamic>>[]});

  final List<Map<String, dynamic>> nearbyRows;
  Map<String, dynamic>? lastRow;

  @override
  Future<List<Map<String, dynamic>>> nearby({
    required double lat,
    required double lon,
    required double radiusM,
  }) async => nearbyRows;

  @override
  Future<String> insert(Map<String, dynamic> row) async {
    lastRow = row;
    return 'nuovo-id';
  }
}

class _FakeGeocodeApi implements GeocodeApi {
  _FakeGeocodeApi({this.results = const <GeocodeResult>[], this.failure});

  final List<GeocodeResult> results;

  /// Quando non è `null`, `search` la lancia invece di rispondere: è il solo
  /// modo per esercitare il ramo "il servizio non ha risposto", distinto da
  /// una risposta valida con zero righe (audit 9).
  final Object? failure;

  @override
  Future<List<GeocodeResult>> search(String query, {int limit = 5}) async {
    final Object? f = failure;
    if (f != null) throw f;
    return results;
  }
}

Widget _app({
  required SpotProposalRepository? repository,
  required GeocodeApi geocodeApi,
  required void Function(SpotInfo?) onResult,
  String initialName = 'Nuovo spot',
  double? lat,
  double? lon,
}) {
  return ProviderScope(
    overrides: [
      spotProposalRepositoryProvider.overrideWithValue(repository),
      geocodeApiProvider.overrideWithValue(geocodeApi),
    ],
    child: MaterialApp(
      theme: kiteDarkTheme,
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Consumer(
        builder: (BuildContext context, WidgetRef ref, Widget? _) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async {
                onResult(await showProposeSpotSheet(
                  context,
                  ref,
                  initialName: initialName,
                  lat: lat,
                  lon: lon,
                ));
              },
              child: const Text('apri'),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('con coordinate note salta il geocoding e mostra i candidati vicini', (
    WidgetTester tester,
  ) async {
    final _FakeProposalApi api = _FakeProposalApi(
      nearbyRows: <Map<String, dynamic>>[
        {'id': 'esistente-1', 'name': 'Lo Stagnone', 'lat': 37.86, 'lon': 12.48, 'country': 'IT', 'distance_m': 200.0},
      ],
    );
    final SpotProposalRepository repo = SpotProposalRepository(api, userId: 'u1');

    await tester.pumpWidget(_app(
      repository: repo,
      geocodeApi: _FakeGeocodeApi(),
      onResult: (_) {},
      lat: 37.8604,
      lon: 12.4809,
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();

    // Percorso "dalla sessione": il titolo è quello dedicato e il geocoding
    // non è mai partito — niente campo "Where it is".
    expect(find.text(_en.spotSessionUnknownTitle), findsOneWidget);
    expect(find.text(_en.spotProposeWhereLabel), findsNothing);

    // I candidati entro il raggio anti-duplicato compaiono con la distanza.
    expect(find.text(_en.spotProposeDuplicateQuestion('Lo Stagnone', '0.2')), findsOneWidget);
    expect(find.byKey(const ValueKey('propose-duplicate-use')), findsOneWidget);
  });

  testWidgets('scegliendo il candidato la sheet ritorna quello, senza inserire nulla', (
    WidgetTester tester,
  ) async {
    final _FakeProposalApi api = _FakeProposalApi(
      nearbyRows: <Map<String, dynamic>>[
        {'id': 'esistente-1', 'name': 'Lo Stagnone', 'lat': 37.86, 'lon': 12.48, 'country': 'IT', 'distance_m': 200.0},
      ],
    );
    final SpotProposalRepository repo = SpotProposalRepository(api, userId: 'u1');
    SpotInfo? result;
    bool resultDelivered = false;

    await tester.pumpWidget(_app(
      repository: repo,
      geocodeApi: _FakeGeocodeApi(),
      onResult: (SpotInfo? r) {
        result = r;
        resultDelivered = true;
      },
      lat: 37.8604,
      lon: 12.4809,
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('propose-duplicate-use')));
    await tester.pumpAndSettle();

    expect(resultDelivered, isTrue);
    expect(result, isNotNull);
    expect(result!.id, 'esistente-1');
    expect(result!.name, 'Lo Stagnone');
    // Nessuna insert: la sheet ha solo ritornato lo spot già esistente.
    expect(api.lastRow, isNull);
  });

  testWidgets('senza coordinate usa il geocoding e propone il risultato scelto', (
    WidgetTester tester,
  ) async {
    final _FakeProposalApi api = _FakeProposalApi();
    final SpotProposalRepository repo = SpotProposalRepository(api, userId: 'u1');
    final _FakeGeocodeApi geocode = _FakeGeocodeApi(
      results: const <GeocodeResult>[
        GeocodeResult(label: 'Marsala, Trapani, Sicilia', lat: 37.8, lon: 12.4, adminArea: 'Sicilia'),
        GeocodeResult(label: 'Marsala, Wisconsin', lat: 43.3, lon: -89.9, adminArea: 'Wisconsin'),
      ],
    );

    await tester.pumpWidget(_app(
      repository: repo,
      geocodeApi: geocode,
      onResult: (_) {},
      initialName: 'La Baia',
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();

    // Nessun candidato ancora: siamo nella fase di ricerca del luogo.
    expect(find.text(_en.spotProposeWhereLabel), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Marsala');
    await tester.pump(kSpotSearchDebounce);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('propose-geocode-result')), findsOneWidget);
    expect(find.text('Marsala, Trapani, Sicilia'), findsOneWidget);
    expect(find.text('Marsala, Wisconsin'), findsOneWidget);

    await tester.tap(find.text('Marsala, Trapani, Sicilia'));
    await tester.pumpAndSettle();

    // candidatesNear vuoto (nearbyRows di default): si salta dritti alla
    // conferma, col nome già precompilato.
    expect(find.byKey(const ValueKey('propose-name-field')), findsOneWidget);
    final TextField nameField = tester.widget<TextField>(find.byKey(const ValueKey('propose-name-field')));
    expect(nameField.controller!.text, 'La Baia');

    await tester.tap(find.byKey(const ValueKey('propose-confirm')));
    await tester.pumpAndSettle();

    expect(api.lastRow, isNotNull);
    expect(api.lastRow!['name'], 'La Baia');
    expect(api.lastRow!['lat'], 37.8);
    expect(api.lastRow!['lon'], 12.4);
    expect(api.lastRow!['admin_area'], 'Sicilia');
  });

  testWidgets('un errore di geocoding mostra il messaggio d errore, non "nessun luogo"', (
    WidgetTester tester,
  ) async {
    final SpotProposalRepository repo = SpotProposalRepository(_FakeProposalApi(), userId: 'u1');
    final _FakeGeocodeApi geocode = _FakeGeocodeApi(failure: Exception('nominatim giù'));

    await tester.pumpWidget(_app(
      repository: repo,
      geocodeApi: geocode,
      onResult: (_) {},
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Marsala');
    await tester.pump(kSpotSearchDebounce);
    await tester.pumpAndSettle();

    // L'invariante che conta di più (audit 9): un servizio che non ha
    // risposto non deve MAI travestirsi da "nessun risultato" — altrimenti
    // l'utente si convince che il suo spot non esiste.
    expect(find.text(_en.spotProposeGeocodeError), findsOneWidget);
    expect(find.text(_en.spotProposeGeocodeEmpty), findsNothing);
  });
}
