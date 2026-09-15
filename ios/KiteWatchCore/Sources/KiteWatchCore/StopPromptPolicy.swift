/// Conferma di stop aperta sulla watch. N168: lo Stop manuale è a due passi —
/// con le mani bagnate un tap solo ferma la sessione per sbaglio. N36: la
/// variante `idle` è la proposta dell'auto-stop, con il countdown residuo.
///
/// Vive nel package (e non nel target watch) perché la regola di transizione
/// fra i due prompt — `StopPromptPolicy` — è logica, non presentazione, e deve
/// essere coperta da `swift test`: il target watch non ne ha uno.
public enum StopPrompt: Equatable {
  case manual
  case idle(IdleReason, secondsLeft: Int)
}

/// Cosa fare quando l'`IdleDetector` emette mentre un prompt è già aperto.
public enum StopPromptDecision: Equatable {
  /// Apri (o sostituisci) il prompt: haptic + countdown.
  case open(StopPrompt)
  /// Non toccare nulla: un countdown sta già chiudendo la sessione.
  case ignore
}

public enum StopPromptPolicy {
  /// N36 vs N168 — la conferma manuale non deve inghiottire l'auto-stop.
  ///
  /// L'`IdleDetector` emette **una sola volta** per condizione e la ripulisce
  /// solo con un campione sopra `idleSpeedMs` o con un `reset()`. Se l'emissione
  /// venisse scartata perché c'è una conferma manuale aperta (il rider tocca
  /// Stop a riva, il dialog resta lì mentre lui si toglie il trapezio), la watch
  /// resterebbe ferma: nessun campione veloce arriverebbe mai a riarmare il
  /// detector e nessuno chiuderebbe il prompt — auto-stop muto e registrazione
  /// per ore, esattamente il difetto che N36 chiude. Quindi il prompt manuale
  /// viene **promosso** a proposta di auto-stop, countdown incluso.
  ///
  /// Un countdown già in corso invece assorbe l'emissione: sta già chiudendo la
  /// sessione, e un "continua" dell'utente riarma comunque il detector.
  public static func onIdle(current: StopPrompt?,
                           reason: IdleReason,
                           secondsLeft: Int) -> StopPromptDecision {
    switch current {
    case .idle:
      return .ignore
    case .manual, .none:
      return .open(.idle(reason, secondsLeft: secondsLeft))
    }
  }
}
