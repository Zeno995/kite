/// Sistema di unità dell'utente (`KitePreferences.units`). Le metriche sono
/// SEMPRE salvate in SI (m, m/s); la conversione avviene solo alla
/// formattazione, in un unico posto. Puro Dart: nessun import Flutter.
enum UnitSystem {
  metric,
  imperial;

  static UnitSystem fromPref(String value) => value == 'imperial' ? imperial : metric;
}

const double _kMsToKt = 1.9438444924;
const double _kMsToMph = 2.2369362921;
const double _kMToFt = 3.280839895;
const double _kMToMi = 0.000621371192;

class UnitFormat {
  const UnitFormat(this.system);

  final UnitSystem system;

  bool get _imperial => system == UnitSystem.imperial;

  String get heightUnit => _imperial ? 'FT' : 'M';
  String get speedUnit => _imperial ? 'MPH' : 'KT';
  String get distanceUnit => _imperial ? 'MI' : 'KM';

  /// Altezza salto/quota: 2 decimali (stessa precisione di `heightM`).
  String height(double meters, {int decimals = 2}) =>
      (_imperial ? meters * _kMToFt : meters).toStringAsFixed(decimals);

  /// Velocità da m/s: nodi (metric) o mph (imperial), 1 decimale.
  String speedMs(double ms, {int decimals = 1}) =>
      (_imperial ? ms * _kMsToMph : ms * _kMsToKt).toStringAsFixed(decimals);

  /// Distanza da metri: km o miglia, 1 decimale.
  String distanceM(double meters, {int decimals = 1}) =>
      (_imperial ? meters * _kMToMi : meters / 1000).toStringAsFixed(decimals);
}
