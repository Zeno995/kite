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
  ///
  /// `throws`, e non "lista vuota in caso di dubbio": questa enumerazione è
  /// l'UNICO percorso che porta le sessioni del watch all'utente. Un `try?`
  /// qui trasformava un errore reale del filesystem (permessi, volume
  /// protetto da Data Protection mentre il dispositivo è bloccato, I/O) in un
  /// drain che non consegna nulla, in silenzio e senza una riga di log.
  /// L'inbox ancora inesistente NON è un errore: vale lista vuota.
  func pending() throws -> [URL] {
    try Self.jsonFiles(in: directory, includingPropertiesForKeys: [.creationDateKey])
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
  ///
  /// L'errore della propria enumerazione risale al chiamante come tutti gli
  /// altri: il metodo è già `throws`, ingoiarlo con un `try?` avrebbe reso
  /// indistinguibile "quarantena vuota" da "quarantena illeggibile".
  func requeueQuarantined() throws -> [URL] {
    let files = try Self.jsonFiles(in: quarantineDirectory, includingPropertiesForKeys: nil)
    var moved: [URL] = []
    for url in files {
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

  /// Elenca i soli `.json` della directory. "Directory assente"
  /// (`NSFileReadNoSuchFileError`) è lo stato normale prima del primo payload
  /// e vale lista vuota; ogni altro errore è reale e risale al chiamante, che
  /// lo logga con il contesto che serve.
  private static func jsonFiles(
    in directory: URL,
    includingPropertiesForKeys keys: [URLResourceKey]?
  ) throws -> [URL] {
    do {
      return try FileManager.default.contentsOfDirectory(
        at: directory,
        includingPropertiesForKeys: keys,
        options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants])
        .filter { $0.pathExtension == "json" }
    } catch let error as NSError
      where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {
      return []
    }
  }

  private static func creationDate(_ url: URL) -> Date? {
    (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate
  }
}
