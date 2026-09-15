import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/coach/coach_repository.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/iap/iap_providers.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/data/remote/auth_repository.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/domain/session_summary.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/metrics/speed_stats.dart';
import 'package:kite/ui/screens/coach/coach_chat_screen.dart';
import 'package:kite/ui/screens/coach/coach_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../support/pump_localized.dart';

/// [CoachApi] finta: nessuna rete, nessun `SupabaseClient`. Registra le
/// richieste così i test possono asserire *cosa* è stato mandato al server
/// (livello, sport, scope), non solo il risultato a schermo — stessa tecnica
/// dei fake `SpotApi`/`WeatherApi` di `spot_test.dart`.
///
/// Gli errori si simulano con [CoachHttpStatus], il tipo che il contratto
/// della Edge Function (E10.3) espone proprio per questo: così il test
/// esercita anche la traduzione status → eccezione del repository, invece di
/// scavalcarla lanciando direttamente l'eccezione di dominio.
class _FakeCoachApi implements CoachApi {
  _FakeCoachApi({this.consentGranted = true, this.body, this.error});

  final bool consentGranted;
  final Map<String, dynamic>? body;
  final Object? error;
  final List<Map<String, dynamic>> requests = [];

  @override
  Future<Map<String, dynamic>> invokeCoach(Map<String, dynamic> body) async {
    requests.add(body);
    final Object? err = error;
    if (err != null) throw err;
    return this.body ??
        {
          'cached': false,
          'model': 'deepseek-chat',
          'createdAt': '2026-09-05T10:00:00.000Z',
          'insights': [
            {'kind': 'pattern', 'headline': 'Atterri più duro in toeside', 'body': 'Corpo del pattern.'},
            {'kind': 'progression', 'headline': 'Foil time in crescita', 'body': 'Corpo della progressione.'},
          ],
        };
  }

  @override
  Future<Map<String, dynamic>?> fetchConsent(String userId) async =>
      consentGranted ? {'user_id': userId, 'opted_in_at': '2026-09-01T10:00:00.000Z', 'revoked_at': null} : null;

  @override
  Future<void> writeConsent({required String userId, required bool granted}) async {}
}

class _FakeAuthClient implements AuthClient {
  _FakeAuthClient(this._user);

  final User? _user;

  @override
  User? get currentUser => _user;

  @override
  Stream<AuthState> get onAuthStateChange {
    final User? user = _user;
    if (user == null) return Stream.value(AuthState(AuthChangeEvent.signedOut, null));
    return Stream.value(
      AuthState(AuthChangeEvent.signedIn, Session(accessToken: 't', tokenType: 'bearer', user: user)),
    );
  }

  @override
  Future<AuthResponse> signInWithIdToken({
    required OAuthProvider provider,
    required String idToken,
    String? accessToken,
    String? nonce,
  }) => throw UnimplementedError('non esercitato da questi test');

  @override
  Future<void> signOut() async {}
}

User _user(String id) => User(
  id: id,
  appMetadata: const {},
  userMetadata: const {},
  aud: 'authenticated',
  createdAt: '2026-09-01T00:00:00.000Z',
);

Future<KitePreferences> _prefs({String sport = 'wing', String level = 'advanced'}) async {
  SharedPreferences.setMockInitialValues({'pref_sport': sport, 'pref_level': level});
  return KitePreferences(await SharedPreferences.getInstance());
}

Future<void> _seed(KiteDb db, int count) async {
  final DateTime now = DateTime.now();
  for (var i = 0; i < count; i++) {
    await db.sessionDao.insertFullSession(
      summary: SessionSummary(
        id: 'coach-s$i',
        sport: Sport.wing,
        startedAt: now.subtract(Duration(days: i + 1)),
        durationS: 3600,
      ),
      metrics: const SessionMetrics(
        speed: SpeedStats(maxSpeedMs: 11, avgMovingSpeedMs: 6, distanceM: 9000, movingTimeS: 3000),
        jumps: [],
        maneuvers: [],
        foil: null,
        issues: [],
      ),
      cleanedTrack: const [],
      spotName: 'Lo Stagnone',
    );
  }
}

