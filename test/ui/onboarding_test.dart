import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/community/spot_proposal_repository.dart';
import 'package:kite/data/community/spot_repository.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/platform/host_platform.dart';
import 'package:kite/ui/foundation/widgets/kite_toggle.dart';
import 'package:kite/ui/foundation/widgets/spot_search_status.dart' show kSpotSearchDebounce;
import 'package:kite/ui/shell/router.dart';
import 'package:shared_preferences/shared_preferences.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

const String _kSpotUuid = '550e8400-e29b-41d4-a716-446655440000';
const String _kOtherSpotUuid = '550e8400-e29b-41d4-a716-446655440001';

/// Fake [SpotApi] — no network, same technique
/// `test/data/spot_repository_test.dart`'s own fake uses. `callLog` tracks
/// every `searchByName` call (query text + call count) so the debounce test
/// can assert exactly one request fires per pause, not one per keystroke.
class _FakeSpotApi implements SpotApi {
  final List<Map<String, dynamic>> rows = [];
  final List<String> callLog = [];

  /// N306 — finché è aperto, `searchByName` resta appesa: è così che il test
  /// osserva lo stato "ricerca in corso" senza dipendere da timing reale.
  Completer<void>? gate;

  @override
  Future<List<Map<String, dynamic>>> searchByName(String query, {int limit = 20}) async {
    callLog.add('searchByName:$query');
    final Completer<void>? pending = gate;
    if (pending != null) await pending.future;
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

/// Fake [SpotProposalApi] per il flusso "cerco un refuso, propongo il nome
/// giusto" (review finale I3): nessun candidato vicino (`nearby` vuoto, si
/// salta la fase duplicati), `insert` ritorna un id fisso.
class _FakeProposalApi implements SpotProposalApi {
  Map<String, dynamic>? lastRow;

  @override
  Future<List<Map<String, dynamic>>> nearby({
    required double lat,
    required double lon,
    required double radiusM,
  }) async => const [];

  @override
  Future<String> insert(Map<String, dynamic> row) async {
    lastRow = row;
    return _kSpotUuid;
  }
}

/// Fake [GeocodeApi]: un solo risultato fisso, a prescindere dalla query —
/// il test non verifica il geocoding in sé (già coperto altrove), solo che
/// lo spot proposto in fondo al percorso resti selezionabile.
class _FakeGeocodeApi implements GeocodeApi {
  @override
  Future<List<GeocodeResult>> search(String query, {int limit = 5}) async => const [
        GeocodeResult(label: 'Lo Stagnone, Trapani, Sicilia', lat: 37.8604, lon: 12.4809, adminArea: 'Sicilia'),
      ];
}

/// Same harness as `router_test.dart`: `kiteDbProvider` is now overridden
/// too — S2 made `HomeScreen` (where onboarding lands on completion) real,
/// and it reads `sessionsStreamProvider` transitively, which throws unless
/// `kiteDbProvider` is wired. Every *other* route the onboarding flow can
/// reach stays DB-free. A fresh in-memory DB (no dev seed) is enough: the
/// one test here that reaches Home only asserts on its always-present
/// greeting header, not on session data.
Widget _appWith(KitePreferences prefs, KiteDb db, {List<Override> extraOverrides = const []}) {
  return ProviderScope(
    overrides: [
      preferencesProvider.overrideWithValue(prefs),
      kiteDbProvider.overrideWithValue(db),
      // In un widget test `defaultTargetPlatform` è sempre
      // TargetPlatform.android (foundation/platform.dart): senza questo
      // default ogni test di questo file leggerebbe la copy Android.
      hostPlatformProvider.overrideWithValue(KiteHostPlatform.ios),
      ...extraOverrides,
    ],
    child: Consumer(
      builder: (context, ref, _) => MaterialApp.router(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: ref.watch(routerProvider),
      ),
    ),
  );
}

Future<KitePreferences> _freshPrefs() async {
  SharedPreferences.setMockInitialValues({});
  return KitePreferences(await SharedPreferences.getInstance());
}

KiteDb _freshDb() => KiteDb(NativeDatabase.memory());

/// Porta il flusso allo step 3 (1 → CONTINUE → 2 → SKIP → 3), il percorso
/// che ogni test del gruppo ripete identico.
Future<void> _toStep3(WidgetTester tester) async {
  await tester.tap(find.text(_en.onboardingContinue.toUpperCase()));
  await tester.pumpAndSettle();
  await tester.tap(find.text(_en.onboardingSkipCaption));
  await tester.pumpAndSettle();
}

/// `HomeScreen` (reached by the last test below, once onboarding completes)
/// holds a live `sessionsStreamProvider` subscription (Drift's `.watch()`).
/// Tearing that down triggers Drift's `StreamQueryStore` to schedule a
/// zero-duration `Timer` — fine in real usage, but `flutter_test`'s binding
/// asserts *no* pending `Timer` exists once a test body returns, and that
/// teardown only happens when the widget tree is disposed, normally *after*
/// the test callback already returned (too late to flush it). So that test
/// explicitly swaps in an empty tree and `pumpAndSettle`s once more before
/// returning — a bare `pump()` isn't enough since with no explicit duration
/// it never advances the fake clock, so the zero-duration timer never fires.
Future<void> _settle(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'step 1 renders 3 sport cards, Wingfoil pre-selected, CONTINUE enabled',
    (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(_appWith(prefs, _freshDb()));
      await tester.pumpAndSettle();

      expect(find.text(_en.onboardingStepCaption(1, 4)), findsOneWidget);
      expect(find.text(_en.onboardingSportTitle), findsOneWidget);
      expect(find.text(_en.onboardingSportWing), findsOneWidget);
      expect(find.text(_en.onboardingSportKite), findsOneWidget);
      expect(find.text(_en.onboardingSportBoth), findsOneWidget);

      // ui-spec §3 1.1: "first selected item shown is Wingfoil" — its
      // checkbox is filled with a check mark, unlike Kitesurf/Both.
      expect(find.text('✓'), findsOneWidget);

      // Sport is the one required step (ui-spec §4): no SKIP anywhere.
      expect(find.text(_en.onboardingSkipCaption), findsNothing);

      // CONTINUE is already enabled — Wingfoil ships pre-selected, not an
      // empty/disabled state the user has to first act on.
      final ElevatedButton button = tester.widget(find.byType(ElevatedButton));
      expect(button.onPressed, isNotNull);
    },
  );

  testWidgets('tapping a different sport card re-selects it', (tester) async {
    final KitePreferences prefs = await _freshPrefs();
    await tester.pumpWidget(_appWith(prefs, _freshDb()));
    await tester.pumpAndSettle();

    await tester.tap(find.text(_en.onboardingSportKite));
    await tester.pumpAndSettle();

    // Still exactly one checked card — Kitesurf now, not Wingfoil.
    expect(find.text('✓'), findsOneWidget);

    await tester.tap(find.text(_en.onboardingContinue.toUpperCase()));
    await tester.pumpAndSettle();
    expect(find.text(_en.onboardingLevelTitle), findsOneWidget);
  });

  testWidgets('back chevron on step 2 returns to step 1', (tester) async {
    final KitePreferences prefs = await _freshPrefs();
    await tester.pumpWidget(_appWith(prefs, _freshDb()));
    await tester.pumpAndSettle();

    await tester.tap(find.text(_en.onboardingContinue.toUpperCase()));
    await tester.pumpAndSettle();
    expect(find.text(_en.onboardingLevelTitle), findsOneWidget);

    // N74: il livello non filtra alcuna leaderboard (get_leaderboard ignora
    // level) — il copy non può prometterlo.
    expect(find.textContaining('discouraging'), findsNothing);
    expect(find.textContaining('leaderboard'), findsNothing);
    expect(
      find.text(_en.onboardingLevelSubtitle),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text(_en.onboardingSportTitle), findsOneWidget);
  });

  testWidgets('N75: il back di sistema allo step 2 torna allo step 1, non chiude il flusso', (
    tester,
  ) async {
    final KitePreferences prefs = await _freshPrefs();
    await tester.pumpWidget(_appWith(prefs, _freshDb()));
    await tester.pumpAndSettle();

    await tester.tap(find.text(_en.onboardingContinue.toUpperCase()));
    await tester.pumpAndSettle();
    expect(find.text(_en.onboardingLevelTitle), findsOneWidget);

    final bool handled = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(handled, isTrue);
    expect(find.text(_en.onboardingSportTitle), findsOneWidget);
  });

  testWidgets('SKIP on step 2 and step 3 advances without a selection change', (
    tester,
  ) async {
    final KitePreferences prefs = await _freshPrefs();
    await tester.pumpWidget(_appWith(prefs, _freshDb()));
    await tester.pumpAndSettle();

    await tester.tap(find.text(_en.onboardingContinue.toUpperCase())); // step 1 -> 2
    await tester.pumpAndSettle();
    expect(find.text(_en.onboardingLevelTitle), findsOneWidget);

    await tester.tap(find.text(_en.onboardingSkipCaption)); // step 2 -> 3
    await tester.pumpAndSettle();
    expect(find.text(_en.onboardingSpotTitle), findsOneWidget);

    await tester.tap(find.text(_en.onboardingSkipCaption)); // step 3 -> 4
    await tester.pumpAndSettle();
    expect(find.text(_en.onboardingPermissionsTitle), findsOneWidget);

    // Step 4 has no SKIP (matches the mockup, which draws none there).
    expect(find.text(_en.onboardingSkipCaption), findsNothing);
  });

  group('Step 3 home spot (ui-spec §3 1.3) — real search as of T11', () {
    testWidgets('nothing typed yet: prompts to search, the CTA offers to continue without a spot', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(
        _appWith(
          prefs,
          _freshDb(),
          extraOverrides: [spotRepositoryProvider.overrideWithValue(SpotRepository(_FakeSpotApi()))],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.onboardingContinue.toUpperCase())); // 1 -> 2
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.onboardingSkipCaption)); // 2 -> 3
      await tester.pumpAndSettle();

      expect(find.textContaining('live wind'), findsNothing);
      expect(find.textContaining('wind forecast'), findsOneWidget);
      expect(find.text(_en.spotSearchEmptyPrompt), findsOneWidget);
      // The CTA never goes dead: with nothing selected it skips forward
      // rather than looking like a blocked step.
      expect(find.text(_en.onboardingSpotContinueWithout.toUpperCase()), findsOneWidget);
      expect(find.text(_en.onboardingSpotSetHome.toUpperCase()), findsNothing);
      final ElevatedButton button = tester.widget(find.byType(ElevatedButton));
      expect(button.onPressed, isNotNull);

      // And it actually advances to step 4.
      await tester.tap(find.byType(ElevatedButton));
      await tester.pumpAndSettle();
      expect(find.text(_en.spotSearchEmptyPrompt), findsNothing);
    });

