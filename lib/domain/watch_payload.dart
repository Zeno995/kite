import 'imu_window.dart';
import 'jump.dart';
import 'session_summary.dart';
import 'track_point.dart';

class UnsupportedSchemaError implements Exception {
  final int found;
  const UnsupportedSchemaError(this.found);

  @override
  String toString() =>
      'UnsupportedSchemaError: schemaVersion $found != ${WatchPayload.supportedSchemaVersion}';
}

/// A32: il payload è JSON valido ma non è un WatchPayload di questo schema —
/// un campo obbligatorio manca o ha il tipo sbagliato. È un guasto
/// *deterministico*: lo stesso file, con lo stesso binario, fallirà sempre
/// allo stesso modo, quindi lato iOS va in quarantena invece di essere
/// ritentato a ogni drain. Classe dedicata (e non `FormatException`) per due
/// motivi: attraversa il confine dell'isolate senza degradare a `RemoteError`
/// come farebbe un `TypeError`, e non si confonde con un `FormatException`
/// nato dentro la pipeline di ingest su un payload sano — che è un bug nostro
/// e deve restare un errore transitorio.
class MalformedPayloadError implements Exception {
  final String detail;
  const MalformedPayloadError(this.detail);

  @override
  String toString() => 'MalformedPayloadError: $detail';
}

class WatchPayload {
  static const int supportedSchemaVersion = 1;

  final SessionSummary summary;
  final List<TrackPoint> track;
  final List<ImuWindow> imu;
  final List<Jump> jumpsOnDevice;

  const WatchPayload({
    required this.summary,
    required this.track,
    required this.imu,
    required this.jumpsOnDevice,
  });

  Map<String, dynamic> toJson() => {
        'schemaVersion': supportedSchemaVersion,
        'summary': summary.toJson(),
        'track': track.map((p) => p.toJson()).toList(),
        'imu': imu.map((w) => w.toJson()).toList(),
        'jumpsOnDevice': jumpsOnDevice.map((j) => j.toJson()).toList(),
      };

  /// Parse "di confine": tutto ciò che il payload ha di strutturalmente
  /// rotto esce come [MalformedPayloadError], mentre uno schema più nuovo
  /// resta [UnsupportedSchemaError] (payload valido, binario vecchio: si
  /// recupera aggiornando l'app). Da usare ovunque il JSON arrivi dal watch;
  /// [WatchPayload.fromJson] resta il parse grezzo per i dati che abbiamo
  /// prodotto noi.
  factory WatchPayload.validated(Map<String, dynamic> j) {
    try {
      return WatchPayload.fromJson(j);
    } on TypeError catch (e) {
      throw MalformedPayloadError('$e');
    } on FormatException catch (e) {
      throw MalformedPayloadError('$e');
    }
  }

  factory WatchPayload.fromJson(Map<String, dynamic> j) {
    final version = j['schemaVersion'] as int;
    // Contratto v1 chiuso: qualunque versione diversa da quella supportata
    // (sia più recente che precedente/invalida, es. 0) viene rifiutata.
    if (version != supportedSchemaVersion) throw UnsupportedSchemaError(version);
    return WatchPayload(
      summary: SessionSummary.fromJson((j['summary'] as Map).cast<String, dynamic>()),
      track: (j['track'] as List)
          .map((e) => TrackPoint.fromJson((e as Map).cast<String, dynamic>()))
          .toList(),
      imu: (j['imu'] as List)
          .map((e) => ImuWindow.fromJson((e as Map).cast<String, dynamic>()))
          .toList(),
      jumpsOnDevice: (j['jumpsOnDevice'] as List)
          .map((e) => Jump.fromJson((e as Map).cast<String, dynamic>()))
          .toList(),
    );
  }
}
