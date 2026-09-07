/// Provider reali derivati dal DB locale (`KiteDb`) — REAL per la
/// classificazione di ui-spec §3: sessioni, dettaglio sessione, quiver gear,
/// statistiche profilo. Nessuna schermata deve importare `data/db.dart`
/// direttamente: questo file (+ `providers.dart` per `kiteDbProvider`) è
/// l'unica superficie.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/kite_log.dart';
import '../domain/session_conditions.dart';
import '../domain/session_metrics.dart';
import '../domain/sport.dart';
import '../domain/track_codec.dart';
import '../domain/track_point.dart';
import 'db.dart';
import 'providers.dart';
import 'session_dao.dart';

// ── Sessions list (Home "last session", History log) ──────────────────────

/// Riga sessione (senza il blob traccia — [SessionMeta]) + metriche già
/// decodificate: evita che ogni schermata ripeta
/// `jsonDecode(row.metricsJson)`. Le metriche sono decodificate eagerly qui
/// (non lazy): il volume di sessioni locali è piccolo (centinaia, non
/// migliaia) e le schermate che consumano questa lista (Home, History)
/// leggono quasi sempre almeno un campo di [metrics]. La ridecodifica a ogni
/// emissione dello stream è invece evitata dalla cache per riga di
/// [sessionsStreamProvider] (N261), che riusa l'istanza finché
/// [matches] resta vero.
class SessionListItem {
  const SessionListItem({
    required this.id,
    required this.sport,
    required this.startedAt,
    required this.durationS,
    required this.spotName,
    required this.spotId,
    required this.feeling,
    required this.metrics,
    required this.visibility,
    required this.syncStatus,
    required this.syncError,
    required this.publishedAt,
    required int fingerprint,
  }) : _fingerprint = fingerprint;

  final String id;
  final Sport sport;
  final DateTime startedAt;
  final int durationS;
  final String? spotName;

  /// Id dello spot remoto collegato alla sessione, `null` finché la sessione
  /// non è associata a uno spot noto.
  final String? spotId;

  /// Valutazione 1..5 scritta dall'utente nel diario (A16), `null` finché
  /// non ne ha data una. Sta qui, e non solo in [SessionDetail], perché
  /// questa lista è l'unica sorgente *reattiva*: Session Detail legge il
  /// feeling corrente da qui dopo un salvataggio.
  final int? feeling;
  final SessionMetrics metrics;

  /// `'private'` (default) / `'followers'` / `'public'` — T2's `Sessions.
  /// visibility` column verbatim. Meaningless until [syncStatus] leaves
  /// `'local'`, but always present (never nullable — the column itself
  /// defaults to `'private'`).
  final String visibility;

  /// Sync badge state (T9): `'local'` (never published), `'queued'`
  /// (outbox entry pending), `'synced'` (fully pushed). Reactive because
  /// this whole model comes off `Sessions.watchSessions()` — a
  /// `SyncService` write to the row flows straight through here, no manual
  /// provider invalidation needed (see `SessionDetailScreen`'s publish
  /// section, the first consumer).
  final String syncStatus;

  /// Ultimo errore di sync leggibile dall'utente; valorizzato solo con
  /// [syncStatus] = `failed`.
  final String? syncError;

  /// `null` until the session's first publish; set once and never cleared
  /// (sessions are immutable after publish — spec §4.2).
  final DateTime? publishedAt;

  /// Hash delle colonne da cui l'item è derivato — `sessionsStreamProvider`
  /// riusa l'istanza quando coincide (N261: niente ridecodifica di
  /// `metricsJson` per righe non toccate).
  final int _fingerprint;

  static int fingerprintOf(SessionMeta m) => Object.hash(
    m.metricsJson.length, m.metricsJson.hashCode, m.metricsVersion, m.spotName,
    m.spotId, m.visibility, m.syncStatus, m.syncError, m.publishedAt,
    m.durationS, m.startedAt, m.feeling,
  );

