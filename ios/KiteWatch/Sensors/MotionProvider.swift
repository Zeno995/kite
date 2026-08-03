import CoreMotion
import KiteWatchCore

/// Wrapper sottile su CMMotionManager (deviceMotion 50Hz) + CMAltimeter
/// (relative altitude): nessuna logica oltre al calcolo di vertG e alla
/// mappatura in MotionSample (contratto Task 6).
///
/// vertG = proiezione di (userAcceleration + gravity) sull'asse gravità, in g:
/// dato che `gravity` ha per definizione modulo ≈1g, il prodotto scalare di un
/// vettore con la propria direzione normalizzata restituisce sempre +modulo,
/// quindi da fermo (userAcceleration ≈ 0) vertG ≈ +1.0 senza bisogno di
/// inversioni di segno ad hoc; in caduta libera userAcceleration ≈ -gravity e
/// vertG scende verso 0, in un impatto/stacco supera 1 — coerente con le
/// soglie di JumpDetector.
final class MotionProvider: NSObject, MotionProviding {
  var onSample: ((MotionSample) -> Void)?

  private let motionManager = CMMotionManager()
  private let altimeter = CMAltimeter()
  private var startDate: Date?
  private var lastAltM: Double = 0

  /// Ancoraggio fra l'orologio monotono di CoreMotion (`CMDeviceMotion.
  /// timestamp`, secondi dal boot — NON wall-clock, non soggetto a jitter di
  /// consegna del callback) e l'epoca di sessione Date-based usata da
  /// `LocationProvider` (tMs relativo a `startDate`, il `Date()` di `start()`).
  /// Impostati una sola volta, al primo campione dopo `start()`:
  /// `firstMotionTimestamp` è il `motion.timestamp` di quel campione,
  /// `firstSampleOffsetMs` è quanti ms sono trascorsi da `startDate` a quel
  /// momento (unica chiamata a `Date()` per tutta la sessione). I campioni
  /// successivi derivano tMs SOLO dal delta monotono di CoreMotion rispetto
  /// al primo campione, così i due clock (location/motion) restano coerenti
  /// senza richiamare `Date()` a 50Hz.
  private var firstMotionTimestamp: TimeInterval?
  private var firstSampleOffsetMs: Double = 0

  func start() {
    startDate = Date()
    firstMotionTimestamp = nil
    firstSampleOffsetMs = 0
    lastAltM = 0

    if CMAltimeter.isRelativeAltitudeAvailable() {
      altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, _ in
        guard let data else { return }
        self?.lastAltM = data.relativeAltitude.doubleValue
      }
    }

    guard motionManager.isDeviceMotionAvailable else { return }
    motionManager.deviceMotionUpdateInterval = 0.02 // 50Hz
    motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
      guard let self, let motion, let startDate = self.startDate else { return }

      if self.firstMotionTimestamp == nil {
        self.firstMotionTimestamp = motion.timestamp
        self.firstSampleOffsetMs = Date().timeIntervalSince(startDate) * 1000
      }
      let deltaMs = (motion.timestamp - self.firstMotionTimestamp!) * 1000
      let tMs = max(0, Int(self.firstSampleOffsetMs + deltaMs))

      let g = motion.gravity
      let a = motion.userAcceleration
      let gMag = (g.x * g.x + g.y * g.y + g.z * g.z).squareRoot()
      let vertG: Double
      if gMag > 0 {
        let ux = g.x / gMag, uy = g.y / gMag, uz = g.z / gMag
        let totalX = a.x + g.x, totalY = a.y + g.y, totalZ = a.z + g.z
        vertG = totalX * ux + totalY * uy + totalZ * uz
      } else {
        vertG = 1.0
      }

      self.onSample?(MotionSample(tMs: tMs, vertG: vertG, altM: self.lastAltM))
    }
  }

  func stop() {
    motionManager.stopDeviceMotionUpdates()
    altimeter.stopRelativeAltitudeUpdates()
  }
}
