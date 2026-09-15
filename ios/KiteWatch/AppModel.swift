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
  /// N166: enqueue/flush verso l'outbox fallito — la sessione NON è persa
  /// (resta il file di store), ma l'utente deve saperlo.
  case transferFailed(String)
}

/// `StopPrompt` (N36/N168) vive in `KiteWatchCore` insieme a
/// `StopPromptPolicy`: la regola di transizione fra prompt manuale e proposta
/// di auto-stop è logica testabile, e qui non c'è un target di test.

/// Stato UI dell'app watch (contratto Task 7).
public enum SessionState: Equatable {
  case idle
  /// N156: prompt di sistema aperti, la sessione non esiste ancora.
  case requestingPermissions
  case recording
  /// N268: `stop()` sta ancora flushando lo store e incodificando il JSON
  /// (fino a qualche MB su una sessione lunga) fuori dal main thread — la UI
  /// mostra questo stato invece di restare congelata su "recording".
  case saving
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

  /// Ultima istantanea live dal recorder (`onLive`, 1 Hz): valori SI grezzi.
  /// `speedMs == nil` = nessun fix recente → la view mostra "—" (data honesty).
  /// La conversione a nodi/km/h:mm:ss è responsabilità delle view (concern di
  /// presentazione, non di stato applicativo).
  public private(set) var live = LiveSnapshot(elapsedS: 0, speedMs: nil, distanceM: 0, gps: .searching)
  public private(set) var lastJump: Jump?
  /// N317: il barometro di questa sessione misura davvero. Finché è `false`
  /// la InSessionView mostra `H —` invece di un'altezza a 0,0 m. Parte `true`
  /// (il caso normale) e il recorder ne dà il verdetto una volta sola.
  public private(set) var baroAvailable = true
  /// N59: Water Lock attivato all'avvio di questa sessione (schermo bloccato,
  /// corona per uscire). watchOS non notifica l'uscita manuale dal Water Lock,
  /// quindi questo resta vero per tutta la sessione: dice "l'abbiamo acceso",
  /// non "è ancora acceso in questo istante".
  public private(set) var waterLockActive = false

  /// Clock 1 Hz della sessione in corso (N157), `nil` fuori da `.recording`.
  private var liveTimer: Task<Void, Never>?
  private var jumpHaptics = HapticThrottle()

  /// Ultimo errore da mostrare (A6): la sessione HealthKit è morta o non è
  /// mai partita. `notice` è invece informativo (recovery riuscita).
  public private(set) var lastError: WatchError?
  public private(set) var notice: String?

  /// N166: stato di consegna verso l'iPhone, per `SyncBadge` in StartView/
  /// SummaryView. Aggiornato da `TransferManager.onStateChange`.
  public private(set) var pendingTransfers = 0
  public private(set) var phoneReachable = false

  /// Suggerimento di scarto per la sessione appena mostrata in summary
  /// (N167/N231, `DiscardPolicy`): `nil` se la sessione è normale — niente
  /// banner, solo il bottone "Fine".
  public private(set) var discardHint: String?

  /// Workout HealthKit (se esiste) prodotto da `stop()` per la sessione
  /// mostrata in summary — risolto una volta sola da `waitForFinishedWorkout`
  /// e riusato tale e quale da `discard()` (N167/N231, fix review round 1):
  /// mai riletto da uno stato condiviso di `workoutController` che potrebbe
  /// ancora appartenere a un ciclo diverso. `nil` anche per una sessione
  /// `.empty` (già gestita direttamente in `stop()`) o se HealthKit non ha
  /// prodotto un `HKWorkout`.
  private var pendingWorkoutForDiscard: HKWorkout?

