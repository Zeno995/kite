import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/community/spot_proposal_repository.dart';
import 'package:kite/domain/community_models.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/foundation/widgets/kite_buttons.dart' show KitePrimaryButton;
import 'package:kite/ui/foundation/widgets/spot_search_status.dart' show kSpotSearchDebounce;
import 'package:kite/ui/screens/spot/propose_spot_sheet.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'harness/phone.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

class _FakeProposalApi implements SpotProposalApi {
  _FakeProposalApi({this.nearbyRows = const <Map<String, dynamic>>[], this.insertFailure});

  final List<Map<String, dynamic>> nearbyRows;
  Map<String, dynamic>? lastRow;

  /// Quando non è `null`, `insert` la lancia invece di scrivere — serve a
  /// esercitare i tre rami di `_confirm` (fix round 1, rilievo 3): senza
  /// questo seam nessun test poteva far fallire l'insert per verificare la
  /// mappatura errore → messaggio.
  final Object? insertFailure;

  @override
  Future<List<Map<String, dynamic>>> nearby({
    required double lat,
    required double lon,
    required double radiusM,
  }) async => nearbyRows;

  @override
  Future<String> insert(Map<String, dynamic> row) async {
    final Object? failure = insertFailure;
    if (failure != null) throw failure;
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

  // Fix round 1, rilievo 1 (CRITICAL, spec §7.3): senza questo pulsante, chi
  // ha davvero uno spot nuovo vicino a uno esistente non aveva nessuna via
  // per proporlo — solo accettare un candidato sbagliato o chiudere la sheet
  // perdendo nome e coordinate.
  testWidgets(
    'nessuno dei candidati e il proprio: si passa alla conferma con nome e coordinate conservati',
    (WidgetTester tester) async {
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
        initialName: 'Il Mio Spot',
        lat: 37.8604,
        lon: 12.4809,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('apri'));
      await tester.pumpAndSettle();

      // Fase duplicati: il candidato mostrato non è il mio.
      expect(find.byKey(const ValueKey('propose-duplicate-use')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('propose-duplicate-none')));
      await tester.pumpAndSettle();

      // Si arriva alla conferma — non si è chiusa la sheet — col nome della
      // sessione già lì, non svuotato dal passaggio di fase.
      final TextField nameField = tester.widget<TextField>(find.byKey(const ValueKey('propose-name-field')));
      expect(nameField.controller!.text, 'Il Mio Spot');

      await tester.tap(find.byKey(const ValueKey('propose-confirm')));
      await tester.pumpAndSettle();

      // Le coordinate proposte sono quelle della sessione, non quelle del
      // candidato scartato: se fossero confuse produrrebbe uno spot nel
      // posto sbagliato.
      expect(api.lastRow, isNotNull);
      expect(api.lastRow!['name'], 'Il Mio Spot');
      expect(api.lastRow!['lat'], 37.8604);
      expect(api.lastRow!['lon'], 12.4809);
    },
  );

