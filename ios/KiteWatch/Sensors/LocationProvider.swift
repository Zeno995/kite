import CoreLocation
import KiteWatchCore

/// Wrapper sottile su CLLocationManager: nessuna logica oltre alla mappatura
/// CLLocation → LocationSample (contratto Task 6). tMs è relativo all'istante
/// in cui `start()` è stato chiamato (timestamp del fix, non wall-clock del
/// callback, per restare fedele all'orario reale della misura GPS).
final class LocationProvider: NSObject, LocationProviding, CLLocationManagerDelegate {
  var onSample: ((LocationSample) -> Void)?

  private let manager = CLLocationManager()
  private var startDate: Date?

  override init() {
    super.init()
    manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
    manager.delegate = self
  }

  /// Da chiamare (da `AppModel`) prima di avviare la sessione: mostra il
  /// prompt di sistema "when in use" il prima possibile invece di scoprirlo
  /// implicitamente al primo `start()` (requisito vincolante differito dal
  /// Task 6). No-op se già concessa/negata in precedenza.
  func requestAuthorization() {
    manager.requestWhenInUseAuthorization()
  }

  func start() {
    startDate = Date()
    manager.requestWhenInUseAuthorization()
    // Legale su watchOS solo con una sessione HKWorkoutSession attiva (già
    // avviata da WorkoutController prima di qui, cfr. AppModel.beginSession):
    // senza questo flag il GPS si ferma non appena il display si spegne
    // (polso abbassato) — bug critico "GPS dies on wrist-down".
    manager.allowsBackgroundLocationUpdates = true
    manager.startUpdatingLocation()
  }

  func stop() {
    manager.stopUpdatingLocation()
  }

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    guard let startDate, let loc = locations.last else { return }
    let tMs = max(0, Int(loc.timestamp.timeIntervalSince(startDate) * 1000))
    let speedMs = loc.speed < 0 ? 0 : loc.speed               // -1 = non disponibile (contratto)
    let accuracyM = loc.horizontalAccuracy < 0 ? nil : loc.horizontalAccuracy // <0 = non valido (contratto)
    onSample?(LocationSample(tMs: tMs, lat: loc.coordinate.latitude, lon: loc.coordinate.longitude,
                              speedMs: speedMs, accuracyM: accuracyM))
  }
}
