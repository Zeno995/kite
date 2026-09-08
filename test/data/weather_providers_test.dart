import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/community/spot_repository.dart';
import 'package:kite/data/community/weather_providers.dart';
import 'package:kite/domain/session_conditions.dart';

/// Offset dello spot usato da ogni fixture: UTC-3 (Jericoacoara). Deliberatamente
/// diverso da qualunque fuso plausibile della macchina che esegue i test: se il
/// codice ricadesse su `toLocal()` (A11/A90) le asserzioni sulle etichette
/// fallirebbero ovunque tranne che in Brasile.
const int _kSpotOffsetSeconds = -3 * 3600;

/// Fake [WeatherApi] — nessuna rete, restituisce il payload normalizzato che la
/// Edge Function `weather` produce dopo questo task.
class FakeWeatherApi implements WeatherApi {
  FakeWeatherApi(
    this.hourly, {
    this.utcOffsetSeconds = _kSpotOffsetSeconds,
    this.timezone = 'America/Fortaleza',
    this.stale = false,
    this.fetchedAt,
  });

  final List<Map<String, dynamic>> hourly;

  /// `null` = payload del server **vecchio** (pre-deploy della Edge Function).
  final int? utcOffsetSeconds;
  final String? timezone;

  /// La Edge Function ha servito la propria cache perché Open-Meteo non
  /// rispondeva, e da quando quel forecast è stato preso (A79).
  final bool stale;
  final DateTime? fetchedAt;
  int callCount = 0;

  @override
  Future<WeatherPayload> fetchHourly({required double lat, required double lon}) async {
    callCount++;
    return WeatherPayload(
      hourly: hourly,
      utcOffsetSeconds: utcOffsetSeconds,
      timezone: timezone,
      stale: stale,
      fetchedAt: fetchedAt,
    );
  }
}

class FakeSpotApiForWeather implements SpotApi {
  FakeSpotApiForWeather({this.lat = 37.86, this.lon = 12.46, this.exists = true});

  final double lat;
  final double lon;
  final bool exists;

  @override
  Future<Map<String, dynamic>?> fetchById(String id) async {
    if (!exists) return null;
    return {'id': id, 'name': 'Lo Stagnone', 'lat': lat, 'lon': lon, 'country': 'IT'};
  }

  @override
  Future<List<Map<String, dynamic>>> searchByName(String query, {int limit = 20}) async => const [];

  @override
  Future<List<Map<String, dynamic>>> nearby({
    required double lat,
    required double lon,
    double deltaDeg = 0.25,
    int limit = 20,
  }) async => const [];
}

/// `atSpot` è l'ora di **orologio dello spot**, costruita come `DateTime.utc(...)`
/// per non trascinarsi dietro il fuso del runner: da lì si derivano sia la
/// stringa naive `localTime` che il vero istante UTC (`utc = locale - offset`).
String _naive(DateTime atSpot) =>
    '${atSpot.year.toString().padLeft(4, '0')}-${atSpot.month.toString().padLeft(2, '0')}-'
    '${atSpot.day.toString().padLeft(2, '0')}T${atSpot.hour.toString().padLeft(2, '0')}:'
    '${atSpot.minute.toString().padLeft(2, '0')}';

DateTime _utcOf(DateTime atSpot) => atSpot.subtract(const Duration(seconds: _kSpotOffsetSeconds));

Map<String, dynamic> _hourAtSpot(
  DateTime atSpot, {
  double? windKn = 15,
  double? gustKn = 20,
  double? dirDeg = 180,
  double? tempC = 26,
}) => {
  'time': _utcOf(atSpot).toIso8601String(),
  'localTime': _naive(atSpot),
  'windKn': windKn,
  'gustKn': gustKn,
  'dirDeg': dirDeg,
  'tempC': tempC,
};

