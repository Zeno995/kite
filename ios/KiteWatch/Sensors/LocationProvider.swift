import CoreLocation
import KiteWatchCore
import os.log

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
  private var mode: SamplingMode = .full
  private var authContinuation: CheckedContinuation<PermissionState, Never>?
  private let locationLog = Logger(subsystem: "com.enzocorsiero.kite.watch", category: "LocationProvider")

  override init() {
    super.init()
    manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
    manager.delegate = self
  }

  var authorizationState: PermissionState { Self.map(manager.authorizationStatus) }

  /// Mostra il prompt "when in use" e attende la risposta (N156: prima era
  /// fire-and-forget e la sessione partiva con il prompt ancora aperto).
  func requestAuthorization() async -> PermissionState {
    let current = authorizationState
    guard current == .notDetermined else { return current }
    return await withCheckedContinuation { cont in
      authContinuation = cont
      manager.requestWhenInUseAuthorization()
    }
  }

  func start() {
    startDate = Date()
    lastSample = nil
    // N152: una sessione precedente può aver lasciato il profilo in eco.
    mode = .full
    manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
    manager.distanceFilter = kCLDistanceFilterNone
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

  /// N152: da fermo BestForNavigation non serve (è il profilo GPS più
  /// costoso) e un `distanceFilter` di 10 m evita di svegliare il chip a ogni
  /// oscillazione del fix a riva.
  func setSamplingMode(_ mode: SamplingMode) {
    guard mode != self.mode else { return }
    self.mode = mode
    manager.desiredAccuracy = mode == .full ? kCLLocationAccuracyBestForNavigation
                                            : kCLLocationAccuracyBest
    manager.distanceFilter = mode == .full ? kCLDistanceFilterNone : 10
    locationLog.info("profilo GPS → \(mode == .full ? "BestForNavigation" : "Best/10m", privacy: .public)")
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

  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    let state = Self.map(manager.authorizationStatus)
    guard state != .notDetermined, let cont = authContinuation else { return }
    authContinuation = nil
    cont.resume(returning: state)
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    locationLog.error("CLLocationManager error: \(error.localizedDescription, privacy: .public)")
  }

  private static func map(_ s: CLAuthorizationStatus) -> PermissionState {
    switch s {
    case .notDetermined: return .notDetermined
    case .denied, .restricted: return .denied
    case .authorizedAlways, .authorizedWhenInUse: return .authorized
    @unknown default: return .denied
    }
  }
}
