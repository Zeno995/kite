import Foundation

public struct LocationSample: Equatable {
  public let tMs: Int
  public let lat: Double
  public let lon: Double
  public let speedMs: Double
  public let accuracyM: Double?

  public init(tMs: Int, lat: Double, lon: Double, speedMs: Double, accuracyM: Double?) {
    self.tMs = tMs; self.lat = lat; self.lon = lon
    self.speedMs = speedMs; self.accuracyM = accuracyM
  }
}

/// `altM` è `nil` quando il barometro non è disponibile o non autorizzato
/// ("Movimento e fitness" negato): l'altezza dei salti NON è misurabile e non
/// va sostituita con uno 0 — cfr. `SessionSummary.baroAvailable` (N317).
public struct MotionSample: Equatable {
  public let tMs: Int
  public let vertG: Double
  public let altM: Double?

  public init(tMs: Int, vertG: Double, altM: Double?) {
    self.tMs = tMs; self.vertG = vertG; self.altM = altM
  }
}

public protocol LocationProviding: AnyObject {
  var onSample: ((LocationSample) -> Void)? { get set }
  func start()
  func stop()
  /// N152: cadenza/profilo di consumo del provider. Chiamata solo sui CAMBI.
  func setSamplingMode(_ mode: SamplingMode)
}

public protocol MotionProviding: AnyObject {
  var onSample: ((MotionSample) -> Void)? { get set }
  func start()
  func stop()
  /// N152: cadenza/profilo di consumo del provider. Chiamata solo sui CAMBI.
  func setSamplingMode(_ mode: SamplingMode)
}

public protocol WorkoutControlling: AnyObject {
  /// Invocato dal wrapper HealthKit quando la HKWorkoutSession termina per
  /// errore (audit A6): il recorder ferma i sensori e propaga a chi lo osserva.
  var onFailure: ((Error) -> Void)? { get set }
  func begin(sport: Sport) throws
  func end()
  /// Riaggancia una HKWorkoutSession recuperata dal sistema (N151). `Any`
  /// perché il package non importa HealthKit: il tipo reale è HKWorkoutSession.
  func resume(recovered: Any)
}

/// Orchestratore di sessione, composto via protocollo sui provider (location/
/// motion/workout): NESSUN import di CoreLocation/CoreMotion/HealthKit qui,
/// le implementazioni reali (thin wrapper) vivono nel target app (ios/KiteWatch/Sensors).
///
/// I `tMs` dei `LocationSample`/`MotionSample` sono per contratto relativi
/// all'ultimo `start()` dei provider (i provider reali se ne occupano). In una
/// sessione nuova quell'istante coincide con l'inizio della sessione e il
/// recorder li consuma così come sono; dopo una ripresa post-crash (`resume`)
/// i provider ripartono da 0 mentre la sessione è già a metà, quindi il
/// recorder li trasla di `tMsOffset` per riportarli sulla timeline della
/// sessione.
public final class SessionRecorder {
  private let location: LocationProviding
  private let motion: MotionProviding
  private let workout: WorkoutControlling
  private let store: CrashSafeStore
  private let now: () -> Date

  /// Cadenza di flush confrontando i tMs dei campioni (non wall-clock): niente
  /// Timer per restare testabile in modo deterministico, cfr. contratto §Task6.
  private static let flushIntervalMs = 5000

  /// N317: quanto si aspetta, **dall'avvio dei provider**, prima di dichiarare
  /// alla UI che il barometro non misura. I primi campioni motion di ogni
  /// sessione sono legittimamente senza quota (`CMAltimeter` consegna a ~1 Hz
  /// e la prima lettura arriva dopo l'avvio di `deviceMotion`): dichiarare
  /// subito "niente altezze" lampeggerebbe a ogni avvio. Cinque secondi non
  /// li supera nessun barometro funzionante.
  static let baroVerdictAfterMs = 5000

  private var jumpDetector = JumpDetector()
  private var imuAggregator = ImuAggregator()
  private var idleDetector = IdleDetector()
  private var sampling = SamplingPolicy()

