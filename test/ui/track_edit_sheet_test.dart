import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/data/session_providers.dart';
import 'package:kite/data/session_repository.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/metrics/metrics_engine.dart';
import 'package:kite/ui/foundation/tokens.dart';
import 'package:kite/ui/screens/session/track_edit_sheet.dart';

import '../fixtures/synth.dart';
import '../support/pump_localized.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

({SessionMetrics metrics, List<TrackPoint> cleanedTrack}) analyzeSessionForTest(
  SynthSession s,
) => analyzeSession(s.payload);

/// Lascia girare l'event loop *reale* per un istante: sia `rawSession` sia
/// `reanalyze` fanno il lavoro pesante in `Isolate.run` (A42), e sotto la
/// fake-async di `testWidgets` il messaggio di ritorno dell'isolate non viene
/// mai consegnato — stessa limitazione del binding già documentata in
/// `session_publish_test.dart` per il gzip di `SyncService`. Nessun seam
/// test-only in produzione: l'harness si adatta, il codice no.
Future<void> settleIsolate(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await tester.pumpAndSettle();
}

void main() {
  late KiteDb db;
  late SessionRepository repo;

  setUp(() {
    db = KiteDb(NativeDatabase.memory());
    repo = SessionRepository(db);
  });
  tearDown(() => db.close());

  Widget wrap(Widget child) => ProviderScope(
    overrides: [
      kiteDbProvider.overrideWithValue(db),
      sessionRepositoryProvider.overrideWithValue(repo),
    ],
    child: localizedHome(home: Scaffold(body: child)),
  );

  testWidgets('shows the raw duration, and Applica re-analyses the chosen window', (tester) async {
    final String id = (await tester.runAsync(
      () => repo.ingestWatchPayload(buildKiteSession().payload.toJson()),
    ))!;
    await tester.pumpWidget(wrap(TrackEditSheet(sessionId: id, initialRangeMs: (0, 60000))));
    await settleIsolate(tester);

    expect(find.byKey(const ValueKey('track-edit-slider')), findsOneWidget);
    expect(find.text('00:00 – 01:00'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('track-edit-apply')));
    await settleIsolate(tester);

    final SessionRow row = (await db.sessionDao.sessionById(id))!;
    expect(row.durationS, 60);
    final SessionMetrics m = SessionMetrics.fromJson((jsonDecode(row.metricsJson) as Map).cast<String, dynamic>());
    expect(m.jumps, hasLength(1));
  });

  testWidgets('a session without raw payload shows the honest unavailable message', (tester) async {
    final s = buildKiteSession();
    final r = analyzeSessionForTest(s);
    await db.sessionDao.insertFullSession(summary: s.payload.summary, metrics: r.metrics, cleanedTrack: r.cleanedTrack);
    await tester.pumpWidget(wrap(TrackEditSheet(sessionId: s.payload.summary.id)));
    await settleIsolate(tester);

    expect(find.text(_en.trackEditUnavailable), findsOneWidget);
    expect(find.byKey(const ValueKey('track-edit-apply')), findsNothing);
  });

  testWidgets('il crop non spende il secondo amber e resta visibile sullo sfondo della sheet', (tester) async {
    final String id = (await tester.runAsync(
      () => repo.ingestWatchPayload(buildKiteSession().payload.toJson()),
    ))!;
    await tester.pumpWidget(wrap(TrackEditSheet(sessionId: id, initialRangeMs: (0, 60000))));
    await settleIsolate(tester);

    final RangeSlider slider =
        tester.widget<RangeSlider>(find.byKey(const ValueKey('track-edit-slider')));
    // L'amber della schermata è già di «Applica» (ui-spec §1.3 one signal).
    expect(slider.activeColor, isNot(KiteColors.dark.signal));
    expect(slider.activeColor, KiteColors.dark.measure);
    // `bgRaised` è lo sfondo della sheet: la parte fuori finestra sarebbe
    // invisibile, cioè nessuna affordance su quanto si sta tagliando.
    expect(slider.inactiveColor, isNot(KiteColors.dark.bgRaised));
    // `textMuted` e non `textTertiary`: regola N274 (E6.2 fix round 2) —
    // dentro una sheet `bgRaised` il tier è `textMuted`, qui anche per la
    // barra inattiva, coerente con la traccia scartata dell'anteprima.
    expect(slider.inactiveColor, KiteColors.dark.textMuted);
  });

  testWidgets('sessione pubblicata: spiegazione corretta e nessun crop scritto', (tester) async {
    final String id = (await tester.runAsync(
      () => repo.ingestWatchPayload(buildKiteSession().payload.toJson()),
    ))!;
    await tester.pumpWidget(wrap(TrackEditSheet(sessionId: id, initialRangeMs: (0, 60000))));
    await settleIsolate(tester);

    await (db.update(db.sessions)..where((t) => t.id.equals(id)))
        .write(SessionsCompanion(publishedAt: Value(DateTime.now())));

    await tester.tap(find.byKey(const ValueKey('track-edit-apply')));
    await settleIsolate(tester);

    expect(find.text(_en.trackEditPublishedError), findsOneWidget);
    expect((await db.sessionDao.sessionById(id))!.cropToMs, isNull);
  });

  testWidgets('altra causa di StateError: messaggio generico, non «pubblicata»', (tester) async {
    final String id = (await tester.runAsync(
      () => repo.ingestWatchPayload(buildKiteSession().payload.toJson()),
    ))!;
    await tester.pumpWidget(wrap(TrackEditSheet(sessionId: id, initialRangeMs: (0, 60000))));
    await settleIsolate(tester);

    // Riga sparita sotto la sheet: `reanalyze` lancia StateError «inesistente».
    // La sessione non è mai stata pubblicata, quindi invitare a rimuoverla
    // dalla community sarebbe una spiegazione falsa.
    await (db.delete(db.sessions)..where((t) => t.id.equals(id))).go();

    await tester.tap(find.byKey(const ValueKey('track-edit-apply')));
    await settleIsolate(tester);

    expect(find.text(_en.trackEditFailed), findsOneWidget);
    expect(find.text(_en.trackEditPublishedError), findsNothing);
  });

  testWidgets('sheet chiusa durante il ricalcolo: il dettaglio non resta pre-crop', (tester) async {
    final String id = (await tester.runAsync(
      () => repo.ingestWatchPayload(buildKiteSession().payload.toJson()),
    ))!;
    final ValueNotifier<bool> visible = ValueNotifier<bool>(true);
    addTearDown(visible.dispose);
    await tester.pumpWidget(wrap(ValueListenableBuilder<bool>(
      valueListenable: visible,
      builder: (_, bool v, _) => v
          ? TrackEditSheet(sessionId: id, initialRangeMs: (0, 60000))
          : const SizedBox.shrink(),
    )));
    await settleIsolate(tester);

    final ProviderContainer container =
        ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
    final SessionDetail before = (await tester.runAsync<SessionDetail?>(
      () => container.read(sessionDetailProvider(id).future),
    ))!;
    expect(before.durationS, greaterThan(60));

    await tester.tap(find.byKey(const ValueKey('track-edit-apply')));
    await tester.pump();
    // L'utente trascina via la sheet mentre gira «Ricalcolo…»: il bottom sheet
    // è dismissibile e non c'è nessun blocco durante `_applying`.
    visible.value = false;
    await tester.pump();
    await settleIsolate(tester);

    expect((await db.sessionDao.sessionById(id))!.durationS, 60);
    final SessionDetail after = (await tester.runAsync<SessionDetail?>(
      () => container.read(sessionDetailProvider(id).future),
    ))!;
    // Senza invalidate valido, `sessionDetailProvider` (FutureProvider, non
    // stream) resterebbe sul valore pre-crop mentre il DB ha già i 60 s.
    expect(after.durationS, 60);
  });
}
