/// Strato dati del Coach reale (fase 3): consenso esplicito + chiamata alla
/// Edge Function `coach`. Stessa divisione delle altre superfici remote
/// (`weather_providers.dart`, `spot_repository.dart`): [CoachApi] è un
/// contratto senza tipi `supabase_flutter` (un fake nei test non ha bisogno
/// di rete), [SupabaseCoachApi] è l'unica implementazione reale,
/// [CoachRepository] costruisce il payload e traduce gli errori.
///
/// Privacy (spec §7): il payload che lascia il telefono contiene SOLO numeri
/// aggregati — [buildCoachMetrics] è una whitelist, non una serializzazione
/// del modello sessione. Nome, email, username, id sessione, nome dello spot,
/// coordinate e tracciato non compaiono da nessuna parte, né qui né sul
/// server (la Edge Function ha una seconda whitelist che scarta il resto).
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/kite_log.dart';
import '../../domain/coach_models.dart';
import '../../domain/jump.dart';
import '../../domain/maneuver.dart';
import '../../domain/sport.dart';
import '../../metrics/foil_metrics.dart';
import '../remote/supabase_providers.dart';
import '../session_providers.dart';

/// Sotto questa soglia il Coach non ha abbastanza materiale per dire
/// qualcosa di vero: la schermata mostra un empty state con il conteggio
/// reale, mai un'analisi generica.
const int kCoachMinSessions = 3;

const String kCoachDisclosureTitle = 'Il Coach usa un fornitore esterno';

const String kCoachDisclosureBody =
    'Per generare gli insight, Kite invia le tue metriche a DeepSeek, un '
    'fornitore con server in Cina. Escono dal telefono solo numeri — '
    'sessioni, altezza dei salti, velocità, foil time, pump, vento medio — '
    'e un identificativo casuale che non è il tuo account.';

const String kCoachDisclosureNever =
    'Non escono mai nome, email, username, posizione, nome dello spot, '
    'tracciato GPS, foto.';

/// Footnote breve, mostrata sotto la chat e nella riga Coach del profilo.
const String kCoachDisclosureShort =
    'Il Coach invia a DeepSeek (Cina) solo metriche pseudonimizzate: mai '
    'nome, email o posizione precisa. Puoi revocare il consenso dal profilo.';

/// Errore HTTP tipizzato del contratto della Edge Function — permette ai
/// test di simulare 402/403/429/502 senza costruire una `FunctionException`.
class CoachHttpStatus implements Exception {
  const CoachHttpStatus(this.status);

  final int status;

  @override
  String toString() => 'CoachHttpStatus($status)';
}

class CoachPremiumRequiredException implements Exception {
  const CoachPremiumRequiredException();
}

class CoachConsentRequiredException implements Exception {
  const CoachConsentRequiredException();
}

class CoachQuotaExceededException implements Exception {
  const CoachQuotaExceededException();
}

/// Backend irraggiungibile o risposta inutilizzabile: la UI mostra un errore
/// con RIPROVA, mai un insight inventato.
class CoachUnavailableException implements Exception {
  const CoachUnavailableException();
}

abstract interface class CoachApi {
  /// `POST /functions/v1/coach` — ritorna il corpo JSON decodificato.
  /// Lancia [CoachHttpStatus] per ogni risposta non 2xx.
  Future<Map<String, dynamic>> invokeCoach(Map<String, dynamic> body);

  /// Riga `coach_consent` dell'utente (`null` se non ha mai deciso).
  Future<Map<String, dynamic>?> fetchConsent(String userId);

  Future<void> writeConsent({required String userId, required bool granted});
}

class SupabaseCoachApi implements CoachApi {
  SupabaseCoachApi(this._client);

  final SupabaseClient _client;

  @override
  Future<Map<String, dynamic>> invokeCoach(Map<String, dynamic> body) async {
    try {
      final FunctionResponse response = await _client.functions.invoke(
        'coach',
        body: body,
      );
      final Object? data = response.data;
      if (data is! Map<Object?, Object?>) throw const CoachHttpStatus(502);
      return data.cast<String, dynamic>();
    } on FunctionException catch (e) {
      throw CoachHttpStatus(e.status);
    }
  }

  @override
  Future<Map<String, dynamic>?> fetchConsent(String userId) {
    return _client
        .from('coach_consent')
        .select('opted_in_at,revoked_at')
        .eq('user_id', userId)
        .maybeSingle();
  }

  @override
  Future<void> writeConsent({
    required String userId,
    required bool granted,
  }) async {
    final String nowIso = DateTime.now().toUtc().toIso8601String();
    await _client.from('coach_consent').upsert(<String, dynamic>{
      'user_id': userId,
      if (granted) 'opted_in_at': nowIso,
      'revoked_at': granted ? null : nowIso,
      'updated_at': nowIso,
    }, onConflict: 'user_id');
  }
}