  bool matches(SessionMeta m) => _fingerprint == fingerprintOf(m);

  /// `null` se il blob metriche non è decodificabile: la riga viene esclusa
  /// dalla lista e loggata, invece di far saltare l'intera Home (C4).
  static SessionListItem? tryFromMeta(SessionMeta m) {
    try {
      return SessionListItem(
        id: m.id,
        sport: m.sport,
        startedAt: m.startedAt,
        durationS: m.durationS,
        spotName: m.spotName,
        spotId: m.spotId,
        feeling: m.feeling,
        metrics: SessionMetrics.fromJson(
          (jsonDecode(m.metricsJson) as Map).cast<String, dynamic>(),
          version: m.metricsVersion,
        ),
        visibility: m.visibility,
        syncStatus: m.syncStatus,
        syncError: m.syncError,
        publishedAt: m.publishedAt,
        fingerprint: fingerprintOf(m),
      );
    } catch (e, st) {
      KiteLog.w(
        'sessions',
        'metricsJson illeggibile per ${m.id} (v${m.metricsVersion})',
        error: e,
        stackTrace: st,
      );
      return null;
    }
  }
}

/// Home "last session" + History log — `watchSessionMetas()` reattivo (mai
/// `track_json`, A39), ordinato per data decrescente (già ordinato lato
/// DAO). La `cache` per id vive quanto la sottoscrizione: a ogni emissione
/// solo le righe effettivamente cambiate vengono ridecodificate (N261).
final sessionsStreamProvider = StreamProvider<List<SessionListItem>>((ref) {
  final KiteDb db = ref.watch(kiteDbProvider);
  final Map<String, SessionListItem> cache = {};
  return db.sessionDao.watchSessionMetas().map((List<SessionMeta> metas) {
    final List<SessionListItem> items = [];
    final Set<String> seen = {};
    for (final SessionMeta m in metas) {
      seen.add(m.id);
      final SessionListItem? cached = cache[m.id];
      final SessionListItem? item = (cached != null && cached.matches(m))
          ? cached
          : SessionListItem.tryFromMeta(m);
      if (item == null) continue;
      cache[m.id] = item;
      items.add(item);
    }
    cache.removeWhere((String id, _) => !seen.contains(id));
    return items;
  });
});

// ── Session detail (3.1 Session detail, 3.2 Jump replay) ──────────────────

/// Riga + metriche + traccia GPS decodificata + gear collegato — tutto ciò
/// che serve a Session Detail (mappa, hero jump, griglia tile, riga
/// condizioni con testo gear — ui-spec 3.1: `6.0 DUOTONE / 1120 ARMSTRONG`,
/// REAL da `SessionGear`/`GearItems`) e Jump Replay (arco altitudine) in
/// una singola lettura.
class SessionDetail {
  const SessionDetail({
    required this.id,
    required this.sport,
    required this.startedAt,
    required this.durationS,
    required this.spotName,
    required this.notes,
    required this.metrics,
    required this.track,
    required this.gear,
    required this.conditions,
    required this.hasRaw,
    required this.deviceModel,
  });

  final String id;
  final Sport sport;
  final DateTime startedAt;
  final int durationS;
  final String? spotName;
  final String? notes;
  final SessionMetrics metrics;
  final List<TrackPoint> track;

  /// Snapshot meteo catturato all'ingest — `null` finché nessuno è stato
  /// catturato (o se il blob è illeggibile): il quad WIND/GUST/DIR/AIR mostra
  /// `—`, mai un numero inventato (N88).
  final SessionConditions? conditions;

  /// Gear linkato a questa sessione via `SessionGear` (0..n righe — una
  /// sessione può non avere gear annotato).
  final List<GearRow> gear;

  /// `true` se esiste ancora il payload grezzo del watch, cioè se la traccia
  /// è ritagliabile (E4.10). `false` per le righe importate prima dello
  /// schema v4 e per quelle scaricate dal server: per loro la voce «Modifica
  /// traccia» resta visibile ma disattivata, mai un crop stimato sulla
  /// traccia già pulita.
  final bool hasRaw;

