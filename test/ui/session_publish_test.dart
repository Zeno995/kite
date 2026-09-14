import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/data/remote/auth_repository.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:kite/data/session_dao.dart';
import 'package:kite/data/sync/sync_api.dart';
import 'package:kite/data/sync/sync_service.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/metrics/metrics_engine.dart';
import 'package:kite/ui/screens/session/session_detail_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../fixtures/fake_sync_api.dart';
import '../fixtures/synth.dart';
import '../support/pump_localized.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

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
      throw UnimplementedError();
  @override
  Future<void> signOut() async {}
}

User _user(String id) => User(id: id, appMetadata: const {}, userMetadata: const {}, aud: 'authenticated', createdAt: '2026-08-04T00:00:00.000Z');

/// `preferencesProvider` fa parte dell'override minimo da E4.2: il selettore
/// di visibilità di una sessione mai pubblicata parte dalla privacy di
/// default scelta in Profilo (qui il default `'private'`, nessun valore
/// salvato).
Widget _app(KiteDb db, SyncService sync, String sessionId, KitePreferences prefs) => ProviderScope(
  overrides: [
    kiteDbProvider.overrideWithValue(db),
    preferencesProvider.overrideWithValue(prefs),
    syncServiceProvider.overrideWithValue(sync),
    authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(_FakeAuthClient(_user('me')))),
  ],
  child: localizedHome(home: SessionDetailScreen(sessionId: sessionId)),
);

Future<void> _settle(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

/// Le label dei bottoni sono l'ultimo posto in cui `KiteText.uppercase()`
/// resta (ui-spec §1.4: mono 600 +.14em UPPERCASE, convenzione di E7.1):
/// l'ARB porta la forma naturale ('Publish session') e il bottone la disegna
/// maiuscola. Chip, segmenti e MonoLabel prendono invece la forma caption
/// già dall'ARB, e per quelle `toUpperCase()` è l'identità.
Finder _label(String text) => find.text(text.toUpperCase());

/// Runs one real `SyncService.drainOnce()` and remounts `SessionDetailScreen`
/// against the same `db`/`sync` so it renders whatever the drain left behind.
///
/// `drainOnce()`'s publish path always gzips the track via a real
/// `Isolate.run` (A93) — under `testWidgets`'s fake-async zone that never
/// completes without `tester.runAsync`. But `SessionDetailScreen` itself
/// live-`.watch()`es this session's row (`sessionsStreamProvider`), and a
/// write delivered through `runAsync`'s real zone to a *currently mounted*
/// watcher deadlocks the test binding — reproduced with a bare widget doing
/// nothing but `ref.watch(sessionsStreamProvider)`, so it's a binding
/// limitation, not a bug in this screen. Unmounting for the drain and
/// remounting fresh afterward sidesteps that deadlock while still exercising
/// the real `SyncService` (`Isolate.run` included) and the real screen
/// rendering the row it left behind.
///
/// DECISIONE DI RECORD (round di fix 3): deviazione dal brief accettata come
/// definitiva, dopo aver rimisurato entrambe le alternative su questo albero:
///  - `await sync.drainOnce()` nudo (forma letterale del brief) → il test
///    **non termina**: ucciso a 5:19 con `--timeout 45s` impostato, cioè
///    nemmeno il timeout per-test riesce a scattare;
///  - `runAsync(sync.drainOnce)` con la schermata montata → `TimeoutException
///    after 0:10:00` con `dart:isolate _RawReceivePort._handleMessage` in cima
///    allo stack.
/// L'unica strada per la conformità letterale sarebbe un seam in produzione
/// (`SyncService`) per saltare l'isolate sotto test: peggiorerebbe la
/// copertura (A93 richiede che il gzip sia *davvero* fuori dall'isolate UI, e
/// `sync_service_test.dart` lo verifica con `gzipOnThisIsolate`) e metterebbe
/// una leva test-only nel percorso di pubblicazione reale. Non si fa: si
/// preferisce l'harness deviante al codice di produzione indebolito.
Future<void> _drainAndRemount(
  WidgetTester tester,
  KiteDb db,
  SyncService sync,
  String sessionId,
  KitePreferences prefs,
) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
  await tester.runAsync(sync.drainOnce);
  await tester.pumpWidget(_app(db, sync, sessionId, prefs));
  await tester.pumpAndSettle();
}

