import 'sport.dart';

class SessionSummary {
  final String id;
  final Sport sport;
  final DateTime startedAt;
  final int durationS;

  const SessionSummary({
    required this.id,
    required this.sport,
    required this.startedAt,
    required this.durationS,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'sport': sport.name,
        'startedAt': startedAt.toIso8601String(),
        'durationS': durationS,
      };

  factory SessionSummary.fromJson(Map<String, dynamic> j) => SessionSummary(
        id: j['id'] as String,
        sport: Sport.fromName(j['sport'] as String),
        startedAt: DateTime.parse(j['startedAt'] as String),
        durationS: j['durationS'] as int,
      );
}