  // Fix round 1, rilievo 3: la mappatura errore → messaggio non aveva nessun
  // test. Fallirebbe se qualcuno smontasse una qualsiasi delle tre
  // distinzioni sotto.
  group('mappatura degli errori di propose', () {
    Future<void> openToConfirm(
      WidgetTester tester, {
      required SpotProposalRepository repo,
      String name = 'Spot Valido',
    }) async {
      await tester.pumpWidget(_app(
        repository: repo,
        geocodeApi: _FakeGeocodeApi(),
        onResult: (_) {},
        initialName: name,
        lat: 37.8604,
        lon: 12.4809,
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('apri'));
      await tester.pumpAndSettle();
      // nearbyRows vuoto di default: si arriva dritti alla conferma.
      expect(find.byKey(const ValueKey('propose-name-field')), findsOneWidget);
    }

    testWidgets('utente non autenticato mostra "accedi", non un errore generico', (
      WidgetTester tester,
    ) async {
      final SpotProposalRepository repo = SpotProposalRepository(_FakeProposalApi(), userId: null);
      await openToConfirm(tester, repo: repo);

      await tester.tap(find.byKey(const ValueKey('propose-confirm')));
      await tester.pumpAndSettle();

      expect(find.text(_en.spotProposeSignInRequired), findsOneWidget);
    });

    testWidgets('codice 42501 mostra il messaggio ambiguo (nome o limite), non "hai 5 proposte"', (
      WidgetTester tester,
    ) async {
      final _FakeProposalApi api = _FakeProposalApi(
        insertFailure: const PostgrestException(message: 'permission denied', code: '42501'),
      );
      final SpotProposalRepository repo = SpotProposalRepository(api, userId: 'u1');
      await openToConfirm(tester, repo: repo);

      await tester.tap(find.byKey(const ValueKey('propose-confirm')));
      await tester.pumpAndSettle();

      // 42501 può venire dal limite di 5 O da una parola non consentita nel
      // nome (il client non la valida mai, vive sul server): il messaggio
      // deve restare onestamente ambiguo, non affermare solo il limite.
      expect(find.text(_en.spotProposeCheckNameOrLimit), findsOneWidget);
      expect(find.text(_en.spotProposeLimitReached), findsNothing);
    });

    testWidgets('codice P0001 (trigger del limite) mostra il messaggio del limite', (
      WidgetTester tester,
    ) async {
      final _FakeProposalApi api = _FakeProposalApi(
        insertFailure: const PostgrestException(message: 'pending limit', code: 'P0001'),
      );
      final SpotProposalRepository repo = SpotProposalRepository(api, userId: 'u1');
      await openToConfirm(tester, repo: repo);

      await tester.tap(find.byKey(const ValueKey('propose-confirm')));
      await tester.pumpAndSettle();

      expect(find.text(_en.spotProposeLimitReached), findsOneWidget);
      expect(find.text(_en.spotProposeCheckNameOrLimit), findsNothing);
    });

    testWidgets('un errore generico mostra il messaggio generico', (WidgetTester tester) async {
      final _FakeProposalApi api = _FakeProposalApi(insertFailure: Exception('rete'));
      final SpotProposalRepository repo = SpotProposalRepository(api, userId: 'u1');
      await openToConfirm(tester, repo: repo);

      await tester.tap(find.byKey(const ValueKey('propose-confirm')));
      await tester.pumpAndSettle();

      expect(find.text(_en.spotProposeError), findsOneWidget);
      expect(find.text(_en.spotProposeSignInRequired), findsNothing);
      expect(find.text(_en.spotProposeLimitReached), findsNothing);
      expect(find.text(_en.spotProposeCheckNameOrLimit), findsNothing);
    });
  });

  // Fix round 1, rilievo 4: `nearby_spots` può tornare fino a 10 righe; senza
  // un tetto e uno scroll la lista andava in overflow su schermi piccoli.
  testWidgets(
    'con molti candidati la lista scorre senza overflow e resta selezionabile',
    (WidgetTester tester) async {
      usePhoneSurface(tester, logical: kSmallPhoneLogicalSize, dpr: 2.0);

      final List<Map<String, dynamic>> manyRows = [
        for (int i = 0; i < 10; i++)
          {
            'id': 'candidato-$i',
            'name': 'Spot $i',
            'lat': 37.86 + i * 0.001,
            'lon': 12.48,
            'country': 'IT',
            'distance_m': (100 * (i + 1)).toDouble(),
          },
      ];
      final _FakeProposalApi api = _FakeProposalApi(nearbyRows: manyRows);
      final SpotProposalRepository repo = SpotProposalRepository(api, userId: 'u1');
      SpotInfo? result;

      await tester.pumpWidget(_app(
        repository: repo,
        geocodeApi: _FakeGeocodeApi(),
        onResult: (SpotInfo? r) => result = r,
        lat: 37.8604,
        lon: 12.4809,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('apri'));
      await tester.pumpAndSettle();

      // L'invariante che questo test protegge: senza `ConstrainedBox` +
      // `ListView`, 10 card (testo + bottone da 48pt ciascuna) su un
      // 375×667 sfondano il `RenderFlex` del Column esterno.
      expectNoOverflow(tester);
      // La lista è lazy (Sliver): solo le righe vicine alla finestra visibile
      // sono realizzate, quindi non tutte e 10 compaiono subito — provarlo
      // è già la prova che è genuinamente uno scroll, non un Column pieno
      // che l'assert di overflow avrebbe comunque lasciato passare se
      // `expectNoOverflow` fosse stato disattivato.
      expect(find.byKey(const ValueKey('propose-duplicate-use')), findsWidgets);
      expect(find.text('Spot 9'), findsNothing);

      // L'ultimo candidato è fuori dalla finestra visibile iniziale: va
      // scrollato in vista come farebbe un dito, non trovato e basta — se la
      // lista non scorresse davvero (es. tornasse un Column pieno che si
      // limita a tagliare il contenuto) questa `scrollUntilVisible` non lo
      // troverebbe mai e il test fallirebbe per timeout.
      final Finder lastQuestion = find.text(_en.spotProposeDuplicateQuestion('Spot 9', '1.0'));
      await tester.scrollUntilVisible(lastQuestion, 200, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();

      final Finder lastCard = find.ancestor(of: lastQuestion, matching: find.byType(Column)).first;
      final Finder lastButton = find.descendant(
        of: lastCard,
        matching: find.byKey(const ValueKey('propose-duplicate-use')),
      );
      await tester.tap(lastButton);
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.id, 'candidato-9');
    },
  );

  // Review finale: confini di lunghezza del gate sul pulsante di conferma
  // (2-60 caratteri, stesso intervallo della policy DB `spots_propose`) e
  // M4 — `_canConfirm` deve contare caratteri veri (`characters.length`),
  // non unità UTF-16 (`String.length`), altrimenti un'emoji fuori dal BMP
  // accende il pulsante per un nome che il server rifiuta comunque.
  group('gate di lunghezza sul pulsante di conferma', () {
    Future<void> openToConfirmWithEmptyName(WidgetTester tester) async {
      final SpotProposalRepository repo = SpotProposalRepository(_FakeProposalApi(), userId: 'u1');
      await tester.pumpWidget(_app(
        repository: repo,
        geocodeApi: _FakeGeocodeApi(),
        onResult: (_) {},
        initialName: '',
        lat: 37.8604,
        lon: 12.4809,
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('apri'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('propose-name-field')), findsOneWidget);
    }

    bool confirmEnabled(WidgetTester tester) =>
        tester.widget<KitePrimaryButton>(find.byKey(const ValueKey('propose-confirm'))).onPressed != null;

    testWidgets('1 carattere: pulsante spento', (WidgetTester tester) async {
      await openToConfirmWithEmptyName(tester);
      await tester.enterText(find.byKey(const ValueKey('propose-name-field')), 'a');
      await tester.pump();
      expect(confirmEnabled(tester), isFalse);
    });

    testWidgets('2 caratteri: pulsante acceso (limite inferiore)', (WidgetTester tester) async {
      await openToConfirmWithEmptyName(tester);
      await tester.enterText(find.byKey(const ValueKey('propose-name-field')), 'ab');
      await tester.pump();
      expect(confirmEnabled(tester), isTrue);
    });

    testWidgets('60 caratteri: pulsante acceso (limite superiore)', (WidgetTester tester) async {
      await openToConfirmWithEmptyName(tester);
      await tester.enterText(find.byKey(const ValueKey('propose-name-field')), 'a' * 60);
      await tester.pump();
      expect(confirmEnabled(tester), isTrue);
    });

    testWidgets('61 caratteri: pulsante spento', (WidgetTester tester) async {
      await openToConfirmWithEmptyName(tester);
      await tester.enterText(find.byKey(const ValueKey('propose-name-field')), 'a' * 61);
      await tester.pump();
      expect(confirmEnabled(tester), isFalse);
    });

    // M4: '🏄' è un solo grafema/carattere ma due unità UTF-16 (fuori dal
    // BMP). Con `.length` invece di `.characters.length` questo test
    // fallirebbe: il pulsante si accenderebbe per un nome che Postgres
    // (`char_length()`) conta 1, sotto il minimo di 2, e la proposta
    // finirebbe in un 42501 ambiguo invece che bloccata prima.
    testWidgets('una sola emoji fuori dal BMP conta 1 carattere, non 2: pulsante spento', (
      WidgetTester tester,
    ) async {
      await openToConfirmWithEmptyName(tester);
      await tester.enterText(find.byKey(const ValueKey('propose-name-field')), '🏄');
      await tester.pump();
      expect('🏄'.length, 2, reason: 'precondizione: due unità UTF-16, un solo grafema');
      expect(confirmEnabled(tester), isFalse);
    });

    testWidgets('due emoji fuori dal BMP contano 2 caratteri: pulsante acceso', (
      WidgetTester tester,
    ) async {
      await openToConfirmWithEmptyName(tester);
      await tester.enterText(find.byKey(const ValueKey('propose-name-field')), '🏄🏄');
      await tester.pump();
      expect(confirmEnabled(tester), isTrue);
    });
  });
}
