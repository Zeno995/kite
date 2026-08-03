/// Soglie on-device. Dove esiste l'equivalente, il valore è speculare a
/// lib/metrics/thresholds.dart — mantenerli allineati in fase di calibrazione.
public enum WatchThresholds {
  /// Picco g totale che candida uno stacco (Dart: analogo a kJumpTakeoffPeakG concettuale).
  public static let jumpTakeoffPeakG = 2.5
  /// Sotto questo g totale il rider è in caduta libera (unità g; range 0.3-0.8).
  public static let jumpFreefallMaxG = 0.6
  /// Entro quanto dallo spike deve comparire il freefall (ms; range 200-800).
  public static let jumpFreefallWindowMs = 500
  /// Airtime minimo valido (ms; speculare a kJumpMinAirtimeMs Dart).
  public static let jumpMinAirtimeMs = 300
  /// Airtime oltre cui il candidato è scartato come falso (ms; range 3000-8000).
  public static let jumpMaxAirtimeMs = 5000
  /// Picco g totale che chiude il salto come atterraggio (unità g; range 1.5-3).
  public static let jumpLandingMinPeakG = 2.0
}
