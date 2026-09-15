import CoreMotion
import KiteWatchCore
import os.log

private let motionLog = Logger(subsystem: "com.enzocorsiero.kite.watch", category: "MotionProvider")

/// Wrapper sottile su CMMotionManager (deviceMotion) + CMAltimeter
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
  /// `nil` finché il barometro non consegna una lettura valida: mai 0 di
  /// default (N317 — con 0 ogni salto risultava alto 0.00 m).
  private var lastAltM: Double?
  private var mode: SamplingMode = .full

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

  /// Cadenza deviceMotion per modalità (N152): 50 Hz servono a rilevare
  /// stacco/atterraggio, 10 Hz bastano a tenere viva la sessione da fermo.
  private static func interval(for mode: SamplingMode) -> TimeInterval {
    mode == .full ? 0.02 : 0.1
  }

  func start() {
    startDate = Date()
    firstMotionTimestamp = nil
    firstSampleOffsetMs = 0
    lastAltM = nil

    startAltimeter()

    guard motionManager.isDeviceMotionAvailable else {
      motionLog.error("deviceMotion non disponibile: nessun salto sarà rilevato")
      return
    }
    motionManager.deviceMotionUpdateInterval = Self.interval(for: mode)
    motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, error in
      guard let self else { return }
      if let error {
        motionLog.error("deviceMotion error: \(error.localizedDescription, privacy: .public)")
        return
      }
      guard let motion, let startDate = self.startDate else { return }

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

  /// N317: l'altimetro richiede "Movimento e fitness". Prima si scartava
  /// l'errore (`guard let data else { return }`) e `lastAltM` restava 0,
  /// quindi ogni salto finiva a 0.00 m in PB e classifiche.
  private func startAltimeter() {
    guard CMAltimeter.isRelativeAltitudeAvailable() else {
      motionLog.error("altimetro assente su questo hardware: altezze non misurabili")
      return
    }
    let status = CMAltimeter.authorizationStatus()
    guard status != .denied, status != .restricted else {
      motionLog.error("altimetro non autorizzato (status \(status.rawValue, privacy: .public)): altezze non misurabili")
      return
    }
    altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, error in
      if let error {
        motionLog.error("altimetro in errore: \(error.localizedDescription, privacy: .public)")
        self?.lastAltM = nil
        return
      }
      guard let data else { return }
      self?.lastAltM = data.relativeAltitude.doubleValue
    }
  }

  /// N152. L'altimetro NON si ferma in eco: `stopRelativeAltitudeUpdates`
  /// azzererebbe la baseline relativa (i delta di quota dei due tratti
  /// diventerebbero incomparabili) a fronte di un consumo trascurabile
  /// rispetto a IMU e GPS.
  func setSamplingMode(_ mode: SamplingMode) {
    guard mode != self.mode else { return }
    self.mode = mode
    guard motionManager.isDeviceMotionActive else { return }
    motionManager.deviceMotionUpdateInterval = Self.interval(for: mode)
    motionLog.info("cadenza IMU → \(mode == .full ? "50Hz" : "10Hz", privacy: .public)")
  }

  func stop() {
    motionManager.stopDeviceMotionUpdates()
    altimeter.stopRelativeAltitudeUpdates()
    mode = .full
  }
}