  /// N317: prova che il barometro ha davvero prodotto una lettura in questa
  /// sessione. Falso ⇒ nessuna altezza di salto è misurata.
  private var sawBaro = false
  /// `onBaroState` è emessa una volta sola per sessione, in un verso o
  /// nell'altro: la UI al polso non deve poter sfarfallare fra "≈ H 2.1 m" e
  /// "H —" a ogni buco di consegna dell'altimetro.
  private var baroStateAnnounced = false

  private var id = ""
  private var sport: Sport = .kite
  private var startedAt = ""
  /// N181: modello del watch che sta registrando, dichiarato dal chiamante
  /// (`WKInterfaceDevice.current().model`). `nil` quando non è noto — il
  /// dettaglio sessione mostra `—`, mai un modello inventato.
  private var deviceModel: String?

  private var trackPoints: [TrackPoint] = []
  private var imuWindows: [ImuWindow] = []
  private var jumps: [Jump] = []

  private var lastAltM: Double?
  private var lastTMs = 0
  private var lastFlushTMs = 0

  private var distance = DistanceAccumulator()

  /// Ultimo fix GPS ricevuto, come lo vede la UI: istante sulla timeline della
  /// sessione, velocità e accuratezza dichiarate. Separati dall'ancora di
  /// `distance` perché qui conta l'ETÀ del fix, non l'intervallo fra due fix.
  private var lastFixTMs: Int?
  private var lastFixSpeedMs: Double?
  private var lastFixAccuracyM: Double?
  /// Tempo "adesso" della sessione, monotono: il massimo fra tutti i tMs visti
  /// (campioni o clock esterno).
  private var liveNowTMs = 0
  /// Ultimo secondo già emesso su `onLive`; -1 = nessuno.
  private var lastLiveSecond = -1

  public private(set) var lastJump: Jump?
  /// Feedback UI: deve arrivare entro <1s dal salto (spec), qui è sincrono
  /// alla chiamata del detector quindi immediato.
  public var onJump: ((Jump) -> Void)?
  /// Istantanea live a 1 Hz. Sostituisce `onTick`: quella era invocata SOLO
  /// dal ramo location, quindi senza fix GPS durata e velocità restavano a
  /// 00:00/0.0 (N157). Ora la emette qualunque sorgente di tempo — campioni
  /// location, campioni motion o il clock esterno di `tick(nowTMs:)`.
  public var onLive: ((LiveSnapshot) -> Void)?
  /// Sessione HealthKit fallita a metà registrazione (A6): i sensori sono già
  /// stati fermati quando questo arriva, il chiamante decide cosa mostrare.
  public var onWorkoutFailure: ((Error) -> Void)?
  /// N36: la sessione sembra finita e dimenticata. Il recorder NON si ferma da
  /// solo — chiede: chi osserva apre la conferma al polso (`AppModel`).
  public var onIdle: ((IdleReason) -> Void)?
  /// N152: cambio di cadenza già applicato ai provider, per diagnostica e UI.
  public var onSamplingMode: ((SamplingMode) -> Void)?
  /// N317: verdetto sul barometro, una volta sola per sessione. `true` alla
  /// prima quota misurata, `false` dopo `baroVerdictAfterMs` senza nessuna:
  /// la InSessionView smette di mostrare l'altezza dei salti invece di
  /// mostrarne una a 0,0 m.
  public var onBaroState: ((Bool) -> Void)?

  /// I sensori sono agganciati e in ascolto. Serve a non fermarli due volte
  /// (fallimento HealthKit seguito da `stop()`) e a ignorare un `onFailure`
  /// che arrivasse a sessione già chiusa.
  private var sensorsRunning = false