Widget _wrap(
  Widget child, {
  required KiteDb db,
  required KitePreferences prefs,
  CoachApi? api,
  bool signedIn = true,
  bool premium = true,
  Locale locale = const Locale('en'),
}) {
  return ProviderScope(
    overrides: [
      kiteDbProvider.overrideWithValue(db),
      preferencesProvider.overrideWithValue(prefs),
      authRepositoryProvider.overrideWithValue(
        AuthRepository.withAuthClient(_FakeAuthClient(signedIn ? _user('u1') : null)),
      ),
      premiumEntitlementProvider.overrideWith((ref) async => premium),
      coachApiProvider.overrideWithValue(api),
    ],
    // `localizedHome` e non una `MaterialApp` nuda: la barra di input della
    // chat legge hint e label di accessibilità dall'ARB.
    child: localizedHome(home: child, locale: locale),
  );
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

void main() {
  late KiteDb db;

  setUp(() => db = KiteDb(NativeDatabase.memory()));
  tearDown(() async => db.close());

  group('CoachScreen — stati di gate (nessun dato inventato)', () {
    testWidgets('offline (nessuna CoachApi): messaggio, nessun insight, nessun badge PRO', (tester) async {
      final KitePreferences prefs = await _prefs();
      await _seed(db, 5);
      await tester.pumpWidget(_wrap(const CoachScreen(), db: db, prefs: prefs, api: null));
      await tester.pumpAndSettle();

      expect(find.text('The Coach needs a connection.'), findsOneWidget);
      expect(find.text('PRO'), findsNothing);
      expect(find.textContaining('ANTEPRIMA'), findsNothing);
      expect(find.textContaining('14 SESSIONI'), findsNothing);
      await _settle(tester);
    });

    testWidgets('senza entitlement: card Kite Pro, nessun badge PRO, nessun insight', (tester) async {
      final KitePreferences prefs = await _prefs();
      await _seed(db, 5);
      await tester.pumpWidget(
        _wrap(const CoachScreen(), db: db, prefs: prefs, api: _FakeCoachApi(), premium: false),
      );
      await tester.pumpAndSettle();

      expect(find.text('The Coach is part of Kite Pro.'), findsOneWidget);
      expect(find.text('DISCOVER KITE PRO'), findsOneWidget);
      expect(find.text('PRO'), findsNothing);
      expect(find.text('Atterri più duro in toeside'), findsNothing);
      await _settle(tester);
    });

    testWidgets('senza consenso: invito ad attivare, nessuna chiamata al backend', (tester) async {
      final KitePreferences prefs = await _prefs();
      await _seed(db, 5);
      final _FakeCoachApi api = _FakeCoachApi(consentGranted: false);
      await tester.pumpWidget(_wrap(const CoachScreen(), db: db, prefs: prefs, api: api));
      await tester.pumpAndSettle();

      expect(find.text('TURN ON THE COACH'), findsOneWidget);
      expect(api.requests, isEmpty);
      await _settle(tester);
    });

    testWidgets('sloggato: invito ad accedere, nessuna chiamata al backend', (tester) async {
      final KitePreferences prefs = await _prefs();
      await _seed(db, 5);
      final _FakeCoachApi api = _FakeCoachApi();
      await tester.pumpWidget(
        _wrap(const CoachScreen(), db: db, prefs: prefs, api: api, signedIn: false),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sign in to let the Coach read your sessions.'), findsOneWidget);
      expect(find.text('SIGN IN'), findsOneWidget);
      expect(api.requests, isEmpty);
      await _settle(tester);
    });

    testWidgets('meno di 3 sessioni: dice quante ne servono e quante ce ne sono', (tester) async {
      final KitePreferences prefs = await _prefs();
      await _seed(db, 2);
      final _FakeCoachApi api = _FakeCoachApi();
      await tester.pumpWidget(_wrap(const CoachScreen(), db: db, prefs: prefs, api: api));
      await tester.pumpAndSettle();

      expect(
        find.text('You need at least 3 sessions in the last 30 days. You have 2.'),
        findsOneWidget,
      );
      expect(api.requests, isEmpty);
      await _settle(tester);
    });
  });

  group('CoachScreen — insight reali', () {
    testWidgets('rende gli insight del backend, il badge PRO e il conteggio reale', (tester) async {
      final KitePreferences prefs = await _prefs();
      await _seed(db, 4);
      final _FakeCoachApi api = _FakeCoachApi();
      await tester.pumpWidget(_wrap(const CoachScreen(), db: db, prefs: prefs, api: api));
      await tester.pumpAndSettle();

      expect(find.text('2 INSIGHTS · 4 SESSIONS (30 DAYS)'), findsOneWidget);
      expect(find.text('PRO'), findsOneWidget);
      expect(find.text('Atterri più duro in toeside'), findsOneWidget);
      expect(find.text('Corpo del pattern.'), findsOneWidget);
      expect(find.text('PATTERN SPOTTED'), findsOneWidget);
      expect(find.text('PROGRESSION · 30 DAYS'), findsOneWidget);

      // Nessuna affordance morta ereditata dal mock.
      expect(find.textContaining('SEE THE'), findsNothing);
      expect(find.text('DISMISS'), findsNothing);
      await _settle(tester);
    });

    testWidgets('la richiesta porta livello e sport reali dalle preferenze', (tester) async {
      final KitePreferences prefs = await _prefs(sport: 'kite', level: 'learning');
      await _seed(db, 4);
      final _FakeCoachApi api = _FakeCoachApi();
      await tester.pumpWidget(_wrap(const CoachScreen(), db: db, prefs: prefs, api: api));
      await tester.pumpAndSettle();

      expect(api.requests, hasLength(1));
      expect(api.requests.single['level'], 'learning');
      expect(api.requests.single['sport'], 'kite');
      expect(api.requests.single['scope'], 'period');
      await _settle(tester);
    });

    testWidgets('errore upstream: stato d\'errore con RIPROVA, nessun contenuto finto', (tester) async {
      final KitePreferences prefs = await _prefs();
      await _seed(db, 4);
      final _FakeCoachApi api = _FakeCoachApi(error: const CoachHttpStatus(502));
      await tester.pumpWidget(_wrap(const CoachScreen(), db: db, prefs: prefs, api: api));
      await tester.pumpAndSettle();

      expect(find.text("The Coach isn't answering. Try again shortly."), findsOneWidget);
      expect(find.text('RETRY'), findsOneWidget);
      expect(find.text('Atterri più duro in toeside'), findsNothing);
      await _settle(tester);
    });

    // Review finale, rilievo 3: la copy della schermata stava in costanti
    // italiane dentro il file, invisibili alla guardia anti-hardcoded — con
    // l'app in inglese il Coach restava in italiano. Le due lingue ora
    // vengono dall'ARB, e il test chiede la stessa schermata in italiano.
    testWidgets('con l\'app in italiano la schermata parla italiano', (tester) async {
      final KitePreferences prefs = await _prefs();
      await _seed(db, 4);
      final _FakeCoachApi api = _FakeCoachApi();
      await tester.pumpWidget(
        _wrap(
          const CoachScreen(),
          db: db,
          prefs: prefs,
          api: api,
          locale: const Locale('it'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('2 INSIGHT · 4 SESSIONI (30 GIORNI)'), findsOneWidget);
      expect(find.text('PATTERN RILEVATO'), findsOneWidget);
      expect(find.text('✦ CHIEDI AL COACH'), findsOneWidget);
      await _settle(tester);
    });

    testWidgets('quota esaurita: messaggio dedicato', (tester) async {
      final KitePreferences prefs = await _prefs();
      await _seed(db, 4);
      final _FakeCoachApi api = _FakeCoachApi(error: const CoachHttpStatus(429));
      await tester.pumpWidget(_wrap(const CoachScreen(), db: db, prefs: prefs, api: api));
      await tester.pumpAndSettle();

      expect(find.text("You've reached today's request limit."), findsOneWidget);
      await _settle(tester);
    });
  });

  group('CoachChatScreen — risposte reali', () {
    testWidgets('parte vuota, senza messaggi di esempio e senza banner ANTEPRIMA', (tester) async {
      final KitePreferences prefs = await _prefs();
      await _seed(db, 4);
      await tester.pumpWidget(
        _wrap(const CoachChatScreen(), db: db, prefs: prefs, api: _FakeCoachApi()),
      );
      await tester.pumpAndSettle();

      expect(find.text('READING YOUR LAST 4 SESSIONS'), findsOneWidget);
      expect(find.textContaining('ANTEPRIMA'), findsNothing);
      expect(find.textContaining('Perché ieri il foil time'), findsNothing);
      expect(find.text('Ask something about your sessions.'), findsOneWidget);
      await _settle(tester);
    });

    testWidgets('inviando una domanda arriva la risposta del backend, mai "arrivo in fase 3"', (tester) async {
      final KitePreferences prefs = await _prefs();
      await _seed(db, 4);
      final _FakeCoachApi api = _FakeCoachApi(
        body: {
          'cached': false,
          'model': 'deepseek-chat',
          'createdAt': '2026-09-05T10:00:00.000Z',
          'insights': [
            {'kind': 'answer', 'headline': 'Il vento è calato', 'body': 'Da 24 a 17 nodi nell\'ultima mezz\'ora.'},
          ],
        },
      );
      await tester.pumpWidget(
        _wrap(const CoachChatScreen(), db: db, prefs: prefs, api: api),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Perché il foil time è calato?');
      await tester.tap(find.byKey(const Key('coachChatSendButton')));
      await tester.pumpAndSettle();

      expect(find.text('Perché il foil time è calato?'), findsOneWidget);
      expect(find.text('Da 24 a 17 nodi nell\'ultima mezz\'ora.'), findsOneWidget);
      expect(find.textContaining('arrivo in fase 3'), findsNothing);
      expect(api.requests.single['scope'], 'chat');
      expect(api.requests.single['question'], 'Perché il foil time è calato?');
      await _settle(tester);
    });

    testWidgets('errore di rete: bolla d\'errore, la domanda resta visibile', (tester) async {
      final KitePreferences prefs = await _prefs();
      await _seed(db, 4);
      final _FakeCoachApi api = _FakeCoachApi(error: const CoachHttpStatus(502));
      await tester.pumpWidget(
        _wrap(const CoachChatScreen(), db: db, prefs: prefs, api: api),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Domanda');
      await tester.tap(find.byKey(const Key('coachChatSendButton')));
      await tester.pumpAndSettle();

      expect(find.text('Domanda'), findsOneWidget);
      expect(find.text("The Coach isn't answering. Try again shortly."), findsOneWidget);
      await _settle(tester);
    });

    testWidgets('senza entitlement la chat non ha barra di input né chiamate al backend', (tester) async {
      final KitePreferences prefs = await _prefs();
      await _seed(db, 4);
      final _FakeCoachApi api = _FakeCoachApi();
      await tester.pumpWidget(
        _wrap(const CoachChatScreen(), db: db, prefs: prefs, api: api, premium: false),
      );
      await tester.pumpAndSettle();

      expect(find.text('The Coach is part of Kite Pro.'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(api.requests, isEmpty);
      await _settle(tester);
    });

    testWidgets('A97: dopo l\'invio la vista scorre in fondo (bolla utente visibile)', (tester) async {
      // Superficie corta apposta: la conversazione dopo l'invio deborda in
      // verticale, così `maxScrollExtent` è davvero > 0 e "in fondo"
      // significa qualcosa. Larghezza 800 come prima di questa riscrittura.
      tester.view.physicalSize = const Size(800, 400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final KitePreferences prefs = await _prefs();
      await _seed(db, 4);
      await tester.pumpWidget(
        _wrap(const CoachChatScreen(), db: db, prefs: prefs, api: _FakeCoachApi()),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Perché atterro duro?');
      await tester.tap(find.byKey(const Key('coachChatSendButton')));
      await tester.pumpAndSettle();

      final ScrollableState scrollable = tester.state(
        find.descendant(
          of: find.byType(SingleChildScrollView),
          matching: find.byType(Scrollable),
        ),
      );
      expect(scrollable.position.maxScrollExtent, greaterThan(0));
      expect(scrollable.position.pixels, scrollable.position.maxScrollExtent);
      await _settle(tester);
    });
  });
}
