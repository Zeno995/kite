import Foundation

/// Aggrega campioni IMU 50Hz in finestre da 1 secondo (schema ImuWindow v1).
/// vertG è l'accelerazione verticale totale in g (≈1.0 da fermo).
/// vertRmsG = deviazione standard nella finestra (vibrazione, non offset da 1g).
public struct ImuAggregator {
  private var second: Int = -1
  private var peak = 0.0
  private var sum = 0.0
  private var sumSq = 0.0
  private var count = 0
  private var lastAlt = 0.0

  public init() {}

  public mutating func add(vertG: Double, altM: Double, tMs: Int) -> ImuWindow? {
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
    lastAlt = altM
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
                     vertRmsG: variance.squareRoot(), baroAltM: lastAlt)
  }

  private mutating func reset() {
    peak = 0; sum = 0; sumSq = 0; count = 0
  }
}