  /// Modello del Watch che ha registrato la sessione; `null` quando non è
  /// noto — l'header del dettaglio mostra `—` invece di un modello fisso
  /// (N181).
  final String? deviceModel;

  /// Metadati e traccia arrivano da due letture proiettate ([SessionDao.metaById]
  /// e [SessionDao.trackJsonById]), mai da un `SELECT *`: la riga porta anche
  /// il payload grezzo del watch (qualche MB), che il dettaglio non usa.
  factory SessionDetail.fromMeta(
    SessionMeta row, {
    required String trackJson,
    required List<GearRow> gear,
  }) => SessionDetail(
    id: row.id,
    sport: row.sport,
    startedAt: row.startedAt,
    durationS: row.durationS,
    spotName: row.spotName,
    notes: row.notes,
    metrics: SessionMetrics.fromJson(
      (jsonDecode(row.metricsJson) as Map).cast<String, dynamic>(),
      version: row.metricsVersion,
    ),
    track: decodeTrack(trackJson),
    gear: gear,
    conditions: _decodeConditions(row.id, row.conditionsJson),
    hasRaw: row.hasRaw,
    deviceModel: row.deviceModel,
  );

  /// `null` (e un warning) invece di far cadere l'intero dettaglio se il blob
  /// condizioni è illeggibile — stessa regola di [SessionListItem.tryFromMeta]
  /// per `metricsJson`.
  static SessionConditions? _decodeConditions(String id, String? json) {
    if (json == null) return null;
    try {
      return SessionConditions.fromJson((jsonDecode(json) as Map).cast<String, dynamic>());
    } catch (e, st) {
      KiteLog.w('sessions', 'conditionsJson illeggibile per $id', error: e, stackTrace: st);
      return null;
    }
  }
}

/// `null` se l'id non esiste (sessione cancellata/mai esistita) — le
/// schermate mostrano uno stato "non trovata" invece di un errore.
///
/// Solo `await` one-shot (`metaById` + `trackJsonById` + due `.get()` per il
/// gear — mai la riga intera, che porterebbe anche il payload grezzo), nessun
/// `ref.watch` su uno [StreamProvider] qui dentro — vedi il doc comment su
/// [gearRollupProvider] per perché quel mix specifico va evitato in un
/// [FutureProvider].
final sessionDetailProvider = FutureProvider.autoDispose
    .family<SessionDetail?, String>((ref, id) async {
  // Vive 2 minuti oltre l'ultimo listener: il back Jump Replay → Session
  // Detail non ripaga la decodifica, ma 20 sessioni aperte in fila non
  // restano in memoria per sempre (A40).
  final KeepAliveLink link = ref.keepAlive();
  Timer? timer;
  ref.onCancel(() => timer = Timer(const Duration(minutes: 2), link.close));
  ref.onResume(() => timer?.cancel());
  ref.onDispose(() => timer?.cancel());

  final KiteDb db = ref.watch(kiteDbProvider);
  final SessionMeta? row = await db.sessionDao.metaById(id);
  if (row == null) return null;
  final String? trackJson = await db.sessionDao.trackJsonById(id);
  if (trackJson == null) return null;

  final List<SessionGearData> links = await (db.select(
    db.sessionGear,
  )..where((t) => t.sessionId.equals(id))).get();
  final List<GearRow> gear = links.isEmpty
      ? const []
      : await (db.select(
          db.gearItems,
        )..where((t) => t.id.isIn(links.map((l) => l.gearId)))).get();

  return SessionDetail.fromMeta(row, trackJson: trackJson, gear: gear);
});

