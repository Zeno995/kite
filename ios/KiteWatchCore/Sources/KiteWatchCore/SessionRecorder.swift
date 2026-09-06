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

public struct MotionSample: Equatable {
  public let tMs: Int
  public let vertG: Double
  public let altM: Double

  public init(tMs: Int, vertG: Double, altM: Double) {
    self.tMs = tMs; self.vertG = vertG; self.altM = altM
  }
}

public protocol LocationProviding: AnyObject {
  var onSample: ((LocationSample) -> Void)? { get set }
  func start()
  func stop()
}

public protocol MotionProviding: AnyObject {
  var onSample: ((MotionSample) -> Void)? { get set }
  func start()
  func stop()
}

public protocol WorkoutControlling: AnyObject {
  func begin(sport: Sport) throws
  func end()
}

/// Orchestratore di sessione, composto via protocollo sui provider (location/
/// motion/workout): NESSUN import di CoreLocation/CoreMotion/HealthKit qui,
/// le implementazioni reali (thin wrapper) vivono nel target app (ios/KiteWatch/Sensors).
///
/// I `tMs` dei `LocationSample`/`MotionSample` sono per contratto già relativi
/// all'avvio della sessione (i provider reali se ne occupano); il recorder si
/// limita a consumarli.
public final class SessionRecorder {
  private let location: LocationProviding
  private let motion: MotionProviding
  private let workout: WorkoutControlling
  private let store: CrashSafeStore
  private let now: () -> Date

  /// Cadenza di flush confrontando i tMs dei campioni (non wall-clock): niente
  /// Timer per restare testabile in modo deterministico, cfr. contratto §Task6.
  private static let flushIntervalMs = 5000

  private var jumpDetector = JumpDetector()
  private var imuAggregator = ImuAggregator()

  private var id = ""
  private var sport: Sport = .kite
  private var startedAt = ""

  private var trackPoints: [TrackPoint] = []
  private var imuWindows: [ImuWindow] = []
  private var jumps: [Jump] = []

  private var lastAltM: Double?
  private var lastTMs = 0
  private var lastFlushTMs = 0

  private var distanceM: Double = 0
  private var lastLocationTMs: Int?

  public private(set) var lastJump: Jump?
  /// Feedback UI: deve arrivare entro <1s dal salto (spec), qui è sincrono
  /// alla chiamata del detector quindi immediato.
  public var onJump: ((Jump) -> Void)?
  public var onTick: ((_ speedMs: Double, _ distanceM: Double, _ elapsedS: Int) -> Void)?

  public init(location: LocationProviding, motion: MotionProviding,
              workout: WorkoutControlling, store: CrashSafeStore,
              now: @escaping () -> Date = Date.init) {
    self.location = location
    self.motion = motion
    self.workout = workout
    self.store = store
    self.now = now
  }

  public func start(sport: Sport) throws {
    id = UUID().uuidString
    self.sport = sport
    startedAt = Iso8601Millis.format(now())

    trackPoints = []; imuWindows = []; jumps = []
    lastJump = nil
    lastAltM = nil
    lastTMs = 0
    lastFlushTMs = 0
    distanceM = 0
    lastLocationTMs = nil
    jumpDetector = JumpDetector()
    imuAggregator = ImuAggregator()

    try workout.begin(sport: sport)
    store.append(.started(SessionSummaryDraft(id: id, sport: sport, startedAt: startedAt)))

    location.onSample = { [weak self] sample in self?.handle(sample) }
    motion.onSample = { [weak self] sample in self?.handle(sample) }
    location.start()
    motion.start()
  }

  public func stop() throws -> WatchPayload {
    location.stop()
    motion.stop()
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
                                  durationS: lastTMs / 1000)
    return WatchPayload(summary: summary, track: trackPoints,
                         imu: imuWindows, jumpsOnDevice: jumps)
  }

  private func handle(_ sample: LocationSample) {
    let point = TrackPoint(tMs: sample.tMs, lat: sample.lat, lon: sample.lon,
                            speedMs: sample.speedMs, accuracyM: sample.accuracyM,
                            baroAltM: lastAltM)
    trackPoints.append(point)
    store.append(.track(point))

    // Distanza: accumulo speedMs * dt tra fix successivi. Scelta deliberata
    // rispetto a un haversine su lat/lon: più semplice, deterministica nei
    // test e già "smoothed" dal GPS stesso (speed) invece di derivare da
    // coordinate rumorose; sufficiente per il feedback live di onTick (non
    // persistito nel payload).
    if let prev = lastLocationTMs {
      let dtS = Double(sample.tMs - prev) / 1000.0
      if dtS > 0 { distanceM += sample.speedMs * dtS }
    }
    lastLocationTMs = sample.tMs

    updateLastTMs(sample.tMs)
    onTick?(sample.speedMs, distanceM, sample.tMs / 1000)
    maybeFlush(sample.tMs)
  }

  private func handle(_ sample: MotionSample) {
    lastAltM = sample.altM

    if let jump = jumpDetector.add(vertG: sample.vertG, altM: sample.altM, tMs: sample.tMs) {
      jumps.append(jump)
      store.append(.jump(jump))
      lastJump = jump
      onJump?(jump)
    }

    if let window = imuAggregator.add(vertG: sample.vertG, altM: sample.altM, tMs: sample.tMs) {
      imuWindows.append(window)
      store.append(.imu(window))
    }

    updateLastTMs(sample.tMs)
    maybeFlush(sample.tMs)
  }

  private func updateLastTMs(_ tMs: Int) {
    if tMs > lastTMs { lastTMs = tMs }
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