    testWidgets('offline (no spotRepositoryProvider): shows the dedicated offline copy, not "no results"', (
      tester,
    ) async {
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(_appWith(prefs, _freshDb()));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.onboardingContinue.toUpperCase()));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.onboardingSkipCaption));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'stagnone');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(find.text(_en.spotSearchOffline), findsOneWidget);
    });

    testWidgets('the search field debounces 300ms — one request per pause, not per keystroke', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final _FakeSpotApi spotApi = _FakeSpotApi()
        ..rows.add({'id': _kSpotUuid, 'name': 'Lo Stagnone', 'lat': 37.86, 'lon': 12.46, 'country': 'IT'});

      await tester.pumpWidget(
        _appWith(
          prefs,
          _freshDb(),
          extraOverrides: [spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi))],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.onboardingContinue.toUpperCase()));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.onboardingSkipCaption));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'stag');
      await tester.pump(const Duration(milliseconds: 100));
      expect(spotApi.callLog, isEmpty, reason: 'still well within the 300ms debounce window');

      // A second keystroke inside the window resets the timer — the first
      // (now-stale) query must never fire.
      await tester.enterText(find.byType(TextField), 'stagnone');
      await tester.pump(const Duration(milliseconds: 100));
      expect(spotApi.callLog, isEmpty, reason: 'the 2nd keystroke reset the debounce timer');

      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();

      expect(spotApi.callLog, ['searchByName:stagnone']);
      expect(find.text('Lo Stagnone'), findsOneWidget);
    });

    testWidgets('a real search result can be selected, enabling SET AS HOME SPOT', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final _FakeSpotApi spotApi = _FakeSpotApi()
        ..rows.add({'id': _kSpotUuid, 'name': 'Lo Stagnone', 'lat': 37.86, 'lon': 12.46, 'country': 'IT'});

      await tester.pumpWidget(
        _appWith(
          prefs,
          _freshDb(),
          extraOverrides: [spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi))],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.onboardingContinue.toUpperCase()));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.onboardingSkipCaption));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'stagnone');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(find.text('Lo Stagnone'), findsOneWidget);
      // Results shown but nothing picked yet: the CTA still moves on, it
      // just doesn't claim to set a home spot.
      final ElevatedButton beforePick = tester.widget(find.byType(ElevatedButton));
      expect(beforePick.onPressed, isNotNull);
      expect(find.text(_en.onboardingSpotContinueWithout.toUpperCase()), findsOneWidget);

      await tester.tap(find.text('Lo Stagnone'));
      await tester.pumpAndSettle();

      final ElevatedButton enabled = tester.widget(find.byType(ElevatedButton));
      expect(enabled.onPressed, isNotNull);
      expect(find.text(_en.onboardingSpotSetHome.toUpperCase()), findsOneWidget);
    });

    testWidgets('a query with no matches shows the honest "no results" message', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final _FakeSpotApi spotApi = _FakeSpotApi();

      await tester.pumpWidget(
        _appWith(
          prefs,
          _freshDb(),
          extraOverrides: [spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi))],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.onboardingContinue.toUpperCase()));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.onboardingSkipCaption));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'nowhere');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(find.text(_en.spotSearchNoResults), findsOneWidget);
    });

    // Review finale I3: cerco con un refuso ("stagnne"), propongo il nome
    // giusto ("Lo Stagnone") dalla sheet — devo poter proseguire. Prima del
    // fix, `canSetHome` pretendeva che l'id selezionato comparisse in
    // `spotSearchProvider('stagnne')`: quella ricerca non trova mai "Lo
    // Stagnone" (nessuna sottostringa in comune), nemmeno dopo
    // l'invalidazione post-proposta, e la CTA restava spenta per sempre.
    testWidgets(
      'I3: refuso nella ricerca + proposta riuscita con nome corretto sblocca AVANTI',
      (tester) async {
        final KitePreferences prefs = await _freshPrefs();
        // Nessuna riga: "stagnne" non troverà mai nulla, nemmeno dopo
        // l'invalidazione — esattamente la condizione che intrappolava
        // l'utente prima del fix.
        final _FakeSpotApi spotApi = _FakeSpotApi();
        final _FakeProposalApi proposalApi = _FakeProposalApi();

        await tester.pumpWidget(
          _appWith(
            prefs,
            _freshDb(),
            extraOverrides: [
              spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi)),
              spotProposalRepositoryProvider.overrideWithValue(
                SpotProposalRepository(proposalApi, userId: 'u1'),
              ),
              geocodeApiProvider.overrideWithValue(_FakeGeocodeApi()),
              // Bypassa il LoginSheet di `ensureSignedIn`: qui si testa il
              // gate di I3, non quello di autenticazione (già coperto
              // altrove).
              isSignedInProvider.overrideWithValue(true),
            ],
          ),
        );
        await tester.pumpAndSettle();
        await _toStep3(tester);

        await tester.enterText(find.byType(TextField), 'stagnne');
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();

        expect(find.text(_en.spotSearchNoResults), findsOneWidget);
        expect(find.byKey(const ValueKey('spot-picker-propose')), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('spot-picker-propose')));
        await tester.pumpAndSettle();

        // Fase "where" della sheet di proposta: si cerca il luogo via
        // geocoding (indipendente dalla query di ricerca spot).
        await tester.enterText(find.byType(TextField).last, 'Marsala');
        await tester.pump(kSpotSearchDebounce);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lo Stagnone, Trapani, Sicilia'));
        await tester.pumpAndSettle();

        // Nessun duplicato (nearby vuoto): si arriva dritti alla conferma,
        // col nome ancora quello del refuso — lo si corregge qui, come nel
        // caso reale.
        expect(find.byKey(const ValueKey('propose-name-field')), findsOneWidget);
        await tester.enterText(find.byKey(const ValueKey('propose-name-field')), 'Lo Stagnone');
        await tester.pump();

        await tester.tap(find.byKey(const ValueKey('propose-confirm')));
        await tester.pumpAndSettle();
        // La sheet chiusa mostra uno SnackBar di conferma (durata default
        // Material, 4s) che altrimenti resta sopra la CTA e ne intercetta
        // il tap sotto: lo si lascia esaurire prima di proseguire.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        // La sheet si è chiusa e lo spot proposto è quello scritto per
        // ultimo ("Lo Stagnone"), non il refuso iniziale.
        expect(proposalApi.lastRow, isNotNull);
        expect(proposalApi.lastRow!['name'], 'Lo Stagnone');
        expect(find.byKey(const ValueKey('propose-name-field')), findsNothing);

        // Il cuore del rilievo: `spotSearchProvider('stagnne')` è ancora
        // vuoto (nessuna riga in `_FakeSpotApi` contiene "stagnne"), eppure
        // la CTA promette di salvare lo spot appena proposto.
        expect(find.text(_en.onboardingSpotSetHome.toUpperCase()), findsOneWidget);
        final ElevatedButton button = tester.widget(find.byType(ElevatedButton));
        expect(button.onPressed, isNotNull);

        await tester.tap(find.byType(ElevatedButton));
        await tester.pumpAndSettle();
        expect(find.text(_en.onboardingPermissionsTitle), findsOneWidget);
        await tester.tap(find.text(_en.onboardingPermissionsFinish.toUpperCase()));
        await tester.pumpAndSettle();

        // "Poter proseguire" vuol dire davvero salvare lo spot proposto, non
        // solo sbloccare il pulsante.
        expect(prefs.homeSpot, _kSpotUuid);
        await _settle(tester);
      },
    );

    testWidgets('ricerca fallita: messaggio dedicato, non "Nessuno spot trovato." (A9)', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final _ThrowingSpotApi spotApi = _ThrowingSpotApi();
      await tester.pumpWidget(
        _appWith(
          prefs,
          _freshDb(),
          extraOverrides: [spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi))],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.onboardingContinue.toUpperCase()));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.onboardingSkipCaption));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'stagnone');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(find.text(_en.spotSearchError), findsOneWidget);
      expect(find.text(_en.spotSearchNoResults), findsNothing);
    });

    testWidgets(
      'A69: cambiando ricerca dopo una selezione la CTA torna "CONTINUE WITHOUT ONE" '
      'e non salva lo spot che non è più a schermo',
      (tester) async {
        final KitePreferences prefs = await _freshPrefs();
        final _FakeSpotApi spotApi = _FakeSpotApi()
          ..rows.add({'id': _kSpotUuid, 'name': 'Lo Stagnone', 'lat': 37.86, 'lon': 12.46, 'country': 'IT'})
          ..rows.add({'id': _kOtherSpotUuid, 'name': 'Punta San Teodoro', 'lat': 40.79, 'lon': 9.67, 'country': 'IT'});

        await tester.pumpWidget(
          _appWith(
            prefs,
            _freshDb(),
            extraOverrides: [spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi))],
          ),
        );
        await tester.pumpAndSettle();
        await _toStep3(tester);

        await tester.enterText(find.byType(TextField), 'stagnone');
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lo Stagnone'));
        await tester.pumpAndSettle();
        expect(find.text(_en.onboardingSpotSetHome.toUpperCase()), findsOneWidget);

        // La selezione appartiene alla query che l'ha prodotta: decade al
        // primo carattere nuovo, non 300ms dopo.
        await tester.enterText(find.byType(TextField), 'punta');
        await tester.pump();
        expect(find.text(_en.onboardingSpotContinueWithout.toUpperCase()), findsOneWidget);
        expect(find.text(_en.onboardingSpotSetHome.toUpperCase()), findsNothing);

        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
        expect(find.text('Punta San Teodoro'), findsOneWidget);
        expect(find.text(_en.onboardingSpotSetHome.toUpperCase()), findsNothing);

        // Toccare la CTA ora prosegue senza spot, non salva Lo Stagnone.
        await tester.tap(find.byType(ElevatedButton));
        await tester.pumpAndSettle();
        expect(find.text(_en.onboardingPermissionsTitle), findsOneWidget);
        await tester.tap(find.text(_en.onboardingPermissionsFinish.toUpperCase()));
        await tester.pumpAndSettle();

        expect(prefs.homeSpot, isNull);
        await _settle(tester);
      },
    );

    testWidgets('N113: SKIP dopo aver toccato uno spot non lo persiste come home spot', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final _FakeSpotApi spotApi = _FakeSpotApi()
        ..rows.add({'id': _kSpotUuid, 'name': 'Lo Stagnone', 'lat': 37.86, 'lon': 12.46, 'country': 'IT'});

      await tester.pumpWidget(
        _appWith(
          prefs,
          _freshDb(),
          extraOverrides: [spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi))],
        ),
      );
      await tester.pumpAndSettle();
      await _toStep3(tester);

      await tester.enterText(find.byType(TextField), 'stagnone');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lo Stagnone'));
      await tester.pumpAndSettle();
      expect(find.text(_en.onboardingSpotSetHome.toUpperCase()), findsOneWidget);

      // Ci ripensa e usa il link SKIP in alto: deve scartare la selezione.
      await tester.tap(find.text(_en.onboardingSkipCaption));
      await tester.pumpAndSettle();
      expect(find.text(_en.onboardingPermissionsTitle), findsOneWidget);
      await tester.tap(find.text(_en.onboardingPermissionsFinish.toUpperCase()));
      await tester.pumpAndSettle();

      expect(prefs.onboardingDone, isTrue);
      expect(prefs.homeSpot, isNull);
      await _settle(tester);
    });

    testWidgets('N306: durante la ricerca dice "Ricerca in corso…", non mostra un elenco RESULTS vuoto', (
      tester,
    ) async {
      final KitePreferences prefs = await _freshPrefs();
      final Completer<void> gate = Completer<void>();
      // Il cancello va richiuso comunque: un future appeso a fine test
      // bloccherebbe l'intera suite.
      addTearDown(() {
        if (!gate.isCompleted) gate.complete();
      });
      final _FakeSpotApi spotApi = _FakeSpotApi()
        ..gate = gate
        ..rows.add({'id': _kSpotUuid, 'name': 'Lo Stagnone', 'lat': 37.86, 'lon': 12.46, 'country': 'IT'});

      await tester.pumpWidget(
        _appWith(
          prefs,
          _freshDb(),
          extraOverrides: [spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi))],
        ),
      );
      await tester.pumpAndSettle();
      await _toStep3(tester);

      await tester.enterText(find.byType(TextField), 'stagnone');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();

      expect(find.text(_en.spotSearchSearching), findsOneWidget);
      expect(find.text(_en.spotSearchResultsCaption), findsNothing);
      expect(find.text(_en.spotSearchNoResults), findsNothing);

      gate.complete();
      await tester.pumpAndSettle();

      expect(find.text(_en.spotSearchSearching), findsNothing);
      expect(find.text(_en.spotSearchResultsCaption), findsOneWidget);
      expect(find.text('Lo Stagnone'), findsOneWidget);
    });
  });

  testWidgets('permissions step: two info cards, no toggles, no notifications promise', (tester) async {
    final KitePreferences prefs = await _freshPrefs();
    await tester.pumpWidget(_appWith(prefs, _freshDb()));
    await tester.pumpAndSettle();

    await tester.tap(find.text(_en.onboardingContinue.toUpperCase())); // 1 -> 2
    await tester.pumpAndSettle();
    await tester.tap(find.text(_en.onboardingSkipCaption)); // 2 -> 3
    await tester.pumpAndSettle();
    await tester.tap(find.text(_en.onboardingSkipCaption)); // 3 -> 4
    await tester.pumpAndSettle();

    expect(find.byType(KiteToggle), findsNothing);
    expect(find.text(_en.onboardingPermissionsTitle), findsOneWidget);
    expect(find.text('Location'), findsOneWidget);
    expect(find.text('Apple Health'), findsOneWidget);
    expect(find.textContaining('always'), findsNothing);
    expect(find.text('Notifications'), findsNothing);
    expect(find.textContaining('Everything works without it'), findsNothing);
    expect(find.textContaining('first session'), findsWidgets);
  });

  testWidgets(
    'completing onboarding via SKIP on step 3 leaves the home spot pref unset '
    '(T11: "si può proseguire senza spot")',
    (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(_appWith(prefs, _freshDb()));
      await tester.pumpAndSettle();

      await tester.tap(find.text(_en.onboardingContinue.toUpperCase())); // 1 -> 2
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.onboardingSkipCaption)); // 2 -> 3
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.onboardingSkipCaption)); // 3 -> 4, no spot picked
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.onboardingPermissionsFinish.toUpperCase()));
      await tester.pumpAndSettle();

      expect(prefs.onboardingDone, isTrue);
      expect(prefs.homeSpot, isNull);

      await _settle(tester);
    },
  );

  testWidgets(
    'completing all 4 steps with a searched home spot sets onboardingDone + '
    'preferences (real uuid) and lands on the home shell',
    (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final _FakeSpotApi spotApi = _FakeSpotApi()
        ..rows.add({'id': _kSpotUuid, 'name': 'Lo Stagnone', 'lat': 37.86, 'lon': 12.46, 'country': 'IT'});

      await tester.pumpWidget(
        _appWith(
          prefs,
          _freshDb(),
          extraOverrides: [spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi))],
        ),
      );
      await tester.pumpAndSettle();

      // Step 1 — Wingfoil ships pre-selected.
      await tester.tap(find.text(_en.onboardingContinue.toUpperCase()));
      await tester.pumpAndSettle();
      expect(find.text(_en.onboardingLevelTitle), findsOneWidget);

      // Step 2 — Intermediate ships pre-selected.
      expect(find.text('Intermediate'), findsOneWidget);
      await tester.tap(find.text(_en.onboardingContinue.toUpperCase()));
      await tester.pumpAndSettle();
      expect(find.text(_en.onboardingSpotTitle), findsOneWidget);

      // Step 3 — search, select, then set.
      await tester.enterText(find.byType(TextField), 'stagnone');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lo Stagnone'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.onboardingSpotSetHome.toUpperCase()));
      await tester.pumpAndSettle();
      expect(find.text(_en.onboardingPermissionsTitle), findsOneWidget);

      // Step 4 — finish.
      await tester.tap(find.text(_en.onboardingPermissionsFinish.toUpperCase()));
      await tester.pumpAndSettle();

      expect(prefs.onboardingDone, isTrue);
      expect(prefs.sport, 'wing');
      expect(prefs.level, 'intermediate');
      expect(prefs.homeSpot, _kSpotUuid);

      // The router's own redirect (onboardingDone == true) now lands us
      // inside the tab shell — Home is real now (ui-spec §3 2.1), same
      // greeting header router_test.dart asserts on.
      expect(find.text(_en.homeGreetingCalm('Rider')), findsOneWidget);
      expect(
        find.text(lookupAppLocalizations(const Locale('en')).tabHomeCaption),
        findsOneWidget,
      );
      expect(find.text(_en.onboardingSportTitle), findsNothing);

      await _settle(tester);
    },
  );

  group('Step 4 permissions (T12) — name field + persisted perm toggles', () {
    testWidgets('empty name field: onboarding still completes, displayName pref stays unset', (
      tester,
    ) async {
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(_appWith(prefs, _freshDb()));
      await tester.pumpAndSettle();

      await tester.tap(find.text(_en.onboardingContinue.toUpperCase())); // 1 -> 2
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.onboardingSkipCaption)); // 2 -> 3
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.onboardingSkipCaption)); // 3 -> 4
      await tester.pumpAndSettle();

      await tester.tap(find.text(_en.onboardingPermissionsFinish.toUpperCase()));
      await tester.pumpAndSettle();

      expect(prefs.onboardingDone, isTrue);
      expect(prefs.displayName, isNull);

      await _settle(tester);
    });

    testWidgets('filling the name field persists it as KitePreferences.displayName', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(_appWith(prefs, _freshDb()));
      await tester.pumpAndSettle();

      await tester.tap(find.text(_en.onboardingContinue.toUpperCase())); // 1 -> 2
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.onboardingSkipCaption)); // 2 -> 3
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.onboardingSkipCaption)); // 3 -> 4
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '  Marco Fadda  ');
      await tester.tap(find.text(_en.onboardingPermissionsFinish.toUpperCase()));
      await tester.pumpAndSettle();

      expect(prefs.displayName, 'Marco Fadda');

      await _settle(tester);
    });

    testWidgets('finishing onboarding writes no permission prefs (they no longer exist)', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(_appWith(prefs, _freshDb()));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.onboardingContinue.toUpperCase()));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.onboardingSkipCaption));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.onboardingSkipCaption));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(_en.onboardingPermissionsFinish.toUpperCase()));
      await tester.tap(find.text(_en.onboardingPermissionsFinish.toUpperCase()));
      await tester.pumpAndSettle();

      final SharedPreferences raw = await SharedPreferences.getInstance();
      expect(raw.containsKey('pref_perm_health'), isFalse);
      expect(raw.containsKey('pref_perm_location'), isFalse);
      expect(prefs.onboardingDone, isTrue);
      await _settle(tester);
    });
  });

  testWidgets('N284/N286: onboarding — progresso annunciato una volta sola e card di scelta con stato', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    final KitePreferences prefs = await _freshPrefs();
    await tester.pumpWidget(_appWith(prefs, _freshDb()));
    await tester.pumpAndSettle();

    // Il progresso è annunciato una volta sola: il testo visibile
    // "STEP 1 OF 4" è escluso, la label vive sull'indicatore.
    expect(find.text(_en.onboardingStepCaption(1, 4)), findsOneWidget);
    expect(find.bySemanticsLabel('Step 1 of 4'), findsOneWidget);

    expect(
      tester.getSemantics(find.text(_en.onboardingSportWing)),
      isSemantics(isChecked: true, isInMutuallyExclusiveGroup: true),
    );
    expect(tester.getSemantics(find.text(_en.onboardingSportKite)), isSemantics(isChecked: false));
    // Il '✓' del checkbox non va letto come "check mark".
    expect(find.bySemanticsLabel('✓'), findsNothing);

    await tester.tap(find.text(_en.onboardingContinue.toUpperCase())); // 1 -> 2
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Step 2 of 4'), findsOneWidget);

    await tester.tap(find.text(_en.onboardingSkipCaption)); // 2 -> 3
    await tester.pumpAndSettle();
    await tester.tap(find.text(_en.onboardingSkipCaption)); // 3 -> 4
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Step 4 of 4'), findsOneWidget);

    handle.dispose();
    await _settle(tester);
  });

  testWidgets('su Android il flusso arriva in fondo senza nominare Watch né Health (N214)',
      (tester) async {
    final KitePreferences prefs = await _freshPrefs();
    await tester.pumpWidget(_appWith(prefs, _freshDb(), extraOverrides: [
      hostPlatformProvider.overrideWithValue(KiteHostPlatform.android),
    ]));
    await tester.pumpAndSettle();

    expect(find.textContaining('ON THE WATCH'), findsNothing);

    await tester.tap(find.text(_en.onboardingContinue.toUpperCase())); // 1 -> 2
    await tester.pumpAndSettle();
    await tester.tap(find.text(_en.onboardingSkipCaption)); // 2 -> 3
    await tester.pumpAndSettle();
    await tester.tap(find.text(_en.onboardingSkipCaption)); // 3 -> 4
    await tester.pumpAndSettle();

    expect(find.text(_en.onboardingPermissionsTitleNoWatch), findsOneWidget);
    expect(find.textContaining('Apple Health'), findsNothing);

    await tester.ensureVisible(find.text(_en.onboardingPermissionsFinish.toUpperCase()));
    await tester.tap(find.text(_en.onboardingPermissionsFinish.toUpperCase()));
    await tester.pumpAndSettle();
    expect(prefs.onboardingDone, isTrue);
    await _settle(tester);
  });
}
