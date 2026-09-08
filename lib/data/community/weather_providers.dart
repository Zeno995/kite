/// Real wind/forecast data (T11) — `functions.invoke('weather', ...)` (the
/// already-deployed Edge Function, T7/T8: `GET /functions/v1/weather?lat=..
/// &lon=..` -> `{fetchedAt, source, cached, timezone, utcOffsetSeconds,
/// hourly:[{time, localTime, windKn, gustKn, dirDeg, tempC}]}`, 48-72h).
/// Same split as `feed_repository.dart`: [WeatherApi]
/// is a thin, network-agnostic contract (plain `Map`/`List`, no
/// `supabase_flutter` type in its public surface); [SupabaseWeatherApi] is
/// the one real implementation; [WeatherRepository] maps the raw hourly
/// rows into [WindNow]/[HourlyForecast] and owns the 15-minute in-memory
/// cache (T11 contract: "Cache meteo in-memory 15 min per spot").
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/kite_log.dart';
import '../../domain/community_models.dart';
import '../../domain/session_conditions.dart';
import '../../domain/time_format.dart';
import '../../domain/weather_utils.dart';
import '../remote/supabase_providers.dart';
import 'spot_repository.dart';

/// Payload normalizzato della Edge Function `weather`: le righe orarie più il
/// fuso dello spot. L'offset è il pezzo che mancava (audit 11/90): senza di
/// esso il client non ha modo di sapere che ore sono *allo spot* e ricadeva
/// sul fuso del telefono.
class WeatherPayload {
  const WeatherPayload({
    required this.hourly,
    required this.utcOffsetSeconds,
    this.timezone,
    this.stale = false,
    this.fetchedAt,
  });

  final List<Map<String, dynamic>> hourly;

  /// `null` = il server non ha (ancora) dichiarato il fuso dello spot: Edge
  /// Function non ridistribuita, o `weather_cache` che serve un payload
  /// prodotto prima del deploy. Va tenuto distinto da `0` (= Greenwich): con
  /// `null` il client non sa che ore sono allo spot e ricade sul fuso del
  /// telefono (comportamento pre-E1.8), con `0` etichetterebbe tutto in UTC.
  final int? utcOffsetSeconds;

  final String? timezone;

  /// `true` quando la Edge Function ha servito la propria cache perché
  /// Open-Meteo non rispondeva: il dato è buono ma vecchio, e va dichiarato.
  final bool stale;

  /// Momento in cui il forecast è stato preso da Open-Meteo (`fetchedAt` del
  /// payload). `null` con una function non ancora ridistribuita.
  final DateTime? fetchedAt;

  static const WeatherPayload empty = WeatherPayload(hourly: [], utcOffsetSeconds: null);

  /// Costruisce il payload dal corpo grezzo della Edge Function, tollerando
  /// sia la forma nuova (`utcOffsetSeconds`/`timezone`/`localTime`) sia quella
  /// vecchia, in cui i due campi di fuso semplicemente non ci sono.
  static WeatherPayload fromResponse(Object? data) {
    if (data is! Map) return empty;
    final Object? hourly = data['hourly'];
    if (hourly is! List) return empty;
    final Object? offset = data['utcOffsetSeconds'];
    final Object? timezone = data['timezone'];
    final Object? fetchedAt = data['fetchedAt'];
    return WeatherPayload(
      hourly: hourly.cast<Map<String, dynamic>>(),
      utcOffsetSeconds: offset is num ? offset.toInt() : null,
      timezone: timezone is String ? timezone : null,
      // `stale`/`fetchedAt` assenti = function non ancora ridistribuita: il
      // payload resta "fresco senza età nota" e la UI non dichiara nulla,
      // cioè il comportamento di prima.
      stale: data['stale'] == true,
      fetchedAt: fetchedAt is String ? DateTime.tryParse(fetchedAt)?.toUtc() : null,
    );
  }
}

/// Contratto sottile e agnostico rispetto alla rete per la chiamata alla Edge
/// Function `weather` — restituisce le righe `hourly` così come sono
/// (`time`/`localTime`/`windKn`/`gustKn`/`dirDeg`/`tempC`) più l'offset dello
/// spot.
abstract interface class WeatherApi {
  Future<WeatherPayload> fetchHourly({required double lat, required double lon});
}

class SupabaseWeatherApi implements WeatherApi {
  SupabaseWeatherApi(this._client);

  final SupabaseClient _client;

