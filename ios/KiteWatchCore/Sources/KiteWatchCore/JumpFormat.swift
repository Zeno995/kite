import Foundation

/// Come si scrive un salto al polso (N317). Una sola regola, condivisa da
/// InSessionView (salto appena rilevato) e SummaryView (salto massimo di fine
/// sessione): le due schermate mostravano lo stesso dato con due regole
/// diverse e la seconda scriveva «≈ H 0.0m» quando il barometro non aveva mai
/// misurato nulla (review finale, finding 6).
///
/// Senza barometro — CMAltimeter non disponibile o «Movimento e fitness»
/// negato — `JumpDetector` mette `heightM = 0` e il summary marca
/// `baroAvailable = false`: quello 0 non è un'altezza bassa, è un'altezza non
/// misurata, e va mostrata come "—". L'airtime viene dall'IMU e resta valido
/// in entrambi i casi.
///
/// La tilde davanti all'altezza dice che è la stima on-device (solo baro), non
/// il valore raffinato che l'iPhone mostrerà dopo l'ack: senza altezza non ha
/// nulla da qualificare e sparisce con lei.
public enum JumpFormat {
  /// "≈ H 2.4m · 0.8s", oppure "H — · 0.8s" senza barometro.
  public static func text(heightM: Double, airtimeMs: Int, baroAvailable: Bool) -> String {
    let airtimeS = Double(airtimeMs) / 1000
    guard baroAvailable else { return String(format: "H — · %.1fs", airtimeS) }
    return String(format: "≈ H %.1fm · %.1fs", heightM, airtimeS)
  }

  /// Salto "massimo" del riassunto di fine sessione; "—" se non ce ne sono.
  ///
  /// Con il barometro il massimo è quello più alto. Senza, le altezze sono
  /// tutte 0 e «il più alto» sarebbe un salto qualsiasi: ordina l'airtime,
  /// l'unica dimensione davvero misurata in quella sessione.
  public static func maxJumpText(jumps: [Jump], baroAvailable: Bool) -> String {
    let best = baroAvailable
      ? jumps.max(by: { $0.heightM < $1.heightM })
      : jumps.max(by: { $0.airtimeMs < $1.airtimeMs })
    guard let best else { return "—" }
    return text(heightM: best.heightM, airtimeMs: best.airtimeMs, baroAvailable: baroAvailable)
  }
}
