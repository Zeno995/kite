import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/session_repository.dart';
import 'package:kite/domain/imu_window.dart';
import 'package:kite/domain/session_conditions.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/domain/session_summary.dart';
import 'package:kite/domain/session_wind.dart';
import 'package:kite/domain/watch_payload.dart';
import 'package:kite/metrics/metrics_engine.dart';
import '../fixtures/synth.dart';

void main() {
  late KiteDb db;
  late SessionRepository repo;

  setUp(() {
    db = KiteDb(NativeDatabase.memory());
    repo = SessionRepository(db);
  });
  tearDown(() => db.close());

  test('ingest end-to-end: JSON watch → sessione persistita con metriche', () async {
    final s = buildKiteSession();
    final id = await repo.ingestWatchPayload(s.payload.toJson());
    expect(id, 'synth-kite-1');
    final row = await db.sessionDao.sessionById(id);
    expect(row, isNotNull);
    expect(row!.metricsJson, contains('jumps'));
  });

  test('ingest idempotente: stesso payload due volte → una sessione', () async {
    final s = buildKiteSession();
    await repo.ingestWatchPayload(s.payload.toJson());
    await repo.ingestWatchPayload(s.payload.toJson());
    expect(await db.sessionDao.allSessions(), hasLength(1));
  });

  test('ingest idempotente: il re-ingest non sovrascrive le annotazioni utente', () async {
    final s = buildKiteSession();
    final analyzed = analyzeSession(s.payload);
    // prima scrittura: come farebbe la UI dopo che l'utente ha annotato la
    // sessione (spot e note manuali)
    await db.sessionDao.insertFullSession(
      summary: s.payload.summary,
      metrics: analyzed.metrics,
      cleanedTrack: analyzed.cleanedTrack,
      spotName: 'Talamone',
      notes: 'super sessione',
    );

    // re-ingest dello stesso payload dal watch (es. rilancio della sync)
    await repo.ingestWatchPayload(s.payload.toJson());

    final rows = await db.sessionDao.allSessions();
    expect(rows, hasLength(1));
    expect(rows.single.spotName, 'Talamone');
    expect(rows.single.notes, 'super sessione');
  });

  test('schema futuro → UnsupportedSchemaError, niente scritture', () async {
    final j = buildKiteSession().payload.toJson()..['schemaVersion'] = 99;
    await expectLater(repo.ingestWatchPayload(j), throwsA(isA<UnsupportedSchemaError>()));
    expect(await db.sessionDao.allSessions(), isEmpty);
  });

  test('ingest salva la traccia compatta e chiama onIngested (A42/N262)', () async {
    final s = buildKiteSession();
    String? ingested;
    repo.onIngested = (String id) => ingested = id;
    final String id = await repo.ingestWatchPayload(s.payload.toJson());
    expect(ingested, id);
    final String? track = await db.sessionDao.trackJsonById(id);
    expect(track, isNot(contains('"accuracyM":null')));
  });

  test('payload malformato dentro l\'isolate riemerge come MalformedPayloadError, mai RemoteError', () async {
    final Map<String, dynamic> j = buildKiteSession().payload.toJson();
    (j['track'] as List)[0] = {'tMs': 'x'};
    await expectLater(
        repo.ingestWatchPayload(j), throwsA(isA<MalformedPayloadError>()));
    expect(await db.sessionDao.allSessions(), isEmpty);
  });

  test('A32: JSON valido ma senza `summary` → MalformedPayloadError, niente scritture', () async {
    // È il caso centrale della quarantena: il file si decodifica ma non è un
    // WatchPayload, e nessun drain futuro di questo binario lo salverà.
    final Map<String, dynamic> j = buildKiteSession().payload.toJson()
      ..remove('summary');
    await expectLater(
        repo.ingestWatchPayload(j), throwsA(isA<MalformedPayloadError>()));
    expect(await db.sessionDao.allSessions(), isEmpty);
  });

  test('payload senza campioni: ack (id) ma nessuna riga scritta', () async {
    final json = buildKiteSession().payload.toJson()
      ..['track'] = <Map<String, dynamic>>[]
      ..['imu'] = <Map<String, dynamic>>[]
      ..['jumpsOnDevice'] = <Map<String, dynamic>>[];

    expect(await repo.ingestWatchPayload(json), 'synth-kite-1');
    expect(await db.sessionDao.allSessions(), isEmpty);
  });

  test('ingest conserva il payload grezzo; reanalyze su [0, 60 s] tiene 1 salto e riallinea tMs', () async {
    final s = buildKiteSession(); // 2 salti: takeoff a 30 s e a 100 s
    final String id = await repo.ingestWatchPayload(s.payload.toJson());

    final RawSession? before = await repo.rawSession(id);
    expect(before, isNotNull);
    expect(before!.payload.track.length, s.payload.track.length);
    expect(before.cropFromMs, isNull);

    await repo.reanalyze(id, fromMs: 0, toMs: 60000);

    final SessionRow row = (await db.sessionDao.sessionById(id))!;
    expect(row.durationS, 60);
    expect(row.cropFromMs, 0);
    expect(row.cropToMs, 60000);
    // `metricsVersion` è la versione di FORMATO del blob (la legge
    // `SessionMetrics.fromJson`), non un contatore di revisioni: resta a
    // `currentVersion`. La revisione la marca `clientUpdatedAt`.
    expect(row.metricsVersion, SessionMetrics.currentVersion);
    expect(row.clientUpdatedAt, isNotNull);
    final SessionMetrics m = SessionMetrics.fromJson(
      (jsonDecode(row.metricsJson) as Map).cast<String, dynamic>(),
      version: row.metricsVersion,
    );
    expect(m.jumps, hasLength(1));
    final List<dynamic> track = jsonDecode(row.trackJson) as List<dynamic>;
    expect((track.last as Map)['tMs'], lessThanOrEqualTo(60000));
    // Il raw resta integro: un secondo crop riparte sempre dall'intera registrazione.
    expect((await repo.rawSession(id))!.payload.track.length, s.payload.track.length);
  });

  test('reanalyze con fromMs > 0 riallinea startedAt e i tMs a zero', () async {
    final s = buildKiteSession();
    final String id = await repo.ingestWatchPayload(s.payload.toJson());
    await repo.reanalyze(id, fromMs: 62000, toMs: 124000);
    final SessionRow row = (await db.sessionDao.sessionById(id))!;
    expect(row.startedAt.toUtc(),
        s.payload.summary.startedAt.toUtc().add(const Duration(seconds: 62)));
    final List<dynamic> track = jsonDecode(row.trackJson) as List<dynamic>;
    expect((track.first as Map)['tMs'], 0);
    expect(row.cropFromMs, 62000);
    // La finestra contiene il secondo salto (takeoff a 100 s), riallineato.
    final SessionMetrics m = SessionMetrics.fromJson(
      (jsonDecode(row.metricsJson) as Map).cast<String, dynamic>(),
      version: row.metricsVersion,
    );
    expect(m.jumps, hasLength(1));
    expect(m.jumps.single.tTakeoffMs, lessThan(62000));
  });

  test('reanalyze rifiuta sessioni pubblicate (immutabilità §4.2) e senza raw', () async {
    final s = buildKiteSession();
    final String id = await repo.ingestWatchPayload(s.payload.toJson());
    await (db.update(db.sessions)..where((t) => t.id.equals(id)))
        .write(SessionsCompanion(publishedAt: Value(DateTime.now())));
    // Tipo dedicato: è l'unica causa per cui la UI può dire «rimuovila dalla
    // community». Resta uno StateError per i chiamanti generici.
    expect(() => repo.reanalyze(id, fromMs: 0, toMs: 1000),
        throwsA(isA<SessionPublishedError>()));

    await (db.update(db.sessions)..where((t) => t.id.equals(id))).write(
        const SessionsCompanion(
            publishedAt: Value(null), rawPayloadJson: Value(null)));
    // Senza raw non è «pubblicata»: la UI deve dare il messaggio generico.
    expect(
        () => repo.reanalyze(id, fromMs: 0, toMs: 1000),
        throwsA(allOf(
            isA<StateError>(), isNot(isA<SessionPublishedError>()))));
  });

  test('reanalyze rifiuta una finestra vuota o invertita', () async {
    final s = buildKiteSession();
    final String id = await repo.ingestWatchPayload(s.payload.toJson());
    expect(() => repo.reanalyze(id, fromMs: 10000, toMs: 10000),
        throwsA(isA<ArgumentError>()));
    expect(() => repo.reanalyze(id, fromMs: 10000, toMs: 5000),
        throwsA(isA<ArgumentError>()));
  });

  test('sessione importata prima dello schema v4: nessun raw, nessun crop', () async {
    final s = buildKiteSession();
    final analyzed = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(
      summary: s.payload.summary,
      metrics: analyzed.metrics,
      cleanedTrack: analyzed.cleanedTrack,
    );
    expect(await repo.rawSession(s.payload.summary.id), isNull);
  });

  test('rawSession di una sessione inesistente è null', () async {
    expect(await repo.rawSession('mai-vista'), isNull);
  });

  test('reanalyze rifiuta una finestra oltre la registrazione: nessuna metrica a zero scritta', () async {
    // Una finestra a 1 h su una registrazione di ~4,5 min: `_crop` non
    // troverebbe nessun campione e la riga verrebbe riscritta con
    // `durationS` 60 e distanza/velocità 0 — il dato inventato che l'ingest
    // scarta a monte (N231).
    final s = buildKiteSession();
    final String id = await repo.ingestWatchPayload(s.payload.toJson());
    final SessionRow before = (await db.sessionDao.sessionById(id))!;

    await expectLater(repo.reanalyze(id, fromMs: 3600000, toMs: 3660000),
        throwsA(isA<ArgumentError>()));

    final SessionRow after = (await db.sessionDao.sessionById(id))!;
    expect(after.durationS, before.durationS);
    expect(after.metricsJson, before.metricsJson);
    expect(after.trackJson, before.trackJson);
    expect(after.cropFromMs, isNull);
    expect(after.cropToMs, isNull);
  });

  test('reanalyze rifiuta una coda oltre la fine della registrazione', () async {
    // `fromMs` è dentro, `toMs` no: la parte finale della finestra non è
    // stata registrata, ma `durationS` la conterebbe come tempo in acqua.
    final s = buildKiteSession();
    final String id = await repo.ingestWatchPayload(s.payload.toJson());
    final int recording = (await repo.rawSession(id))!.durationMs;

    await expectLater(repo.reanalyze(id, fromMs: 0, toMs: recording + 60000),
        throwsA(isA<ArgumentError>()));
    // L'estremo esatto della registrazione resta invece accettato.
    await repo.reanalyze(id, fromMs: 0, toMs: recording);
    expect((await db.sessionDao.sessionById(id))!.cropToMs, recording);
  });

  test('reanalyze rifiuta una finestra sotto il secondo (durata 0)', () async {
    final s = buildKiteSession();
    final String id = await repo.ingestWatchPayload(s.payload.toJson());
    await expectLater(repo.reanalyze(id, fromMs: 0, toMs: 500),
        throwsA(isA<ArgumentError>()));
    expect((await db.sessionDao.sessionById(id))!.cropToMs, isNull);
  });

  test('reanalyze rifiuta una finestra dentro un buco GPS: nessun campione', () async {
    // `buildGpsGapSession`: 900 s di navigazione, 600 s di buco, altri 900 s.
    // La finestra sta dentro la registrazione ma non contiene né punti né
    // salti — distanza e velocità sarebbero 0 per assenza di dati, non
    // perché il rider era fermo.
    final s = buildGpsGapSession();
    final String id = await repo.ingestWatchPayload(s.payload.toJson());
    final SessionRow before = (await db.sessionDao.sessionById(id))!;

    await expectLater(repo.reanalyze(id, fromMs: 1000000, toMs: 1100000),
        throwsA(isA<ArgumentError>()));

    final SessionRow after = (await db.sessionDao.sessionById(id))!;
    expect(after.durationS, before.durationS);
    expect(after.metricsJson, before.metricsJson);
    expect(after.cropFromMs, isNull);
  });

  test('reanalyze rifiuta un fromMs negativo', () async {
    final s = buildKiteSession();
    final String id = await repo.ingestWatchPayload(s.payload.toJson());
    await expectLater(repo.reanalyze(id, fromMs: -1000, toMs: 60000),
        throwsA(isA<ArgumentError>()));
  });

  test('cropPayload trasporta baroAvailable e gli estremi di quota IMU (N315/N317)', () {
    // Il ritaglio è l'unico punto in cui questi campi possono sparire: sono
    // opzionali, e ricostruirli è impossibile. `baroMinAltM` del secondo di
    // stacco (0,0) è diverso dalla quota di fine secondo (l'apice, 3,0): se
    // il crop lo perdesse, `ImuWindow.minAltM` ricadrebbe sull'apice e
    // `refineJumps` partirebbe da una baseline già a mezz'aria (N315).
    final WatchPayload full = buildKiteSession().payload;
    final ImuWindow takeoff =
        full.imu.firstWhere((ImuWindow w) => w.tMs == 30000);
    expect(takeoff.baroMinAltM, 0.0);
    expect(takeoff.baroAltM, 3.0);

    final WatchPayload cropped =
        SessionRepository.cropPayload(full, 20000, 60000);

    final ImuWindow moved =
        cropped.imu.firstWhere((ImuWindow w) => w.tMs == 10000);
    expect(moved.baroAltM, takeoff.baroAltM);
    expect(moved.baroMinAltM, takeoff.baroMinAltM);
    expect(moved.baroMaxAltM, takeoff.baroMaxAltM);
    expect(moved.vertPeakG, takeoff.vertPeakG);
    // `baroAvailable` viaggia com'è, in entrambi i versi.
    expect(cropped.summary.baroAvailable, isTrue);
    expect(
        SessionRepository.cropPayload(
          WatchPayload(
            summary: SessionSummary(
              id: full.summary.id,
              sport: full.summary.sport,
              startedAt: full.summary.startedAt,
              durationS: full.summary.durationS,
              baroAvailable: false,
            ),
            track: full.track,
            imu: full.imu,
            jumpsOnDevice: full.jumpsOnDevice,
          ),
          20000,
          60000,
        ).summary.baroAvailable,
        isFalse);
  });

  test('il salto dentro la finestra conserva l\'altezza misurata sull\'intera registrazione', () async {
    // Il crop non deve cambiare il valore di un salto che cade tutto dentro
    // la finestra: stesso payload IMU, stessa altezza.
    final s = buildKiteSession();
    final double expectedHeightM =
        analyzeSession(s.payload).metrics.jumps.first.heightM;
    final String id = await repo.ingestWatchPayload(s.payload.toJson());

    await repo.reanalyze(id, fromMs: 0, toMs: 60000);

    final SessionRow row = (await db.sessionDao.sessionById(id))!;
    final SessionMetrics m = SessionMetrics.fromJson(
      (jsonDecode(row.metricsJson) as Map).cast<String, dynamic>(),
      version: row.metricsVersion,
    );
    expect(m.jumps, hasLength(1));
    expect(m.jumps.single.heightM, closeTo(expectedHeightM, 0.001));
    expect(expectedHeightM, greaterThan(1.0));
  });

  test('il crop conserva baroAvailable: watch senza barometro → nessuna altezza inventata (N317)', () async {
    final Map<String, dynamic> json = buildKiteSession().payload.toJson();
    (json['summary'] as Map<String, dynamic>)['baroAvailable'] = false;
    final String id = await repo.ingestWatchPayload(json);
    expect((await repo.rawSession(id))!.payload.summary.baroAvailable, isFalse);

    await repo.reanalyze(id, fromMs: 0, toMs: 60000);

    final SessionRow row = (await db.sessionDao.sessionById(id))!;
    final SessionMetrics m = SessionMetrics.fromJson(
      (jsonDecode(row.metricsJson) as Map).cast<String, dynamic>(),
      version: row.metricsVersion,
    );
    // Il salto dentro la finestra c'è ed è dichiarato, ma senza altimetro
    // non ha un'altezza misurata: fuori da `jumps` (un 0.00 m in PB e medie
    // sarebbe inventato), dentro il conteggio.
    expect(m.jumps, isEmpty);
    expect(m.jumpsWithoutHeight, 1);
  });

  test('reanalyze ripassa il vento delle condizioni: etichette manovre conservate', () async {
    final s = buildKiteSession();
    final String id = await repo.ingestWatchPayload(s.payload.toJson());
    // Come lo scriverebbe `SessionEnricher` dopo aver risolto spot e meteo.
    final SessionConditions cond = SessionConditions(
      windKn: 18,
      gustKn: 24,
      dirDeg: 0,
      observedAtUtc: s.payload.summary.startedAt.toUtc(),
      source: 'open-meteo',
    );
    await (db.update(db.sessions)..where((t) => t.id.equals(id))).write(
        SessionsCompanion(conditionsJson: Value(jsonEncode(cond.toJson()))));

    // Finestra ampia: contiene il primo bordo, la prima virata e il secondo.
    await repo.reanalyze(id, fromMs: 0, toMs: 130000);

    final SessionRow row = (await db.sessionDao.sessionById(id))!;
    final SessionMetrics m = SessionMetrics.fromJson(
      (jsonDecode(row.metricsJson) as Map).cast<String, dynamic>(),
      version: row.metricsVersion,
    );
    expect(m.wind, isNotNull);
    expect(m.wind!.source, WindSource.forecastAxis);
    expect(m.maneuvers, isNotEmpty);
    // «Niente vento, niente etichette» (N222): col vento le etichette ci sono.
    expect(m.maneuvers.every((mn) => mn.kind != null), isTrue);
  });

  test('condizioni illeggibili: il crop prosegue senza vento, mai stimato', () async {
    final s = buildKiteSession();
    final String id = await repo.ingestWatchPayload(s.payload.toJson());
    await (db.update(db.sessions)..where((t) => t.id.equals(id))).write(
        const SessionsCompanion(conditionsJson: Value('{"dirDeg":"nord"}')));

    await repo.reanalyze(id, fromMs: 0, toMs: 130000);

    final SessionRow row = (await db.sessionDao.sessionById(id))!;
    final SessionMetrics m = SessionMetrics.fromJson(
      (jsonDecode(row.metricsJson) as Map).cast<String, dynamic>(),
      version: row.metricsVersion,
    );
    expect(m.wind, isNull);
    expect(m.maneuvers, isNotEmpty);
    expect(m.maneuvers.every((mn) => mn.kind == null), isTrue);
  });
}