  /// Traslazione applicata ai `tMs` in arrivo dai provider per riportarli sulla
  /// timeline della sessione. Vale 0 per una sessione nuova (i provider sono
  /// avviati nello stesso istante in cui la sessione inizia, quindi le due
  /// origini coincidono) ed è impostata solo da `resume`.
  ///
  /// Serve perché i provider reali rifondano la propria origine temporale ad
  /// ogni `start()` (`LocationProvider.startDate = Date()`,
  /// `MotionProvider.startDate = Date()`): dopo una ripresa post-crash i nuovi
  /// campioni ripartirebbero da tMs ≈ 0 mentre gli eventi già registrati sono
  /// a centinaia di secondi. Senza questa traslazione la traccia diventerebbe
  /// non monotona ([0…900000, 0, 1000, …]), `durationS` (= `lastTMs`/1000)
  /// resterebbe congelata al valore pre-crash e `onLive` rimanderebbe il
  /// cronometro a 00:00.
  private var tMsOffset = 0

  public init(location: LocationProviding, motion: MotionProviding,
              workout: WorkoutControlling, store: CrashSafeStore,
              now: @escaping () -> Date = Date.init) {
    self.location = location
    self.motion = motion
    self.workout = workout
    self.store = store
    self.now = now
  }

  public func start(sport: Sport, deviceModel: String? = nil) throws {
    id = UUID().uuidString
    self.sport = sport
    self.deviceModel = deviceModel
    startedAt = Iso8601Millis.format(now())

    resetState()

    try workout.begin(sport: sport)
    store.append(.started(SessionSummaryDraft(id: id, sport: sport, startedAt: startedAt,
                                              deviceModel: deviceModel)))
    attachSensors()
  }

