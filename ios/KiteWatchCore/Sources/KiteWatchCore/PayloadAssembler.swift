import Foundation

/// Ricostruisce un `WatchPayload` da una sequenza di `StoreEvent` (l'output
/// di `CrashSafeStore.recover`). Stessa forma di aggregazione usata da
/// `SessionRecorder.stop()` per il flusso live (collezioni popolate dagli
/// stessi eventi che vengono scritti sullo store): condivisa qui per il
/// percorso di recovery post-crash (spec §4.1 "mai una sessione persa"), che
/// ricostruisce sessioni interrotte a partire dai soli eventi flushati su
/// disco prima del crash — in quel caso non arriva mai uno "stop" esplicito.
///
/// `durationS` qui è il massimo tMs *persistito* / 1000, non identico al
/// `durationS` che avrebbe calcolato il recorder live sugli stessi campioni
/// grezzi: un `ImuWindow.tMs` è sempre l'inizio (floor al secondo) della
/// finestra chiusa, non l'istante del campione che l'ha chiusa, quindi in
/// assenza di un `.track` successivo questa ricostruzione può sottostimare
/// `durationS` fino a ~1s. Divergenza nota e accettata per il caso d'uso
/// (recovery di una sessione già interrotta da crash — vedi commento in
/// `SessionRecorder.stop()` per il dettaglio completo).
///
/// `nil` solo se manca l'evento `.started` (nessun summary da cui costruire
/// id/sport/startedAt). Una sessione con `.started` ma zero campioni produce
/// comunque un payload valido (collezioni vuote, `durationS` 0): la
/// decisione se valga la pena metterla in outbox spetta al chiamante (vedi
/// recovery in `AppModel`, che richiede almeno un campione prima di
/// recuperare/svuotare il file).
public enum PayloadAssembler {
  public static func assemble(events: [StoreEvent]) -> WatchPayload? {
    var draft: SessionSummaryDraft?
    var track: [TrackPoint] = []
    var imu: [ImuWindow] = []
    var jumps: [Jump] = []
    // Stesso criterio di `SessionRecorder.lastTMs`: il massimo tMs osservato
    // sugli stream con un campo tMs esplicito (track/imu). I salti non
    // aggiornano questo massimo autonomamente nemmeno nel recorder live — il
    // campione motion che li genera lo fa già tramite lo stesso `handle`.
    var lastTMs = 0

    // Dedup per timestamp: un flush parziale ritentato, o una `resume` che
    // ri-legge eventi già persistiti, possono presentare lo stesso campione due
    // volte. tMs (track/imu) e tTakeoffMs (jump) sono univoci per stream nella
    // stessa sessione, quindi bastano a riconoscere il duplicato.
    var seenTrack = Set<Int>(), seenImu = Set<Int>(), seenJump = Set<Int>()
    for event in events {
      switch event {
      case .started(let d):
        draft = d
      case .track(let point):
        guard seenTrack.insert(point.tMs).inserted else { continue }
        track.append(point)
        if point.tMs > lastTMs { lastTMs = point.tMs }
      case .imu(let window):
        guard seenImu.insert(window.tMs).inserted else { continue }
        imu.append(window)
        if window.tMs > lastTMs { lastTMs = window.tMs }
      case .jump(let jump):
        guard seenJump.insert(jump.tTakeoffMs).inserted else { continue }
        jumps.append(jump)
      }
    }

    guard let draft else { return nil }
    // N317 — percorso di recovery: il flag `sawBaro` del recorder live non è
    // persistito, quindi si deduce dagli eventi. Una sola quota diversa da
    // nil in una finestra imu (o in un track point) dimostra che il
    // barometro stava misurando. Se non ce n'è nessuna, tutte le altezze
    // ricostruite varrebbero comunque 0: dichiararlo è l'unica lettura onesta.
    let baroSeen = imu.contains { $0.baroAltM != nil } || track.contains { $0.baroAltM != nil }
    let summary = SessionSummary(id: draft.id, sport: draft.sport,
                                  startedAt: draft.startedAt, durationS: lastTMs / 1000,
                                  baroAvailable: baroSeen, deviceModel: draft.deviceModel)
    return WatchPayload(summary: summary, track: track, imu: imu, jumpsOnDevice: jumps)
  }
}
