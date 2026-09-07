import 'sport.dart';

class SessionSummary {
  final String id;
  final Sport sport;
  final DateTime startedAt;
  final int durationS;

  /// N317: `false` se il watch non aveva il barometro (o il permesso
  /// "Movimento e fitness" era negato) — nessuna altezza di salto misurata.
  /// Default `true`: i payload scritti prima di questo campo venivano da
  /// watch con barometro attivo.
  final bool baroAvailable;

  /// Modello del Watch che ha registrato (`WKInterfaceDevice.model`);
  /// `null` per payload precedenti o sessioni non registrate da un watch.
  final String? deviceModel;

  const SessionSummary({
    required this.id,
    required this.sport,
    required this.startedAt,
    required this.durationS,
    this.baroAvailable = true,
    this.deviceModel,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'sport': sport.name,
        'startedAt': startedAt.toIso8601String(),
        'durationS': durationS,
        'baroAvailable': baroAvailable,
        if (deviceModel != null) 'deviceModel': deviceModel,
      };

  factory SessionSummary.fromJson(Map<String, dynamic> j) => SessionSummary(
        id: j['id'] as String,
        sport: Sport.fromName(j['sport'] as String),
        startedAt: DateTime.parse(j['startedAt'] as String),
        durationS: j['durationS'] as int,
        baroAvailable: j['baroAvailable'] as bool? ?? true,
        deviceModel: j['deviceModel'] as String?,
      );
}
