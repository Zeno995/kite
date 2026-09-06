import Foundation

/// Aggrega campioni IMU 50Hz in finestre da 1 secondo (schema ImuWindow).
/// vertG è l'accelerazione verticale totale in g (≈1.0 da fermo).
/// vertRmsG = deviazione standard nella finestra (vibrazione, non offset da 1g).
///
/// La quota viene riportata tre volte e le tre letture dicono cose diverse:
/// `baroAltM` è l'ultima del secondo (contratto storico, usato dal rilevatore
/// di touch-down in virata), `baroMinAltM`/`baroMaxAltM` sono gli estremi
/// misurati dentro il secondo — senza di essi la baseline pre-stacco di un
/// salto non è ricostruibile a valle (N219/N315).
public struct ImuAggregator {
  private var second: Int = -1
  private var peak = 0.0
  private var sum = 0.0
  private var sumSq = 0.0
  private var count = 0
  /// Ultima quota nota: NON si azzera fra finestre (il barometro consegna a
  /// ~1 Hz, un secondo può non avere letture proprie).
  private var lastAlt: Double?
  /// Estremi della finestra corrente: si azzerano a ogni finestra, e restano
  /// `nil` se in quel secondo non è arrivata nessuna lettura.
  private var minAlt: Double?
  private var maxAlt: Double?

  public init() {}

  public mutating func add(vertG: Double, altM: Double?, tMs: Int) -> ImuWindow? {
    let s = tMs / 1000
    var completed: ImuWindow?
    if s != second, count > 0 {
      completed = makeWindow()
      reset()
    }
    second = s
    peak = max(peak, abs(vertG))
    sum += vertG
    sumSq += vertG * vertG
    count += 1
    if let altM {
      lastAlt = altM
      minAlt = min(minAlt ?? altM, altM)
      maxAlt = max(maxAlt ?? altM, altM)
    }
    return completed
  }

  public mutating func flush() -> ImuWindow? {
    guard count > 0 else { return nil }
    let w = makeWindow()
    reset()
    return w
  }

  private func makeWindow() -> ImuWindow {
    let mean = sum / Double(count)
    let variance = max(0, sumSq / Double(count) - mean * mean)
    return ImuWindow(tMs: second * 1000, vertPeakG: peak,
                     vertRmsG: variance.squareRoot(), baroAltM: lastAlt,
                     baroMinAltM: minAlt, baroMaxAltM: maxAlt)
  }

  private mutating func reset() {
    peak = 0; sum = 0; sumSq = 0; count = 0
    minAlt = nil; maxAlt = nil   // lastAlt NON si azzera: è l'ultima quota nota
  }
}
