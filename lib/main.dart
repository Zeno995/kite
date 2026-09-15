import 'dart:async';

import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_bootstrap.dart';
import 'core/crash_reporting.dart';
import 'data/community/profile_repository.dart';
import 'data/community/weather_providers.dart';
import 'data/db.dart';
import 'data/providers.dart';
import 'data/remote/secure_session_storage.dart';
import 'data/remote/supabase_env.dart';
import 'data/remote/supabase_providers.dart';
import 'data/session_enricher.dart';
import 'data/session_providers.dart';
import 'data/session_repository.dart';
import 'data/sync/sync_scheduler.dart';
import 'data/sync/sync_service.dart';
import 'dev/dev_seed.dart';
import 'l10n/app_localizations.dart';
import 'platform/watch_sync.dart';
import 'ui/foundation/theme.dart';
import 'ui/screens/misconfigured_build_screen.dart';
import 'ui/shell/router.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // N216/N132: UI disegnata solo portrait (ui-spec §1.6: 402×874).
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  final BackendMode backendMode = currentBackendMode;
  if (backendMode == BackendMode.releaseMisconfigured) {
    // A46: una release senza define era una build "sana" all'apparenza ma
    // offline-only, senza alcun segnale. È un errore di packaging, non uno
    // stato d'uso: si mostra la schermata di errore e nient'altro.
    runApp(const MisconfiguredBuildApp());
    return;
  }
  await CrashReporting.run(() async {
    // Backend condizionale: senza --dart-define-from-file=.env.app una build
    // debug parte offline-only, zero crash (spec §8 — tracking senza login).
    if (backendMode == BackendMode.configured) {
      const SupabaseEnv env = SupabaseEnv.fromDefines;
      await Supabase.initialize(
        url: env.url,
        // `publishableKey` è il parametro non deprecato di supabase_flutter
        // 2.16; accetta comunque la classica anon key JWT (SUPABASE_ANON_KEY).
        publishableKey: env.anonKey,
        authOptions: FlutterAuthClientOptions(
          // N147: il default (`SharedPreferencesLocalStorage`) lascia access
          // e refresh token in chiaro in NSUserDefaults; questo li sposta nel
          // Keychain migrando quello che c'era.
          localStorage: SecureSessionStorage(persistSessionKey: env.persistSessionKey),
        ),
      );
    }
    // DB separato per il debug: il seed di sviluppo non può mai finire nel DB
    // che una build Ad Hoc/release apre sullo stesso device (N177).
    final db = KiteDb(driftDatabase(name: kDebugMode ? 'kite-dev' : 'kite'));
    final repository = SessionRepository(db);
    MethodChannelWatchSync(onPayload: repository.ingestWatchPayload);
    final prefs = await SharedPreferences.getInstance();
    if (kDebugMode) {
      await seedDevDataIfEmpty(db);
    } else {
      // Difesa per i device già contaminati prima di questo cambio.
      await purgeDevSeedData(db);
    }
    runApp(
      ProviderScope(
        overrides: [
          kiteDbProvider.overrideWithValue(db),
          sessionRepositoryProvider.overrideWithValue(repository),
          preferencesProvider.overrideWithValue(KitePreferences(prefs)),
        ],
        child: const KiteApp(),
      ),
    );
  });
}

/// `ConsumerStatefulWidget` (not the plain `ConsumerWidget` this was before
/// T9) solely to host the [WidgetsBindingObserver] that kicks the sync
/// worker (T9 — `data/sync/sync_service.dart`) on app start and on
/// `AppLifecycleState.resumed`, e che possiede il [SyncScheduler] dei retry
/// (N144); gli altri trigger vivono altrove: "dopo ogni enqueue" dentro
/// `SyncService` (`publishSession`/`updateMeta` kick their own drain) e
/// "token rinnovato" in `syncResumeProvider`.
class KiteApp extends ConsumerStatefulWidget {
  const KiteApp({super.key});

  @override
  ConsumerState<KiteApp> createState() => _KiteAppState();
}