/// Riga del payload **vecchio**: nessun `localTime`, nessun `tempC`, solo
/// l'istante UTC. È ciò che il client riceve finché la Edge Function non è
/// ridistribuita (e per i ~30 minuti in cui `weather_cache` serve ancora
/// risposte prodotte prima del deploy).
Map<String, dynamic> _hourLegacy(
  DateTime utc, {
  double? windKn = 15,
  double? gustKn = 20,
  double? dirDeg = 180,
}) => {
  'time': utc.toIso8601String(),
  'windKn': windKn,
  'gustKn': gustKn,
  'dirDeg': dirDeg,
};

String _labelInPhoneZone(DateTime utc) => '${utc.toLocal().hour.toString().padLeft(2, '0')}:00';

/// Etichette attese dal fallback: le ore **nel fuso del telefono**, limitate al
/// giorno di calendario locale di [nowUtc] (il bucket "oggi"). Ricalcolate qui
/// invece di essere hard-coded perché il risultato dipende, per definizione,
/// dal fuso del runner.
List<String> _phoneZoneLabelsToday(List<DateTime> utcs, DateTime nowUtc) {
  final DateTime today = nowUtc.toLocal();
  return [
    for (final DateTime u in utcs)
      if (u.toLocal().year == today.year && u.toLocal().month == today.month && u.toLocal().day == today.day)
        _labelInPhoneZone(u),
  ];
}