void main() {
  late KiteDb db;
  late FakeSyncApi api;
  late SyncService sync;
  late String sessionId;
  late KitePreferences prefs;

  setUp(() async {
    db = KiteDb(NativeDatabase.memory());
    SharedPreferences.setMockInitialValues({});
    prefs = KitePreferences(await SharedPreferences.getInstance());
    final SynthSession s = buildKiteSession();
    final analyzed = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(summary: s.payload.summary, metrics: analyzed.metrics, cleanedTrack: analyzed.cleanedTrack, spotName: 'Talamone');
    sessionId = s.payload.summary.id;
    api = FakeSyncApi();
    sync = SyncService(db: db, api: api, currentUserId: () => 'me', autoDrain: false);
  });
  tearDown(() => db.close());

  testWidgets('Pubblica → In coda… → drain → Pubblicata (N3)', (tester) async {
    await tester.pumpWidget(_app(db, sync, sessionId, prefs));
    await tester.pumpAndSettle();
    await tester.ensureVisible(_label(_en.visibilityPublicCaption));
    await tester.tap(_label(_en.visibilityPublicCaption));
    await tester.pumpAndSettle();
    await tester.ensureVisible(_label(_en.sessionPublishCta));
    await tester.tap(_label(_en.sessionPublishCta));
    await tester.pumpAndSettle();

    expect(_label(_en.syncStatusQueuedCaption), findsOneWidget);
    final SessionMeta queued = (await db.sessionDao.metaById(sessionId))!;
    expect(queued.syncStatus, 'queued');
    expect(queued.visibility, 'public');
    expect(queued.publishedByUserId, 'me');

    await _drainAndRemount(tester, db, sync, sessionId, prefs);
    expect(_label(_en.syncStatusPublishedCaption), findsOneWidget);
    expect(api.sessions.keys, [sessionId]);
    await _settle(tester);
  });

  testWidgets('errore permanente → "Pubblicazione non riuscita" con motivo e RIPROVA', (tester) async {
    api.failNextCall('publishSession', const SyncPermanentException('23514', 'max_jump_m fuori range'));
    await tester.pumpWidget(_app(db, sync, sessionId, prefs));
    await tester.pumpAndSettle();
    await tester.ensureVisible(_label(_en.sessionPublishCta));
    await tester.tap(_label(_en.sessionPublishCta));
    await tester.pumpAndSettle();
    await _drainAndRemount(tester, db, sync, sessionId, prefs);

    expect(_label(_en.syncStatusFailedCaption), findsOneWidget);
    expect(find.textContaining('23514'), findsOneWidget);

    await tester.ensureVisible(find.text(_en.commonRetryCaption));
    await tester.tap(find.text(_en.commonRetryCaption));
    await tester.pumpAndSettle();
    expect(_label(_en.syncStatusQueuedCaption), findsOneWidget);

    await _drainAndRemount(tester, db, sync, sessionId, prefs);
    expect(_label(_en.syncStatusPublishedCaption), findsOneWidget);
    await _settle(tester);
  });

  testWidgets('RIPORTA A LOCALE riespone il selettore di visibilità', (tester) async {
    api.failNextCall('publishSession', const SyncPermanentException('42501', 'rls'));
    await tester.pumpWidget(_app(db, sync, sessionId, prefs));
    await tester.pumpAndSettle();
    await tester.ensureVisible(_label(_en.sessionPublishCta));
    await tester.tap(_label(_en.sessionPublishCta));
    await tester.pumpAndSettle();
    await _drainAndRemount(tester, db, sync, sessionId, prefs);

    await tester.ensureVisible(find.text(_en.sessionDiscardToLocalCaption));
    await tester.tap(find.text(_en.sessionDiscardToLocalCaption));
    await tester.pumpAndSettle();
    expect(_label(_en.sessionPublishCta), findsOneWidget);
    expect((await db.sessionDao.metaById(sessionId))!.syncStatus, 'local');
    await _settle(tester);
  });
}
