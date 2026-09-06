/// Stato permesso, indipendente da CoreLocation/HealthKit (mappato dai wrapper).
public enum PermissionState: Equatable { case notDetermined, denied, authorized }

public enum StartBlocker: Equatable {
  case locationDenied, healthDenied, locationPending

  public var message: String {
    switch self {
    case .locationDenied: return "Posizione disattivata: abilitala in Impostazioni › Privacy › Posizione › Kite"
    case .healthDenied: return "Salute non autorizzata: abilita Kite in Impostazioni › Salute"
    case .locationPending: return "In attesa del permesso Posizione…"
    }
  }
}

/// N156/N307: una sessione parte SOLO con posizione e HealthKit concessi.
public enum StartGate {
  public static func check(location: PermissionState, health: PermissionState) -> StartBlocker? {
    switch location {
    case .denied: return .locationDenied
    case .notDetermined: return .locationPending
    case .authorized: break
    }
    return health == .denied ? .healthDenied : nil
  }
}