  /// Oltre 10 s la richiesta viene abbandonata: `functions.invoke` non ha un
  /// timeout proprio e un blocco di rete verso la Edge Function lasciava il
  /// Future appeso per tutta la vita del processo, con Home e Spot fermi su un
  /// caricamento indistinguibile dall'assenza di dato (A80). `.timeout` non
  /// chiude il socket — `invoke` accetta anche un `abortSignal` che lo
  /// chiuderebbe, al prezzo di un timer pendente a ogni chiamata riuscita —
  /// ma sblocca la UI e fa arrivare al provider un `TimeoutException`
  /// ritentabile, che è ciò che serve qui.
  @override
  Future<WeatherPayload> fetchHourly({required double lat, required double lon}) async {
    final FunctionResponse response = await _client.functions
        .invoke(
          'weather',
          method: HttpMethod.get,
          queryParameters: {'lat': '$lat', 'lon': '$lon'},
        )
        .timeout(const Duration(seconds: 10));
    // `utcOffsetSeconds` assente = funzione non ancora ridistribuita: il
    // payload lo riporta come `null` (non come 0) e `_map` ricade sul fuso del
    // telefono, così l'app nuova e il server vecchio convivono durante il
    // rollout senza spostare le ore di nessuno.
    return WeatherPayload.fromResponse(response.data);
  }
}

/// Current wind + hourly forecast for one spot, bucketed into up to 3 local
/// calendar days relative to [today] (bucket 0/1/2). Only [hourly] (today)
/// drives the Home hero, which has no day tabs.
class WeatherSnapshot {
  const WeatherSnapshot({
    required this.now,
    required this.today,
    required this.hourly,
    this.hourlyDay1 = const [],
    this.hourlyDay2 = const [],
    this.staleMinutes,
  });

  final WindNow now;

  /// Local midnight of the day [hourly] refers to — the screens derive the
  /// day-tab labels from this, never from a hardcoded weekday.
  final DateTime today;
  final List<HourlyForecast> hourly;
  final List<HourlyForecast> hourlyDay1;
  final List<HourlyForecast> hourlyDay2;

  /// Non-null solo quando il server ha servito la propria cache: età del dato
  /// in minuti. `null` sia per un dato fresco sia quando il server non ha
  /// mandato `fetchedAt` — mai una stima inventata.
  final int? staleMinutes;
}

/// In cache i **rows grezzi**, non lo snapshot: `_map` deriva "Now" e il bucket
/// "oggi" dall'istante di lettura, quindi congelare lo snapshot per 15 minuti
/// serviva il vento dell'ora della fetch e, a cavallo di mezzanotte, il giorno
/// sbagliato (N305). Rimappare 72 righe costa nulla.
class _CacheEntry {
  const _CacheEntry(this.payload, this.fetchedAt);

  final WeatherPayload payload;
  final DateTime fetchedAt;
}

class _SpotHour {
  const _SpotHour({
    required this.utc,
    required this.atSpot,
    required this.windKn,
    required this.gustKn,
    required this.dirDeg,
    required this.tempC,
  });

  /// Istante assoluto — l'unico confronto legittimo con "adesso".
  final DateTime utc;

  /// Ora di orologio allo spot, con flag UTC per non mescolare fusi.
  final DateTime atSpot;

  final double windKn;
  final double gustKn;
  final double dirDeg;
  final double? tempC;
}

/// Il minimo che `SessionEnricher` deve poter chiamare: così il suo test non
/// ha bisogno di un [WeatherRepository] intero (né di uno `SpotRepository`
/// dentro di esso).
abstract interface class SessionConditionsSource {
  Future<SessionConditions?> conditionsAt(String spotId, DateTime instantUtc);
}