/// Solo la traccia dell'ultima sessione, sottocampionata per la thumbnail
/// della Home (88 px): decodifica fuori dall'isolate UI, nessuna
/// `SessionDetail` completa trattenuta per un'anteprima.
final lastSessionTrackProvider = FutureProvider.autoDispose
    .family<List<TrackPoint>, String>((ref, id) async {
  final KiteDb db = ref.watch(kiteDbProvider);
  final String? json = await db.sessionDao.trackJsonById(id);
  if (json == null) return const [];
  return Isolate.run(() => downsampleTrack(decodeTrack(json), 240));
});

/// Istante corrente osservabile: `main.dart` lo invalida su resume, così i
/// rollup temporali si ricalcolano invece di restare congelati al primo
/// build (A41). Legge l'ora da [clockProvider] (N12), così un override del
/// clock nei test fissa anche questo istante; resta overridabile in proprio
/// con `overrideWithValue` per chi vuole solo un istante fisso.
final appClockProvider = Provider<DateTime>((ref) => ref.watch(clockProvider)());

// ── Gear rollup (9.1 Gear quiver) ──────────────────────────────────────────

/// Un item quiver con le statistiche d'uso ricavate dal join
/// `GearItems` ↔ `SessionGear` ↔ `Sessions` (join fatto in Dart, non SQL: il
/// volume locale non giustifica una query composita, e riusare
/// [sessionsStreamProvider] mantiene questo provider reattivo alle nuove
/// sessioni senza una seconda sottoscrizione al DB).
class GearRollupItem {
  const GearRollupItem({
    required this.gear,
    required this.sessionCount,
    required this.hoursTracked,
    required this.bestHeightM,
    required this.bestFoilRatio,
    required this.sessionStartDates,
  });

  final GearRow gear;
  final int sessionCount;
  final double hoursTracked;

  /// Salto più alto registrato in una sessione che usava questo gear (`null`
  /// se il gear non è mai stato usato in una sessione con salti — es. una
  /// board/foil senza jump associati).
  final double? bestHeightM;

  /// Miglior `foilRatio` (0–1) tra le sessioni che usavano questo gear
  /// (`null` se nessuna sessione linkata aveva metriche foil, es. gear kite).
  final double? bestFoilRatio;

  /// `startedAt` of every session linked to this gear item, unordered —
  /// additive field for S10 Gear quiver's "sessions per month" histogram
  /// (ui-spec §3 9.1's own documented substitution for "sessions by wind",
  /// which this codebase has no wind data to back — see the binding
  /// controller decision in that screen's file doc comment). Screens that
  /// only need the aggregates above can ignore this; it costs nothing extra
  /// to compute since [_rollupFor] already builds `linkedSessions` internally.
  final List<DateTime> sessionStartDates;
}

/// Internal — `GearItems`/`SessionGear` as reactive streams so
/// [gearRollupProvider] can stay a plain synchronous [Provider] (see its
/// doc comment for why: mixing `ref.watch` on a [StreamProvider] with an
/// `async`/`await` [FutureProvider] body is a real deadlock trap in
/// Riverpod 2.6 — reading such a provider via `.future` can hang forever
/// instead of resolving, verified directly against this codebase's
/// `flutter_riverpod` version with a minimal reproduction before writing
/// this workaround. Not exposed to screens — nothing outside this file
/// needs the raw rows, only the joined [GearRollupItem]s).
final _gearItemsStreamProvider = StreamProvider<List<GearRow>>((ref) {
  final KiteDb db = ref.watch(kiteDbProvider);
  return db.select(db.gearItems).watch();
});

final _sessionGearStreamProvider = StreamProvider<List<SessionGearData>>((ref) {
  final KiteDb db = ref.watch(kiteDbProvider);
  return db.select(db.sessionGear).watch();
});

