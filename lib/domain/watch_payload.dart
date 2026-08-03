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
