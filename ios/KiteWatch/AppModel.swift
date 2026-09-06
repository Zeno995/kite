import Foundation
import HealthKit
import Observation
import os.log
import WatchKit
import KiteWatchCore

private let watchLog = Logger(subsystem: "com.enzocorsiero.kite.watch", category: "AppModel")

/// Errori mostrabili all'utente sulla watch (A6/N55): stringa già localizzata
/// dal sistema, la view decide come presentarla.
public enum WatchError: Equatable {
  case workoutFailed(String)
  case startFailed(String)
}

/// Stato UI dell'app watch (contratto Task 7).
public enum SessionState: Equatable {
  case idle
  case recording
  case summary(WatchPayload)
}

/// Orchestratore UI: costruisce `SessionRecorder` con i provider reali
/// (`LocationProvider`/`MotionProvider`/`WorkoutController`, target
/// `ios/KiteWatch/Sensors`) e guida le tre viste (`StartView`/
/// `InSessionView`/`SummaryView`) tramite `state`.
///
/// Trasferimento verso l'iPhone (`TransferManager`, WatchConnectivity, target
/// `ios/KiteWatch/Transfer`) e recovery post-crash: Task 8.
@Observable
public final class AppModel {
  public private(set) var state: SessionState = .idle

  /// Ultimo tick live dal recorder (`onTick`): valori SI grezzi (m/s, metri,
  /// secondi). La conversione a nodi/km/mm:ss è responsabilità delle view
  /// (concern di presentazione, non di stato applicativo).
  public private(set) var speedMs: Double = 0
  public private(set) var distanceM: Double = 0
  public private(set) var elapsedS: Int = 0
  public private(set) var lastJump: Jump?

  /// Ultimo errore da mostrare (A6): la sessione HealthKit è morta o non è
  /// mai partita. `notice` è invece informativo (recovery riuscita).
  public private(set) var lastError: WatchError?
  public private(set) var notice: String?

  private let locationProvider = LocationProvider()
  private let motionProvider = MotionProvider()
  private let workoutController = WorkoutController()
  private var recorder: SessionRecorder?
  private let transferManager: TransferManager
  /// Store crash-safe della sessione in corso, tenuto qui (non solo dentro
  /// `recorder`) perché `stop()` deve poterlo `clear()`-are dopo un
  /// `outbox.enqueue` riuscito — vedi invariante documentata su
  /// `beginSession`/`recoverCrashedSessions`.
  private var currentStore: CrashSafeStore?

  /// Guardia sincrona anti doppio-tap: `state` passa a `.recording` solo
  /// *dopo* l'`await` dell'autorizzazione HealthKit dentro `start`, quindi
  /// un secondo tap rapido su "Start" vedrebbe ancora `state == .idle` e
  /// supererebbe la guard su `state`. Questo flag si alza sincronamente,
  /// prima del `Task`, e si abbassa non appena la sessione raggiunge
  /// `.recording` (o torna a `.idle` per un fallimento di avvio).
  private var isStarting = false

  /// Recovery post-crash (spec §4.1 "mai una sessione persa") gira qui,
  /// *prima* che qualunque sessione possa partire: alla creazione di
  /// `AppModel` scansiona `Documents` per file `session-*.jsonl` residui
  /// (il file della sessione corrente non esiste ancora a questo punto, cfr.
  /// nota Task 7 — store per-sessione creato solo in `beginSession`), quindi
  /// non c'è rischio di spazzare via una sessione in corso.
  public init() {
    transferManager = TransferManager(outboxDirectory: Self.outboxDirectoryURL())

    // Sweep spostata su un task di background (`Task.detached`, priority
    // `.utility`) invece di girare sincrona qui in `init`: su una JSONL
    // multi-MB residua da un crash può richiedere abbastanza tempo da far
    // scattare il watchdog di avvio di watchOS (l'app viene killata se il
    // main thread resta bloccato troppo a lungo al lancio). `recoverCrashedSessions`
    // è uno static func che tocca solo `outbox` (thread-safe di suo: coda
    // seriale interna, cfr. `TransferOutbox`) e il filesystem — nessuno
    // stato di `AppModel` è coinvolto, quindi nessun problema di
    // main-actor-safety nello spostarla fuori dal main thread. Nessuna race
    // con una sessione avviata nel frattempo: il file di store per-sessione
    // usa un nome `session-<UUID>.jsonl` (vedi `newStoreFileURL`), quindi una
    // nuova sessione scrive sempre su un file diverso da quelli che questa
    // sweep sta ancora esaminando.
    let outbox = transferManager.outbox!
    Task.detached(priority: .utility) {
      Self.recoverCrashedSessions(outbox: outbox)
    }

    // N151: se il sistema ha ancora una HKWorkoutSession attiva, l'app è
    // ripartita da un crash a sessione aperta. Chiesto in coda alla sweep
    // (l'ordine fra le due è ripreso in E3.4).
    resumeAfterCrash()
  }

