/// Esito della politica di scarto applicata a un payload appena chiuso da
/// `stop()` (N167/N231): distingue una sessione senza alcun dato reale
/// (niente da consegnare, mai un 0:00/0 km inventato) da una breve ma con
/// dati (proposta di scarto, decide l'utente) da una normale (si tiene).
public enum DiscardVerdict: Equatable {
  case keep
  case suggestDiscard(reason: String)
  case empty
}

public enum DiscardPolicy {
  /// Nessun campione (né GPS né salti da IMU) → `.empty`: non c'è nulla da
  /// registrare, l'enqueue verso l'iPhone viene saltato a monte. Salti senza
  /// traccia (permesso posizione negato a metà sessione) sono dati reali e
  /// non fanno scattare `.empty` — vedi `testJumpsWithoutTrackAreNotEmpty`.
  public static func verdict(for payload: WatchPayload) -> DiscardVerdict {
    if payload.track.isEmpty && payload.jumpsOnDevice.isEmpty { return .empty }
    if payload.summary.durationS < WatchThresholds.minSessionDurationS {
      return .suggestDiscard(reason: "Sessione di \(payload.summary.durationS) s")
    }
    return .keep
  }
}
