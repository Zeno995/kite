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
  /// N156/N307: uno dei due permessi necessari manca — la sessione non parte.
  case permissionDenied(StartBlocker)
}

/// Stato UI dell'app watch (contratto Task 7).
public enum SessionState: Equatable {
  case idle
  /// N156: prompt di sistema aperti, la sessione non esiste ancora.
  case requestingPermissions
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

  /// La sweep di recovery gira una volta sola per processo (vedi `init`).
  private var sweepStarted = false

  /// Entro quanto far partire comunque la sweep se `recoverActiveWorkoutSession`
  /// non richiama (vedi `resumeAfterCrash`).
  private static let sweepFallbackDelay: TimeInterval = 5

  /// Recovery post-crash (spec §4.1 "mai una sessione persa").
  ///
  /// ORDINE VINCOLANTE (A29): prima la ripresa (`resumeAfterCrash`), poi la
  /// sweep (`startRecoverySweepOnce`). `recoverCrashedSessions` enqueue-a e
  /// *cancella* (`CrashSafeStore.clear()`) ogni `session-*.jsonl` che trova, e
  /// la ripresa va a cercare esattamente lo stesso file: lanciate in parallelo
  /// (la sweep su un task di background, la ripresa dietro un round-trip XPC
  /// verso healthd) la sweep vincerebbe quasi sempre e la ripresa non
  /// troverebbe più nulla da riprendere — chiuderebbe la HKWorkoutSession e
  /// basta; nel caso opposto la stessa sessione finirebbe due volte in outbox
  /// (una dalla sweep, una da `stop()`).
  public init() {
    transferManager = TransferManager(outboxDirectory: Self.outboxDirectoryURL())

    // N151: se il sistema ha ancora una HKWorkoutSession attiva, l'app è
    // ripartita da un crash a sessione aperta. La sweep parte dal completion
    // di questa (vedi `resumeAfterCrash`).
    resumeAfterCrash()
  }

  /// Cancella errore e avviso mostrati (tap dell'utente sul banner).
  public func clearError() { lastError = nil; notice = nil }

  /// Avvia una sessione: richiede prima le autorizzazioni runtime necessarie
  /// (HealthKit workout + CoreLocation "when in use" — requisito vincolante
  /// differito dal Task 6), poi costruisce e avvia il `SessionRecorder`.
  ///
  /// N156/N307: i due prompt vengono *attesi* e il loro esito passa da
  /// `StartGate`. Senza posizione o con Salute negata la sessione non parte e
  /// l'utente vede il perché (`lastError`), invece di tornare in silenzio alla
  /// schermata iniziale.
  ///
  /// Le richieste di autorizzazione sono no-op se già concesse/negate in
  /// precedenza (comportamento standard di sistema), quindi vengono ripetute
  /// a ogni `start` invece di tenere un flag "già richiesto": più semplice e
  /// innocuo.
  public func start(sport: Sport) {
    guard state == .idle, !isStarting else { return }
    isStarting = true
    lastError = nil
    state = .requestingPermissions
    Task { @MainActor in
      let loc = await self.locationProvider.requestAuthorization()
      let health = await self.workoutController.requestAuthorization()
      if let blocker = StartGate.check(location: loc, health: health) {
        self.lastError = .permissionDenied(blocker)
        self.state = .idle
        self.isStarting = false
        return
      }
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
      // N156: si arriva qui solo dopo che `start` ha atteso i due prompt di
      // sistema, quindi il Water Lock non scatta più con un alert aperto.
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
  /// La sweep di recovery parte da qui, e solo dopo che la ripresa ha deciso
  /// (vedi l'ordine vincolante documentato su `init`).
  public func resumeAfterCrash() {
    workoutController.recoverActiveSession { [weak self] hkSession in
      DispatchQueue.main.async {
        guard let self else { return }
        if let hkSession { self.resume(recovered: hkSession) }
        self.startRecoverySweepOnce()
      }
    }
    // Rete di sicurezza: se `recoverActiveWorkoutSession` non richiamasse mai
    // (healthd non raggiungibile), la sweep resterebbe bloccata per sempre e
    // le sessioni residue da un crash non arriverebbero mai in outbox. Il
    // latch `sweepStarted` rende innocuo l'arrivo di entrambi i percorsi.
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.sweepFallbackDelay) { [weak self] in
      self?.startRecoverySweepOnce()
    }
  }

  /// Avvia la sweep di recovery, una volta sola per processo.
  ///
  /// I candidati sono presi QUI, sul main, nell'istante in cui sappiamo qual è
  /// lo store della sessione viva (`currentStore`, appena impostato da una
  /// ripresa riuscita): quel file è escluso, e un file creato dopo — sessione
  /// avviata dall'utente nel frattempo — semplicemente non è nella lista.
  /// Sul main gira solo `contentsOfDirectory` (pochi elementi); il parsing dei
  /// JSONL, che su una sessione lunga è multi-MB e può far scattare il
  /// watchdog di avvio di watchOS, resta sul task di background.
  private func startRecoverySweepOnce() {
    guard !sweepStarted else { return }
    sweepStarted = true
    guard let outbox = transferManager.outbox else {
      watchLog.error("sweep di recovery saltata: outbox non disponibile")
      return
    }
    let live = currentStore?.fileURL.standardizedFileURL
    let candidates = Self.activeStoreFiles().filter { $0.standardizedFileURL != live }
    Task.detached(priority: .utility) {
      Self.recoverCrashedSessions(outbox: outbox, files: candidates)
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

  /// Ricostruisce ed enqueue-a gli store `session-*.jsonl` residui passati in
  /// `files` (selezionati da `startRecoverySweepOnce`, che esclude lo store
  /// della sessione viva). Invariante (vedi `beginSession`/`stop`): un file
  /// `session-*.jsonl` su disco significa "sessione non ancora consegnata
  /// all'outbox" — una sessione terminata normalmente viene ripulita da
  /// `stop()` subito dopo un `outbox.enqueue` riuscito, quindi ciò che arriva
  /// qui a un nuovo avvio sono solo sessioni interrotte da crash (nessuna
  /// `stop()` mai arrivata) o il cui enqueue era fallito. Solo i file con
  /// almeno un `.started` *e* almeno un campione (track/imu/jump) vengono
  /// ricostruiti ed enqueued: un file con solo `.started` non porta nulla di
  /// utile da trasferire, e viene lasciato sul disco invece di essere
  /// cancellato "a caso" (fuori scope per questo task — nessuna pulizia di
  /// file senza dati).
  private static func recoverCrashedSessions(outbox: TransferOutbox, files: [URL]) {
    for url in files {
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