  /// Conferma di stop aperta (N36/N168), `nil` se non c'è nulla da confermare.
  public private(set) var stopPrompt: StopPrompt?
  private var idleCountdown: Task<Void, Never>?
  /// Scadenza della conferma manuale: un dialog aperto e mai risposto (schermo
  /// che si spegne, guanti, distrazione) non deve restare a schermo per il
  /// resto della sessione.
  private var manualPromptTimeout: Task<Void, Never>?
  /// Secondi di grazia prima che l'auto-stop chiuda da solo: chi è rientrato a
  /// riva senza guardare la watch non deve perdere la sessione, chi l'ha
  /// dimenticata non deve registrare all'infinito (spec §8).
  static let idleCountdownS = 30
  /// Dopo quanto una conferma manuale senza risposta si chiude da sola. Si
  /// chiude *continuando* a registrare, mai fermando: chi ha aperto il dialog
  /// e non ha confermato non ha chiesto di finire. A quel punto la sessione è
  /// di nuovo sotto l'auto-stop, che è chi deve decidere quando è finita.
  static let manualPromptTimeoutS = 60

  private let locationProvider = LocationProvider()
  private let motionProvider = MotionProvider()
  private let workoutController = WorkoutController()
  private var recorder: SessionRecorder?
  private let transferManager: TransferManager
  /// Store crash-safe della sessione in corso, tenuto qui (non solo dentro
  /// `recorder`) perché `stop()` deve poterlo `clear()`-are dopo un
  /// `outbox.enqueue` riuscito — vedi invariante documentata su
  /// `beginSession`/`SessionRecovery`.
  private var currentStore: CrashSafeStore?

  /// Guardia sincrona anti doppio-tap: `state` passa a `.recording` solo
  /// *dopo* l'`await` dell'autorizzazione HealthKit dentro `start`, quindi
  /// un secondo tap rapido su "Start" vedrebbe ancora `state == .idle` e
  /// supererebbe la guard su `state`. Questo flag si alza sincronamente,
  /// prima del `Task`, e si abbassa non appena la sessione raggiunge
  /// `.recording` (o torna a `.idle` per un fallimento di avvio).
  private var isStarting = false

  /// La sweep di recovery post-crash, una sola per processo. Tutto ciò che
  /// potrebbe entrare in conflitto con lei la attende (`start`) invece di
  /// correrle accanto; lei, a sua volta, attende `recoveryGate`.
  private let recoveryTask: Task<Void, Never>

  /// Cancello fra la decisione della recovery HealthKit e la sweep (A29): la
  /// sweep non guarda nessun `session-*.active` finché non sa quale file la
  /// ripresa ha adottato. Risolto una sola volta per processo, dal primo dei
  /// due chiamanti di `resumeAfterCrash` (`init` o `WatchAppDelegate`).
  private let recoveryGate: RecoveryGate

  /// La recovery HealthKit è già stata interrogata in questo processo: la
  /// risposta vale per entrambi i chiamanti, che non devono duplicarla.
  private var recoveryStarted = false

  /// Oltre questo tempo senza risposta da `recoverActiveWorkoutSession` la
  /// sweep parte comunque, senza toccare nessun `.active` (li riprenderà il
  /// prossimo avvio): restare in attesa bloccherebbe anche `start()`.
  private static let recoveryDecisionTimeoutS: TimeInterval = 10