class WeatherRepository implements SessionConditionsSource {
  WeatherRepository(this._api, this._spotRepo, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final WeatherApi _api;
  final SpotRepository _spotRepo;
  final DateTime Function() _now;

  static const Duration _ttl = Duration(minutes: 15);
  final Map<String, _CacheEntry> _cache = {};

  /// `null` quando lo spot non ha coordinate note o l'upstream non ha righe
  /// orarie utilizzabili — mai uno snapshot inventato. Gli errori (rete,
  /// funzione, RLS) **si propagano**: distinguere "non disponibile" da
  /// "richiesta fallita" è compito del provider e della UI (audit 9/10).
  Future<WeatherSnapshot?> fetch(String spotId) async {
    final DateTime now = _now().toUtc();
    final WeatherPayload? payload = await _payloadFor(spotId, now);
    return payload == null ? null : _map(payload, now);
  }

  /// Payload grezzo, dalla cache se fresco. Estratto da [fetch] perché anche
  /// [conditionsAt] ne ha bisogno e le due non devono duplicare la rete.
  Future<WeatherPayload?> _payloadFor(String spotId, DateTime nowUtc) async {
    final _CacheEntry? cached = _cache[spotId];
    if (cached != null && nowUtc.difference(cached.fetchedAt) < _ttl) return cached.payload;
    final SpotCoordinates? coords = await _spotRepo.coordinatesFor(spotId);
    if (coords == null) return null;
    final WeatherPayload payload = await _api.fetchHourly(lat: coords.lat, lon: coords.lon);
    if (payload.hourly.isEmpty) return null;
    _cache[spotId] = _CacheEntry(payload, nowUtc);
    return payload;
  }

  /// Condizioni allo spot nell'istante [instantUtc] — l'ora del forecast più
  /// vicina, purché entro 90 minuti. Fuori da quella finestra (sessione di
  /// giorni fa, forecast che non copre il passato) restituisce `null`: mai
  /// un'estrapolazione (N45).
  @override
  Future<SessionConditions?> conditionsAt(String spotId, DateTime instantUtc) async {
    final DateTime target = instantUtc.toUtc();
    final WeatherPayload? payload = await _payloadFor(spotId, _now().toUtc());
    if (payload == null) return null;
    Map<String, dynamic>? bestRow;
    DateTime? bestAt;
    Duration bestGap = const Duration(minutes: 90);
    for (final Map<String, dynamic> row in payload.hourly) {
      final Object? rawTime = row['time'];
      if (rawTime is! String) continue;
      final DateTime? at = DateTime.tryParse(rawTime)?.toUtc();
      if (at == null) continue;
      final Duration gap = at.difference(target).abs();
      if (gap <= bestGap) {
        bestGap = gap;
        bestRow = row;
        bestAt = at;
      }
    }
    if (bestRow == null || bestAt == null) return null;
    final Object? wind = bestRow['windKn'];
    final Object? gust = bestRow['gustKn'];
    final Object? dir = bestRow['dirDeg'];
    if (wind is! num || gust is! num || dir is! num) return null;
    final Object? temp = bestRow['tempC'];
    return SessionConditions(
      windKn: wind.round(),
      gustKn: gust.round(),
      dirDeg: dir.round(),
      tempC: temp is num ? temp.round() : null,
      observedAtUtc: bestAt,
      source: 'open-meteo',
    );
  }

  /// Parse naive → `DateTime` con flag UTC. La stringa di Open-Meteo
  /// (`2026-08-04T14:00`) non porta offset: interpretarla come UTC la tiene
  /// confrontabile con l'ora allo spot senza che il fuso del dispositivo entri
  /// mai nel calcolo.
  static DateTime? _parseNaiveAsUtc(String raw) {
    final String trimmed = raw.endsWith('Z') ? raw.substring(0, raw.length - 1) : raw;
    return DateTime.tryParse('${trimmed}Z');
  }

  WeatherSnapshot? _map(WeatherPayload payload, DateTime nowUtc) {
    // Offset noto => tutto (etichette, bucket, "Now", filtro best window) vive
    // nel fuso dello spot. Offset assente (server non ancora ridistribuito, o
    // `weather_cache` che serve un payload vecchio) => non c'è modo di sapere
    // che ore sono allo spot: si resta sul fuso del telefono, cioè il
    // comportamento precedente a questo task, corretto per lo spot di casa —
    // che è il caso normale. Forzare UTC reintrodurrebbe A11/A90 per tutti.
    final int? offsetSeconds = payload.utcOffsetSeconds;
    final Duration? offset = offsetSeconds == null ? null : Duration(seconds: offsetSeconds);
    final DateTime nowAtSpot = offset == null ? nowUtc.toLocal() : nowUtc.add(offset);

    final List<_SpotHour> hours = [];
    for (final Map<String, dynamic> row in payload.hourly) {
      // Una singola riga con un campo mancante/di tipo sbagliato viene
      // saltata, non fa cadere le altre 71 (audit 38).
      final Object? rawTime = row['time'];
      final Object? wind = row['windKn'];
      final Object? gust = row['gustKn'];
      final Object? dir = row['dirDeg'];
      if (rawTime is! String || wind is! num || gust is! num || dir is! num) continue;
      final DateTime? utc = DateTime.tryParse(rawTime)?.toUtc();
      if (utc == null) continue;
      final Object? rawLocal = row['localTime'];
      final DateTime atSpot = (rawLocal is String ? _parseNaiveAsUtc(rawLocal) : null) ??
          (offset == null ? utc.toLocal() : utc.add(offset));
      final Object? temp = row['tempC'];
      hours.add(
        _SpotHour(
          utc: utc,
          atSpot: atSpot,
          windKn: wind.toDouble(),
          gustKn: gust.toDouble(),
          dirDeg: dir.toDouble(),
          tempC: temp is num ? temp.toDouble() : null,
        ),
      );
    }
    if (hours.isEmpty) return null;
    hours.sort((a, b) => a.utc.compareTo(b.utc));

    // "Now" = l'ultima riga non successiva all'istante corrente, con fallback
    // alla prima se l'intero forecast è ancora nel futuro.
    _SpotHour nowHour = hours.first;
    for (final _SpotHour h in hours) {
      if (!h.utc.isAfter(nowUtc)) {
        nowHour = h;
      } else {
        break;
      }
    }
    final WindNow windNow = WindNow(
      speedKt: nowHour.windKn.round(),
      gustKt: nowHour.gustKn.round(),
      dirLabel: compassLabelFor(nowHour.dirDeg),
      dirDeg: nowHour.dirDeg.round(),
      tempC: nowHour.tempC?.round(),
    );

    // UTC-flagged solo per il confronto fra giorni (evita artefatti da ora
    // legale sulla sottrazione): il campo pubblico `today` sotto usa invece
    // il costruttore locale, per restare la "mezzanotte locale" documentata
    // su `WeatherSnapshot.today` (E1 lo sostituirà con la mezzanotte nel
    // fuso dello spot mantenendo la firma).
    final DateTime todayAtSpotUtc = DateTime.utc(nowAtSpot.year, nowAtSpot.month, nowAtSpot.day);
    final List<List<_SpotHour>> buckets = [[], [], []];
    for (final _SpotHour h in hours) {
      final DateTime day = DateTime.utc(h.atSpot.year, h.atSpot.month, h.atSpot.day);
      final int dayOffset = day.difference(todayAtSpotUtc).inDays;
      if (dayOffset >= 0 && dayOffset < buckets.length) buckets[dayOffset].add(h);
    }

    // Età del dato solo quando il server dichiara di aver servito la cache E
    // dice da quando: senza `fetchedAt` non si stima, si tace (A79). Un'età
    // negativa (orologio del telefono indietro rispetto al server) non è
    // un'età: si tace anche lì, invece di scrivere "DATO DI -3 MIN FA".
    final DateTime? fetchedAt = payload.fetchedAt;
    final int? rawAge = payload.stale && fetchedAt != null
        ? nowUtc.difference(fetchedAt).inMinutes
        : null;
    final int? staleMinutes = rawAge != null && rawAge >= 0 ? rawAge : null;

    return WeatherSnapshot(
      now: windNow,
      today: DateTime(nowAtSpot.year, nowAtSpot.month, nowAtSpot.day),
      // Solo il bucket di oggi filtra le finestre già chiuse (audit 45): per
      // domani e dopodomani ogni ora è ancora futura.
      hourly: _toForecast(buckets[0], nowHourAtSpot: nowAtSpot.hour),
      hourlyDay1: _toForecast(buckets[1]),
      hourlyDay2: _toForecast(buckets[2]),
      staleMinutes: staleMinutes,
    );
  }

  static List<HourlyForecast> _toForecast(List<_SpotHour> hours, {int? nowHourAtSpot}) {
    final List<HourlyForecast> plain = [
      for (final _SpotHour h in hours)
        HourlyForecast(hourLabel: _hourLabel(h.atSpot), windKt: h.windKn.round(), isBestWindow: false),
    ];
    final BestWindowResult? best = bestWindow(plain, nowHour: nowHourAtSpot);
    if (best == null) return plain;
    return [
      for (final HourlyForecast f in plain)
        (f.hourLabel == best.startHourLabel || f.hourLabel == best.endHourLabel)
            ? HourlyForecast(hourLabel: f.hourLabel, windKt: f.windKt, isBestWindow: true)
            : f,
    ];
  }

  static String _hourLabel(DateTime t) => formatHm24(t);
}

// ── Riverpod wiring ─────────────────────────────────────────────────────

final weatherApiProvider = Provider<WeatherApi?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  return client == null ? null : SupabaseWeatherApi(client);
});

