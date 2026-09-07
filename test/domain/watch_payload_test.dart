import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/jump.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/domain/watch_payload.dart';

Map<String, dynamic> _validJson() => {
      'schemaVersion': 1,
      'summary': {
        'id': 'abc-123',
        'sport': 'kite',
        'startedAt': '2026-08-01T10:30:00.000Z',
        'durationS': 3600,
      },
      'track': [
        {'tMs': 0, 'lat': 43.0, 'lon': 10.0, 'speedMs': 8.5, 'accuracyM': 5.0, 'baroAltM': 0.0},
        {'tMs': 1000, 'lat': 43.0001, 'lon': 10.0, 'speedMs': 9.0, 'accuracyM': null, 'baroAltM': 0.1},
      ],
      'imu': [
        {'tMs': 0, 'vertPeakG': 1.1, 'vertRmsG': 0.3, 'baroAltM': 0.0},
      ],
      'jumpsOnDevice': [
        {'tTakeoffMs': 500, 'airtimeMs': 800, 'heightM': 2.5, 'landingPeakG': 3.2},
      ],
    };

void main() {
  test('fromJson/toJson round-trip conserva tutti i campi', () {
    final p = WatchPayload.fromJson(_validJson());
    expect(p.summary.id, 'abc-123');
    expect(p.summary.sport, Sport.kite);
    expect(p.summary.durationS, 3600);
    expect(p.track, hasLength(2));
    expect(p.track[1].accuracyM, isNull);
    expect(p.imu.single.vertRmsG, 0.3);
    expect(p.jumpsOnDevice.single.heightM, 2.5);

    final back = WatchPayload.fromJson(p.toJson());
    expect(back.toJson(), p.toJson());
  });

  test('schemaVersion maggiore di quella supportata lancia UnsupportedSchemaError', () {
    final j = _validJson()..['schemaVersion'] = 2;
    expect(() => WatchPayload.fromJson(j), throwsA(isA<UnsupportedSchemaError>()));
  });

  test('schemaVersion 0 (o comunque < 1) lancia UnsupportedSchemaError', () {
    final j = _validJson()..['schemaVersion'] = 0;
    expect(() => WatchPayload.fromJson(j), throwsA(isA<UnsupportedSchemaError>()));
  });

  test('sport wing viene parsato', () {
    final j = _validJson();
    (j['summary'] as Map<String, dynamic>)['sport'] = 'wing';
    expect(WatchPayload.fromJson(j).summary.sport, Sport.wing);
  });

  test('baroAvailable: assente = true (payload watch pre-N317), false rispettato', () {
    expect(WatchPayload.fromJson(_validJson()).summary.baroAvailable, isTrue);

    final j = _validJson();
    (j['summary'] as Map<String, dynamic>)['baroAvailable'] = false;
    final p = WatchPayload.fromJson(j);
    expect(p.summary.baroAvailable, isFalse);
    expect(WatchPayload.fromJson(p.toJson()).summary.baroAvailable, isFalse);
  });

  test('Jump round-trip', () {
    const jump = Jump(tTakeoffMs: 1, airtimeMs: 2, heightM: 3.0, landingPeakG: 4.0);
    expect(Jump.fromJson(jump.toJson()).toJson(), jump.toJson());
  });

  test('validated: campo obbligatorio mancante → MalformedPayloadError (A32)', () {
    final j = _validJson()..remove('summary');
    expect(() => WatchPayload.validated(j),
        throwsA(isA<MalformedPayloadError>()));
  });

  test('validated: tipo sbagliato dentro la traccia → MalformedPayloadError', () {
    final j = _validJson();
    j['track'] = <dynamic>[
      <String, dynamic>{'tMs': 'non-un-numero'}
    ];
    expect(() => WatchPayload.validated(j),
        throwsA(isA<MalformedPayloadError>()));
  });

  test('validated: schema più nuovo resta UnsupportedSchemaError, non malformato', () {
    // Payload valido, binario vecchio: si recupera aggiornando l\'app, quindi
    // lato iOS niente ack — il watch deve conservarlo.
    final j = _validJson()..['schemaVersion'] = 2;
    expect(() => WatchPayload.validated(j),
        throwsA(isA<UnsupportedSchemaError>()));
  });

  test('validated: payload sano è parsato come fromJson', () {
    expect(WatchPayload.validated(_validJson()).toJson(),
        WatchPayload.fromJson(_validJson()).toJson());
  });
}
