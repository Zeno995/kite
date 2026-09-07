import Foundation

/// Cadenza dei sensori. `full` = IMU 50 Hz + GPS BestForNavigation (rider in
/// acqua, salti da rilevare); `eco` = IMU 10 Hz + GPS Best (rider fermo a
/// riva: nessun salto possibile, ma la sessione resta aperta e tracciata).
public enum SamplingMode: Equatable { case full, eco }

/// N152: gate di velocità sul campionamento (spec §4.1/§12). Isteresi
/// asimmetrica deliberata — si scende in eco solo dopo `ecoAfterIdleMs`
/// continui sotto soglia, si risale a `full` al PRIMO fix in movimento: la
/// latenza di ritorno è al massimo un fix GPS (1 s), e un salto richiede
/// comunque secondi di planata prima dello stacco, quindi nessun salto può
/// cadere nella finestra a 10 Hz.
public struct SamplingPolicy {
  public private(set) var mode: SamplingMode = .full
  /// Istante del primo fix della serie continua sotto soglia. `nil` = l'ultimo
  /// fix era in movimento, quindi il conto ricomincia da capo.
  private var slowSinceTMs: Int?

  public init() {}

  /// Ritorna la nuova modalità SOLO quando cambia (niente riconfigurazioni
  /// ridondanti dei provider a ogni fix).
  public mutating func observe(speedMs: Double, tMs: Int) -> SamplingMode? {
    if speedMs >= WatchThresholds.idleSpeedMs {
      slowSinceTMs = nil
      guard mode != .full else { return nil }
      mode = .full
      return .full
    }
    let since = slowSinceTMs ?? tMs
    slowSinceTMs = since
    guard mode != .eco, tMs - since >= WatchThresholds.ecoAfterIdleMs else { return nil }
    mode = .eco
    return .eco
  }

  public mutating func reset() {
    mode = .full
    slowSinceTMs = nil
  }
}
