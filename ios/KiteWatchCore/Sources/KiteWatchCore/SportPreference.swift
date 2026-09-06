/// N172: l'ultimo sport usato va ricordato fra i lanci — un wingfoiler che
/// apre l'app di fretta e preme Start non deve registrare "kite" (metriche
/// foil non calcolate, classifica wing che non conta la sessione).
///
/// La persistenza vera vive in `@AppStorage(SportPreference.storageKey)` nella
/// view; qui c'è solo la mappatura stringa↔Sport, testabile senza UserDefaults.
///
/// Scelta deliberata: NON riceviamo lo sport preferito dall'iPhone via
/// `updateApplicationContext`. Il profilo iPhone ammette "both" (spec §3) e
/// non saprebbe decidere; l'ultimo sport realmente registrato al polso è il
/// default più accurato e non richiede né un canale WC in più né una
/// sincronizzazione da mantenere.
public enum SportPreference {
  public static let storageKey = "kite.lastSport"

  public static func decode(_ raw: String?) -> Sport {
    guard let raw, let sport = Sport(rawValue: raw) else { return .kite }
    return sport
  }

  public static func encode(_ sport: Sport) -> String { sport.rawValue }
}
