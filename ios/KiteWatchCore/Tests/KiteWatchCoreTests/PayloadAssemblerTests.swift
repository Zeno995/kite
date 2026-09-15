import XCTest
@testable import KiteWatchCore

final class PayloadAssemblerTests: XCTestCase {
  // MARK: sessione completa: summary + tutte le collezioni popolate

  func testAssembleFullSessionMatchesSummaryAndCollections() {
    let draft = SessionSummaryDraft(id: "s1", sport: .wing, startedAt: "2026-08-03T10:00:00.000Z")
    let track = TrackPoint(tMs: 1000, lat: 43, lon: 10, speedMs: 5)
    let imu = ImuWindow(tMs: 2000, vertPeakG: 2.0, vertRmsG: 1.2, baroAltM: 3.0)
    let jump = Jump(tTakeoffMs: 500, airtimeMs: 700, heightM: 1.5, landingPeakG: 3.0)

    let events: [StoreEvent] = [.started(draft), .track(track), .jump(jump), .imu(imu)]
    let payload = PayloadAssembler.assemble(events: events)

    XCTAssertEqual(payload?.summary.id, "s1")
    XCTAssertEqual(payload?.summary.sport, .wing)
    XCTAssertEqual(payload?.summary.startedAt, draft.startedAt)
    XCTAssertEqual(payload?.summary.durationS, 2, "durationS = ultimo tMs osservato (imu, 2000ms) / 1000")
    XCTAssertEqual(payload?.track, [track])
    XCTAssertEqual(payload?.imu, [imu])
    XCTAssertEqual(payload?.jumpsOnDevice, [jump])
  }

  // MARK: caso recovery: sessione interrotta da crash, nessuno "stop" esplicito

  func testAssembleRecoveredPartialSessionWithoutExplicitStop() {
    let draft = SessionSummaryDraft(id: "crash1", sport: .kite, startedAt: "2026-08-03T09:00:00.000Z")
    let events: [StoreEvent] = [
      .started(draft),
      .track(TrackPoint(tMs: 100, lat: 43, lon: 10, speedMs: 4)),
      .track(TrackPoint(tMs: 3400, lat: 43.001, lon: 10.001, speedMs: 5)),
    ]
    let payload = PayloadAssembler.assemble(events: events)

    XCTAssertEqual(payload?.summary.id, "crash1")
    XCTAssertEqual(payload?.summary.durationS, 3, "3400ms troncato, nessuno stop esplicito nel flusso di eventi")
    XCTAssertEqual(payload?.track.count, 2)
  }

  // MARK: nessun .started → nessun summary costruibile

  func testAssembleWithoutStartedReturnsNil() {
    let events: [StoreEvent] = [.track(TrackPoint(tMs: 0, lat: 0, lon: 0, speedMs: 0))]
    XCTAssertNil(PayloadAssembler.assemble(events: events))
  }

  func testAssembleEmptyEventsReturnsNil() {
    XCTAssertNil(PayloadAssembler.assemble(events: []))
  }

  // MARK: .started senza campioni → payload valido ma vuoto (durationS 0)
  //
  // La decisione se valga la pena metterlo in outbox spetta al chiamante
  // (AppModel, che richiede almeno un campione prima di recuperare): qui è
  // solo verificato che l'assembler non lanci/non ritorni nil per questo caso.

  func testAssembleStartedOnlyReturnsEmptyPayloadWithZeroDuration() {
    let draft = SessionSummaryDraft(id: "empty1", sport: .kite, startedAt: "2026-08-03T09:00:00.000Z")
    let payload = PayloadAssembler.assemble(events: [.started(draft)])

    XCTAssertEqual(payload?.summary.durationS, 0)
    XCTAssertEqual(payload?.track, [])
    XCTAssertEqual(payload?.imu, [])
    XCTAssertEqual(payload?.jumpsOnDevice, [])
  }

  func testAssembleDeduplicatesEventsByTimestamp() {
    let draft = SessionSummaryDraft(id: "d", sport: .kite, startedAt: "2026-08-03T09:00:00.000Z")
    let p = TrackPoint(tMs: 100, lat: 43, lon: 10, speedMs: 4)
    let j = Jump(tTakeoffMs: 500, airtimeMs: 700, heightM: 1.5, landingPeakG: 3)
    let w = ImuWindow(tMs: 0, vertPeakG: 1, vertRmsG: 0, baroAltM: 0)
    let payload = PayloadAssembler.assemble(events: [.started(draft), .track(p), .track(p), .jump(j), .jump(j), .imu(w), .imu(w)])
    XCTAssertEqual(payload?.track.count, 1)
    XCTAssertEqual(payload?.jumpsOnDevice.count, 1)
    XCTAssertEqual(payload?.imu.count, 1)
  }

  /// N317: nel percorso di recovery il flag `sawBaro` del recorder live non
  /// esiste più (l'app è morta). Una sola quota fra gli eventi persistiti
  /// dimostra che il barometro stava misurando; nessuna, e le altezze
  /// ricostruite varrebbero tutte 0.
  func testBaroAvailabilityIsDeducedFromThePersistedQuotas() {
    let draft = SessionSummaryDraft(id: "rec", sport: .kite,
                                    startedAt: "2026-08-01T10:30:00.000Z")
    let withoutBaro: [StoreEvent] = [
      .started(draft),
      .track(TrackPoint(tMs: 0, lat: 43, lon: 10, speedMs: 8)),
      .imu(ImuWindow(tMs: 0, vertPeakG: 1.1, vertRmsG: 0.2, baroAltM: nil)),
    ]
    XCTAssertEqual(PayloadAssembler.assemble(events: withoutBaro)?.summary.baroAvailable, false)

    let withImuBaro = withoutBaro + [
      .imu(ImuWindow(tMs: 1000, vertPeakG: 1.1, vertRmsG: 0.2, baroAltM: 3.5)),
    ]
    XCTAssertEqual(PayloadAssembler.assemble(events: withImuBaro)?.summary.baroAvailable, true)

    let withTrackBaro = withoutBaro + [
      .track(TrackPoint(tMs: 1000, lat: 43, lon: 10, speedMs: 8, baroAltM: 3.5)),
    ]
    XCTAssertEqual(PayloadAssembler.assemble(events: withTrackBaro)?.summary.baroAvailable, true)
  }
}