class _KiteAppState extends ConsumerState<KiteApp> with WidgetsBindingObserver {
  /// Riarma i retry dell'outbox finché l'app è in foreground (N144);
  /// cancellato su pause/detach così nessun timer resta appeso in background.
  SyncScheduler? _scheduler;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Post-frame, not inline: `ref.read` here would run before the
    // ProviderScope's overrides (kiteDbProvider et al., set in `main()`
    // above) are guaranteed attached to this widget's element tree.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _kickSync();
      // Registers `profileBootstrapProvider`'s `authUserProvider` listener
      // (T12 — pushes onboarding prefs onto `profiles` on first login). A
      // plain `read`, not `watch`: this widget doesn't need to rebuild when
      // it changes, it only needs the provider instantiated once so its
      // internal `ref.listen` stays alive (same "read once to keep it
      // alive" technique this uses for `syncServiceProvider` just above).
      ref.read(profileBootstrapProvider);
      // Same technique, for `syncResumeProvider` (fix wave, Important 2) —
      // resumes an auth-paused `SyncService` and kicks its drain on every
      // successful sign-in, not only app start/resume.
      ref.read(syncResumeProvider);
      // Ogni sessione appena arrivata dal watch prova a darsi uno spot e uno
      // snapshot condizioni (audit 13, N45). Fire-and-forget: l'ingest ha già
      // salvato tutto il resto, e senza backend `sessionEnricherProvider` è
      // `null` e l'hook non fa nulla.
      ref.read(sessionRepositoryProvider).onIngested = (String sessionId) {
        unawaited(ref.read(sessionEnricherProvider)?.enrich(sessionId) ?? Future<void>.value());
      };
      _kickEnrichment();
    });
  }

  @override
  void dispose() {
    _scheduler?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        // A41: i rollup temporali (30 giorni) sono derivati da
        // `appClockProvider`; senza questa invalidazione resterebbero
        // congelati all'istante del primo build.
        ref.invalidate(appClockProvider);
        _kickSync();
        _kickEnrichment();
        // Il forecast invecchia mentre l'app è in background: senza questo, un
        // processo vivo da stamattina mostrava il vento delle 09:00 alle 17:00
        // (audit 10). Invalidare la family sveglia solo le istanze ancora
        // osservate da una schermata montata.
        ref.invalidate(weatherProvider);
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _scheduler?.cancel();
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
        break;
    }
  }

  /// Avvio e ritorno in foreground: ripassa sulle sessioni rimaste senza
  /// spot o senza condizioni. L'arricchimento all'ingest gira nel momento
  /// peggiore possibile — watch sincronizzato in spiaggia, telefono senza
  /// dati — e senza questa riprova quelle sessioni restavano incomplete per
  /// sempre (fix round 1, Rilievo 1). Fire-and-forget come ogni altro kick
  /// qui accanto; no-op senza backend configurato.
  void _kickEnrichment() {
    unawaited(
      ref.read(sessionEnricherProvider)?.enrichPending() ?? Future<void>.value(),
    );
  }

  /// Foreground/avvio: se c'è un utente, un worker eventualmente in pausa
  /// riparte (A12 — il token è già stato rinnovato da supabase_flutter
  /// mentre l'app era in background) e il drain viene armato dallo scheduler
  /// (N144). No-op quando il backend non è configurato o la coda è vuota.
  void _kickSync() {
    final SyncService? sync = ref.read(syncServiceProvider);
    if (sync == null) return;
    if (ref.read(authUserProvider).valueOrNull != null) sync.resumeAfterAuth();
    unawaited((_scheduler ??= SyncScheduler(sync)).kick());
  }

  @override
  Widget build(BuildContext context) {
    final GoRouter router = ref.watch(routerProvider);
    final Locale? locale = ref.watch(localeProvider);
    return MaterialApp.router(
      onGenerateTitle: (BuildContext context) =>
          AppLocalizations.of(context).appTitle,
      theme: kiteLightTheme,
      darkTheme: kiteDarkTheme,
      themeMode: ThemeMode.system,
      // `null` (default): la lingua segue il sistema, con fallback su `en`
      // (primo di `supportedLocales`) per ogni lingua diversa da it/en.
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: router,
      // N278: rete di sicurezza. Sotto 1.6× ogni schermata deve reggere da
      // sola (i widget test girano SENZA questo clamp); oltre, numerali
      // hero e tab bar a 5 colonne non hanno più spazio fisico.
      builder: (BuildContext context, Widget? child) =>
          MediaQuery.withClampedTextScaling(maxScaleFactor: 1.6, child: child!),
    );
  }
}