  /// Cancella errore e avviso mostrati (tap dell'utente sul banner).
  public func clearError() { lastError = nil; notice = nil }

  /// Avvia una sessione: richiede prima le autorizzazioni runtime necessarie
  /// (HealthKit workout + CoreLocation "when in use" — requisito vincolante
  /// differito dal Task 6), poi costruisce e avvia il `SessionRecorder`.
  ///
  /// Le richieste di autorizzazione sono no-op se già concesse/negate in
  /// precedenza (comportamento standard di sistema), quindi vengono ripetute
  /// a ogni `start` invece di tenere un flag "già richiesto": più semplice e
  /// innocuo.
  public func start(sport: Sport) {
    guard state == .idle, !isStarting else { return }
    isStarting = true
    Task { @MainActor in
      self.locationProvider.requestAuthorization()
      // Best-effort: se l'autorizzazione HealthKit fallisce o viene negata,
      // proviamo comunque ad avviare — `workout.begin(sport:)` propagherà
      // l'errore HealthKit standard, gestito sotto in `beginSession`.
      try? await self.workoutController.requestAuthorization()
      self.beginSession(sport: sport)
    }
  }

  private func beginSession(sport: Sport) {
    speedMs = 0
    distanceM = 0
    elapsedS = 0
    lastJump = nil
    lastError = nil
    notice = nil

    // File per-sessione (UUID indipendente dall'id generato internamente da
    // `recorder.start`, non serve che combacino): niente path fisso, così
    // niente `clear()` distruttivo di una sessione precedente ancora non
    // consegnata. Invariante: un file `session-*.jsonl` su disco significa
    // "sessione non ancora consegnata all'outbox" — sopravvive a un crash
    // (rete di sicurezza, raccolto da `recoverCrashedSessions` al prossimo
    // avvio) e viene ripulito esplicitamente da `stop()` solo DOPO che
    // `outbox.enqueue` ha scritto la copia durevole in outbox (vedi sotto).
    let store = CrashSafeStore(fileURL: Self.newStoreFileURL())
    currentStore = store

    let recorder = SessionRecorder(location: locationProvider, motion: motionProvider,
                                    workout: workoutController, store: store)
    wire(recorder)

    do {
      try recorder.start(sport: sport)
      self.recorder = recorder
      state = .recording
      // Water lock qui (non in InSessionView.onAppear): "sessione avviata"
      // è un evento di stato applicativo, non di comparsa della view, e
      // questo è il punto in cui la HKWorkoutSession è certamente già
      // attiva (`recorder.start` chiama `workout.begin` per primo) — API
      // doc (WKInterfaceDevice.h): enableWaterLock è consentito solo con
      // un'app in foreground e una sessione workout/location attiva.
      WKInterfaceDevice.current().enableWaterLock()
    } catch {
      // `workout.begin` fallisce PRIMA che `SessionRecorder.start` scriva
      // `.started` nello store (vedi ordine in `SessionRecorder.start`),
      // quindi qui non c'è mai stato nulla da flushare su disco.
      watchLog.error("beginSession fallita: \(error.localizedDescription, privacy: .public)")
      lastError = .startFailed(error.localizedDescription)
      self.recorder = nil
      currentStore = nil
      state = .idle
    }
    isStarting = false
  }