/// Whitelist delle metriche che possono lasciare il telefono. Ogni chiave
/// esiste anche nella whitelist server (`supabase/functions/coach/lib.ts`,
/// `METRIC_KEYS`): quello che non è qui non può arrivare al modello.
/// Le chiavi assenti (nessun salto, nessun foil) NON vengono emesse a zero:
/// uno zero inventato è un dato falso, non un dato mancante.
Map<String, num> buildCoachMetrics(
  List<SessionListItem> sessions, {
  required DateTime now,
  int days = 30,
}) {
  final DateTime from = now.subtract(Duration(days: days));
  final List<SessionListItem> window = sessions
      .where((SessionListItem s) => s.startedAt.isAfter(from))
      .toList();

  final Map<String, num> metrics = <String, num>{
    'sessions': window.length,
    'days': days,
  };
  if (window.isEmpty) return metrics;

  int durationS = 0;
  int jumpCount = 0;
  double? maxJumpM;
  double jumpSumM = 0;
  double? maxAirtimeS;
  double maxSpeedMs = 0;
  double speedSumMs = 0;
  double distanceM = 0;
  int foilTimeS = 0;
  int pumpCount = 0;
  int foilSessions = 0;
  int gybes = 0;
  int gybesOk = 0;

  for (final SessionListItem s in window) {
    durationS += s.durationS;
    distanceM += s.metrics.speed.distanceM;
    speedSumMs += s.metrics.speed.avgMovingSpeedMs;
    if (s.metrics.speed.maxSpeedMs > maxSpeedMs) {
      maxSpeedMs = s.metrics.speed.maxSpeedMs;
    }
    for (final Jump jump in s.metrics.jumps) {
      jumpCount++;
      jumpSumM += jump.heightM;
      if (maxJumpM == null || jump.heightM > maxJumpM) maxJumpM = jump.heightM;
      final double airtimeS = jump.airtimeMs / 1000;
      if (maxAirtimeS == null || airtimeS > maxAirtimeS) maxAirtimeS = airtimeS;
    }
    for (final Maneuver maneuver in s.metrics.maneuvers) {
      if (maneuver.kind != ManeuverKind.gybe) continue;
      // A52: una manovra senza esito misurato non è un fallimento — resta
      // fuori dal denominatore, non abbassa il tasso di riuscita.
      final bool? success = maneuver.success;
      if (success == null) continue;
      gybes++;
      if (success) gybesOk++;
    }
    final FoilMetrics? foil = s.metrics.foil;
    if (foil != null) {
      foilSessions++;
      foilTimeS += foil.foilTimeS;
      pumpCount += foil.pumpCount;
    }
  }

  metrics['hoursOnWater'] = _round2(durationS / 3600);
  metrics['distanceKm'] = _round2(distanceM / 1000);
  metrics['topSpeedKn'] = _round2(maxSpeedMs * _msToKn);
  metrics['avgSpeedKn'] = _round2(speedSumMs / window.length * _msToKn);
  if (jumpCount > 0) {
    metrics['jumpCount'] = jumpCount;
    metrics['maxJumpM'] = _round2(maxJumpM!);
    metrics['avgJumpM'] = _round2(jumpSumM / jumpCount);
    metrics['maxAirtimeS'] = _round2(maxAirtimeS!);
  }
  if (foilSessions > 0 && durationS > 0) {
    metrics['foilTimeMin'] = _round2(foilTimeS / 60);
    metrics['foilPct'] = _round2(foilTimeS / durationS * 100);
    metrics['pumpPerMin'] = _round2(pumpCount / (durationS / 60));
  }
  if (gybes > 0) {
    metrics['gybeSuccessPct'] = _round2(gybesOk / gybes * 100);
  }
  return metrics;
}

const double _msToKn = 1.9438444924;

double _round2(double v) => (v * 100).roundToDouble() / 100;

class CoachRepository {
  CoachRepository(this._api);

  final CoachApi _api;

  Future<CoachResult> insights({
    required List<SessionListItem> sessions,
    required Sport sport,
    required String level,
    DateTime? now,
    int days = 30,
  }) {
    final Map<String, num> metrics = buildCoachMetrics(
      sessions,
      now: now ?? DateTime.now(),
      days: days,
    );
    return _call(<String, dynamic>{
      'scope': 'period',
      'scopeKey': 'period:$days',
      'locale': 'it',
      'level': level,
      'sport': sport.name,
      'metrics': metrics,
    });
  }

  Future<CoachInsight> answer({
    required String question,
    required List<SessionListItem> sessions,
    required Sport sport,
    required String level,
    DateTime? now,
  }) async {
    final String trimmed = question.trim();
    final Map<String, num> metrics = buildCoachMetrics(
      sessions,
      now: now ?? DateTime.now(),
    );
    // scopeKey = hash della domanda: due volte la stessa domanda con le
    // stesse metriche riusano la cache server invece di ripagare DeepSeek.
    final String key = sha256
        .convert(utf8.encode(trimmed))
        .toString()
        .substring(0, 32);
    final CoachResult result = await _call(<String, dynamic>{
      'scope': 'chat',
      'scopeKey': 'chat:$key',
      'locale': 'it',
      'level': level,
      'sport': sport.name,
      'metrics': metrics,
      'question': trimmed,
    });
    return result.insights.first;
  }

