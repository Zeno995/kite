import 'dart:convert';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kite/data/community/spot_proposal_repository.dart';
import 'package:kite/data/db.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/data/remote/auth_repository.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:kite/data/session_dao.dart' show SessionMeta;
import 'package:kite/data/sync/sync_api.dart';
import 'package:kite/ui/foundation/widgets/login_sheet.dart' show LoginSheet;
import 'package:kite/dev/dev_seed.dart';
import 'package:kite/domain/jump.dart';
import 'package:kite/domain/session_conditions.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/domain/session_summary.dart';
import 'package:kite/domain/session_wind.dart';
import 'package:kite/data/sync/sync_service.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/metrics/metrics_engine.dart';
import 'package:kite/metrics/speed_stats.dart';
import 'package:kite/metrics/upwind.dart';
import 'package:kite/ui/foundation/widgets/kite_buttons.dart';
import 'package:kite/ui/foundation/widgets/kite_chips.dart';
import 'package:kite/ui/screens/session/session_detail_screen.dart';
import 'package:kite/ui/shell/router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../fixtures/fake_sync_api.dart';
import '../fixtures/synth.dart';
import '../support/pump_localized.dart';
import 'harness/phone.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

/// Same rationale as `test/ui/home_test.dart` — `SessionDetailScreen` reads
/// `sessionDetailProvider`/`sessionsStreamProvider`/`isAllTimePbProvider`,
/// all layered on Drift's `.watch()`, so only `kiteDbProvider` needs
/// overriding. No go_router ancestor: none of these tests tap a nav
/// element (back/replay/all-jumps), and `context.go`/`context.pop` only run
/// inside `onTap` closures, never during build.
Widget _appWith(KiteDb db, String sessionId, {KitePreferences? prefs}) {
  return ProviderScope(
    overrides: [
      kiteDbProvider.overrideWithValue(db),
      if (prefs != null) preferencesProvider.overrideWithValue(prefs),
    ],
    child: localizedHome(
      home: SessionDetailScreen(sessionId: sessionId),
    ),
  );
}

/// La sezione Condividi legge la privacy di default da `preferencesProvider`
/// (E4.2): senza override il provider lancia, quindi ogni test ne passa uno.
Future<KitePreferences> _prefs([Map<String, Object> values = const {}]) async {
  SharedPreferences.setMockInitialValues(values);
  return KitePreferences(await SharedPreferences.getInstance());
}

/// `SessionDetailScreen` holds a live `sessionsStreamProvider` subscription
/// (Drift's `.watch()` under the hood). See `home_test.dart`'s identical
/// helper for why this explicit teardown pump is required — `flutter_test`
/// asserts no pending `Timer` exists once a test body returns, and the
/// stream's `StreamQueryStore` teardown timer only fires once the widget
/// tree is actually disposed and a frame elapses time afterwards.
Future<void> _settle(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

/// Sessione minima e senza numeri "interessanti": le uniche cifre a schermo
/// nei due test sul quad condizioni sono quelle del blob, così `findsWidgets`
/// su '18'/'24' non può inciampare in una metrica.
Future<void> _insertBareSession(KiteDb db, String id) => db.sessionDao.insertFullSession(
  summary: SessionSummary(id: id, sport: Sport.wing, startedAt: DateTime(2026, 1, 1, 10), durationS: 600),
  metrics: const SessionMetrics(
    speed: SpeedStats(maxSpeedMs: 0, avgMovingSpeedMs: 0, distanceM: 0, movingTimeS: 0),
    jumps: [],
    maneuvers: [],
    foil: null,
    issues: [],
  ),
  cleanedTrack: const [],
);

/// Sessione con [count] salti, per il foglio "ALL N JUMPS" (A21) e per il
/// numerale a due cifre della hero card (A77).
Future<void> _insertManyJumpsSession(KiteDb db, {int count = 20, double firstHeightM = 12.40}) {
  return db.sessionDao.insertFullSession(
    summary: SessionSummary(
      id: 'many-jumps',
      sport: Sport.kite,
      startedAt: DateTime(2026, 3, 1, 10),
      durationS: 3600,
    ),
    metrics: SessionMetrics(
      speed: const SpeedStats(maxSpeedMs: 0, avgMovingSpeedMs: 0, distanceM: 0, movingTimeS: 0),
      jumps: [
        for (int i = 0; i < count; i++)
          Jump(
            tTakeoffMs: 10000 + i * 60000,
            airtimeMs: 2000 + i * 10,
            // Il primo è il migliore: la hero card mostra 12.40.
            heightM: firstHeightM - i * 0.1,
            landingPeakG: 1.8,
          ),
      ],
      maneuvers: const [],
      foil: null,
      issues: const [],
    ),
    cleanedTrack: const [],
    spotName: 'Many Jumps Spot',
  );
}

/// `AuthClient` già loggato — stessa tecnica di `test/ui/leaderboard_test.dart`.
class _FakeAuthClient implements AuthClient {
  _FakeAuthClient(this._user);

  final User _user;

  @override
  User? get currentUser => _user;

  @override
  Stream<AuthState> get onAuthStateChange => Stream.value(
    AuthState(AuthChangeEvent.signedIn, Session(accessToken: 't', tokenType: 'bearer', user: _user)),
  );

  @override
  Future<AuthResponse> signInWithIdToken({required OAuthProvider provider, required String idToken, String? accessToken, String? nonce}) =>
      throw UnimplementedError('non esercitato qui');

  @override
  Future<void> signOut() async {}
}

User _fakeUser(String id) => User(
  id: id,
  appMetadata: const {},
  userMetadata: const {},
  aud: 'authenticated',
  createdAt: '2026-08-04T00:00:00.000Z',
);

/// Fake [SpotProposalApi] per il percorso primario "dai un nome a questo
/// posto" (spec §7.1, review finale — copertura zero fino a qui). Nessun
/// candidato vicino (`nearby` vuoto): si salta la fase duplicati e si arriva
/// dritti alla conferma, come previsto quando le coordinate vengono da una
/// traccia GPS reale.
class _FakeSessionProposalApi implements SpotProposalApi {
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
    return 'session-proposed-spot-id';
  }
}