  /// Callback comuni a una sessione nuova (`beginSession`) e a una ripresa
  /// dopo un crash (`resume`).
  private func wire(_ recorder: SessionRecorder) {
    recorder.onTick = { [weak self] speedMs, distanceM, elapsedS in
      DispatchQueue.main.async {
        self?.speedMs = speedMs
        self?.distanceM = distanceM
        self?.elapsedS = elapsedS
      }
    }
    recorder.onJump = { [weak self] jump in
      DispatchQueue.main.async {
        self?.lastJump = jump
      }
    }
    // A6: la HKWorkoutSession è morta a metà registrazione. I sensori sono
    // già fermi (il recorder li spegne prima di notificare): chiudiamo la
    // sessione con quanto raccolto invece di restare a dire "sto registrando"
    // con il GPS fermo.
    recorder.onWorkoutFailure = { [weak self] error in
      DispatchQueue.main.async {
        guard let self else { return }
        self.lastError = .workoutFailed(error.localizedDescription)
        self.stop()
      }
    }
  }

  /// N151: chiamato da `WatchAppDelegate.handleActiveWorkoutRecovery` e in `init`.
  public func resumeAfterCrash() {
    workoutController.recoverActiveSession { [weak self] hkSession in
      guard let hkSession else { return }
      DispatchQueue.main.async { self?.resume(recovered: hkSession) }
    }
  }

  /// Riprende la sessione interrotta dal crash: stesso store (quindi stesso
  /// id, stessi eventi già persistiti, nuovi campioni appesi in coda) e stessa
  /// HKWorkoutSession. Se lo store non è ricostruibile la sessione HealthKit
  /// viene chiusa in modo pulito invece di restare aperta a consumare batteria.
  private func resume(recovered hkSession: HKWorkoutSession) {
    guard state == .idle, !isStarting, recorder == nil else { return }
    // Il file di store più recente è la sessione interrotta.
    guard let url = Self.activeStoreFiles().max(by: { Self.modified($0) < Self.modified($1) }),
          case let events = CrashSafeStore.recover(fileURL: url),
          case .started(let draft)? = events.first else {
      workoutController.discardRecovered(hkSession)
      return
    }
    let store = CrashSafeStore(fileURL: url)
    currentStore = store
    let recorder = SessionRecorder(location: locationProvider, motion: motionProvider,
                                    workout: workoutController, store: store)
    wire(recorder)
    do {
      try recorder.resume(draft: draft, events: events, recovered: hkSession)
      self.recorder = recorder
      state = .recording
      notice = "Sessione ripresa"
    } catch {
      watchLog.error("resume fallita: \(error.localizedDescription, privacy: .public)")
      currentStore = nil
      workoutController.discardRecovered(hkSession)
      lastError = .startFailed(error.localizedDescription)
    }
  }

  public func stop() {
    guard let recorder else { return }
    self.recorder = nil
    let store = currentStore
    currentStore = nil
    do {
      let payload = try recorder.stop()
      // Best-effort, come il resto della gestione errori di questo task
      // placeholder (nessun canale UI): un enqueue fallito qui non deve
      // impedire di mostrare comunque il summary all'utente. Se l'enqueue
      // riesce, l'outbox ora ha la copia durevole del payload (destinata a
      // sparire solo con un ack) e il file di store per-sessione non serve
      // più: lo ripuliamo per evitare che `recoverCrashedSessions`, al
      // prossimo avvio, lo ritrovi e lo rimetta in outbox una seconda volta
      // (double-transfer di una sessione già consegnata correttamente). Se
      // l'enqueue fallisce, il file resta sul disco apposta — è ancora la
      // rete di sicurezza, e verrà raccolto dalla recovery al prossimo
      // avvio.
      if (try? transferManager.outbox.enqueue(payload)) != nil {
        try? store?.clear()
      }
      state = .summary(payload)
    } catch {
      // Flush finale fallito: torniamo a idle piuttosto che restare bloccati
      // su "recording" con un recorder ormai terminato. Il file di store resta
      // sul disco (nessun `clear()`): è ancora la rete di sicurezza per una
      // sessione il cui flush finale non è mai stato confermato. Un eventuale
      // `lastError` già impostato (fallimento HealthKit che ci ha portati
      // qui) resta quello mostrato.
      watchLog.error("stop fallita: \(error.localizedDescription, privacy: .public)")
      state = .idle
    }
  }