  /// Recovery post-crash (spec §4.1 "mai una sessione persa").
  ///
  /// A29 — nessuna concorrenza fra la sweep e la sessione viva. La sweep
  /// enqueue-a e *cancella* (`CrashSafeStore.clear()`) i file di sessione che
  /// trova, quindi non deve mai girare accanto a qualcuno che sta scrivendo o
  /// leggendo lo stesso file. Tre difese, in ordine:
  /// 1. la sweep parte solo dopo che la recovery HealthKit (N151) ha deciso, e
  ///    non tocca il `session-*.active` che la ripresa ha adottato — qualunque
  ///    sia l'età del file. È il criterio di esclusione esplicito che sostituisce
  ///    la vecchia finestra sull'mtime: quella sbagliava in entrambi i versi
  ///    (cancellava sotto un recorder appena montato un file fermo da >10 s, e
  ///    rinunciava a recuperare un orfano di crash appena scritto);
  /// 2. `start(sport:)` attende `recoveryTask` prima di creare uno store;
  /// 3. `resumeAfterCrash()` è one-shot: i due chiamanti (questo `init` e
  ///    `WatchAppDelegate.handleActiveWorkoutRecovery`) condividono la stessa
  ///    decisione, quindi nessuno può montare un recorder a sweep in corso.
  ///
  /// ORDINE (vincolo di E3.2, ripristinato): prima la ripresa, poi la sweep.
  /// Invertirlo renderebbe la ripresa inutile — la sweep porterebbe via il file
  /// della sessione interrotta prima che `resume` possa adottarlo.
  public init() {
    transferManager = TransferManager(outboxDirectory: Self.outboxDirectoryURL())
    let outbox = transferManager.outbox!
    let dir = Self.documentsURL()
    let gate = RecoveryGate()
    let timeout = Self.recoveryDecisionTimeoutS
    recoveryGate = gate
    // Il parsing dei JSONL, su una sessione lunga, è multi-MB: fuori dal main
    // thread, altrimenti fa scattare il watchdog di avvio di watchOS.
    recoveryTask = Task.detached(priority: .utility) {
      let ownership = await gate.ownership(timeoutS: timeout)
      if case .undecided = ownership {
        watchLog.error("recovery HealthKit senza risposta entro \(timeout, privacy: .public)s: sweep dei soli file chiusi")
      }
      for o in SessionRecovery.sweep(directory: dir, outbox: outbox, activeOwnership: ownership) {
        watchLog.info("recovery \(o.file.lastPathComponent, privacy: .public): \(String(describing: o.result), privacy: .public)")
      }
    }
    // N151: se il sistema ha ancora una HKWorkoutSession attiva, l'app è
    // ripartita da un crash a sessione aperta. Nessuna attesa qui: è la sweep
    // ad attendere questa decisione.
    Task { @MainActor [weak self] in
      self?.resumeAfterCrash()
    }
    // N166: `self` è già interamente inizializzato qui — tutte le stored
    // property sopra sono assegnate — quindi la closure può catturarlo
    // debolmente senza violare la definite initialization di Swift.
    transferManager.onStateChange = { [weak self] pending, reachable in
      DispatchQueue.main.async {
        self?.pendingTransfers = pending
        self?.phoneReachable = reachable
      }
    }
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
      // A29: sweep e sessione viva mai concorrenti. L'attesa include la
      // decisione della recovery HealthKit, ma è limitata da
      // `recoveryDecisionTimeoutS`: `start` non può restare appeso.
      await self.recoveryTask.value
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
    live = LiveSnapshot(elapsedS: 0, speedMs: nil, distanceM: 0, gps: .searching)
    lastJump = nil
    jumpHaptics = HapticThrottle()
    lastError = nil
    notice = nil

    // File per-sessione (UUID indipendente dall'id generato internamente da
    // `recorder.start`, non serve che combacino): niente path fisso, così
    // niente `clear()` distruttivo di una sessione precedente ancora non
    // consegnata. Invariante (l'altra metà è in `SessionRecovery`): un
    // `session-*.active` è la sessione viva — o quella interrotta da un crash,
    // che la sweep raccoglie solo dopo che la recovery HealthKit ha rinunciato
    // a riprenderla; diventa `session-*.jsonl` (sempre recuperabile) se `stop()` chiude
    // la sessione ma l'enqueue fallisce. Viene ripulito esplicitamente da
    // `stop()` solo DOPO che `outbox.enqueue` ha scritto la copia durevole.
    let store = CrashSafeStore(fileURL: Self.newStoreFileURL())
    currentStore = store

    let recorder = SessionRecorder(location: locationProvider, motion: motionProvider,
                                    workout: workoutController, store: store)
    wire(recorder)

    do {
      try recorder.start(sport: sport, deviceModel: WKInterfaceDevice.current().model)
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
      waterLockActive = true
      startLiveTimer()
    } catch {
      // `workout.begin` fallisce PRIMA che `SessionRecorder.start` scriva
      // `.started` nello store (vedi ordine in `SessionRecorder.start`),
      // quindi qui non c'è mai stato nulla da flushare su disco.
      watchLog.error("beginSession fallita: \(error.localizedDescription, privacy: .public)")
      lastError = .startFailed(error.localizedDescription)
      self.recorder = nil
      currentStore = nil
      stopLiveTimer()
      state = .idle
    }
    isStarting = false
  }

