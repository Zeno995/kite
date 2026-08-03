class TrackPoint {
  final int tMs;
  final double lat;
  final double lon;
  final double speedMs;
  final double? accuracyM;
  final double? baroAltM;

  const TrackPoint({
    required this.tMs,
    required this.lat,
    required this.lon,
    required this.speedMs,
    this.accuracyM,
    this.baroAltM,
  });

  TrackPoint copyWith({double? speedMs}) => TrackPoint(
        tMs: tMs,
        lat: lat,
        lon: lon,
        speedMs: speedMs ?? this.speedMs,
        accuracyM: accuracyM,
        baroAltM: baroAltM,
      );

  Map<String, dynamic> toJson() => {
        'tMs': tMs,
        'lat': lat,
        'lon': lon,
        'speedMs': speedMs,
        'accuracyM': accuracyM,
        'baroAltM': baroAltM,
      };

  factory TrackPoint.fromJson(Map<String, dynamic> j) => TrackPoint(
        tMs: j['tMs'] as int,
        lat: (j['lat'] as num).toDouble(),
        lon: (j['lon'] as num).toDouble(),
        speedMs: (j['speedMs'] as num).toDouble(),
        accuracyM: (j['accuracyM'] as num?)?.toDouble(),
        baroAltM: (j['baroAltM'] as num?)?.toDouble(),
      );
}