void main() {
  group('WeatherPayload.fromResponse', () {
    test('payload nuovo: offset e timezone letti dal server', () {
      final WeatherPayload payload = WeatherPayload.fromResponse({
        'timezone': 'America/Fortaleza',
        'utcOffsetSeconds': -10800,
        'hourly': [_hourAtSpot(DateTime.utc(2026, 8, 4, 14))],
      });

      expect(payload.utcOffsetSeconds, -10800);
      expect(payload.timezone, 'America/Fortaleza');
      expect(payload.hourly, hasLength(1));
    });

    test('payload vecchio (nessun utcOffsetSeconds): offset null, non 0', () {
      final WeatherPayload payload = WeatherPayload.fromResponse({
        'fetchedAt': '2026-08-04T10:00:00.000Z',
        'source': 'open-meteo',
        'hourly': [_hourLegacy(DateTime.utc(2026, 8, 4, 12))],
      });

      expect(
        payload.utcOffsetSeconds,
        isNull,
        reason: '0 significherebbe Greenwich: "offset ignoto" è un\'altra cosa',
      );
      expect(payload.timezone, isNull);
      expect(payload.hourly, hasLength(1));
    });

    test('corpo inatteso: payload vuoto invece di un\'eccezione', () {
      expect(WeatherPayload.fromResponse(null).hourly, isEmpty);
      expect(WeatherPayload.fromResponse('boom').hourly, isEmpty);
      expect(WeatherPayload.fromResponse({'hourly': 'nope'}).hourly, isEmpty);
      expect(
        WeatherPayload.fromResponse({'hourly': <Object>[], 'utcOffsetSeconds': 'x'}).utcOffsetSeconds,
        isNull,
      );
    });
  });

  group('WeatherRepository.fetch', () {
    test('null when the spot has no known coordinates', () async {
      final WeatherRepository repo = WeatherRepository(
        FakeWeatherApi(const []),
        SpotRepository(FakeSpotApiForWeather(exists: false)),
      );

      expect(await repo.fetch('unknown'), isNull);
    });

    test('null when the upstream response has no hourly data', () async {
      final WeatherRepository repo = WeatherRepository(
        FakeWeatherApi(const []),
        SpotRepository(FakeSpotApiForWeather()),
      );

      expect(await repo.fetch('spot-1'), isNull);
    });

    test('maps the closest-past hour into WindNow (speed/gust rounded, dirLabel from dirDeg)', () async {
      final FakeWeatherApi api = FakeWeatherApi([
        _hourAtSpot(DateTime.utc(2026, 8, 4, 11), windKn: 14.4, gustKn: 18.6, dirDeg: 150),
        _hourAtSpot(DateTime.utc(2026, 8, 4, 12), windKn: 22.4, gustKn: 27.6, dirDeg: 157),
        _hourAtSpot(DateTime.utc(2026, 8, 4, 13), windKn: 24, gustKn: 29, dirDeg: 160),
      ]);
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => _utcOf(DateTime.utc(2026, 8, 4, 12, 30)),
      );

      final WeatherSnapshot? snapshot = await repo.fetch('spot-1');

      expect(snapshot, isNotNull);
      expect(snapshot!.now.speedKt, 22); // 22.4 rounds to 22
      expect(snapshot.now.gustKt, 28); // 27.6 rounds to 28
      expect(snapshot.now.dirLabel, 'SSE'); // 157° nearest to 157.5 (SSE)
      expect(snapshot.now.dirDeg, 157);
    });

    test('caches within the 15-minute TTL — a second fetch inside the window skips the network', () async {
      DateTime clock = _utcOf(DateTime.utc(2026, 8, 4, 12));
      final FakeWeatherApi api = FakeWeatherApi([
        _hourAtSpot(DateTime.utc(2026, 8, 4, 12)),
        _hourAtSpot(DateTime.utc(2026, 8, 4, 13)),
      ]);
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => clock,
      );

      await repo.fetch('spot-1');
      expect(api.callCount, 1);

      clock = clock.add(const Duration(minutes: 10));
      await repo.fetch('spot-1');
      expect(api.callCount, 1, reason: 'still within the 15-minute TTL');

      clock = clock.add(const Duration(minutes: 6));
      await repo.fetch('spot-1');
      expect(api.callCount, 2, reason: 'TTL expired — refetches');
    });

    test('payload fresco: staleMinutes è null (A79)', () async {
      final FakeWeatherApi api = FakeWeatherApi([_hourAtSpot(DateTime.utc(2026, 8, 4, 12))]);
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => _utcOf(DateTime.utc(2026, 8, 4, 12, 10)),
      );

      final WeatherSnapshot? snapshot = await repo.fetch('spot-1');

      expect(snapshot!.staleMinutes, isNull);
    });

    test('payload stantio: staleMinutes è l\'età reale del dato, non un numero inventato (A79)', () async {
      final DateTime nowUtc = _utcOf(DateTime.utc(2026, 8, 4, 12, 10));
      final FakeWeatherApi api = FakeWeatherApi(
        [_hourAtSpot(DateTime.utc(2026, 8, 4, 12))],
        stale: true,
        fetchedAt: nowUtc.subtract(const Duration(minutes: 42)),
      );
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => nowUtc,
      );

      final WeatherSnapshot? snapshot = await repo.fetch('spot-1');

      expect(snapshot!.staleMinutes, 42);
      expect(snapshot.now.speedKt, 15, reason: 'il dato stantio si mostra comunque, non è "non disponibile"');
    });

    test('stale senza fetchedAt: staleMinutes resta null invece di stimare (A79)', () async {
      final FakeWeatherApi api = FakeWeatherApi(
        [_hourAtSpot(DateTime.utc(2026, 8, 4, 12))],
        stale: true,
      );
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => _utcOf(DateTime.utc(2026, 8, 4, 12, 10)),
      );

      expect((await repo.fetch('spot-1'))!.staleMinutes, isNull);
    });

    test('fetchedAt nel futuro (clock del telefono indietro): staleMinutes resta null (A79)', () async {
      final DateTime nowUtc = _utcOf(DateTime.utc(2026, 8, 4, 12, 10));
      final FakeWeatherApi api = FakeWeatherApi(
        [_hourAtSpot(DateTime.utc(2026, 8, 4, 12))],
        stale: true,
        fetchedAt: nowUtc.add(const Duration(minutes: 3)),
      );
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => nowUtc,
      );

      expect((await repo.fetch('spot-1'))!.staleMinutes, isNull);
    });

    test('caches per-spot independently', () async {
      final FakeWeatherApi api = FakeWeatherApi([_hourAtSpot(DateTime.utc(2026, 8, 4, 12))]);
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => _utcOf(DateTime.utc(2026, 8, 4, 12)),
      );

      await repo.fetch('spot-1');
      await repo.fetch('spot-2');
      expect(api.callCount, 2);
    });

    test('buckets hourly entries into today/tomorrow/day-after calendar days at the spot', () async {
      final FakeWeatherApi api = FakeWeatherApi([
        _hourAtSpot(DateTime.utc(2026, 8, 4, 8), windKn: 12),
        _hourAtSpot(DateTime.utc(2026, 8, 4, 9), windKn: 14),
        _hourAtSpot(DateTime.utc(2026, 8, 5, 8), windKn: 20),
        _hourAtSpot(DateTime.utc(2026, 8, 6, 8), windKn: 8),
      ]);
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => _utcOf(DateTime.utc(2026, 8, 4, 8)),
      );

      final WeatherSnapshot? snapshot = await repo.fetch('spot-1');

      expect(snapshot, isNotNull);
      expect(snapshot!.hourly, hasLength(2));
      expect(snapshot.today, DateTime(2026, 8, 4));
      expect(snapshot.hourlyDay1, hasLength(1));
      expect(snapshot.hourlyDay2, hasLength(1));
      expect(snapshot.hourlyDay1.single.windKt, 20);
    });

    test('flags the real best-window hours via domain/weather_utils.dart bestWindow', () async {
      final FakeWeatherApi api = FakeWeatherApi([
        _hourAtSpot(DateTime.utc(2026, 8, 4, 8), windKn: 10),
        _hourAtSpot(DateTime.utc(2026, 8, 4, 9), windKn: 12),
        _hourAtSpot(DateTime.utc(2026, 8, 4, 17), windKn: 22),
        _hourAtSpot(DateTime.utc(2026, 8, 4, 18), windKn: 26),
        _hourAtSpot(DateTime.utc(2026, 8, 4, 19), windKn: 18),
      ]);
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => _utcOf(DateTime.utc(2026, 8, 4, 8)),
      );

      final WeatherSnapshot? snapshot = await repo.fetch('spot-1');

      final Set<String> bestHours = {
        for (final h in snapshot!.hourly)
          if (h.isBestWindow) h.hourLabel,
      };
      expect(bestHours, {'17:00', '18:00'});
    });

    test('etichette e bucket seguono il fuso dello spot, non quello del telefono (A11/A90)', () async {
      final FakeWeatherApi api = FakeWeatherApi([
        _hourAtSpot(DateTime.utc(2026, 8, 4, 14), windKn: 18),
        _hourAtSpot(DateTime.utc(2026, 8, 4, 23), windKn: 11),
        _hourAtSpot(DateTime.utc(2026, 8, 5, 1), windKn: 9),
      ]);
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => _utcOf(DateTime.utc(2026, 8, 4, 14, 20)),
      );

      final WeatherSnapshot? snapshot = await repo.fetch('spot-1');

      expect(snapshot, isNotNull);
      expect(snapshot!.hourly.map((h) => h.hourLabel), ['14:00', '23:00']);
      expect(snapshot.hourlyDay1.map((h) => h.hourLabel), ['01:00']);
      expect(snapshot.now.speedKt, 18);
      expect(snapshot.now.tempC, 26);
    });

    test('una riga con un valore null non abbatte le altre 71 (A38)', () async {
      final FakeWeatherApi api = FakeWeatherApi([
        _hourAtSpot(DateTime.utc(2026, 8, 4, 10), windKn: 12),
        _hourAtSpot(DateTime.utc(2026, 8, 4, 11), gustKn: null),
        _hourAtSpot(DateTime.utc(2026, 8, 4, 12), windKn: 16),
      ]);
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => _utcOf(DateTime.utc(2026, 8, 4, 12, 5)),
      );

      final WeatherSnapshot? snapshot = await repo.fetch('spot-1');

      expect(snapshot, isNotNull);
      expect(snapshot!.hourly.map((h) => h.hourLabel), ['10:00', '12:00']);
      expect(snapshot.now.speedKt, 16);
    });

    test('best window di oggi non guarda indietro rispetto all\'ora dello spot (A45)', () async {
      final FakeWeatherApi api = FakeWeatherApi([
        _hourAtSpot(DateTime.utc(2026, 8, 4, 9), windKn: 26),
        _hourAtSpot(DateTime.utc(2026, 8, 4, 10), windKn: 28),
        _hourAtSpot(DateTime.utc(2026, 8, 4, 17), windKn: 20),
        _hourAtSpot(DateTime.utc(2026, 8, 4, 18), windKn: 21),
        _hourAtSpot(DateTime.utc(2026, 8, 5, 9), windKn: 26),
        _hourAtSpot(DateTime.utc(2026, 8, 5, 10), windKn: 28),
      ]);
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => _utcOf(DateTime.utc(2026, 8, 4, 15)),
      );

      final WeatherSnapshot? snapshot = await repo.fetch('spot-1');

      final Set<String> bestToday = {
        for (final h in snapshot!.hourly)
          if (h.isBestWindow) h.hourLabel,
      };
      expect(bestToday, {'17:00', '18:00'}, reason: 'alle 15 la finestra 09-10 è passata');
      final Set<String> bestTomorrow = {
        for (final h in snapshot.hourlyDay1)
          if (h.isBestWindow) h.hourLabel,
      };
      expect(bestTomorrow, {'09:00', '10:00'}, reason: 'i giorni futuri non filtrano per ora');
    });

    test('dentro il TTL la cache riusa i rows ma ricalcola Now e i bucket (N305)', () async {
      DateTime clock = _utcOf(DateTime.utc(2026, 8, 4, 23, 55));
      final FakeWeatherApi api = FakeWeatherApi([
        _hourAtSpot(DateTime.utc(2026, 8, 4, 23), windKn: 11),
        _hourAtSpot(DateTime.utc(2026, 8, 5, 0), windKn: 25),
        _hourAtSpot(DateTime.utc(2026, 8, 5, 1), windKn: 27),
      ]);
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => clock,
      );

      final WeatherSnapshot? before = await repo.fetch('spot-1');
      expect(before!.now.speedKt, 11);
      expect(before.hourly.map((h) => h.hourLabel), ['23:00']);

      clock = clock.add(const Duration(minutes: 10)); // 00:05 allo spot, dentro il TTL
      final WeatherSnapshot? after = await repo.fetch('spot-1');

      expect(api.callCount, 1, reason: 'niente rete: il TTL di 15 minuti vale ancora');
      expect(after!.now.speedKt, 25, reason: 'Now ricalcolato sull\'ora corrente, non su quella della fetch');
      expect(after.hourly.map((h) => h.hourLabel), ['00:00', '01:00'], reason: 'il bucket "oggi" è il giorno nuovo');
    });

    test('payload vecchio (né utcOffsetSeconds né localTime): fuso del telefono, non UTC', () async {
      // Finestra di rollout: la Edge Function non è ancora ridistribuita, la
      // risposta non porta offset né `localTime`. L'unico fuso disponibile è
      // quello del telefono — comportamento pre-E1.8, corretto per lo spot di
      // casa. Forzare UTC sposterebbe le ore di 2h in CEST senza dirlo.
      final List<DateTime> utcs = [
        DateTime.utc(2026, 8, 4, 10),
        DateTime.utc(2026, 8, 4, 11),
        DateTime.utc(2026, 8, 4, 12),
      ];
      final DateTime nowUtc = DateTime.utc(2026, 8, 4, 12, 5);
      final FakeWeatherApi api = FakeWeatherApi(
        [
          _hourLegacy(utcs[0], windKn: 12),
          _hourLegacy(utcs[1], windKn: 14),
          _hourLegacy(utcs[2], windKn: 16),
        ],
        utcOffsetSeconds: null,
        timezone: null,
      );
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => nowUtc,
      );

      final WeatherSnapshot? snapshot = await repo.fetch('spot-1');

      expect(snapshot, isNotNull);
      expect(snapshot!.now.speedKt, 16);
      expect(snapshot.now.tempC, isNull, reason: 'il server vecchio non manda tempC: "—", non uno zero');
      expect(snapshot.hourly.map((h) => h.hourLabel), _phoneZoneLabelsToday(utcs, nowUtc));
      if (nowUtc.toLocal().timeZoneOffset != Duration.zero) {
        // Discrimina davvero solo su un runner non-UTC; su un runner UTC le due
        // liste coincidono e l'asserzione sopra resta comunque corretta.
        expect(
          snapshot.hourly.map((h) => h.hourLabel),
          isNot(['10:00', '11:00', '12:00']),
          reason: 'con offset ignoto le etichette non devono essere quelle UTC',
        );
      }
    });

    test('offset noto ma righe senza localTime: le ore si ricostruiscono dall\'offset dello spot', () async {
      // Server ridistribuito a metà: `utcOffsetSeconds` c'è, le righe in cache
      // no. Il fallback per-riga usa l'offset del payload, non il telefono.
      final FakeWeatherApi api = FakeWeatherApi([
        _hourLegacy(_utcOf(DateTime.utc(2026, 8, 4, 14)), windKn: 18),
        _hourLegacy(_utcOf(DateTime.utc(2026, 8, 4, 23)), windKn: 11),
        _hourLegacy(_utcOf(DateTime.utc(2026, 8, 5, 1)), windKn: 9),
      ]);
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => _utcOf(DateTime.utc(2026, 8, 4, 14, 20)),
      );

      final WeatherSnapshot? snapshot = await repo.fetch('spot-1');

      expect(snapshot, isNotNull);
      expect(snapshot!.hourly.map((h) => h.hourLabel), ['14:00', '23:00']);
      expect(snapshot.hourlyDay1.map((h) => h.hourLabel), ['01:00']);
      expect(snapshot.now.speedKt, 18);
    });

    test('un errore di rete non viene inghiottito: fetch rilancia', () async {
      final WeatherRepository repo = WeatherRepository(
        _ThrowingWeatherApi(),
        SpotRepository(FakeSpotApiForWeather()),
        now: () => _utcOf(DateTime.utc(2026, 8, 4, 12)),
      );

      await expectLater(repo.fetch('spot-1'), throwsA(isA<StateError>()));
    });
  });

  group('WeatherRepository.conditionsAt', () {
    test('conditionsAt restituisce l\'ora più vicina all\'inizio sessione (N45)', () async {
      final FakeWeatherApi api = FakeWeatherApi([
        _hourAtSpot(DateTime.utc(2026, 8, 4, 15), windKn: 17, gustKn: 23, dirDeg: 200, tempC: 29),
        _hourAtSpot(DateTime.utc(2026, 8, 4, 16), windKn: 21, gustKn: 27, dirDeg: 205, tempC: 30),
      ]);
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => _utcOf(DateTime.utc(2026, 8, 4, 18)),
      );

      final SessionConditions? c = await repo.conditionsAt('spot-1', _utcOf(DateTime.utc(2026, 8, 4, 15, 50)));

      expect(c, isNotNull);
      expect(c!.windKn, 21);
      expect(c.gustKn, 27);
      expect(c.dirDeg, 205);
      expect(c.tempC, 30);
      expect(c.dirLabel, 'SSW');
      expect(c.source, 'open-meteo');
    });

    test('conditionsAt: nessuna ora entro 90 minuti => null, mai un valore inventato', () async {
      final FakeWeatherApi api = FakeWeatherApi([
        _hourAtSpot(DateTime.utc(2026, 8, 4, 15), windKn: 17),
      ]);
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => _utcOf(DateTime.utc(2026, 8, 4, 18)),
      );

      expect(await repo.conditionsAt('spot-1', _utcOf(DateTime.utc(2026, 8, 1, 15))), isNull);
    });
  });
}

class _ThrowingWeatherApi implements WeatherApi {
  @override
  Future<WeatherPayload> fetchHourly({required double lat, required double lon}) async =>
      throw StateError('rete assente');
}