/// Come [gearRollupProvider], ma conservando lo stato degli stream sotto
/// (N311): `AsyncLoading` finché gear, link e sessioni non hanno emesso
/// almeno una volta, così S10 non può mostrare "0 ITEMS" e l'empty state
/// "No gear yet" durante il caricamento — indistinguibili da un quiver
/// davvero vuoto quando si legge solo `valueOrNull ?? const []`.
final gearRollupAsyncProvider = Provider<AsyncValue<List<GearRollupItem>>>((
  ref,
) {
  final AsyncValue<List<GearRow>> gearRows = ref.watch(_gearItemsStreamProvider);
  final AsyncValue<List<SessionGearData>> links = ref.watch(
    _sessionGearStreamProvider,
  );
  final AsyncValue<List<SessionListItem>> sessions = ref.watch(
    sessionsStreamProvider,
  );

  for (final AsyncValue<Object> source in [gearRows, links, sessions]) {
    if (source.hasError) {
      return AsyncValue<List<GearRollupItem>>.error(
        source.error!,
        source.stackTrace ?? StackTrace.empty,
      );
    }
  }
  if (!gearRows.hasValue || !links.hasValue || !sessions.hasValue) {
    return const AsyncValue<List<GearRollupItem>>.loading();
  }

  final List<SessionGearData> linkRows = links.requireValue;
  final sessionById = {for (final s in sessions.requireValue) s.id: s};
  return AsyncValue<List<GearRollupItem>>.data([
    for (final gear in gearRows.requireValue)
      _rollupFor(gear, linkRows, sessionById),
  ]);
});

/// Retry per il ramo `error` di [gearRollupAsyncProvider] (S10, review round
/// 1 di E6.13 — Important: quel ramo mostrava solo testo, nessuna azione,
/// contro il vincolo globale "dove l'utente è coinvolto, stato di errore
/// con retry"). Rilancia i tre stream drift sottostanti da zero: invalidare
/// solo [gearRollupAsyncProvider] non basterebbe, perché quel `Provider` si
/// limiterebbe a rileggere gli stessi [_gearItemsStreamProvider]/
/// [_sessionGearStreamProvider]/[sessionsStreamProvider] — ancora nel loro
/// stato d'errore se quello era transitorio ma non ancora ri-emesso.
void retryGearRollup(WidgetRef ref) {
  ref.invalidate(_gearItemsStreamProvider);
  ref.invalidate(_sessionGearStreamProvider);
  ref.invalidate(sessionsStreamProvider);
}

/// Sincrono, per i chiamanti che non distinguono il caricamento (E4.4/E4.5
/// lo usano per popolare le sheet gear).
final gearRollupProvider = Provider<List<GearRollupItem>>(
  (ref) => ref.watch(gearRollupAsyncProvider).valueOrNull ?? const [],
);

GearRollupItem _rollupFor(
  GearRow gear,
  List<SessionGearData> links,
  Map<String, SessionListItem> sessionById,
) {
  final List<SessionListItem> linkedSessions = [
    for (final link in links)
      if (link.gearId == gear.id && sessionById[link.sessionId] != null)
        sessionById[link.sessionId]!,
  ];

  double? bestHeight;
  double? bestFoilRatio;
  var totalDurationS = 0;
  for (final session in linkedSessions) {
    totalDurationS += session.durationS;
    for (final jump in session.metrics.jumps) {
      if (bestHeight == null || jump.heightM > bestHeight) {
        bestHeight = jump.heightM;
      }
    }
    final double? foilRatio = session.metrics.foil?.foilRatio;
    if (foilRatio != null &&
        (bestFoilRatio == null || foilRatio > bestFoilRatio)) {
      bestFoilRatio = foilRatio;
    }
  }

  return GearRollupItem(
    gear: gear,
    sessionCount: linkedSessions.length,
    hoursTracked: totalDurationS / 3600,
    bestHeightM: bestHeight,
    bestFoilRatio: bestFoilRatio,
    sessionStartDates: [for (final s in linkedSessions) s.startedAt],
  );
}