  /// Callback comuni a una sessione nuova (`beginSession`) e a una ripresa
  /// dopo un crash (`resume`).
  private func wire(_ recorder: SessionRecorder) {
    recorder.onLive = { [weak self] snapshot in
      DispatchQueue.main.async { self?.live = snapshot }
    }
    recorder.onJump = { [weak self] jump in
      DispatchQueue.main.async {
        guard let self else { return }
        self.lastJump = jump
        // N158: parità con Hoolan (spec §4.1 "feedback al polso entro 1s"):
        // il rider atterra col polso abbassato e lo schermo spento, il testo
        // giallo non lo vede nessuno. `.notification` è l'unico pattern che
        // si sente attraverso una muta da 4 mm.
        if self.jumpHaptics.allow(tMs: jump.tTakeoffMs + jump.airtimeMs) {
          WKInterfaceDevice.current().play(.notification)
        }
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
    // N317: verdetto sul barometro, una volta sola per sessione.
    recorder.onBaroState = { [weak self] available in
      DispatchQueue.main.async { self?.baroAvailable = available }
    }
    // N36: il recorder non si ferma da solo, chiede. Qui nasce il countdown.
    recorder.onIdle = { [weak self] reason in
      DispatchQueue.main.async { self?.startIdleCountdown(reason) }
    }
  }

  /// N36 — auto-stop con conferma al polso: haptic, prompt e countdown. Se
  /// nessuno risponde entro `idleCountdownS`, la sessione si chiude da sola:
  /// è il caso che l'auto-stop esiste per coprire (watch dimenticata che
  /// registra per ore, lamentela numero uno contro WOO).
  private func startIdleCountdown(_ reason: IdleReason) {
    guard state == .recording else { return }
    // Il caso interessante è `stopPrompt == .manual`: scartare qui l'emissione
    // significherebbe perderla per sempre (il detector l'ha già consumata e la
    // watch, ferma, non produrrà mai il campione veloce che la riarma). La
    // regola sta in `StopPromptPolicy`, dove `swift test` la copre.
    guard case .open(let prompt) = StopPromptPolicy.onIdle(
      current: stopPrompt, reason: reason, secondsLeft: Self.idleCountdownS) else { return }
    manualPromptTimeout?.cancel(); manualPromptTimeout = nil
    idleCountdown?.cancel()
    WKInterfaceDevice.current().play(.notification)
    stopPrompt = prompt
    idleCountdown = Task { @MainActor [weak self] in
      var left = Self.idleCountdownS
      while left > 0 {
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        // Il prompt è sparito (risposta dell'utente o sessione chiusa
        // altrimenti): il countdown non ha più titolo per fermare nulla.
        guard let self, case .idle = self.stopPrompt else { return }
        left -= 1
        self.stopPrompt = .idle(reason, secondsLeft: left)
        if left % 10 == 0 { WKInterfaceDevice.current().play(.click) }
      }
      self?.confirmStop()   // nessuna risposta: sessione finita
    }
  }

  /// Bottone Stop (N168): apre la conferma, non ferma. Due passi, perché con
  /// le mani bagnate un tap accidentale costerebbe la sessione.
  public func requestStop() {
    guard state == .recording, stopPrompt == nil else { return }
    stopPrompt = .manual
    // Nessuna risposta entro `manualPromptTimeoutS`: il dialog si chiude e la
    // registrazione continua. Non è una scorciatoia per fermare (chi non
    // conferma non ha chiesto di finire): serve a non lasciare la sessione
    // dietro una conferma aperta, dove né l'utente né l'auto-stop la vedono.
    manualPromptTimeout = Task { @MainActor [weak self] in
      try? await Task.sleep(nanoseconds: UInt64(Self.manualPromptTimeoutS) * 1_000_000_000)
      guard !Task.isCancelled, let self, self.stopPrompt == .manual else { return }
      watchLog.info("conferma manuale senza risposta: chiusa, la sessione continua")
      self.dismissStopPrompt()
    }
  }

  /// "Termina sessione" nella conferma, e la scadenza del countdown. Il
  /// prompt lo chiude `stop()`, che è l'unica uscita da `.recording`.
  public func confirmStop() { stop() }

  /// "Continua": nessuno stop, e il detector viene riarmato — altrimenti la
  /// condizione resterebbe consumata e l'auto-stop muto per il resto della
  /// sessione.
  public func dismissStopPrompt() {
    idleCountdown?.cancel(); idleCountdown = nil
    manualPromptTimeout?.cancel(); manualPromptTimeout = nil
    stopPrompt = nil
    recorder?.rearmIdle()
  }

  /// N151: chiamato da `WatchAppDelegate.handleActiveWorkoutRecovery` e da
  /// `init`. One-shot per processo (A29): la risposta di
  /// `recoverActiveWorkoutSession` riguarda un solo crash e vale per entrambi
  /// i chiamanti; una seconda interrogazione potrebbe montare un recorder su un
  /// file che la sweep — già sbloccata dalla prima decisione — sta trattando.
  /// Qualunque sia l'esito, il cancello viene sempre risolto: è ciò che
  /// sblocca la sweep (e quindi `start()`).
  public func resumeAfterCrash() {
    guard !recoveryStarted else { return }
    recoveryStarted = true
    let gate = recoveryGate
    workoutController.recoverActiveSession { [weak self] hkSession in
      DispatchQueue.main.async {
        var adopted: URL?
        if let self, let hkSession {
          adopted = self.resume(recovered: hkSession)
        }
        // Da qui la sweep può girare: sa quale `.active` non toccare.
        Task { await gate.decide(resumed: adopted) }
      }
    }
  }

  /// Riprende la sessione interrotta dal crash: stesso store (quindi stesso
  /// id, stessi eventi già persistiti, nuovi campioni appesi in coda) e stessa
  /// HKWorkoutSession. Se lo store non è ricostruibile la sessione HealthKit
  /// viene chiusa in modo pulito invece di restare aperta a consumare batteria.
  ///
  /// Restituisce il file `.active` adottato — l'unico che la sweep dovrà
  /// lasciare stare — o `nil` se non c'è stato nulla da riprendere.
  private func resume(recovered hkSession: HKWorkoutSession) -> URL? {
    guard state == .idle, !isStarting, recorder == nil else { return nil }
    // Il file `.active` più recente è la sessione interrotta. La sweep non l'ha
    // ancora potuto toccare (attende questa decisione), quindi è ancora lì
    // qualunque sia l'età del crash.
    guard let url = Self.activeStoreFiles().max(by: { Self.modified($0) < Self.modified($1) }),
          case let events = CrashSafeStore.recover(fileURL: url),
          case .started(let draft)? = events.first else {
      workoutController.discardRecovered(hkSession)
      return nil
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
      // Stesso clock 1 Hz dell'avvio nuovo (N157): la sessione ripresa non
      // deve restare appesa ai soli campioni, o con GPS e IMU muti il
      // cronometro si congelerebbe come prima del fix. L'origine è l'istante
      // in cui `resume` ha riavviato i provider, cioè adesso — vedi
      // `startLiveTimer`.
      startLiveTimer()
      notice = "Sessione ripresa"
      return url
    } catch {
      watchLog.error("resume fallita: \(error.localizedDescription, privacy: .public)")
      currentStore = nil
      workoutController.discardRecovered(hkSession)
      lastError = .startFailed(error.localizedDescription)
      // Nessun recorder vivo su questo file: la sweep può recuperarlo, così i
      // dati raccolti prima del crash finiscono comunque in outbox.
      return nil
    }
  }

  /// Qualunque sia la via d'uscita da `.recording` (conferma manuale,
  /// scadenza dell'auto-stop, fallimento HealthKit), nessuna conferma
  /// sopravvive alla sessione: un `stopPrompt` stantio bloccherebbe
  /// `requestStop` e riaprirebbe il dialog sulla sessione successiva.
  ///
  /// N268: il flush finale dello store e l'encode JSON del payload (fino a
  /// qualche MB su una sessione lunga) girano fuori dal main thread — restare
  /// sul main qui congelerebbe l'interfaccia sull'ultimo frame di
  /// `.recording` per la durata dell'encode. `state` passa subito a
  /// `.saving`, così la UI mostra un feedback invece di restare ferma.
  public func stop() {
    idleCountdown?.cancel(); idleCountdown = nil
    manualPromptTimeout?.cancel(); manualPromptTimeout = nil
    stopPrompt = nil
    guard let recorder else { return }
    self.recorder = nil
    stopLiveTimer()
    let store = currentStore
    currentStore = nil
    state = .saving
    let outbox = transferManager.outbox!
    let workoutController = self.workoutController
    // N167/N231 (fix review round 1): l'id della sessione che sta per essere
    // chiusa, letto ORA — nessun altro `begin`/`resume` può intervenire nel
    // frattempo (`state` è già `.saving`, un solo recorder alla volta) prima
    // che `recorder.stop()` sotto inneschi `workoutController.end()` per
    // QUESTA sessione. Serve a correlare il workout HealthKit (asincrono)
    // che ne risulterà, invece di leggere uno stato condiviso che può ancora
    // appartenere alla sessione precedente (bug reale corretto in review:
    // sessione A tenuta, sessione B vuota subito dopo → veniva cancellata A).
    let cycleID = workoutController.currentCycleID
    // Review finale (finding 5): i sensori si staccano QUI, sul main, cioè sullo stesso thread su
    // cui i provider consegnano i campioni (`startDeviceMotionUpdates(to:
    // .main)` a 50 Hz, idem location). Senza questo, i campioni già in coda sul
    // main entrerebbero in `handle(_:)` mentre il task qui sotto esegue
    // `recorder.stop()` dallo sfondo: due thread sugli stessi array del
    // recorder e sullo stesso file crash-safe, a ogni fine sessione. Al task
    // detached resta solo flush/encode del payload.
    recorder.detachSensors()
    Task.detached(priority: .userInitiated) { [weak self] in
      // N166: popolata dal ramo `catch` dell'enqueue qui sotto e letta più giù
      // dentro `MainActor.run` — mai scritta né letta fuori da questo stesso
      // `Task`, quindi nessuna race nonostante non sia isolata a un attore.
      var transferFailureMessage: String?
      let outcome: Result<(WatchPayload, DiscardVerdict), Error> = Result {
        let payload = try recorder.stop()
        let verdict = DiscardPolicy.verdict(for: payload)
        switch verdict {
        case .keep, .suggestDiscard:
          // Un enqueue fallito non deve impedire di mostrare il summary. Se
          // riesce, l'outbox ha ora la copia durevole del payload (destinata
          // a sparire solo con un ack) e il file di store per-sessione non
          // serve più: lo ripuliamo, altrimenti la prossima sweep lo
          // rimetterebbe in outbox una seconda volta.
          do {
            try outbox.enqueue(payload)
            try? store?.clear()
          } catch {
            watchLog.error("enqueue fallito: \(error.localizedDescription, privacy: .public)")
            transferFailureMessage = error.localizedDescription
            // Resta la rete di sicurezza, ma la sessione è chiusa: da
            // `.active` a `.jsonl`, così la prossima sweep la raccoglie
            // subito invece di aspettare la grazia sui file ancora "vivi".
            if let url = store?.fileURL {
              let pending = url.deletingPathExtension()
                .appendingPathExtension(SessionRecovery.pendingExtension)
              do {
                try FileManager.default.moveItem(at: url, to: pending)
              } catch let e {
                watchLog.error("rename .active→.jsonl fallito: \(e.localizedDescription, privacy: .public)")
              }
            }
          }
        case .empty:
          // N231: niente da consegnare — mai un file 0:00/0 km in outbox.
          try? store?.clear()
        }
        return (payload, verdict)
      }
      // N167/N231 (fix review round 1): attende SEMPRE l'esito HealthKit di
      // QUESTO ciclo prima di decidere se scartare — sia qui per il ramo
      // `.empty` automatico, sia più tardi per `discard()` (bottone "Scarta"
      // in summary), che riusa `resolvedWorkout` invece di rileggere uno
      // stato condiviso del controller. `nil` se il salvataggio non ha
      // prodotto un `HKWorkout` o se l'esito non arriva entro il timeout di
      // sicurezza di `WorkoutController` — mai il workout di un altro ciclo.
      let resolvedWorkout = await workoutController.waitForFinishedWorkout(cycle: cycleID)
      await MainActor.run {
        guard let self else { return }
        switch outcome {
        case .success(let (payload, verdict)):
          switch verdict {
          case .keep:
            self.discardHint = nil
            self.pendingWorkoutForDiscard = resolvedWorkout
          case .suggestDiscard(let reason):
            self.discardHint = reason
            self.pendingWorkoutForDiscard = resolvedWorkout
          case .empty:
            self.discardHint = nil
            self.pendingWorkoutForDiscard = nil
            self.lastError = .startFailed("Nessun dato GPS registrato")
            workoutController.discardWorkout(resolvedWorkout)
            self.state = .idle
            return
          }
          // N166: la sessione NON è persa (resta il file di store, la sweep
          // successiva la ripresenterà) ma l'invio verso l'iPhone è fallito —
          // l'utente lo vede al posto di credere la consegna già in corso.
          if let transferFailureMessage {
            self.lastError = .transferFailed(transferFailureMessage)
          }
          self.state = .summary(payload)
        case .failure(let error):
          // Flush finale fallito: torniamo a idle piuttosto che restare
          // bloccati su "saving" con un recorder ormai terminato. Il file di
          // store resta sul disco (nessun `clear()`): è ancora la rete di
          // sicurezza per una sessione il cui flush finale non è mai stato
          // confermato.
          watchLog.error("stop fallito: \(error.localizedDescription, privacy: .public)")
          self.lastError = .startFailed("Salvataggio fallito: \(error.localizedDescription)")
          self.state = .idle
        }
      }
    }
  }

  /// Bottone "Scarta" in SummaryView (N167): l'utente non vuole la sessione
  /// appena vista (spesso perché breve, dopo il suggerimento di
  /// `discardHint`) — rimuove il file dall'outbox (mai consegnato a Dart se
  /// arriva prima dell'ack) e il workout HealthKit associato.
  public func discard() {
    guard case .summary(let payload) = state else { return }
    do {
      try transferManager.outbox.acknowledge(sessionId: payload.summary.id)
    } catch {
      // `acknowledge` è già no-op silenzioso per il caso benigno "file non
      // trovato" (race con l'ack Dart): un `throw` qui è per costruzione un
      // errore filesystem reale (fix review round 1 — mai un `catch` muto).
      // Non blocca comunque lo scarto lato utente: il workout HealthKit
      // viene rimosso in ogni caso, e un file d'outbox rimasto per un errore
      // di I/O sarà comunque ripulito dal prossimo ack o dalla sweep.
      watchLog.error("acknowledge fallita in discard(): \(error.localizedDescription, privacy: .public)")
    }
    workoutController.discardWorkout(pendingWorkoutForDiscard)
    pendingWorkoutForDiscard = nil
    discardHint = nil
    state = .idle
  }

  /// Bottone "Fine" in SummaryView: torna a idle.
  public func finish() {
    discardHint = nil
    pendingWorkoutForDiscard = nil
    state = .idle
  }

  /// Clock 1 Hz che tiene vivo il cronometro anche senza campioni (N157) e
  /// alimenta la condizione "nessun fix" dell'IdleDetector (E3.5). Non usa
  /// `Timer`: un `Task` è cancellabile e non richiede un RunLoop attivo.
  ///
  /// `start` è l'istante in cui i sensori sono (ri)partiti — `recorder.start`
  /// e `recorder.resume` chiamano `attachSensors()` come ultima cosa, e questo
  /// metodo è invocato subito dopo il loro ritorno. I tMs prodotti qui stanno
  /// quindi sulla stessa timeline dei campioni dei provider, che è ciò che
  /// `SessionRecorder.tick(nowTMs:)` si aspetta: è il recorder a riportarli
  /// sulla timeline della sessione con `tMsOffset`.
  ///
  /// Per questo la regola è una sola sui due percorsi, avvio nuovo e ripresa
  /// post-crash: qui non si ricalcola nessuna origine da `startedAt` (lo fa
  /// già `resume`, e due calcoli separati potrebbero divergere). Senza il timer
  /// anche in ripresa, una sessione recuperata dopo un crash con GPS e IMU
  /// muti resterebbe col cronometro congelato — N157 nel suo ramo peggiore.
  private func startLiveTimer() {
    let start = Date()
    liveTimer?.cancel()
    liveTimer = Task { @MainActor [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        guard let self, self.state == .recording, let recorder = self.recorder else { return }
        recorder.tick(nowTMs: Int(Date().timeIntervalSince(start) * 1000))
      }
    }
  }

  private func stopLiveTimer() {
    liveTimer?.cancel()
    liveTimer = nil
    waterLockActive = false
  }

  /// Nome file univoco per sessione (`session-<UUID>.active`): evita che due
  /// sessioni consecutive condividano — e quindi concatenino o si contendano
  /// — lo stesso file di backing di `CrashSafeStore`.
  private static func newStoreFileURL() -> URL {
    documentsURL().appendingPathComponent(
      "session-\(UUID().uuidString).\(SessionRecovery.activeExtension)")
  }

  /// Store di sessione ancora aperti su disco (`session-*.active` in
  /// `Documents`): dopo un crash è la sessione interrotta da riprendere.
  static func activeStoreFiles() -> [URL] {
    let files = (try? FileManager.default.contentsOfDirectory(
      at: documentsURL(), includingPropertiesForKeys: nil)) ?? []
    return files.filter {
      $0.lastPathComponent.hasPrefix("session-")
        && $0.pathExtension == SessionRecovery.activeExtension
    }
  }

  /// Data di ultima modifica, `.distantPast` se illeggibile (file sparito
  /// nel frattempo): un file di cui non sappiamo nulla non deve vincere il
  /// confronto con uno databile.
  static func modified(_ url: URL) -> Date {
    (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
  }

  private static func documentsURL() -> URL {
    FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
  }

  private static func outboxDirectoryURL() -> URL {
    documentsURL().appendingPathComponent("outbox", isDirectory: true)
  }
}
