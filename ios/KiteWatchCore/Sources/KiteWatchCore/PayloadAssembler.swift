import Foundation

/// Ricostruisce un `WatchPayload` da una sequenza di `StoreEvent` (l'output
/// di `CrashSafeStore.recover`). Stessa aggregazione logica usata da
/// `SessionRecorder.stop()` per il flusso live (collezioni popolate negli
/// stessi punti in cui gli eventi vengono scritti sullo store, `durationS`
/// = massimo tMs osservato / 1000): condivisa qui per il percorso di
/// recovery post-crash (spec §4.1 "mai una sessione persa"), che ricostruisce
/// sessioni interrotte a partire dai soli eventi flushati su disco prima del
/// crash — in quel caso non arriva mai uno "stop" esplicito.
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

    for event in events {
      switch event {
      case .started(let d):
        draft = d
      case .track(let point):
        track.append(point)
        if point.tMs > lastTMs { lastTMs = point.tMs }
      case .imu(let window):
        imu.append(window)
        if window.tMs > lastTMs { lastTMs = window.tMs }
      case .jump(let jump):
        jumps.append(jump)
      }
    }

    guard let draft else { return nil }
    let summary = SessionSummary(id: draft.id, sport: draft.sport,
                                  startedAt: draft.startedAt, durationS: lastTMs / 1000)
    return WatchPayload(summary: summary, track: track, imu: imu, jumpsOnDevice: jumps)
  }
}