/// Total hours across only the sessions that have *at least one* gear item
/// linked (`SessionGear`) — S10 Gear quiver's header "N H TRACKED" figure.
/// Deliberately distinct from [ProfileStats.hoursOnWater] (every session,
/// gear-linked or not): summing [GearRollupItem.hoursTracked] across items
/// would double-count a session linked to more than one gear item, so this
/// dedups by session id first, then sums each linked session's duration
/// exactly once.
final gearLinkedHoursProvider = Provider<double>((ref) {
  final List<SessionGearData> links =
      ref.watch(_sessionGearStreamProvider).valueOrNull ?? const [];
  final List<SessionListItem> sessions =
      ref.watch(sessionsStreamProvider).valueOrNull ?? const [];
  final sessionById = {for (final s in sessions) s.id: s};

  final Set<String> linkedSessionIds = {
    for (final link in links)
      if (sessionById.containsKey(link.sessionId)) link.sessionId,
  };

  var totalDurationS = 0;
  for (final id in linkedSessionIds) {
    totalDurationS += sessionById[id]!.durationS;
  }
  return totalDurationS / 3600;
});

// ── Profile stats (10.1 Profile — PB grid) ─────────────────────────────────

/// Personal bests + monte-ore aggregati su tutte le sessioni locali.
class ProfileStats {
  const ProfileStats({
    required this.bestHeightM,
    required this.bestAirtimeS,
    required this.topSpeedKt,
    required this.hoursOnWater,
  });

  final double? bestHeightM;
  final double? bestAirtimeS;
  final double? topSpeedKt;
  final double hoursOnWater;

  static const ProfileStats empty = ProfileStats(
    bestHeightM: null,
    bestAirtimeS: null,
    topSpeedKt: null,
    hoursOnWater: 0,
  );
}

/// m/s → nodi (1 m/s = 1.9438444924 kt).
const double _msToKt = 1.9438444924;

/// Derivato in modo sincrono da [sessionsStreamProvider] (non un
/// `FutureProvider` proprio): finché lo stream non ha emesso nulla il
/// profilo mostra semplicemente [ProfileStats.empty] invece di uno stato di
/// loading separato da gestire — coerente con "0 sessioni" essendo uno
/// stato dati legittimo, non un errore.
final profileStatsProvider = Provider<ProfileStats>((ref) {
  final List<SessionListItem> sessions =
      ref.watch(sessionsStreamProvider).valueOrNull ?? const [];
  if (sessions.isEmpty) return ProfileStats.empty;

  double? bestHeight;
  double? bestAirtimeS;
  double? topSpeedMs;
  var totalDurationS = 0;
  for (final session in sessions) {
    totalDurationS += session.durationS;
    for (final jump in session.metrics.jumps) {
      if (bestHeight == null || jump.heightM > bestHeight) {
        bestHeight = jump.heightM;
      }
      final double airtimeS = jump.airtimeMs / 1000;
      if (bestAirtimeS == null || airtimeS > bestAirtimeS) {
        bestAirtimeS = airtimeS;
      }
    }
    final double maxSpeedMs = session.metrics.speed.maxSpeedMs;
    if (topSpeedMs == null || maxSpeedMs > topSpeedMs) topSpeedMs = maxSpeedMs;
  }

  return ProfileStats(
    bestHeightM: bestHeight,
    bestAirtimeS: bestAirtimeS,
    topSpeedKt: topSpeedMs == null ? null : topSpeedMs * _msToKt,
    hoursOnWater: totalDurationS / 3600,
  );
});

// ── All-time PB check (3.1 Session detail — "NEW PB" tag) ─────────────────

