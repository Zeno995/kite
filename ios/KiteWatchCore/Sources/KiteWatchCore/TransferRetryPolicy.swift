import Foundation

/// Stato di consegna di un payload in outbox. Persistito accanto ai file di
/// sessione (`transfer-state.state`, estensione diversa da `.json` così non
/// viene mai scambiato per una sessione in coda).
public struct TransferState: Codable, Equatable {
  public var deliveredAt: Date?
  public var failures: Int
  public var lastAttemptAt: Date?

  public init(deliveredAt: Date? = nil, failures: Int = 0, lastAttemptAt: Date? = nil) {
    self.deliveredAt = deliveredAt
    self.failures = failures
    self.lastAttemptAt = lastAttemptAt
  }
}

/// Quando ha senso (ri)spedire un payload.
///
/// N161: `retryPending` scattava a ogni cambio di reachability e rispediva
/// per intero anche i payload già consegnati e in attesa del solo ack Dart —
/// e l'ack arriva solo quando l'utente apre l'app iPhone, quindi anche ore
/// dopo. Un payload consegnato si ritenta solo dopo `deliveredCooldownS`.
///
/// N160: un transfer fallito (telefono fuori range) si ritenta con backoff
/// esponenziale, non a raffica.
public enum TransferRetryPolicy {
  public static let deliveredCooldownS: TimeInterval = 900   // 15 min
  public static let firstBackoffS: TimeInterval = 30
  public static let maxBackoffS: TimeInterval = 300          // 5 min

  public static func backoffS(failures: Int) -> TimeInterval {
    min(maxBackoffS, firstBackoffS * pow(2, Double(max(0, failures))))
  }

  public static func shouldSend(_ state: TransferState?, now: Date) -> Bool {
    guard let state else { return true }
    if let deliveredAt = state.deliveredAt {
      return now.timeIntervalSince(deliveredAt) >= deliveredCooldownS
    }
    guard let lastAttemptAt = state.lastAttemptAt else { return true }
    return now.timeIntervalSince(lastAttemptAt) >= backoffS(failures: state.failures)
  }
}