  /// Recovery post-crash (N151): riprende la sessione `draft` dagli eventi
  /// già persistiti (letti dallo stesso file, che continua a essere lo store:
  /// il chiamante passa un `CrashSafeStore` sullo STESSO URL, così i nuovi
  /// eventi vengono appesi e non c'è né perdita né duplicazione).
  public func resume(draft: SessionSummaryDraft, events: [StoreEvent], recovered: Any) throws {
    id = draft.id
    sport = draft.sport
    startedAt = draft.startedAt
    // Il modello sta nel draft persistito: una ripresa post-crash non deve
    // perderlo, o la sessione ripartita finirebbe con `deviceModel` nil
    // mentre quella interrotta l'aveva.
    deviceModel = draft.deviceModel
    resetState()

    for e in events {
      switch e {
      case .started: break
      case .track(let p):
        trackPoints.append(p)
        updateLastTMs(p.tMs)
        // La distanza va RICOSTRUITA dai fix recuperati con la stessa regola
        // del percorso live: senza, dopo una ripresa `onLive` ripartirebbe da
        // 0 metri mentre il cronometro continua, e la InSessionView mostrerebbe
        // un numero che contraddice la sessione (0,2 km su una da 15 km).
        distance.add(tMs: p.tMs, lat: p.lat, lon: p.lon,
                     speedMs: p.speedMs, accuracyM: p.accuracyM)
        if p.baroAltM != nil { sawBaro = true }
      case .imu(let w):
        imuWindows.append(w); updateLastTMs(w.tMs)
        if w.baroAltM != nil { sawBaro = true }
      case .jump(let j):
        jumps.append(j); lastJump = j
      }
    }
    // Stato live ripristinato dagli stessi fix recuperati: il cronometro
    // riprende da `lastTMs` (non da 00:00) e il primo snapshot dopo la ripresa
    // dice la verità sull'età del fix pre-crash invece di ripartire da
    // "searching" con una traccia già piena. `lastLiveSecond = -1` perché il
    // primo `emitLive` dopo la ripresa deve passare, qualunque secondo sia.
    lastFixTMs = trackPoints.last?.tMs
    lastFixSpeedMs = trackPoints.last?.speedMs
    lastFixAccuracyM = trackPoints.last?.accuracyM
    liveNowTMs = lastTMs
    lastLiveSecond = -1
    // N317: la prova che il barometro misurava è negli eventi già persistiti,
    // esattamente come la deduce `PayloadAssembler` sul percorso di recovery.
    // Senza questa lettura una sessione ripresa e fermata prima della prima
    // quota post-ripresa dichiarerebbe `baroAvailable = false` e farebbe
    // buttare via le altezze dei salti pre-crash, che erano misurate.
    if sawBaro { announceBaroStateIfNeeded(true) }

    // `lastAltM` NON viene ripristinato dai `baroAltM` recuperati di proposito:
    // `CMAltimeter` fornisce quota RELATIVA e rifonda la propria origine ad ogni
    // `startRelativeAltitudeUpdates`, quindi i valori pre-crash e quelli post
    // ripresa stanno su origini diverse. Meglio nessuna quota (`nil`) sui primi
    // TrackPoint dopo la ripresa che una quota su un riferimento sbagliato.

    // Origine dei nuovi campioni: i provider ripartono da 0 quando
    // `attachSensors()` (qui sotto) li riavvia, cioè adesso. Il tempo davvero
    // trascorso dall'inizio della sessione è `now() - startedAt`; il `max` con
    // `lastTMs` garantisce la monotonia anche se l'orologio di sistema è stato
    // spostato indietro o `startedAt` non è parsabile.
    let elapsedMs = Iso8601Millis.parse(draft.startedAt).map {
      Int(now().timeIntervalSince($0) * 1000)
    } ?? lastTMs
    tMsOffset = max(lastTMs, elapsedMs)

    // Prossimo flush automatico 5s dopo la ripresa. Lasciando `lastFlushTMs`
    // sui tMs pre-crash mentre i nuovi ripartono dall'offset, `maybeFlush`
    // resterebbe negativa per tutta la parte ripresa: la sessione più a rischio
    // perderebbe proprio la rete di sicurezza crash-safe fino a `stop()`.
    lastFlushTMs = tMsOffset

    // Il tratto percorso mentre l'app era morta non è misurabile, e la corda
    // che lo scavalca non ne è una stima: il totale ricostruito sopra si ferma
    // all'ultimo fix pre-crash e la catena si spezza qui.
    //
    // Non basta lasciar fare al confronto dei `tMs`: `tMsOffset` è
    // `max(lastTMs, elapsedMs)` e collassa su `lastTMs` in due casi
    // raggiungibili — `startedAt` non parsabile (`?? lastTMs`) e orologio di
    // sistema spostato indietro. In entrambi il primo fix dopo la ripresa
    // cadrebbe a ~1 s dall'ultimo pre-crash, sotto `maxSampleGapMs`, e la
    // corda dell'intero outage (potenzialmente chilometri) verrebbe sommata.
    // `breakChain()` non dipende dall'orologio, che proprio lì è per ipotesi
    // inaffidabile.
    distance.breakChain()

    workout.resume(recovered: recovered)
    attachSensors()
  }

  /// Stato azzerato all'inizio di una sessione (`start`) e di una ripresa
  /// (`resume`). Unico punto: un campo aggiunto qui non può essere dimenticato
  /// in uno dei due percorsi e produrre stato stantio nella sessione ripresa.
  private func resetState() {
    trackPoints = []
    imuWindows = []
    jumps = []
    lastJump = nil
    lastAltM = nil
    lastTMs = 0
    lastFlushTMs = 0
    distance.reset()
    lastFixTMs = nil
    lastFixSpeedMs = nil
    lastFixAccuracyM = nil
    liveNowTMs = 0
    lastLiveSecond = -1
    tMsOffset = 0
    sawBaro = false
    baroStateAnnounced = false
    sampling.reset()
    jumpDetector = JumpDetector()
    imuAggregator = ImuAggregator()
    idleDetector = IdleDetector()
  }

