import 'package:flutter_test/flutter_test.dart';
import 'package:kite/core/kite_log.dart';
import 'package:kite/data/community/spot_repository.dart';
import 'package:kite/data/community/weather_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class _ThrowingWeatherApi implements WeatherApi {
  @override
  Future<WeatherPayload> fetchHourly({required double lat, required double lon}) async {
    throw const FormatException('payload inatteso');
  }
}

class _FakeSpotApi implements SpotApi {
  @override
  Future<Map<String, dynamic>?> fetchById(String id) async =>
      {'id': id, 'name': 'Lo Stagnone', 'lat': 37.86, 'lon': 12.46, 'country': 'IT'};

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

void main() {
  group('KiteLog', () {
    test('un sink riceve livello, tag, messaggio, errore e stack', () {
      final List<KiteLogRecord> got = [];
      void sink(KiteLogRecord r) => got.add(r);
      KiteLog.addSink(sink);
      addTearDown(() => KiteLog.removeSink(sink));

      final StackTrace st = StackTrace.current;
      KiteLog.w('weather', 'fetch fallito', error: const FormatException('x'), stackTrace: st);

      expect(got, hasLength(1));
      expect(got.single.level, KiteLogLevel.warning);
      expect(got.single.tag, 'weather');
      expect(got.single.message, 'fetch fallito');
      expect(got.single.error, isA<FormatException>());
      expect(got.single.stackTrace, same(st));
      expect(got.single.forward, isTrue);
    });

    test('un sink che lancia non blocca gli altri', () {
      final List<KiteLogRecord> got = [];
      void bad(KiteLogRecord r) => throw StateError('sink rotto');
      void good(KiteLogRecord r) => got.add(r);
      KiteLog.addSink(bad);
      KiteLog.addSink(good);
      addTearDown(() {
        KiteLog.removeSink(bad);
        KiteLog.removeSink(good);
      });

      KiteLog.i('test', 'ciao');
      expect(got.map((KiteLogRecord r) => r.message), contains('ciao'));
    });

    test('removeSink: dopo la rimozione non arriva più nulla', () {
      final List<KiteLogRecord> got = [];
      void sink(KiteLogRecord r) => got.add(r);
      KiteLog.addSink(sink);
      KiteLog.removeSink(sink);
      KiteLog.e('test', 'perso');
      expect(got, isEmpty);
    });
  });

  test('weatherProvider: errore propagato alla UI E un warning in KiteLog, non silenzio', () async {
    final List<KiteLogRecord> got = [];
    void sink(KiteLogRecord r) => got.add(r);
    KiteLog.addSink(sink);
    addTearDown(() => KiteLog.removeSink(sink));

    final ProviderContainer container = ProviderContainer(
      overrides: [
        weatherApiProvider.overrideWithValue(_ThrowingWeatherApi()),
        spotApiProvider.overrideWithValue(_FakeSpotApi()),
      ],
    );
    addTearDown(container.dispose);

    // A10: l'errore non diventa più un `null` indistinguibile da "spot senza
    // meteo" — la UI deve poter mostrare lo stato d'errore con il retry.
    await expectLater(
      container.read(weatherProvider('spot-1').future),
      throwsA(isA<FormatException>()),
    );
    expect(got.where((KiteLogRecord r) => r.tag == 'weather' && r.level == KiteLogLevel.warning), hasLength(1));
    expect(got.single.error, isA<FormatException>());
  });
}
