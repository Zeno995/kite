import '../domain/session_wind.dart';
import '../domain/track_point.dart';
import 'geo.dart';
import 'maneuver_detector.dart';
import 'thresholds.dart';

/// Vento della sessione a partire dal forecast dello spot
/// ([forecastFromDeg], direzione **da cui** soffia) e dall'asse di
/// navigazione della traccia.
///
/// L'asse (statistica assiale, [estimateTravelAxisDeg]) è preciso ma
/// ambiguo a 180°: i candidati perpendicolari sono `asse+90` e `asse-90`.
/// Il forecast è grossolano (una cella oraria di modello) ma non ambiguo:
/// si sceglie il candidato più vicino al forecast. Quando i due candidati
/// sono quasi equidistanti (asse parallelo al vento, entro
/// [kWindAxisAmbiguousDeg]) l'asse non porta informazione utile e si
/// restituisce il forecast così com'è.
///
/// L'asse affina il forecast, non lo sostituisce: se il candidato scelto
/// dista dal forecast più di [kWindAxisMaxDeviationDeg] l'asse lo sta
/// contraddicendo, non affinando, e si torna al forecast puro (N222, fix
/// round 1).
///
/// Senza forecast restituisce `null`: nessun vento inventato (N222).
/// [travelAxisDeg] permette di riusare un asse già calcolato.
SessionWind? resolveSessionWind({
  required List<TrackPoint> track,
  required double? forecastFromDeg,
  double? travelAxisDeg,
}) {
  if (forecastFromDeg == null) return null;
  final double forecast = ((forecastFromDeg % 360) + 360) % 360;
  final bool hasMotion =
      track.any((TrackPoint p) => p.speedMs >= kMovingSpeedMs);
  if (track.length < 12 || !hasMotion) {
    // Nessun asse stimabile: estimateTravelAxisDeg restituirebbe 0, che è
    // indistinguibile da un asse nord-sud reale.
    return SessionWind(fromDeg: forecast, source: WindSource.forecast);
  }
  final double axis = travelAxisDeg ?? estimateTravelAxisDeg(track);
  final double a = (axis + 90) % 360;
  final double b = (axis + 270) % 360;
  final double da = angleDiffDeg(a, forecast);
  final double db = angleDiffDeg(b, forecast);
  if ((da - db).abs() <= kWindAxisAmbiguousDeg) {
    // Asse parallelo al vento: entrambi i candidati distano ~90°, nessuno
    // dei due è "il lato giusto". Caso limite del tetto qui sotto (con
    // `|da-db| ≤ 20` lo scarto minimo è ≥ 80°, quindi scatterebbe comunque):
    // resta esplicito perché nomina la situazione fisica, ed è la soglia
    // che il piano prescrive per riconoscerla.
    return SessionWind(fromDeg: forecast, source: WindSource.forecast);
  }
  final double chosen = da < db ? a : b;
  if (angleDiffDeg(chosen, forecast) > kWindAxisMaxDeviationDeg) {
    // L'asse non conferma il forecast da nessuno dei due lati: contraddice
    // l'unica misura reale del vento. Meglio un forecast grossolano che una
    // direzione ricavata da un asse che, evidentemente, non è
    // perpendicolare al vento (bordi asimmetrici, deriva, sessione corta).
    return SessionWind(fromDeg: forecast, source: WindSource.forecast);
  }
  return SessionWind(fromDeg: chosen, source: WindSource.forecastAxis);
}
