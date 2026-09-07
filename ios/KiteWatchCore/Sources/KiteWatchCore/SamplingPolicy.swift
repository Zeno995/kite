import Foundation

/// Cadenza dei sensori. `full` = IMU 50 Hz + GPS BestForNavigation (rider in
/// acqua, salti da rilevare); `eco` = IMU 10 Hz + GPS Best (rider fermo a
/// riva: nessun salto possibile, ma la sessione resta aperta e tracciata).
public enum SamplingMode: Equatable { case full, eco }

/// Profilo del GPS per modalità di campionamento.
///
/// Vive qui e non dentro `LocationProvider` perché la **cadenza di consegna**
/// dei fix non è un dettaglio del wrapper CoreLocation: da quei fix dipendono
/// `GpsQuality` (che dichiara `.lost` dopo `gpsLostAfterMs` senza fix) e
/// `IdleDetector` (che misura il fermo su `observe(sample:)` e il silenzio su
/// `tick`). Diradare la consegna in eco — la prima stesura metteva un
/// `distanceFilter` di 10 m — significa che un rider fermo a riva, con il GPS
/// perfettamente agganciato, vede l'icona GPS diventare "perso" ~30 s dopo
/// l'ingresso in eco e riceve l'auto-stop con il motivo sbagliato (`.noGps` a
/// 10 min invece di `.stationary` a 5): due stati falsi mostrati in UI e
/// causati dall'app stessa (fix round 1, rilievo 3).
///
/// Il risparmio di `eco` resta quello vero e senza effetti collaterali sulla
/// verità mostrata: accuratezza richiesta più bassa qui e IMU da 50 a 10 Hz
/// in `MotionProvider`.
public struct GpsProfile: Equatable {
  /// `true` ⇒ `kCLLocationAccuracyBestForNavigation` (il profilo più costoso).
  public let bestForNavigation: Bool
  /// Spostamento minimo (m) per la consegna di un fix; `0` = nessun filtro,
  /// i fix continuano ad arrivare anche da fermo. **Invariante**: nessuna
  /// modalità può alzarlo sopra 0 finché `GpsQuality` e `IdleDetector`
  /// leggono la salute della sessione dall'arrivo dei fix.
  public let distanceFilterM: Double

  public init(bestForNavigation: Bool, distanceFilterM: Double) {
    self.bestForNavigation = bestForNavigation
    self.distanceFilterM = distanceFilterM
  }

  public static func of(_ mode: SamplingMode) -> GpsProfile {
    switch mode {
    case .full: return GpsProfile(bestForNavigation: true, distanceFilterM: 0)
    case .eco: return GpsProfile(bestForNavigation: false, distanceFilterM: 0)
    }
  }
}

/// N152: gate di velocità sul campionamento (spec §4.1/§12). Isteresi
/// asimmetrica deliberata — si scende in eco solo dopo `ecoAfterIdleMs`
/// continui sotto soglia, si risale a `full` al PRIMO fix in movimento: la
/// latenza di ritorno è al massimo un fix GPS (1 s), e un salto richiede
/// comunque secondi di planata prima dello stacco, quindi nessun salto può
/// cadere nella finestra a 10 Hz.
public struct SamplingPolicy {
  public private(set) var mode: SamplingMode = .full
  /// Istante del primo fix della serie continua sotto soglia. `nil` = l'ultimo
  /// fix era in movimento, quindi il conto ricomincia da capo.
  private var slowSinceTMs: Int?

  public init() {}

  /// Ritorna la nuova modalità SOLO quando cambia (niente riconfigurazioni
  /// ridondanti dei provider a ogni fix).
  public mutating func observe(speedMs: Double, tMs: Int) -> SamplingMode? {
    if speedMs >= WatchThresholds.idleSpeedMs {
      slowSinceTMs = nil
      guard mode != .full else { return nil }
      mode = .full
      return .full
    }
    let since = slowSinceTMs ?? tMs
    slowSinceTMs = since
    guard mode != .eco, tMs - since >= WatchThresholds.ecoAfterIdleMs else { return nil }
    mode = .eco
    return .eco
  }

  public mutating func reset() {
    mode = .full
    slowSinceTMs = nil
  }
}
