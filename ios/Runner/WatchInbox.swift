import Foundation

// Nessun logger qui: ogni operazione che può fallire `throw`, e chi la
// chiama (`AppDelegate`) logga con il contesto che serve.

/// Inbox app-owned dei payload arrivati dal watch: Foundation puro, nessun
/// WatchConnectivity e nessun Flutter, così `AppDelegate` resta solo colla e
/// questa logica è esercitabile in `RunnerTests` con una directory
/// temporanea (N4).
struct WatchInbox {
  /// Codici `FlutterError` che descrivono un payload che NON diventerà
  /// ingeribile riprovando lo stesso file con lo stesso binario (A32):
  /// ritentarlo a ogni drain è solo lavoro sprecato, e il file non uscirebbe
  /// mai dall'inbox.
  static let permanentFailureCodes: Set<String> = ["unsupported_schema", "malformed_payload"]

  let directory: URL

  var quarantineDirectory: URL {
    directory.appendingPathComponent("quarantine", isDirectory: true)
  }

  init(directory: URL) { self.directory = directory }

  @discardableResult
  func spool(_ data: Data, sessionId: String) throws -> URL {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let url = directory.appendingPathComponent("\(sessionId).json")
    try data.write(to: url, options: .atomic)
    return url
  }

  /// Solo la root, mai `quarantine/` (che è una sottodirectory: per questo
  /// `skipsSubdirectoryDescendants`). Ordine FIFO per data di creazione, così
  /// due sessioni della stessa giornata raggiungono Dart nell'ordine in cui
  /// sono state registrate.
  func pending() -> [URL] {
    let files = (try? FileManager.default.contentsOfDirectory(
      at: directory,
      includingPropertiesForKeys: [.creationDateKey],
      options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants])) ?? []
    return files
      .filter { $0.pathExtension == "json" }
      .sorted { (Self.creationDate($0) ?? .distantPast) < (Self.creationDate($1) ?? .distantPast) }
  }

  func remove(_ url: URL) throws {
    try FileManager.default.removeItem(at: url)
  }

  /// Sposta in `quarantine/`: il payload non viene mai cancellato (potrebbe
  /// tornare ingeribile con un aggiornamento dell'app, vedi
  /// `requeueQuarantined`), ma esce dal giro di consegna.
  @discardableResult
  func quarantine(_ url: URL) throws -> URL {
    try FileManager.default.createDirectory(at: quarantineDirectory, withIntermediateDirectories: true)
    let dest = quarantineDirectory.appendingPathComponent(url.lastPathComponent)
    if FileManager.default.fileExists(atPath: dest.path) {
      try FileManager.default.removeItem(at: dest)
    }
    try FileManager.default.moveItem(at: url, to: dest)
    return dest
  }

  /// Rimette in coda tutto ciò che è in quarantena. Il chiamante
  /// (`AppDelegate`) la invoca una sola volta per build dell'app: il caso
  /// tipico di `unsupported_schema` è "watchOS ha aggiornato la watch app
  /// prima dell'iPhone", e si risolve esattamente con l'aggiornamento
  /// dell'iPhone.
  func requeueQuarantined() throws -> [URL] {
    let files = (try? FileManager.default.contentsOfDirectory(
      at: quarantineDirectory, includingPropertiesForKeys: nil)) ?? []
    var moved: [URL] = []
    for url in files where url.pathExtension == "json" {
      let dest = directory.appendingPathComponent(url.lastPathComponent)
      if FileManager.default.fileExists(atPath: dest.path) {
        // Il watch ha già ritrasmesso lo stesso payload: la copia fresca
        // vince, quella in quarantena si butta.
        try FileManager.default.removeItem(at: url)
        continue
      }
      try FileManager.default.moveItem(at: url, to: dest)
      moved.append(dest)
    }
    return moved
  }

  static func sessionId(of url: URL) -> String {
    url.deletingPathExtension().lastPathComponent
  }

  /// Merge cumulativo degli ack in attesa (A87). Dedup preservando l'ordine
  /// (il più recente in coda) e cap FIFO a `limit`: i più vecchi che cadono
  /// sono ack che il watch non ha mai visto e per cui si è già auto-riparato
  /// ritrasmettendo il payload, mentre una lista illimitata verrebbe
  /// rispedita per intero a ogni `updateApplicationContext`.
  static func mergeAck(existing: [String], adding sessionId: String, limit: Int = 50) -> [String] {
    var out = existing.filter { $0 != sessionId }
    out.append(sessionId)
    if out.count > limit { out.removeFirst(out.count - limit) }
    return out
  }

  private static func creationDate(_ url: URL) -> Date? {
    (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate
  }
}
