/// E4.18 — la superficie che dice "questa scrittura non è ancora passata".
///
/// Verifica il comportamento vero, non i mock: la coda è un `OutboxDao` su un
/// DB in memoria, il worker è un [SyncService] reale con una `FakeSyncApi`
/// che rifiuta la DELETE, e "Riprova adesso" deve far arrivare davvero la
/// chiamata al server.
library;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:kite/data/sync/sync_api.dart';
import 'package:kite/data/sync/sync_service.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/domain/session_summary.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/metrics/speed_stats.dart';
import 'package:kite/ui/foundation/format.dart';
import 'package:kite/platform/host_platform.dart';
import 'package:kite/ui/screens/profile/profile_screen.dart';
import 'package:kite/ui/shell/router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fixtures/fake_sync_api.dart';
import '../support/pump_localized.dart';

/// Le stringhe attese sono quelle dell'ARB, non copie scritte a mano: il
/// router di prova monta la locale di default dei widget test (`en`).
final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));
const Locale _enLocale = Locale('en');

/// Il Profilo è più alto della superficie di default di `flutter_test`
/// (800×600): una superficie alta quanto un iPhone evita un
/// `ensureVisible` per ogni riga (stessa nota di `profile_paywall_test.dart`).
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(402, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

/// `ProfileScreen` tiene una sottoscrizione drift viva: va smontata dentro il
/// corpo del test, altrimenti il timer del teardown resta appeso.
Future<void> _settle(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

void main() {
  late KiteDb db;

  setUp(() {
    db = KiteDb(NativeDatabase.memory());
    PackageInfo.setMockInitialValues(
      appName: 'Kite',
      packageName: 'com.enzocorsiero.kite',
      version: '1.0.0',
      buildNumber: '3',
      buildSignature: '',
    );
  });

  tearDown(() async => db.close());

  Future<KitePreferences> prefs() async {
    SharedPreferences.setMockInitialValues({'onboarding_done': true});
    return KitePreferences(await SharedPreferences.getInstance());
  }

  Future<Widget> profileApp(SyncService sync) async {
    final GoRouter router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(path: '/', builder: (_, _) => const ProfileScreen()),
        GoRoute(
          path: '/session/:id',
          builder: (_, GoRouterState state) =>
              Scaffold(body: Text('DETTAGLIO ${state.pathParameters['id']}')),
        ),
      ],
    );
    return localizedRouterAppFollowingProvider(
      routerConfig: router,
      overrides: [
        preferencesProvider.overrideWithValue(await prefs()),
        kiteDbProvider.overrideWithValue(db),
        syncServiceProvider.overrideWithValue(sync),
        hostPlatformProvider.overrideWithValue(KiteHostPlatform.ios),
      ],
    );
  }

  SyncService service(FakeSyncApi api) => SyncService(
    db: db,
    api: api,
    autoDrain: false,
    currentUserId: () => 'me',
  );

  /// Sessione minima con traccia vuota: basta a essere pubblicata (e a
  /// fallire), e resta sotto la soglia oltre cui il publish comprime la
  /// traccia in un isolate — cosa che dentro il fake-async di `testWidgets`
  /// non tornerebbe mai.
  Future<void> insertSession(String id, DateTime startedAt) =>
      db.sessionDao.insertFullSession(
    summary: SessionSummary(
      id: id,
      sport: Sport.kite,
      startedAt: startedAt,
      durationS: 3600,
    ),
    metrics: const SessionMetrics(
      speed: SpeedStats(
        maxSpeedMs: 16.5,
        avgMovingSpeedMs: 9.0,
        distanceM: 1000,
        movingTimeS: 0,
      ),
      jumps: [],
      maneuvers: [],
      foil: null,
      issues: [],
    ),
    cleanedTrack: const [],
    spotName: 'Talamone',
  );

  /// Accoda una `delete_gear` e la fa fallire in modo permanente: l'entry
  /// resta parcheggiata in coda col suo motivo (nessun dead-letter).
  Future<void> parkGearDelete(FakeSyncApi api, SyncService sync) async {
    await db.gearDao.insertGear(
      id: 'g1',
      kind: 'wing',
      name: 'Slick',
      sizeLabel: '5.0',
    );
    await sync.deleteGear('g1');
    api.failNextCall(
      'deleteGear',
      const SyncPermanentException('42501', 'row-level security'),
    );
    await sync.drainOnce();
  }

  testWidgets('coda vuota: nessuna riga di sincronizzazione in Impostazioni', (
    tester,
  ) async {
    _useTallSurface(tester);
    await tester.pumpWidget(await profileApp(service(FakeSyncApi())));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('profile-sync-row')), findsNothing);
    expect(find.text(_en.syncStatusTitle), findsNothing);
    // Le altre righe ci sono: la sezione è montata, manca solo questa.
    expect(find.byKey(const ValueKey('profile-gear-row')), findsOneWidget);

    await _settle(tester);
  });

  testWidgets(
    'una delete_gear parcheggiata si legge col motivo, e Riprova adesso la fa passare',
    (tester) async {
      _useTallSurface(tester);
      final FakeSyncApi api = FakeSyncApi();
      final SyncService sync = service(api);
      await parkGearDelete(api, sync);

      await tester.pumpWidget(await profileApp(sync));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('profile-sync-row')), findsOneWidget);
      // Il trailing porta anche il chevron della riga.
      expect(find.textContaining(_en.syncStatusPendingCaption(1)), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('profile-sync-row')));
      await tester.pumpAndSettle();

      // Le intestazioni della sheet sono le sue (fix round 1, rilievo 1):
      // `syncStatusQueuedCaption`/`syncStatusFailedCaption` restano il badge
      // di UNA sessione nel dettaglio e non vanno riusate qui.
      expect(find.text(_en.syncStatusSheetQueuedCaption), findsOneWidget);
      expect(find.text(_en.syncStatusQueuedCaption), findsNothing);

      // Che cosa è, che cosa resta storto, e il motivo in chiaro.
      expect(find.text('Rimozione di un gear dal quiver'), findsOneWidget);
      expect(
        find.text(_en.syncStatusConsequence('il gear resta fuori dal quiver')),
        findsOneWidget,
      );
      expect(find.textContaining('42501'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('sync-retry-now')));
      await tester.pumpAndSettle();

      // La DELETE è davvero partita, e la sheet non promette più niente.
      expect(api.deletedGearIds, ['g1']);
      expect(find.text(_en.syncStatusEmpty), findsOneWidget);
      expect(find.byKey(const ValueKey('sync-retry-now')), findsNothing);

      await tester.tapAt(const Offset(200, 20)); // chiude la sheet
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('profile-sync-row')), findsNothing);

      await _settle(tester);
    },
  );

  testWidgets(
    'un riprova che fallisce di nuovo lascia la riga col motivo nuovo',
    (tester) async {
      _useTallSurface(tester);
      final FakeSyncApi api = FakeSyncApi();
      final SyncService sync = service(api);
      await parkGearDelete(api, sync);

      await tester.pumpWidget(await profileApp(sync));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('profile-sync-row')));
      await tester.pumpAndSettle();

      api.failNextCall(
        'deleteGear',
        const SyncPermanentException('42703', 'column does not exist'),
      );
      await tester.tap(find.byKey(const ValueKey('sync-retry-now')));
      await tester.pumpAndSettle();

      expect(api.deletedGearIds, isEmpty);
      expect(find.textContaining('42703'), findsOneWidget);
      expect(find.byKey(const ValueKey('sync-retry-now')), findsOneWidget);

      await _settle(tester);
    },
  );

  // Fix round 1, rilievo 2: il caso che *produce* la maggior parte delle
  // entry ferme è la sessione scaduta, ed è esattamente quello in cui
  // `drainOnce` non prova niente. Il bottone non può limitarsi a lampeggiare.
  testWidgets(
    'worker in pausa per un 401: il riprova lo dice invece di tacere',
    (tester) async {
      _useTallSurface(tester);
      final FakeSyncApi api = FakeSyncApi();
      final SyncService sync = service(api);
      await parkGearDelete(api, sync);

      await tester.pumpWidget(await profileApp(sync));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('profile-sync-row')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('sync-retry-notice')), findsNothing);

      // La sessione scade: il tentativo parte e si ferma sul 401.
      api.failNextCall(
        'deleteGear',
        const SyncAuthException(SyncErrorCode.unauthorized, 'expired'),
      );
      await tester.tap(find.byKey(const ValueKey('sync-retry-now')));
      await tester.pumpAndSettle();

      expect(find.text(_en.syncStatusRetryAuthPaused), findsOneWidget);
      expect(api.deletedGearIds, isEmpty);
      // Lo stato d'errore tiene il suo retry: il bottone resta premibile.
      expect(find.byKey(const ValueKey('sync-retry-now')), findsOneWidget);

      // Secondo tap a worker ormai in pausa: nessun tentativo, stesso avviso.
      await tester.tap(find.byKey(const ValueKey('sync-retry-now')));
      await tester.pumpAndSettle();
      expect(find.text(_en.syncStatusRetryAuthPaused), findsOneWidget);
      expect(api.deletedGearIds, isEmpty);

      // Dopo il nuovo sign-in riparte davvero, e l'avviso sparisce.
      sync.resumeAfterAuth();
      await tester.tap(find.byKey(const ValueKey('sync-retry-now')));
      await tester.pumpAndSettle();
      expect(api.deletedGearIds, ['g1']);
      expect(find.byKey(const ValueKey('sync-retry-notice')), findsNothing);

      await _settle(tester);
    },
  );

  testWidgets(
    'una pubblicazione in dead-letter si vede fuori dal suo dettaglio, e ci porta',
    (tester) async {
      _useTallSurface(tester);
      final FakeSyncApi api = FakeSyncApi();
      final SyncService sync = service(api);
      const String id = 's1';
      final DateTime startedAt = DateTime.now().subtract(
        const Duration(days: 1),
      );
      await insertSession(id, startedAt);
      api.failNextCall(
        'publishSession',
        const SyncPermanentException('23514', 'violates check max_jump_m'),
      );
      await sync.publishSession(id, 'public');
      // Il publish gzippa la traccia in un `Isolate.run` vero (A93), che sotto
      // il fake-async di `testWidgets` non tornerebbe mai: il drain di
      // preparazione gira nella zona reale, ad albero ancora non montato
      // (stessa ragione di `session_publish_test.dart`).
      await tester.runAsync(sync.drainOnce);

      await tester.pumpWidget(await profileApp(sync));
      await tester.pumpAndSettle();

      expect(find.textContaining(_en.syncStatusPendingCaption(1)), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('profile-sync-row')));
      await tester.pumpAndSettle();

      expect(
        find.text(
          _en.syncStatusFailedPublish(
            KiteFormat.dayMonth(_enLocale, startedAt),
          ),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('23514'), findsOneWidget);
      expect(find.text(_en.syncStatusSheetStoppedCaption), findsOneWidget);
      expect(find.text(_en.syncStatusFailedCaption), findsNothing);
      // Riprovare o riportare a locale resta una scelta per sessione (E1.6):
      // la riga porta al dettaglio invece di duplicarne i comandi.
      expect(find.byKey(const ValueKey('sync-retry-now')), findsNothing);

      await tester.tap(find.byKey(ValueKey('sync-failed-$id')));
      await tester.pumpAndSettle();

      expect(find.text('DETTAGLIO $id'), findsOneWidget);
      expect(KiteRoutes.sessionDetail(id), '/session/$id');

      await _settle(tester);
    },
  );
}
