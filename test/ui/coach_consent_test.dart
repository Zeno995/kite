import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/core/kite_log.dart';
import 'package:kite/data/coach/coach_repository.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/screens/coach/coach_consent_sheet.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeCoachApi implements CoachApi {
  _FakeCoachApi({this.writeFailure});

  /// Quando non è `null`, `writeConsent` la lancia invece di persistere:
  /// serve a esercitare il ramo «l'utente ha detto sì ma la riga non è mai
  /// stata scritta», che è l'unico modo per cui la sheet può mentire.
  final Object? writeFailure;

  Map<String, dynamic>? consentRow;
  final List<bool> writes = <bool>[];

  @override
  Future<Map<String, dynamic>> invokeCoach(Map<String, dynamic> body) async =>
      throw UnimplementedError();

  @override
  Future<Map<String, dynamic>?> fetchConsent(String userId) async => consentRow;

  @override
  Future<void> writeConsent({required String userId, required bool granted}) async {
    writes.add(granted);
    final Object? failure = writeFailure;
    if (failure != null) throw failure;
    consentRow = <String, dynamic>{
      'opted_in_at': '2026-09-05T10:00:00.000Z',
      'revoked_at': granted ? null : '2026-09-05T11:00:00.000Z',
    };
  }
}

/// Il consenso è per-utente (`coach_consent.user_id`): senza un utente
/// autenticato non c'è nulla da scrivere, quindi la sheet va esercitata da
/// loggati — stesso override usato da `profile_paywall_test.dart`.
final User _signedInUser = User(
  id: 'u1',
  appMetadata: const <String, dynamic>{},
  userMetadata: const <String, dynamic>{},
  aud: 'authenticated',
  createdAt: '2026-08-04T00:00:00.000Z',
);

Widget _app(
  _FakeCoachApi? api,
  void Function(bool) onResult, {
  bool signedIn = true,
  void Function(WidgetRef)? onRef,
  Locale locale = const Locale('en'),
}) {
  return ProviderScope(
    overrides: [
      // `null` = backend non configurato: `coachRepositoryProvider` ne
      // deriva `null` esattamente come in produzione offline.
      coachApiProvider.overrideWithValue(api),
      authUserProvider.overrideWith(
        (ref) => Stream<User?>.value(signedIn ? _signedInUser : null),
      ),
    ],
    child: MaterialApp(
      theme: kiteDarkTheme,
      // Delegate veri: da questa review la sheet legge la sua copy
      // dall'ARB, quindi senza `AppLocalizations` non si costruisce.
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Consumer(
        builder: (BuildContext context, WidgetRef ref, Widget? _) {
          // Come nelle schermate reali, che mostrano il Coach solo da
          // loggati: lo stato auth è già osservato quando si apre la sheet.
          ref.watch(authUserProvider);
          onRef?.call(ref);
          return Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  onResult(await showCoachConsentSheet(context, ref));
                },
                child: const Text('apri'),
              ),
            ),
          );
        },
      ),
    ),
  );
}