  private func attachSensors() {
    workout.onFailure = { [weak self] error in
      guard let self, self.sensorsRunning else { return }
      self.location.stop()
      self.motion.stop()
      self.sensorsRunning = false
      self.onWorkoutFailure?(error)
    }
    location.onSample = { [weak self] sample in self?.handle(sample) }
    motion.onSample = { [weak self] sample in self?.handle(sample) }
    // N152: ogni sessione (nuova o ripresa) parte a pieno regime — `sampling`
    // è appena stato resettato e i provider possono essere rimasti in eco da
    // una sessione precedente.
    location.setSamplingMode(.full)
    motion.setSamplingMode(.full)
    location.start()
    motion.start()
    sensorsRunning = true
  }

  /// Stacca i sensori: nessun campione entra più nel recorder da qui in poi.
  ///
  /// Review finale (finding 5): va chiamata sul thread su cui i provider CONSEGNANO i campioni (il
  /// main: `startDeviceMotionUpdates(to: .main)` a 50 Hz, idem location) e
  /// PRIMA di spostare `stop()` su un altro thread. `AppModel.stop()` esegue
  /// `recorder.stop()` su un `Task.detached` per non congelare la UI durante
  /// flush ed encode: senza questo distacco preventivo i campioni già in coda
  /// sul main continuerebbero a entrare in `handle(_:)` mentre lo stop muta
  /// gli stessi array (`trackPoints`/`imuWindows`/`jumps`) e flusha lo stesso
  /// `CrashSafeStore` dallo sfondo — accesso esclusivo violato su un Array
  /// Swift, eventi persi da un `buffer.removeAll()` concorrente, righe JSONL
  /// interlacciate.
  ///
  /// Idempotente: `stop()` la richiama e non rispegne i provider due volte.
  public func detachSensors() {
    location.onSample = nil
    motion.onSample = nil
    // `workout.onFailure` resta com'è: la sua closure è già inerte a sensori
    // fermi (`guard self.sensorsRunning`) e HealthKit la invoca da una coda
    // sua, dove scriverla da qui sarebbe una corsa nuova invece che una tolta.
    guard sensorsRunning else { return }
    location.stop()
    motion.stop()
    sensorsRunning = false
  }

  public func stop() throws -> WatchPayload {
    detachSensors()
    workout.end()

    // Salto già atterrato ma non ancora emesso: il detector rinvia
    // l'emissione di 200 ms (finestra di picco dell'impatto) o 300 ms
    // (conferma dell'atterraggio morbido), e chi ferma il workout subito dopo
    // l'atterraggio cade proprio lì. Stesso motivo del flush imu qui sotto, e
    // stesso trattamento del percorso live: collezione in memoria, evento su
    // store (così lo recupera anche il recovery da crash), `lastJump` e
    // `onJump`.
    if let jump = jumpDetector.flush() {
      jumps.append(jump)
      store.append(.jump(jump))
      lastJump = jump
      onJump?(jump)
    }

    // Finestra imu in corso (secondo parziale finale): senza questo flush
    // esplicito andrebbe persa, dato che ImuAggregator la chiude solo al
    // cambio di secondo successivo (che a fine sessione non arriva mai).
    if let w = imuAggregator.flush() {
      imuWindows.append(w)
      store.append(.imu(w))
    }

    try store.flush()

    // Deliberatamente NON instradato attraverso `PayloadAssembler.assemble`
    // (Task 8): qui le collezioni (`trackPoints`/`imuWindows`/`jumps`) sono
    // già accumulate incrementalmente negli stessi punti in cui vengono
    // scritte su `store` (vedi `handle(_:)` sotto) — sono lo specchio esatto
    // degli eventi persistiti, popolate in memoria mentre arrivano.
    // Instradarle attraverso l'assembler richiederebbe rileggere gli eventi
    // dal file (via `CrashSafeStore.recover(fileURL:)`, esporre `fileURL` da
    // `CrashSafeStore`) invece di riusare dati già in memoria: un giro di
    // I/O in più e superficie di rischio aggiuntiva sui test già verdi di
    // questa classe. Le collezioni in sé sono equivalenti; `durationS` NO:
    // qui `lastTMs` è il tMs grezzo dell'ultimo campione location/motion
    // ricevuto (`updateLastTMs`), mentre `PayloadAssembler` lo deriva dal
    // massimo tMs tra gli eventi `.track`/`.imu` *persistiti* — e un
    // `ImuWindow.tMs` è sempre l'inizio (floor al secondo) della finestra
    // chiusa, non l'istante del campione che l'ha chiusa. Se l'ultimo
    // evento utile prima di un ipotetico crash fosse una finestra imu senza
    // un `.track` successivo, `PayloadAssembler` sottostimerebbe `durationS`
    // fino a ~1s rispetto a questo percorso live. Divergenza nota e accettata
    // per il caso di recovery (nessuna sessione live in memoria, solo eventi
    // su disco da un crash: è l'unico caso che ha davvero bisogno
    // dell'assembler, coperto da `AppModel` recovery — un errore di ~1s su
    // `durationS` di una sessione già interrotta da crash non è ritenuto
    // significativo).
    let summary = SessionSummary(id: id, sport: sport, startedAt: startedAt,
                                  durationS: lastTMs / 1000, baroAvailable: sawBaro,
                                  deviceModel: deviceModel)
    return WatchPayload(summary: summary, track: trackPoints,
                         imu: imuWindows, jumpsOnDevice: jumps)
  }