final weatherRepositoryProvider = Provider<WeatherRepository?>((ref) {
  final WeatherApi? api = ref.watch(weatherApiProvider);
  final SpotRepository? spotRepo = ref.watch(spotRepositoryProvider);
  if (api == null || spotRepo == null) return null;
  return WeatherRepository(api, spotRepo);
});

/// Meteo di uno spot. `null` = spot senza coordinate o upstream senza dati
/// (onestà: "Meteo non disponibile"); un **errore** resta un errore, così la
/// UI può distinguerlo e offrire "Riprova" (audit 10).
///
/// `autoDispose` con `keepAlive` a tempo allineato al TTL del repository: chi
/// rientra in Home/Spot dopo 15 minuti ottiene una fetch nuova invece del
/// forecast congelato al primo avvio del processo.
final weatherProvider = FutureProvider.autoDispose.family<WeatherSnapshot?, String>((
  ref,
  spotId,
) async {
  final WeatherRepository? repo = ref.watch(weatherRepositoryProvider);
  if (repo == null) return null;
  final KeepAliveLink link = ref.keepAlive();
  final Timer timer = Timer(const Duration(minutes: 15), link.close);
  ref.onDispose(timer.cancel);
  try {
    return await repo.fetch(spotId);
  } catch (e, st) {
    KiteLog.w('weather', 'fetch meteo fallita per $spotId', error: e, stackTrace: st);
    rethrow;
  }
});