/// Additive helper for S3 Session detail: `true` only when [sessionId]'s own
/// best jump height *is* the current all-time best across every local
/// session — ui-spec §3 3.1's "NEW PB" tag is explicit that this must be a
/// genuine all-time PB, not merely that session's own local max. Built on
/// top of the already-existing [profileStatsProvider] (itself derived from
/// [sessionsStreamProvider]): same epsilon-equality comparison the S2 Home
/// screen already performs inline for its "last session" card's PB tag,
/// promoted here to a reusable provider so Session Detail doesn't have to
/// duplicate that comparison a second time. Additive only — no existing
/// provider signature changed.
final isAllTimePbProvider = Provider.family<bool, String>((ref, sessionId) {
  final List<SessionListItem> sessions =
      ref.watch(sessionsStreamProvider).valueOrNull ?? const [];
  final ProfileStats profile = ref.watch(profileStatsProvider);
  if (profile.bestHeightM == null) return false;

  SessionListItem? match;
  for (final s in sessions) {
    if (s.id == sessionId) {
      match = s;
      break;
    }
  }
  if (match == null || match.metrics.jumps.isEmpty) return false;

  final double sessionBest = match.metrics.jumps
      .map((j) => j.heightM)
      .reduce((a, b) => a > b ? a : b);
  return (sessionBest - profile.bestHeightM!).abs() < 1e-9;
});

// ── 30-day rollup (2.1 Home — "30 DAYS" tile row) ──────────────────────────

/// Sessions/hours in the trailing 30 days + a naive foil-time delta against
/// the *previous* 30-day window (days 31–60 ago). ui-spec §3 2.1 samples
/// `14 SESSIONS`, `31 H ON WATER`, `+18% FOIL TIME` — added additively for
/// S2 Home: this rollup had no provider yet, same "derive synchronously off
/// [sessionsStreamProvider]" shape as [profileStatsProvider]/
/// [gearRollupProvider] above, so screens don't need a separate loading
/// state.
class ThirtyDayStats {
  const ThirtyDayStats({
    required this.sessionCount,
    required this.hoursOnWater,
    required this.foilTimeDeltaPct,
  });

  final int sessionCount;
  final double hoursOnWater;

  /// `(current30dFoilS - previous30dFoilS) / previous30dFoilS * 100`,
  /// rounded to the nearest integer — `null` when the previous window has
  /// zero foil seconds to divide by (a brand-new account, or — as with this
  /// repo's dev seed, whose 4 sessions all land within the trailing ~8 days
  /// — simply no session in the 31–60-day-ago window at all). Naive by
  /// design: two fixed 30-day slices measured back from `DateTime.now()` at
  /// read time, no timezone-aware calendar bucketing, no partial-window
  /// pro-rating. Good enough for a dashboard tile; revisit if this ever
  /// feeds something more analytical than "up or down".
  final int? foilTimeDeltaPct;

  static const ThirtyDayStats empty = ThirtyDayStats(
    sessionCount: 0,
    hoursOnWater: 0,
    foilTimeDeltaPct: null,
  );
}

final thirtyDayStatsProvider = Provider<ThirtyDayStats>((ref) {
  final List<SessionListItem> sessions =
      ref.watch(sessionsStreamProvider).valueOrNull ?? const [];
  if (sessions.isEmpty) return ThirtyDayStats.empty;

  final DateTime now = ref.watch(appClockProvider);
  final DateTime cutoff30 = now.subtract(const Duration(days: 30));
  final DateTime cutoff60 = now.subtract(const Duration(days: 60));

  var sessionCount = 0;
  var totalDurationS = 0;
  var currentFoilS = 0;
  var previousFoilS = 0;

  for (final session in sessions) {
    final int foilS = session.metrics.foil?.foilTimeS ?? 0;
    if (session.startedAt.isAfter(cutoff30)) {
      sessionCount++;
      totalDurationS += session.durationS;
      currentFoilS += foilS;
    } else if (session.startedAt.isAfter(cutoff60)) {
      previousFoilS += foilS;
    }
  }

  final int? foilTimeDeltaPct = previousFoilS == 0
      ? null
      : (((currentFoilS - previousFoilS) / previousFoilS) * 100).round();

  return ThirtyDayStats(
    sessionCount: sessionCount,
    hoursOnWater: totalDurationS / 3600,
    foilTimeDeltaPct: foilTimeDeltaPct,
  );
});