  /// Clock esterno 1 Hz (`AppModel`): alimenta la condizione "nessun fix"
  /// dell'IdleDetector — che per definizione non può arrivare dai campioni — e
  /// tiene vivo il live anche quando entrambi gli stream sensore tacciono (GPS
  /// non ancora agganciato, IMU non disponibile).
  ///
  /// `nowTMs` sta sulla timeline dei PROVIDER, esattamente come i `tMs` dei
  /// campioni: ms trascorsi dall'ultimo avvio dei sensori. Il recorder lo
  /// trasla di `tMsOffset` come fa in `handle`, così chi arma il timer non deve
  /// sapere nulla della timeline della sessione e usa la stessa regola in
  /// avvio e in ripresa (`let start = Date()` subito dopo `start`/`resume`).
  /// Per una sessione nuova la traslazione è 0 e le due timeline coincidono.
  ///
  /// Senza questa simmetria il clock non poteva essere armato dopo un `resume`
  /// (l'avrebbe riportato a 00:00 e avrebbe fatto misurare all'IdleDetector il
  /// silenzio dalla ripresa invece che dall'ultimo fix), e una sessione ripresa
  /// dopo un crash restava senza cronometro a sensori muti (N157).
  public func tick(nowTMs: Int) {
    let tMs = nowTMs + tMsOffset
    if let reason = idleDetector.tick(nowTMs: tMs) { onIdle?(reason) }
    emitLive(nowTMs: tMs)
  }

  /// L'utente ha risposto "continua" al prompt di auto-stop: il detector
  /// riparte da zero, altrimenti resterebbe muto per il resto della sessione.
  public func rearmIdle() { idleDetector.reset() }

  private func handle(_ sample: LocationSample) {
    let tMs = sample.tMs + tMsOffset
    let point = TrackPoint(tMs: tMs, lat: sample.lat, lon: sample.lon,
                            speedMs: sample.speedMs, accuracyM: sample.accuracyM,
                            baroAltM: lastAltM)
    trackPoints.append(point)
    store.append(.track(point))

    distance.add(tMs: tMs, lat: sample.lat, lon: sample.lon,
                 speedMs: sample.speedMs, accuracyM: sample.accuracyM)

    lastFixTMs = tMs
    lastFixSpeedMs = sample.speedMs
    lastFixAccuracyM = sample.accuracyM

    updateLastTMs(tMs)
    emitLive(nowTMs: tMs)

    // N152: il gate di velocità vive qui perché la velocità arriva solo dal
    // GPS. `observe` risponde solo sui cambi, quindi i provider vengono
    // riconfigurati due volte per pausa, non a ogni fix.
    if let mode = sampling.observe(speedMs: sample.speedMs, tMs: tMs) {
      location.setSamplingMode(mode)
      motion.setSamplingMode(mode)
      onSamplingMode?(mode)
    }

    // Il detector vede `tMs` (timeline della sessione), non `sample.tMs`
    // (timeline dei provider, rifondata a 0 da ogni `resume`): `tick(nowTMs:)`
    // è alimentato da un clock esterno sulla timeline della sessione e le due
    // condizioni si confrontano fra loro. Con l'origine dei provider, dopo una
    // ripresa il primo `tick` vedrebbe un buco pari a `tMsOffset` e
    // annuncerebbe "nessun GPS" con il GPS che sta trasmettendo.
    if let reason = idleDetector.observe(
      sample: LocationSample(tMs: tMs, lat: sample.lat, lon: sample.lon,
                             speedMs: sample.speedMs, accuracyM: sample.accuracyM)) {
      onIdle?(reason)
    }

    maybeFlush(tMs)
  }