/// `SyncApi` mai chiamata: con `autoDrain: false` il drain non parte e
/// `publishSession` fallisce prima, sul DB chiuso (N89).
class _UnusedSyncApi implements SyncApi {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}


void main() {
  late KiteDb db;

  setUp(() {
    db = KiteDb(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets(
    'renders the hero jump height + airtime + grade badge (dev-seed-wing-pb)',
    (tester) async {
      await seedDevDataIfEmpty(db);
      await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', prefs: await _prefs()));
      await tester.pumpAndSettle();

      // ui-spec §3 3.1 sample: hero jump `2.94` airtime, grade `A` (1.8g
      // landing) — dev-seed-wing-pb semina esattamente quel salto
      // (lib/dev/dev_seed.dart). L'altezza mostrata è 8.96 e non gli 8.42
      // seminati perché `jump_refiner.dart` fonde la stima barometrica con
      // la balistica dei 2940 ms di volo.
      expect(find.text('8.96'), findsOneWidget);
      expect(find.text('2.94'), findsOneWidget);
      expect(find.text('A'), findsOneWidget);

      await _settle(tester);
    },
  );

  testWidgets('shows the NEW PB tag for the session holding the all-time max', (
    tester,
  ) async {
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', prefs: await _prefs()));
    await tester.pumpAndSettle();

    // 8.96 M is the max across all 4 seeded sessions (others land 7.94,
    // 6.06, and no jump at all) — genuinely an all-time PB, not merely this
    // session's own local max. Delta vs the next-best (7.94): `+1.03 M`.
    expect(find.text('NEW PB +1.03 M'), findsOneWidget);

    await _settle(tester);
  });

  testWidgets(
    'hides the NEW PB tag for a session that is not the all-time max',
    (tester) async {
      await seedDevDataIfEmpty(db);
      // dev-seed-kite-1's best jump is 6.06 M — dev-seed-wing-pb's 8.96 M
      // is the real all-time max, so this session must not claim a PB.
      // (6.06 renders twice: the hero height *and* the kite-only "avg
      // height" metric tile, since this session has a single jump.)
      await tester.pumpWidget(_appWith(db, 'dev-seed-kite-1', prefs: await _prefs()));
      await tester.pumpAndSettle();

      expect(find.text('6.06'), findsWidgets);
      expect(find.textContaining('NEW PB'), findsNothing);

      await _settle(tester);
    },
  );

  testWidgets('shows the quiet "no jumps" card for a jump-less session', (
    tester,
  ) async {
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-no-jump', prefs: await _prefs()));
    await tester.pumpAndSettle();

    expect(find.text('No jumps this session'), findsOneWidget);
    expect(find.textContaining('NEW PB'), findsNothing);
    // No hero jump card / REPLAY CTA when there's nothing to replay.
    expect(find.text('▶ REPLAY'), findsNothing);

    await _settle(tester);
  });

  testWidgets(
    'renders conditions as "—" placeholders, never a fabricated wind value',
    (tester) async {
      await seedDevDataIfEmpty(db);
      await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', prefs: await _prefs()));
      await tester.pumpAndSettle();

      // ui-spec §3 3.1's own sample shows `22 KT WIND · 27 KT GUST · SSE
      // DIR · 28° AIR`; il seed non ha alcuno snapshot condizioni, quindi il
      // quad deve restare a placeholder, mai quel valore inventato.
      expect(find.text('22 KT'), findsNothing);
      expect(find.textContaining('22'), findsNothing);
      expect(find.text('—'), findsWidgets);

      await _settle(tester);
    },
  );

  testWidgets(
    'renders the track map plate (painter smoke test) with a real track',
    (tester) async {
      await seedDevDataIfEmpty(db);
      await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', prefs: await _prefs()));
      await tester.pumpAndSettle();

      // dev-seed-wing-pb's track is a real generated GPS walk (see
      // lib/dev/dev_seed.dart's `_Walker`) — long enough to exercise the
      // polyline projection + jump/start dots + scale-bar math inside the
      // CustomPainter without throwing, and the SPEED/FOIL toggle actually
      // recolors the polyline on tap.
      expect(tester.takeException(), isNull);
      expect(find.byType(CustomPaint), findsWidgets);
      expect(find.text('SPEED'), findsOneWidget);
      expect(find.text('FOIL'), findsOneWidget);
      expect(find.text('No GPS track'), findsNothing);

      await tester.tap(find.text('FOIL'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await _settle(tester);
    },
  );

  testWidgets('kite session: no FOIL map toggle, SPEED only (N87)', (tester) async {
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-kite-1', prefs: await _prefs()));
    await tester.pumpAndSettle();

    expect(find.text('SPEED'), findsOneWidget);
    expect(find.text('FOIL'), findsNothing);

    await _settle(tester);
  });

  testWidgets(
    'renders the gear caption for a session with linked gear',
    (tester) async {
      // `dev-seed-wing-pb` already has `dev-seed-gear-wing-60` ('Duotone
      // Slick 6.0', size '6.0') linked via `_seedDevGear` in dev_seed.dart —
      // no extra DB writes needed to exercise the non-empty gear-caption
      // branch (`_gearCaption`'s `'—'` fallback only fires for the empty
      // list). `_gearCaption` upper-cases both fields:
      // `'${sizeLabel.toUpperCase()} ${name.toUpperCase()}'`.
      await seedDevDataIfEmpty(db);
      await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', prefs: await _prefs()));
      await tester.pumpAndSettle();

      expect(find.text('6.0 DUOTONE SLICK 6.0'), findsOneWidget);

      await _settle(tester);
    },
  );

  testWidgets('shows "No GPS track" when a session has no track points', (
    tester,
  ) async {
    // A gap the dev seed never produces (every seed session has a walked
    // track) — inserted directly via the DAO to exercise the empty-track
    // edge case explicitly called out by the task brief.
    await db.sessionDao.insertFullSession(
      summary: SessionSummary(
        id: 'no-track-session',
        sport: Sport.wing,
        startedAt: DateTime(2026, 1, 1, 10),
        durationS: 600,
      ),
      metrics: const SessionMetrics(
        speed: SpeedStats(
          maxSpeedMs: 0,
          avgMovingSpeedMs: 0,
          distanceM: 0,
          movingTimeS: 0,
        ),
        jumps: [],
        maneuvers: [],
        foil: null,
        issues: [],
      ),
      cleanedTrack: const [],
      spotName: 'Empty Spot',
    );

    await tester.pumpWidget(_appWith(db, 'no-track-session', prefs: await _prefs()));
    await tester.pumpAndSettle();

    expect(find.text('No GPS track'), findsOneWidget);
    expect(find.text('No jumps this session'), findsOneWidget);

    await _settle(tester);
  });

  testWidgets('sessione senza altimetro: nessuna altezza, ma i salti sono dichiarati', (
    tester,
  ) async {
    await db.sessionDao.insertFullSession(
      summary: SessionSummary(
        id: 'no-baro-session',
        sport: Sport.kite,
        startedAt: DateTime(2026, 2, 2, 15),
        durationS: 1800,
        baroAvailable: false,
      ),
      metrics: const SessionMetrics(
        speed: SpeedStats(
          maxSpeedMs: 11,
          avgMovingSpeedMs: 8,
          distanceM: 9000,
          movingTimeS: 1200,
        ),
        jumps: [],
        maneuvers: [],
        foil: null,
        issues: [],
        jumpsWithoutHeight: 4,
      ),
      cleanedTrack: const [],
      spotName: 'No Baro Spot',
    );

    await tester.pumpWidget(_appWith(db, 'no-baro-session', prefs: await _prefs()));
    await tester.pumpAndSettle();

    expect(find.text('4 jumps · height not measured'), findsOneWidget);
    expect(find.text('Enable Motion & Fitness on the watch to measure height'),
        findsOneWidget);
    expect(find.text('0.00'), findsNothing, reason: 'mai un\'altezza inventata');

    await _settle(tester);
  });

  testWidgets(
    'shows the plain "New PB" tag with no delta for a first-ever PB '
    '(nothing to compare against)',
    (tester) async {
      // A completely empty DB (no dev seed, no other session anywhere) —
      // this session's only jump is trivially the all-time best since
      // there's nothing else to compare it against. `_previousBestExcluding`
      // returns `null` here, and per the uniform "1d cleanup" edge-case
      // treatment, that must render the same plain "New PB" tag Session
      // Detail already shows (no strikethrough/delta), not omit the tag.
      await db.sessionDao.insertFullSession(
        summary: SessionSummary(
          id: 'first-ever-pb-session',
          sport: Sport.wing,
          startedAt: DateTime(2026, 1, 1, 10),
          durationS: 600,
        ),
        metrics: const SessionMetrics(
          speed: SpeedStats(
            maxSpeedMs: 0,
            avgMovingSpeedMs: 0,
            distanceM: 0,
            movingTimeS: 0,
          ),
          jumps: [
            Jump(
              tTakeoffMs: 1000,
              airtimeMs: 2000,
              heightM: 5.0,
              landingPeakG: 1.8,
            ),
          ],
          maneuvers: [],
          foil: null,
          issues: [],
        ),
        cleanedTrack: const [],
        spotName: 'First Ever Spot',
      );

      await tester.pumpWidget(_appWith(db, 'first-ever-pb-session', prefs: await _prefs()));
      await tester.pumpAndSettle();

      // `MonoLabel` uppercases at render time, so the mixed-case `pbLabel`
      // ('New PB') renders as 'NEW PB' — same casing the existing "shows the
      // NEW PB tag..." test above asserts for the with-delta case.
      expect(find.text('NEW PB'), findsOneWidget);
      expect(find.textContaining('NEW PB +'), findsNothing);

      await _settle(tester);
    },
  );

  testWidgets('quad condizioni: valori reali dal blob, nessuna nota-promessa (N88)', (tester) async {
    const String sessionId = 'conditions-session';
    await _insertBareSession(db, sessionId);
    await db.sessionDao.updateAnnotations(
      id: sessionId,
      conditionsJson: Value(
        jsonEncode(
          SessionConditions(
            windKn: 18,
            gustKn: 24,
            dirDeg: 200,
            tempC: 29,
            observedAtUtc: DateTime.utc(2026, 8, 4, 15),
            source: 'open-meteo',
          ).toJson(),
        ),
      ),
    );

    await tester.pumpWidget(_appWith(db, sessionId, prefs: await _prefs()));
    await tester.pumpAndSettle();

    expect(find.text('18'), findsWidgets);
    expect(find.text('24'), findsWidgets);
    expect(find.text('SSW'), findsOneWidget);
    expect(find.text('29°'), findsOneWidget);
    expect(find.textContaining('Conditions logging arrives'), findsNothing);

    await _settle(tester);
  });

  testWidgets('senza blob condizioni il quad resta a — (data honesty)', (tester) async {
    const String sessionId = 'no-conditions-session';
    await _insertBareSession(db, sessionId);

    await tester.pumpWidget(_appWith(db, sessionId, prefs: await _prefs()));
    await tester.pumpAndSettle();

    expect(find.text('—'), findsWidgets);
    expect(find.textContaining('Conditions logging arrives'), findsNothing);

    await _settle(tester);
  });

  testWidgets('wing senza metriche foil: tile a "—", mai 0:00 (N319)', (
    tester,
  ) async {
    await db.sessionDao.insertFullSession(
      summary: SessionSummary(
        id: 'wing-no-imu',
        sport: Sport.wing,
        startedAt: DateTime(2026, 1, 2, 10),
        durationS: 1800,
      ),
      metrics: const SessionMetrics(
        speed: SpeedStats(
          maxSpeedMs: 9,
          avgMovingSpeedMs: 7,
          distanceM: 12000,
          movingTimeS: 1500,
        ),
        jumps: [],
        maneuvers: [],
        foil: null,
        issues: [],
      ),
      cleanedTrack: const [],
    );

    await tester.pumpWidget(_appWith(db, 'wing-no-imu', prefs: await _prefs()));
    await tester.pumpAndSettle();

    // `MonoLabel` maiuscola le didascalie a render time (cfr. gli altri
    // test di questo file sul tag 'NEW PB').
    expect(find.text('FOIL TIME · —'), findsOneWidget);
    expect(find.text('0:00'), findsNothing);
    // pump/min senza foil non è zero: è sconosciuto
    expect(find.text('PUMP / MIN'), findsOneWidget);
    expect(find.text('—'), findsWidgets);

    await _settle(tester);
  });

  testWidgets('senza vento il tile conta le virate e la nota lo dice (N222)', (
    tester,
  ) async {
    final SynthSession s = buildWingSession();
    final analyzed = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(
      summary: s.payload.summary,
      metrics: analyzed.metrics,
      cleanedTrack: analyzed.cleanedTrack,
    );

    await tester.pumpWidget(_appWith(db, s.payload.summary.id, prefs: await _prefs()));
    await tester.pumpAndSettle();

    // `MonoLabel` maiuscola le didascalie a render time.
    expect(find.text('TURNS LANDED'), findsOneWidget);
    expect(find.text('GYBES LANDED'), findsNothing);
    expect(
      find.text(
        'Wind unknown for this session: turns are counted, not classified.',
      ),
      findsOneWidget,
    );

    await _settle(tester);
  });

  // Ogni blob v2 già in DB porta `kind` per convenzione (asse+90°) e nessun
  // vento: la schermata non deve contarci sopra dei "gybes" mentre la nota
  // dichiara di non conoscere il vento (fix round 1).
  testWidgets('blob v2 in DB: etichette vecchie ignorate, tile e nota concordi', (
    tester,
  ) async {
    final SynthSession s = buildWingSession();
    final analyzed = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(
      summary: s.payload.summary,
      metrics: analyzed.metrics,
      cleanedTrack: analyzed.cleanedTrack,
    );
    final Map<String, dynamic> v2 =
        (jsonDecode(jsonEncode(analyzed.metrics.toJson())) as Map)
            .cast<String, dynamic>()
          ..remove('wind');
    v2['maneuvers'] = [
      for (final Object? raw in v2['maneuvers'] as List)
        {...(raw as Map).cast<String, dynamic>(), 'kind': 'gybe'},
    ];
    await (db.update(db.sessions)
          ..where((t) => t.id.equals(s.payload.summary.id)))
        .write(
          SessionsCompanion(
            metricsJson: Value(jsonEncode(v2)),
            metricsVersion: const Value(2),
          ),
        );

    await tester.pumpWidget(_appWith(db, s.payload.summary.id, prefs: await _prefs()));
    await tester.pumpAndSettle();

    expect(find.text('TURNS LANDED'), findsOneWidget);
    expect(find.text('GYBES LANDED'), findsNothing);
    expect(
      find.text(
        'Wind unknown for this session: turns are counted, not classified.',
      ),
      findsOneWidget,
    );

    await _settle(tester);
  });

  // Vento noto (è nel quad qui sopra) ma non applicato alle manovre: la
  // schermata non può dire "wind unknown" e mostrare DIR SSW nella stessa
  // colonna (fix round 1).
  testWidgets('condizioni note ma vento non applicato: la nota distingue i casi', (
    tester,
  ) async {
    final SynthSession s = buildWingSession();
    final analyzed = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(
      summary: s.payload.summary,
      metrics: analyzed.metrics,
      cleanedTrack: analyzed.cleanedTrack,
    );
    await db.sessionDao.updateAnnotations(
      id: s.payload.summary.id,
      conditionsJson: Value(
        jsonEncode(
          SessionConditions(
            windKn: 18,
            gustKn: 24,
            dirDeg: 200,
            tempC: 29,
            observedAtUtc: DateTime.utc(2026, 8, 4, 15),
            source: 'open-meteo',
          ).toJson(),
        ),
      ),
    );

    await tester.pumpWidget(_appWith(db, s.payload.summary.id, prefs: await _prefs()));
    await tester.pumpAndSettle();

    expect(find.text('SSW'), findsOneWidget);
    expect(
      find.text(
        'Wind 200° (SSW) 18 kt logged for this session, but not applied to '
        'its turns: turns are counted, not classified.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Wind unknown'), findsNothing);
    expect(find.text('TURNS LANDED'), findsOneWidget);

    await _settle(tester);
  });

  testWidgets('mostra VMG e angolo al vento, "—" quando non ci sono dati (N223)', (
    tester,
  ) async {
    await db.sessionDao.insertFullSession(
      summary: SessionSummary(
        id: 'upwind-session',
        sport: Sport.wing,
        startedAt: DateTime(2026, 1, 3, 10),
        durationS: 3600,
      ),
      metrics: const SessionMetrics(
        speed: SpeedStats(
          maxSpeedMs: 11,
          avgMovingSpeedMs: 8,
          distanceM: 24000,
          movingTimeS: 3000,
        ),
        jumps: [],
        maneuvers: [],
        foil: null,
        issues: [],
        wind: SessionWind(fromDeg: 0, source: WindSource.forecastAxis),
        upwind: UpwindStats(
          vmgMs: 5.66,
          avgAngleDeg: 45.2,
          avgSpeedMs: 8,
          pointCount: 240,
        ),
      ),
      cleanedTrack: const [],
    );

    await tester.pumpWidget(_appWith(db, 'upwind-session', prefs: await _prefs()));
    await tester.pumpAndSettle();

    // `MonoLabel` maiuscola le didascalie a render time.
    expect(find.text('UPWIND VMG KT'), findsOneWidget);
    expect(find.text('11.0'), findsOneWidget); // 5.66 m/s ≈ 11.0 kt
    expect(find.text('UPWIND ANGLE °'), findsOneWidget);
    expect(find.text('45'), findsOneWidget);

    await _settle(tester);
  });

  testWidgets('senza bolina misurata i tile VMG mostrano "—" (data honesty)', (
    tester,
  ) async {
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', prefs: await _prefs()));
    await tester.pumpAndSettle();

    expect(find.text('UPWIND VMG KT'), findsOneWidget);
    expect(find.text('UPWIND ANGLE °'), findsOneWidget);
    expect(find.text('—'), findsWidgets);

    await _settle(tester);
  });

  testWidgets('never-published session pre-selects the default visibility pref', (tester) async {
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(
      _appWith(db, 'dev-seed-wing-pb', prefs: await _prefs({'pref_default_visibility': 'followers'})),
    );
    await tester.pumpAndSettle();

    final KiteSegmentedControl control = tester.widget(find.byType(KiteSegmentedControl));
    expect(control.selectedIndex, 1); // private=0, followers=1, public=2
    await _settle(tester);
  });

  testWidgets('diary: feeling, notes and gear are saved on the local row and re-rendered', (tester) async {
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-kite-1', prefs: await _prefs()));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const ValueKey('diary-save-button')));
    await tester.tap(find.byKey(const ValueKey('diary-feeling-4')));
    await tester.enterText(find.byKey(const ValueKey('diary-notes-field')), 'Onshore, gusty');
    // dev seed: dev-seed-kite-1 ha gia' North Reach 9.0; aggiungiamo la 4.5.
    await tester.tap(find.byKey(const ValueKey('diary-gear-dev-seed-gear-wing-45')));
    await tester.tap(find.byKey(const ValueKey('diary-save-button')));
    await tester.pumpAndSettle();

    final SessionRow row = (await db.sessionDao.sessionById('dev-seed-kite-1'))!;
    expect(row.feeling, 4);
    expect(row.notes, 'Onshore, gusty');
    final links = await (db.select(db.sessionGear)..where((t) => t.sessionId.equals('dev-seed-kite-1'))).get();
    expect(links.map((l) => l.gearId).toSet(), {'dev-seed-gear-kite-90', 'dev-seed-gear-wing-45'});
    // La riga condizioni mostra il gear appena collegato (sessionDetailProvider
    // invalidato). Il testo cercato e' nel formato della didascalia
    // condizioni ('<taglia> <NOME>'), non in quello del chip del diario
    // ('<NOME> <taglia>'): senza la taglia in testa la stringa vivrebbe in
    // entrambi i widget e non direbbe piu' nulla sul re-render.
    expect(find.textContaining('4.5 DUOTONE SLICK 4.5'), findsOneWidget);
    await _settle(tester);
  });

  testWidgets('diary: deselecting the feeling clears it on the row and stays cleared', (tester) async {
    // Review E4.5 round 1, rilievo 2: il chip si deselezionava ma la riga
    // restava col vecchio valore, e al rientro tornava acceso.
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-kite-1', prefs: await _prefs()));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const ValueKey('diary-save-button')));
    await tester.tap(find.byKey(const ValueKey('diary-feeling-4')));
    await tester.tap(find.byKey(const ValueKey('diary-save-button')));
    await tester.pumpAndSettle();
    expect((await db.sessionDao.sessionById('dev-seed-kite-1'))!.feeling, 4);

    // Secondo tocco sullo stesso chip = deseleziono.
    await tester.tap(find.byKey(const ValueKey('diary-feeling-4')));
    await tester.tap(find.byKey(const ValueKey('diary-save-button')));
    await tester.pumpAndSettle();

    expect((await db.sessionDao.sessionById('dev-seed-kite-1'))!.feeling, isNull);
    await _settle(tester);
  });

  testWidgets('diary: feeling and gear chips honour the 48px tap target (ui-spec §4)', (tester) async {
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-kite-1', prefs: await _prefs()));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const ValueKey('diary-save-button')));
    for (final String key in <String>['diary-feeling-1', 'diary-feeling-5', 'diary-gear-dev-seed-gear-wing-45']) {
      final Size size = tester.getSize(find.byKey(ValueKey(key)));
      expect(size.height, greaterThanOrEqualTo(48), reason: key);
      expect(size.width, greaterThanOrEqualTo(48), reason: key);
    }
    await _settle(tester);
  });

  testWidgets('published session keeps the visibility control and a change is written locally', (tester) async {
    await seedDevDataIfEmpty(db);
    await (db.update(db.sessions)..where((t) => t.id.equals('dev-seed-wing-pb'))).write(
      SessionsCompanion(
        visibility: const Value('public'),
        syncStatus: const Value('synced'),
        publishedAt: Value(DateTime.now()),
      ),
    );
    await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', prefs: await _prefs()));
    await tester.pumpAndSettle();

    expect(find.text(_en.syncStatusPublishedCaption), findsOneWidget);
    expect(find.text(_en.sessionPublishCta.toUpperCase()), findsNothing);
    final Finder control = find.byKey(const ValueKey('publish-visibility-control'));
    expect(control, findsOneWidget);
    expect(tester.widget<KiteSegmentedControl>(control).selectedIndex, 2);

    await tester.ensureVisible(control);
    await tester.tap(find.text(_en.visibilityPrivateCaption));
    await tester.pumpAndSettle();

    expect((await db.sessionDao.sessionById('dev-seed-wing-pb'))!.visibility, 'private');
    expect(tester.widget<KiteSegmentedControl>(control).selectedIndex, 0);
    await _settle(tester);
  });

  testWidgets('published session shows "Rimuovi dalla community" (needs a SyncService)', (tester) async {
    await seedDevDataIfEmpty(db);
    await (db.update(db.sessions)..where((t) => t.id.equals('dev-seed-wing-pb'))).write(
      SessionsCompanion(syncStatus: const Value('synced'), publishedAt: Value(DateTime.now())),
    );
    final FakeSyncApi fake = FakeSyncApi();
    final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          kiteDbProvider.overrideWithValue(db),
          preferencesProvider.overrideWithValue(await _prefs()),
          syncServiceProvider.overrideWithValue(service),
        ],
        child: localizedHome(home: const SessionDetailScreen(sessionId: 'dev-seed-wing-pb')),
      ),
    );
    await tester.pumpAndSettle();

    final Finder button = find.byKey(const ValueKey('publish-unpublish-button'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.text(_en.commonRemove));
    await tester.pumpAndSettle();

    expect((await db.sessionDao.sessionById('dev-seed-wing-pb'))!.syncStatus, 'local');
    expect(find.text(_en.sessionPublishCta.toUpperCase()), findsOneWidget);
    await _settle(tester);
  });

  testWidgets('con la pubblicazione in coda la rimozione è disabilitata', (tester) async {
    // Review E4.7 round 1, rilievo 4: con `queued` il publish può essere
    // fermo sulla rete e al ritorno riscrive `syncStatus: 'synced'` sopra il
    // `local`/`private` appena scritto da `unpublishSession` — riga
    // "Pubblicata" a schermo, copia remota cancellata dalla delete che drena
    // regolarmente.
    await seedDevDataIfEmpty(db);
    await (db.update(db.sessions)..where((t) => t.id.equals('dev-seed-wing-pb'))).write(
      SessionsCompanion(syncStatus: const Value('queued'), publishedAt: Value(DateTime.now())),
    );
    final FakeSyncApi fake = FakeSyncApi();
    final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          kiteDbProvider.overrideWithValue(db),
          preferencesProvider.overrideWithValue(await _prefs()),
          syncServiceProvider.overrideWithValue(service),
        ],
        child: localizedHome(home: const SessionDetailScreen(sessionId: 'dev-seed-wing-pb')),
      ),
    );
    await tester.pumpAndSettle();

    final Finder button = find.byKey(const ValueKey('publish-unpublish-button'));
    await tester.ensureVisible(button);
    expect(tester.widget<KiteOutlineButton>(button).onPressed, isNull);

    // E un tap non apre nulla: la sessione resta come sta.
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text(_en.commonRemove), findsNothing);
    expect((await db.sessionDao.sessionById('dev-seed-wing-pb'))!.syncStatus, 'queued');
    await _settle(tester);
  });

  testWidgets('⋯ → Elimina sessione → confirm deletes the local row and leaves the screen', (tester) async {
    await seedDevDataIfEmpty(db);
    final GoRouter router = GoRouter(
      initialLocation: '/session/dev-seed-no-jump',
      routes: [
        GoRoute(path: KiteRoutes.home, builder: (c, s) => const Scaffold(body: Text('HOME'))),
        GoRoute(path: '/session/:id', builder: (c, s) => SessionDetailScreen(sessionId: s.pathParameters['id']!)),
      ],
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [kiteDbProvider.overrideWithValue(db), preferencesProvider.overrideWithValue(await _prefs())],
      child: localizedRouterHome(routerConfig: router),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('session-more-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('session-edit-track-row')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('session-delete-row')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_en.commonDelete));
    await tester.pumpAndSettle();

    expect(await db.sessionDao.sessionById('dev-seed-no-jump'), isNull);
    expect(find.text('HOME'), findsOneWidget);
    await _settle(tester);
  });

  testWidgets('header shows the recording device model, or "—" when unknown (N181)', (tester) async {
    // Il seed va per primo: `seedDevDataIfEmpty` semina solo su un DB vuoto.
    await seedDevDataIfEmpty(db);
    await db.sessionDao.insertFullSession(
      summary: SessionSummary(
        id: 'series9', sport: Sport.kite, startedAt: DateTime(2026, 1, 1, 10), durationS: 600,
        deviceModel: 'Apple Watch Series 9',
      ),
      metrics: const SessionMetrics(
        speed: SpeedStats(maxSpeedMs: 0, avgMovingSpeedMs: 0, distanceM: 0, movingTimeS: 0),
        jumps: [], maneuvers: [], foil: null, issues: [],
      ),
      cleanedTrack: const [],
    );

    await tester.pumpWidget(_appWith(db, 'series9', prefs: await _prefs()));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('session-device-model'))).data,
      'APPLE WATCH SERIES 9',
    );
    expect(find.text('WATCH ULTRA'), findsNothing);
    await _settle(tester);

    // Il seed di debug non viene da nessun watch: nessun modello inventato,
    // l'header mostra il trattino.
    await tester.pumpWidget(_appWith(db, 'dev-seed-kite-1', prefs: await _prefs()));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('session-device-model'))).data,
      '—',
    );
    expect(find.text('WATCH ULTRA'), findsNothing);
    await _settle(tester);
  });

  testWidgets('A21: il foglio "ALL 20 JUMPS" scrolla fino al ventesimo salto', (tester) async {
    usePhoneSurface(tester);
    await _insertManyJumpsSession(db);
    await tester.pumpWidget(_appWith(db, 'many-jumps', prefs: await _prefs()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('ALL 20 JUMPS'));
    await tester.pumpAndSettle();

    expectNoOverflow(tester);
    expect(find.text('#1'), findsOneWidget);
    expect(find.text('#20'), findsNothing); // fuori dalla finestra, ma raggiungibile

    final Finder sheetList = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.byType(Scrollable),
    );
    expect(sheetList, findsOneWidget);

    await tester.scrollUntilVisible(find.text('#20'), 120, scrollable: sheetList);
    await tester.pumpAndSettle();
    expect(find.text('#20'), findsOneWidget);

    await _settle(tester);
  });

  testWidgets('A23: una sessione mai pubblicata non parte da "Privata" e spiega le opzioni', (
    tester,
  ) async {
    usePhoneSurface(tester);
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', prefs: await _prefs()));
    await tester.pumpAndSettle();

    final Finder control = find.byKey(const ValueKey('publish-visibility-control'));
    // `ensureVisible` e non `scrollUntilVisible`: la schermata ha più di uno
    // Scrollable (la pagina e i chip gear del diario) e il contenuto è già
    // costruito, dentro un SingleChildScrollView.
    await tester.ensureVisible(control);
    await tester.pumpAndSettle();

    // 1 = Follower. Prima era 0 (Privata): una sessione mai pubblicata ha
    // `visibility: 'private'` solo per default di colonna, non per scelta
    // dell'utente.
    expect(tester.widget<KiteSegmentedControl>(control).selectedIndex, 1);
    expect(
      find.text(_en.visibilityFollowersNote),
      findsOneWidget,
    );

    await tester.tap(find.text(_en.visibilityPrivateCaption));
    await tester.pumpAndSettle();
    expect(
      find.text(_en.visibilityPrivateNote),
      findsOneWidget,
    );

    await _settle(tester);
  });

  testWidgets(
    'A23: "Privata" scelta davvero in Profilo resta selezionata al publish',
    (tester) async {
      // Fix round 1, rilievo 3: il test qui sopra non discrimina — 'followers'
      // è anche il fallback, quindi passerebbe identico se la preferenza
      // venisse ignorata del tutto. Questo è il caso che conta: il suo
      // fallimento pubblicherebbe più largamente di quanto l'utente ha
      // chiesto.
      usePhoneSurface(tester);
      await seedDevDataIfEmpty(db);
      await tester.pumpWidget(
        _appWith(
          db,
          'dev-seed-wing-pb',
          prefs: await _prefs({'pref_default_visibility': 'private'}),
        ),
      );
      await tester.pumpAndSettle();

      final Finder control = find.byKey(
        const ValueKey('publish-visibility-control'),
      );
      await tester.ensureVisible(control);
      await tester.pumpAndSettle();

      expect(tester.widget<KiteSegmentedControl>(control).selectedIndex, 0);
      expect(
        find.text(_en.visibilityPrivateNote),
        findsOneWidget,
      );

      await _settle(tester);
    },
  );

  testWidgets(
    'A23: "Pubblica" scelta in Profilo non viene retrocessa a Follower',
    (tester) async {
      usePhoneSurface(tester);
      await seedDevDataIfEmpty(db);
      await tester.pumpWidget(
        _appWith(
          db,
          'dev-seed-wing-pb',
          prefs: await _prefs({'pref_default_visibility': 'public'}),
        ),
      );
      await tester.pumpAndSettle();

      final Finder control = find.byKey(
        const ValueKey('publish-visibility-control'),
      );
      await tester.ensureVisible(control);
      await tester.pumpAndSettle();

      expect(tester.widget<KiteSegmentedControl>(control).selectedIndex, 2);
      expect(
        find.text(_en.visibilityPublicNote),
        findsOneWidget,
      );

      await _settle(tester);
    },
  );

  test(
    'A23: il default preselezionato dal publish è quello che Profilo dichiara',
    () {
      // Le due costanti vivono in file diversi (UI e data layer) e prima
      // divergevano: Profilo/export dicevano PRIVATE, il selettore partiva da
      // Follower. Questo test è il vincolo che le tiene allineate.
      expect(kVisibilityValues[kPublishDefaultVisibilityIndex], kDefaultVisibility);
    },
  );

  testWidgets('N89: publishSession che lancia mostra la SnackBar, non un errore async muto', (
    tester,
  ) async {
    usePhoneSurface(tester);
    await seedDevDataIfEmpty(db);

    // DB separato e già chiuso: la transazione di `publishSession` lancia,
    // mentre lo schermo continua a leggere il DB vero. Il secondo `KiteDb` è
    // deliberato (executor diverso, nessuna race): l'avviso di drift
    // sporcherebbe soltanto l'output.
    final bool warned = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    addTearDown(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = warned);
    final KiteDb brokenDb = KiteDb(NativeDatabase.memory());
    await brokenDb.close();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          kiteDbProvider.overrideWithValue(db),
          preferencesProvider.overrideWithValue(await _prefs()),
          authRepositoryProvider.overrideWithValue(
            AuthRepository.withAuthClient(_FakeAuthClient(_fakeUser('me'))),
          ),
          syncServiceProvider.overrideWithValue(
            SyncService(db: brokenDb, api: _UnusedSyncApi(), autoDrain: false),
          ),
        ],
        child: localizedHome(
          home: const SessionDetailScreen(sessionId: 'dev-seed-wing-pb'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final Finder cta = find.text(_en.sessionPublishCta.toUpperCase());
    await tester.ensureVisible(cta);
    await tester.pumpAndSettle();
    await tester.tap(cta);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text(_en.sessionPublishFailed), findsOneWidget);
    // Il bottone è tornato utilizzabile, non bloccato su "Pubblicazione…".
    expect(find.text(_en.sessionPublishCta.toUpperCase()), findsOneWidget);

    await _settle(tester);
  });

  testWidgets('A77: hero card con altezza a due cifre a 375pt e 1.3× — nessun overflow', (
    tester,
  ) async {
    usePhoneSurface(tester, logical: kSmallPhoneLogicalSize, dpr: 2.0);
    useTextScale(tester, 1.3);
    await _insertManyJumpsSession(db);
    await tester.pumpWidget(_appWith(db, 'many-jumps', prefs: await _prefs()));
    await tester.pumpAndSettle();

    expect(find.text('12.40'), findsOneWidget);
    expectNoOverflow(tester);

    await _settle(tester);
  });

  testWidgets('A107: nome gear lungo a 375pt — la conditions row ellissizza, non sfora', (
    tester,
  ) async {
    usePhoneSurface(tester, logical: kSmallPhoneLogicalSize, dpr: 2.0);
    await _insertManyJumpsSession(db);
    await db.into(db.gearItems).insert(
      GearItemsCompanion.insert(
        id: 'gear-long',
        kind: 'foil',
        name: 'Armstrong High Aspect 1125 Front Wing Performance',
        sizeLabel: '1125',
      ),
    );
    await db
        .into(db.sessionGear)
        .insert(SessionGearCompanion.insert(sessionId: 'many-jumps', gearId: 'gear-long'));

    await tester.pumpWidget(_appWith(db, 'many-jumps', prefs: await _prefs()));
    await tester.pumpAndSettle();

    expectNoOverflow(tester);

    await _settle(tester);
  });

  testWidgets('N254: il plate della mappa è isolato in un RepaintBoundary', (tester) async {
    usePhoneSurface(tester);
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', prefs: await _prefs()));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('sessionTrackPlate')),
      findsOneWidget,
    );
    expect(
      find.ancestor(
        of: find.byKey(const ValueKey('sessionTrackPlate')),
        matching: find.byType(RepaintBoundary),
      ),
      findsWidgets,
    );

    await _settle(tester);
  });

  // ── "Dai un nome a questo posto" (spec §7.1) — percorso PRIMARIO della
  // proposta spot, copertura zero fino alla review finale: nessun test
  // esercitava il gate offline/autenticazione né la chiamata a
  // `saveEnrichment` al termine di una proposta riuscita.
  group('session-name-spot — percorso primario di proposta (spec §7.1)', () {
    const String sessionId = 'session-no-spot';

    Future<void> insertSessionWithTrackNoSpot(KiteDb db) => db.sessionDao.insertFullSession(
      summary: SessionSummary(id: sessionId, sport: Sport.wing, startedAt: DateTime(2026, 1, 1, 10), durationS: 600),
      metrics: const SessionMetrics(
        speed: SpeedStats(maxSpeedMs: 0, avgMovingSpeedMs: 0, distanceM: 0, movingTimeS: 0),
        jumps: [],
        maneuvers: [],
        foil: null,
        issues: [],
      ),
      // `session_enricher` ha già provato `nearest()` senza trovare nulla: la
      // traccia esiste (coordinate reali) ma `spotName` resta null — è
      // esattamente la condizione che accende il bottone.
      cleanedTrack: const [TrackPoint(tMs: 0, lat: 37.86, lon: 12.48, speedMs: 5)],
    );

    testWidgets('offline (nessun spotProposalRepositoryProvider): il bottone non compare', (tester) async {
      await insertSessionWithTrackNoSpot(db);
      await tester.pumpWidget(_appWith(db, sessionId, prefs: await _prefs()));
      await tester.pumpAndSettle();

      // `spotName` è vuoto: senza il gate offline il bottone comparirebbe
      // comunque, solo spento — qui deve mancare del tutto (Task 9's own
      // doc comment: `ProposeSpotSheet._confirm` fa un `!` non-null sul
      // repository).
      expect(find.byKey(const ValueKey('session-name-spot')), findsNothing);
      expect(find.text(_en.sessionUnnamedSpot), findsOneWidget);
      await _settle(tester);
    });

    testWidgets('utente non autenticato: il tap apre il LoginSheet, non la sheet di proposta', (
      tester,
    ) async {
      await insertSessionWithTrackNoSpot(db);
      final _FakeSessionProposalApi proposalApi = _FakeSessionProposalApi();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            kiteDbProvider.overrideWithValue(db),
            preferencesProvider.overrideWithValue(await _prefs()),
            spotProposalRepositoryProvider.overrideWithValue(
              SpotProposalRepository(proposalApi, userId: 'u1'),
            ),
            // Esplicito: è il ramo "non loggato" di `ensureSignedIn` che
            // questo test vuole esercitare, non solo il default del test
            // harness.
            isSignedInProvider.overrideWithValue(false),
          ],
          child: localizedHome(home: const SessionDetailScreen(sessionId: sessionId)),
        ),
      );
      await tester.pumpAndSettle();

      final Finder button = find.byKey(const ValueKey('session-name-spot'));
      expect(button, findsOneWidget);
      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(find.byType(LoginSheet), findsOneWidget);
      expect(find.text(_en.spotSessionUnknownTitle), findsNothing);
      expect(proposalApi.lastRow, isNull);
      expect((await db.sessionDao.metaById(sessionId))!.spotId, isNull);

      // Si chiude il LoginSheet (barrier) invece di completare il login: il
      // percorso resta "non ha proposto nulla", non un login a metà.
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      await _settle(tester);
    });

    testWidgets(
      'proposta riuscita: chiama saveEnrichment con lo spotId giusto e spegne il bottone',
      (tester) async {
        await insertSessionWithTrackNoSpot(db);
        final _FakeSessionProposalApi proposalApi = _FakeSessionProposalApi();
        final FakeSyncApi syncApi = FakeSyncApi();
        final SyncService syncService = SyncService(
          db: db,
          api: syncApi,
          currentUserId: () => 'u1',
          autoDrain: false,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              kiteDbProvider.overrideWithValue(db),
              preferencesProvider.overrideWithValue(await _prefs()),
              spotProposalRepositoryProvider.overrideWithValue(
                SpotProposalRepository(proposalApi, userId: 'u1'),
              ),
              syncServiceProvider.overrideWithValue(syncService),
              isSignedInProvider.overrideWithValue(true),
            ],
            child: localizedHome(home: const SessionDetailScreen(sessionId: sessionId)),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('session-name-spot')));
        await tester.pumpAndSettle();

        // Percorso "dalla sessione": lat/lon noti, il geocoding si salta —
        // si arriva dritti alla fase di conferma (nearby vuoto: nessun
        // duplicato).
        expect(find.text(_en.spotSessionUnknownTitle), findsOneWidget);
        final Finder nameField = find.byKey(const ValueKey('propose-name-field'));
        expect(nameField, findsOneWidget);
        await tester.enterText(nameField, 'Spot Nuovo Dalla Sessione');
        await tester.pump();

        await tester.tap(find.byKey(const ValueKey('propose-confirm')));
        await tester.pumpAndSettle();
        // Lo SnackBar di conferma (durata Material default, 4s) altrimenti
        // resta a schermo: lo si lascia esaurire.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        expect(proposalApi.lastRow, isNotNull);
        expect(proposalApi.lastRow!['name'], 'Spot Nuovo Dalla Sessione');
        expect(proposalApi.lastRow!['lat'], 37.86);
        expect(proposalApi.lastRow!['lon'], 12.48);

        // Il cuore del test: `saveEnrichment` ha scritto esattamente l'id e
        // il nome dello spot appena proposto, non un vecchio/altro valore.
        final SessionMeta? meta = await db.sessionDao.metaById(sessionId);
        expect(meta, isNotNull);
        expect(meta!.spotId, 'session-proposed-spot-id');
        expect(meta.spotName, 'Spot Nuovo Dalla Sessione');

        // La schermata si è ri-arricchita da sé (invalidate del provider
        // one-shot): il bottone di proposta è sparito, il titolo mostra il
        // nome vero.
        expect(find.byKey(const ValueKey('session-name-spot')), findsNothing);
        expect(find.text('Spot Nuovo Dalla Sessione'), findsOneWidget);

        await _settle(tester);
      },
    );
  });
}
