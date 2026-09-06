import CoreLocation
import KiteWatchCore

/// Wrapper sottile su CLLocationManager: nessuna logica oltre alla traduzione
/// CLLocation → GpsFix, che `LocationSampleMapper` filtra e mappa in
/// LocationSample (contratto Task 6). tMs è relativo all'istante in cui
/// `start()` è stato chiamato (timestamp del fix, non wall-clock del callback,
/// per restare fedele all'orario reale della misura GPS).
final class LocationProvider: NSObject, LocationProviding, CLLocationManagerDelegate {
  var onSample: ((LocationSample) -> Void)?

  private let manager = CLLocationManager()
  private var startDate: Date?
  private var lastSample: LocationSample?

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
    lastSample = nil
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
    guard let startDate else { return }
    let fixes = locations.map {
      GpsFix(timestamp: $0.timestamp, lat: $0.coordinate.latitude, lon: $0.coordinate.longitude,
             speedMs: $0.speed, horizontalAccuracyM: $0.horizontalAccuracy)
    }
    let samples = LocationSampleMapper.map(fixes: fixes, startDate: startDate,
                                           now: Date(), previous: lastSample)
    for s in samples {
      lastSample = s
      onSample?(s)
    }
  }
}