  private func handle(_ sample: MotionSample) {
    let tMs = sample.tMs + tMsOffset
    // N317: senza lettura barometrica `lastAltM` resta com'era (nil all'inizio
    // della sessione), non torna a 0: uno 0 sarebbe una quota misurata.
    if let alt = sample.altM {
      lastAltM = alt
      sawBaro = true
      announceBaroStateIfNeeded(true)
    }

    if let jump = jumpDetector.add(vertG: sample.vertG, altM: sample.altM, tMs: tMs) {
      jumps.append(jump)
      store.append(.jump(jump))
      lastJump = jump
      onJump?(jump)
    }

    if let window = imuAggregator.add(vertG: sample.vertG, altM: sample.altM, tMs: tMs) {
      imuWindows.append(window)
      store.append(.imu(window))
    }

    updateLastTMs(tMs)
    emitLive(nowTMs: tMs)
    maybeFlush(tMs)
  }

  private func updateLastTMs(_ tMs: Int) {
    if tMs > lastTMs { lastTMs = tMs }
  }

  /// Emette al massimo uno snapshot per secondo di sessione: 50 Hz di IMU non
  /// devono ridisegnare la UI 50 volte (ui-spec §1.7). `liveNowTMs` è
  /// monotono: un campione arretrato non fa tornare indietro il cronometro.
  private func emitLive(nowTMs: Int) {
    liveNowTMs = max(liveNowTMs, nowTMs)
    let second = liveNowTMs / 1000
    guard second != lastLiveSecond else { return }
    lastLiveSecond = second

    // Il conto parte da `tMsOffset`, l'istante di sessione in cui i provider
    // sono stati avviati (0 per una sessione nuova): dopo un `resume` la
    // sessione è già a centinaia di secondi, ma l'altimetro è appena
    // ripartito e ha diritto agli stessi cinque secondi.
    if !sawBaro, liveNowTMs - tMsOffset >= Self.baroVerdictAfterMs {
      announceBaroStateIfNeeded(false)
    }

    let ageMs = lastFixTMs.map { liveNowTMs - $0 }
    let fresh = (ageMs ?? Int.max) <= WatchThresholds.gpsFixStaleAfterMs
    onLive?(LiveSnapshot(
      elapsedS: second,
      speedMs: fresh ? lastFixSpeedMs : nil,
      distanceM: distance.totalM,
      gps: GpsQuality.evaluate(lastFixAgeMs: ageMs, accuracyM: lastFixAccuracyM)))
  }

  private func announceBaroStateIfNeeded(_ available: Bool) {
    guard !baroStateAnnounced else { return }
    baroStateAnnounced = true
    onBaroState?(available)
  }

  private func maybeFlush(_ tMs: Int) {
    guard tMs - lastFlushTMs >= Self.flushIntervalMs else { return }
    // Best-effort: un flush periodico fallito non interrompe la sessione, i
    // dati restano nel buffer e verranno scritti al prossimo flush riuscito
    // (o a stop(), che invece propaga l'errore).
    try? store.flush()
    lastFlushTMs = tMs
  }
}
