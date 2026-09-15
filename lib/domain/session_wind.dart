/// Direzione del vento durante una sessione, con la sua provenienza.
///
/// Convenzione meteorologica, la stessa di Open-Meteo e di
/// `SessionConditions.dirDeg`: [SessionWind.fromDeg] è la direzione **da
/// cui** soffia il vento, 0 = da nord, 90 = da est.
///
/// Non esiste un "vento stimato per convenzione": l'asse di navigazione dà
/// la perpendicolare a meno di 180°, e sceglierne sempre un lato (`asse +
/// 90`) sbagliava lato in circa metà delle sessioni (N222). Senza una
/// sorgente reale questo oggetto è `null` e le metriche che ne dipendono
/// non vengono calcolate.
library;

enum WindSource {
  /// Forecast orario dello spot all'ora della sessione (Open-Meteo, via
  /// `SessionConditions.dirDeg`). Usato così com'è quando l'asse di
  /// navigazione non aggiunge informazione.
  forecast,

  /// Forecast dello spot, affinato con l'asse di navigazione della
  /// sessione: si sceglie fra `asse+90` e `asse-90` il lato più vicino al
  /// forecast. Più preciso del solo forecast, e non ambiguo.
  forecastAxis;

  static WindSource fromName(String name) => WindSource.values.byName(name);
}

class SessionWind {
  /// Direzione da cui soffia il vento, in [0, 360).
  final double fromDeg;
  final WindSource source;

  const SessionWind({required this.fromDeg, required this.source});

  Map<String, dynamic> toJson() => {
        'fromDeg': fromDeg,
        'source': source.name,
      };

  factory SessionWind.fromJson(Map<String, dynamic> j) => SessionWind(
        fromDeg: (j['fromDeg'] as num).toDouble(),
        source: WindSource.fromName(j['source'] as String),
      );
}