  /// Bottone "Fine" in SummaryView: torna a idle.
  public func finish() {
    state = .idle
  }

  /// Nome file univoco per sessione (`session-<UUID>.jsonl`): evita che due
  /// sessioni consecutive condividano — e quindi concatenino o si contendano
  /// — lo stesso file di backing di `CrashSafeStore`.
  private static func newStoreFileURL() -> URL {
    let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    return dir.appendingPathComponent("session-\(UUID().uuidString).jsonl")
  }

  /// Store di sessione presenti su disco (`session-*.jsonl` in `Documents`).
  /// Invariante di `beginSession`/`stop`: un file qui significa "sessione non
  /// ancora consegnata all'outbox" — dopo un crash è la sessione interrotta.
  private static func activeStoreFiles() -> [URL] {
    let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
    return files.filter { $0.lastPathComponent.hasPrefix("session-") && $0.pathExtension == "jsonl" }
  }

  /// Data di ultima modifica, `.distantPast` se illeggibile (file sparito
  /// nel frattempo): un file di cui non sappiamo nulla non deve vincere il
  /// confronto con uno databile.
  private static func modified(_ url: URL) -> Date {
    (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
  }

  private static func outboxDirectoryURL() -> URL {
    let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    return dir.appendingPathComponent("outbox", isDirectory: true)
  }

  /// Scansiona `Documents` per store `session-*.jsonl` residui. Invariante
  /// (vedi `beginSession`/`stop`): un file `session-*.jsonl` su disco
  /// significa "sessione non ancora consegnata all'outbox" — una sessione
  /// terminata normalmente viene ripulita da `stop()` subito dopo un
  /// `outbox.enqueue` riuscito, quindi ciò che questa scansione trova a un
  /// nuovo avvio sono solo sessioni interrotte da crash (nessuna `stop()`
  /// mai arrivata) o il cui enqueue era fallito. Solo i file con almeno un
  /// `.started` *e* almeno un campione (track/imu/jump) vengono ricostruiti
  /// ed enqueued: un file con solo `.started` non porta nulla di utile da
  /// trasferire, e viene lasciato sul disco invece di essere cancellato "a
  /// caso" (fuori scope per questo task — nessuna pulizia di file senza
  /// dati).
  private static func recoverCrashedSessions(outbox: TransferOutbox) {
    let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    guard let files = try? FileManager.default.contentsOfDirectory(
      at: dir, includingPropertiesForKeys: nil) else { return }

    for url in files where url.lastPathComponent.hasPrefix("session-") && url.pathExtension == "jsonl" {
      let events = CrashSafeStore.recover(fileURL: url)
      let hasStarted = events.contains {
        if case .started = $0 { return true }
        return false
      }
      let hasSample = events.contains {
        switch $0 {
        case .track, .imu, .jump: return true
        case .started: return false
        }
      }
      guard hasStarted, hasSample, let payload = PayloadAssembler.assemble(events: events) else { continue }

      // Best-effort come il resto della gestione errori di AppModel in
      // questo task: un enqueue/clear fallito qui non deve bloccare l'avvio
      // dell'app. Se `enqueue` fallisce, il file di store resta sul disco e
      // verrà ritentato al prossimo avvio (nessuna cancellazione senza
      // conferma dell'enqueue).
      guard (try? outbox.enqueue(payload)) != nil else { continue }
      try? CrashSafeStore(fileURL: url).clear()
    }
  }
}
