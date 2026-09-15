/// Perché la sessione sembra finita e dimenticata.
public enum IdleReason: Equatable { case stationary, noGps }

/// N36: rileva "sessione finita e dimenticata" — il rider è a riva da minuti,
/// o la watch è in tasca e non arriva più un fix. Emette una sola volta per
/// condizione (chi la consuma apre un prompt, non uno ogni secondo);
/// `reset()` — l'utente ha risposto "continua" — la riarma.
///
/// Puro e deterministico: nessun clock interno, i tempi arrivano dai campioni
/// (`observe`) e da un clock esterno (`tick`), entrambi sulla stessa timeline.
public struct IdleDetector {
  private var stationarySinceTMs: Int?
  private var lastFixTMs: Int?
  private var stationaryFired = false
  private var noGpsFired = false

  public init() {}

  public mutating func observe(sample: LocationSample) -> IdleReason? {
    lastFixTMs = sample.tMs
    noGpsFired = false
    if sample.speedMs >= WatchThresholds.idleSpeedMs {
      stationarySinceTMs = nil
      stationaryFired = false
      return nil
    }
    let since = stationarySinceTMs ?? sample.tMs
    stationarySinceTMs = since
    if !stationaryFired, sample.tMs - since >= WatchThresholds.idleAfterMs {
      stationaryFired = true
      return .stationary
    }
    return nil
  }

  /// Condizione "nessun fix": per definizione non può arrivare dai campioni,
  /// serve un clock esterno (`SessionRecorder.tick(nowTMs:)`).
  public mutating func tick(nowTMs: Int) -> IdleReason? {
    guard let last = lastFixTMs else {
      // Nessun riferimento da cui misurare il silenzio: questo tick lo fonda.
      // Vale prima del primo fix (una sessione che il GPS non aggancia mai
      // arriva comunque alla proposta di stop) e dopo un `reset()`: senza
      // questa rifondazione il "continua" dell'utente ri-annuncerebbe lo
      // stesso silenzio al tick successivo, un prompt al secondo.
      lastFixTMs = nowTMs
      return nil
    }
    guard !noGpsFired,
          nowTMs - last >= WatchThresholds.gpsSilenceAfterMs else { return nil }
    noGpsFired = true
    return .noGps
  }

  public mutating func reset() {
    stationarySinceTMs = nil
    stationaryFired = false
    noGpsFired = false
    lastFixTMs = nil
  }
}
