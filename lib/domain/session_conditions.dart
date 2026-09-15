/// Snapshot meteo di **una** sessione: il vento che c'era davvero mentre il
/// rider era in acqua, catturato all'ingest (o al primo momento utile) e poi
/// immutabile come la sessione stessa. È l'input che la spec §7 chiede per il
/// Coach e il contenuto del quad WIND/GUST/DIR/AIR in Session Detail (N45/N88).
///
/// Ogni campo è misurato, mai stimato: se l'ora della sessione non è coperta
/// dal forecast, l'intero oggetto resta assente e la UI mostra `—`.
library;

import 'weather_utils.dart';

class SessionConditions {
  const SessionConditions({
    required this.windKn,
    required this.gustKn,
    required this.dirDeg,
    required this.observedAtUtc,
    required this.source,
    this.tempC,
  });

  /// Tollerante come ogni altro parser di blob in questo codebase: un campo
  /// mancante o di tipo sbagliato fa fallire il parse (il chiamante logga e
  /// mostra `—`), mai un valore di comodo.
  factory SessionConditions.fromJson(Map<String, dynamic> json) => SessionConditions(
    windKn: (json['windKn'] as num).round(),
    gustKn: (json['gustKn'] as num).round(),
    dirDeg: (json['dirDeg'] as num).round(),
    tempC: (json['tempC'] as num?)?.round(),
    observedAtUtc: DateTime.parse(json['observedAt'] as String).toUtc(),
    source: json['source'] as String? ?? 'open-meteo',
  );

  final int windKn;
  final int gustKn;
  final int dirDeg;

  /// `null` quando l'upstream non dà la temperatura per quell'ora.
  final int? tempC;

  /// Ora del campione usato (non l'ora di inizio sessione): serve a dire, se
  /// mai servisse, quanto è "vicino" il dato.
  final DateTime observedAtUtc;

  /// `'open-meteo'` oggi — l'unico produttore. Presente per non dover
  /// indovinare la provenienza quando ne arriveranno altri.
  final String source;

  String get dirLabel => compassLabelFor(dirDeg.toDouble());

  Map<String, dynamic> toJson() => {
    'v': 1,
    'windKn': windKn,
    'gustKn': gustKn,
    'dirDeg': dirDeg,
    'tempC': tempC,
    'observedAt': observedAtUtc.toUtc().toIso8601String(),
    'source': source,
  };
}