  Future<CoachResult> _call(Map<String, dynamic> body) async {
    Map<String, dynamic> raw;
    try {
      raw = await _api.invokeCoach(body);
    } on CoachHttpStatus catch (e, st) {
      KiteLog.w(
        'coach',
        'Edge Function coach: HTTP ${e.status}',
        error: e,
        stackTrace: st,
      );
      switch (e.status) {
        case 402:
          throw const CoachPremiumRequiredException();
        case 403:
          throw const CoachConsentRequiredException();
        case 429:
          throw const CoachQuotaExceededException();
        default:
          throw const CoachUnavailableException();
      }
    } catch (e, st) {
      KiteLog.w(
        'coach',
        'Edge Function coach non raggiungibile',
        error: e,
        stackTrace: st,
      );
      throw const CoachUnavailableException();
    }

    final Object? rawInsights = raw['insights'];
    if (rawInsights is! List<Object?> || rawInsights.isEmpty) {
      KiteLog.w('coach', 'risposta senza insight utilizzabili');
      throw const CoachUnavailableException();
    }
    final List<CoachInsight> insights = <CoachInsight>[];
    for (final Object? item in rawInsights) {
      if (item is! Map<Object?, Object?>) continue;
      final Object? headline = item['headline'];
      final Object? text = item['body'];
      if (headline is! String || text is! String) continue;
      final Object? kind = item['kind'];
      insights.add(
        CoachInsight(
          kind: CoachInsightKind.fromName(kind is String ? kind : 'answer'),
          headline: headline,
          body: text,
        ),
      );
    }
    if (insights.isEmpty) {
      KiteLog.w('coach', 'insight ricevuti tutti senza headline o body');
      throw const CoachUnavailableException();
    }

    final Object? createdAt = raw['createdAt'];
    return CoachResult(
      insights: insights,
      cached: raw['cached'] == true,
      createdAt:
          (createdAt is String ? DateTime.tryParse(createdAt) : null)
              ?.toLocal() ??
          DateTime.now(),
    );
  }

  Future<bool> hasConsent(String userId) async {
    final Map<String, dynamic>? row = await _api.fetchConsent(userId);
    if (row == null) return false;
    final Object? optedInRaw = row['opted_in_at'];
    final DateTime? optedIn = optedInRaw is String
        ? DateTime.tryParse(optedInRaw)
        : null;
    if (optedIn == null) return false;
    final Object? revokedRaw = row['revoked_at'];
    final DateTime? revoked = revokedRaw is String
        ? DateTime.tryParse(revokedRaw)
        : null;
    return revoked == null || revoked.isBefore(optedIn);
  }

  Future<void> grantConsent(String userId) =>
      _api.writeConsent(userId: userId, granted: true);

  Future<void> revokeConsent(String userId) =>
      _api.writeConsent(userId: userId, granted: false);
}

// ── Riverpod wiring ─────────────────────────────────────────────────────

/// `null` offline / backend non configurato — stesso contratto delle altre
/// superfici remote.
final Provider<CoachApi?> coachApiProvider = Provider<CoachApi?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  return client == null ? null : SupabaseCoachApi(client);
});

final Provider<CoachRepository?> coachRepositoryProvider =
    Provider<CoachRepository?>((ref) {
      final CoachApi? api = ref.watch(coachApiProvider);
      return api == null ? null : CoachRepository(api);
    });

/// `false` quando l'utente non ha mai acconsentito, ha revocato, non è
/// loggato o il backend non è configurato. L'errore NON viene inghiottito:
/// se la lettura fallisce il provider lo propaga, così la UI mostra un
/// errore invece di trattarlo come "consenso mancante".
final AutoDisposeFutureProvider<bool> coachConsentProvider =
    FutureProvider.autoDispose<bool>((ref) async {
      final CoachRepository? repo = ref.watch(coachRepositoryProvider);
      final String? userId = ref.watch(authUserProvider).valueOrNull?.id;
      if (repo == null || userId == null) return false;
      return repo.hasConsent(userId);
    });

Future<void> grantCoachConsentAction(WidgetRef ref) async {
  final CoachRepository? repo = ref.read(coachRepositoryProvider);
  final String? userId = ref.read(authUserProvider).valueOrNull?.id;
  if (repo == null || userId == null) {
    // Senza backend o senza utente non c'è riga da scrivere: il consenso
    // resta non concesso, e chi ha chiamato lo scopre dall'eccezione invece
    // di credere a un salvataggio mai avvenuto.
    throw const CoachUnavailableException();
  }
  await repo.grantConsent(userId);
  ref.invalidate(coachConsentProvider);
}

Future<void> revokeCoachConsentAction(WidgetRef ref) async {
  final CoachRepository? repo = ref.read(coachRepositoryProvider);
  final String? userId = ref.read(authUserProvider).valueOrNull?.id;
  if (repo == null || userId == null) {
    throw const CoachUnavailableException();
  }
  await repo.revokeConsent(userId);
  ref.invalidate(coachConsentProvider);
}