void main() {
  testWidgets('la sheet dichiara DeepSeek, la Cina e cosa non esce mai dal telefono', (tester) async {
    final _FakeCoachApi api = _FakeCoachApi();
    late bool granted;

    await tester.pumpWidget(_app(api, (bool v) => granted = v));
    await tester.pumpAndSettle();

    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();

    expect(find.text('The Coach uses an external provider'), findsOneWidget);
    expect(find.textContaining('DeepSeek'), findsWidgets);
    expect(find.textContaining('China'), findsWidgets);
    expect(find.textContaining('Name, email'), findsWidgets);
    expect(find.text('TURN ON THE COACH'), findsOneWidget);
    expect(find.text('NOT NOW'), findsOneWidget);

    await tester.tap(find.text('TURN ON THE COACH'));
    await tester.pumpAndSettle();

    expect(api.writes, [true]);
    expect(granted, isTrue);
  });

  // Review finale, rilievo 3: la superficie di consenso GDPR era scritta in
  // italiano nel codice e restava italiana con l'app in inglese. Le due
  // lingue ora vengono dall'ARB: il test le chiede entrambe.
  testWidgets('con l\'app in italiano la sheet parla italiano', (tester) async {
    final _FakeCoachApi api = _FakeCoachApi();

    await tester.pumpWidget(
      _app(api, (_) {}, locale: const Locale('it')),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();

    expect(find.text('Il Coach usa un fornitore esterno'), findsOneWidget);
    expect(find.textContaining('Cina'), findsWidgets);
    expect(find.text('ATTIVA IL COACH'), findsOneWidget);
    expect(find.text('NON ORA'), findsOneWidget);
  });

  testWidgets('NOT NOW non scrive alcun consenso', (tester) async {
    final _FakeCoachApi api = _FakeCoachApi();
    late bool granted;

    await tester.pumpWidget(_app(api, (bool v) => granted = v));
    await tester.pumpAndSettle();

    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('NOT NOW'));
    await tester.pumpAndSettle();

    expect(api.writes, isEmpty);
    expect(granted, isFalse);
  });

  testWidgets(
    'scrittura fallita: la sheet ritorna false, non finge un consenso concesso',
    (tester) async {
      // L'invariante del doc comment di `showCoachConsentSheet` («un
      // consenso non persistito non è un consenso»): se l'upsert su
      // `coach_consent` fallisce, la riga non esiste e la Edge Function
      // continuerà a rispondere 403 — dire `true` al chiamante qui
      // significherebbe aprire il Coach su un consenso che non c'è.
      final List<KiteLogRecord> logs = <KiteLogRecord>[];
      void sink(KiteLogRecord r) => logs.add(r);
      KiteLog.addSink(sink);
      addTearDown(() => KiteLog.removeSink(sink));

      final _FakeCoachApi api = _FakeCoachApi(
        writeFailure: const SocketException('rete assente'),
      );
      late bool granted;

      await tester.pumpWidget(_app(api, (bool v) => granted = v));
      await tester.pumpAndSettle();

      await tester.tap(find.text('apri'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('TURN ON THE COACH'));
      await tester.pumpAndSettle();

      // Il tentativo c'è stato...
      expect(api.writes, [true]);
      // ...ma non è andato a buon fine: nessun consenso, e nessun crash.
      expect(api.consentRow, isNull);
      expect(granted, isFalse);
      expect(tester.takeException(), isNull);
      // Nessun `catch` muto: l'errore vero è finito nel log strutturato.
      expect(
        logs.where(
          (KiteLogRecord r) =>
              r.tag == 'coach' &&
              r.level == KiteLogLevel.warning &&
              r.error is SocketException,
        ),
        isNotEmpty,
      );
    },
  );

  testWidgets('senza utente autenticato la sheet non concede nulla', (tester) async {
    final _FakeCoachApi api = _FakeCoachApi();
    late bool granted;

    await tester.pumpWidget(_app(api, (bool v) => granted = v, signedIn: false));
    await tester.pumpAndSettle();

    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('TURN ON THE COACH'));
    await tester.pumpAndSettle();

    // `coach_consent.user_id` non è nullable: non c'è riga da scrivere.
    expect(api.writes, isEmpty);
    expect(granted, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('senza backend la sheet non concede nulla', (tester) async {
    late bool granted;

    await tester.pumpWidget(_app(null, (bool v) => granted = v));
    await tester.pumpAndSettle();

    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('TURN ON THE COACH'));
    await tester.pumpAndSettle();

    expect(granted, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'grant/revoke senza repository lanciano CoachUnavailableException',
    (tester) async {
      // Il contratto che regge la sheet: le action non ritornano in
      // silenzio quando non c'è nulla da scrivere — chi chiama deve poter
      // distinguere «salvato» da «non salvato».
      late WidgetRef ref;

      await tester.pumpWidget(
        _app(null, (_) {}, onRef: (WidgetRef r) => ref = r),
      );
      await tester.pumpAndSettle();

      await expectLater(
        grantCoachConsentAction(ref),
        throwsA(isA<CoachUnavailableException>()),
      );
      await expectLater(
        revokeCoachConsentAction(ref),
        throwsA(isA<CoachUnavailableException>()),
      );

    },
  );

  testWidgets(
    'grant/revoke senza utente lanciano CoachUnavailableException',
    (tester) async {
      late WidgetRef ref;

      await tester.pumpWidget(
        _app(
          _FakeCoachApi(),
          (_) {},
          signedIn: false,
          onRef: (WidgetRef r) => ref = r,
        ),
      );
      await tester.pumpAndSettle();

      await expectLater(
        grantCoachConsentAction(ref),
        throwsA(isA<CoachUnavailableException>()),
      );
      await expectLater(
        revokeCoachConsentAction(ref),
        throwsA(isA<CoachUnavailableException>()),
      );
    },
  );
}
