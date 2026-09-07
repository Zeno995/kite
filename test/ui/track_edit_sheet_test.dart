import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/data/session_repository.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/metrics/metrics_engine.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/screens/session/track_edit_sheet.dart';

import '../fixtures/synth.dart';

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
    child: MaterialApp(theme: kiteDarkTheme, home: Scaffold(body: child)),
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

    expect(find.textContaining('non disponibile'), findsOneWidget);
    expect(find.byKey(const ValueKey('track-edit-apply')), findsNothing);
  });
}
