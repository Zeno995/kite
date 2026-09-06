import XCTest
@testable import KiteWatchCore

final class GenerationGateTests: XCTestCase {
  func testResolveBeforeRegisterDeliversImmediately() {
    let gate = GenerationGate<String>()
    gate.resolve(id: 1, value: "A")

    var received: String?
    gate.register(id: 1) { received = $0 }

    XCTAssertEqual(received, "A")
  }

  func testRegisterBeforeResolveDeliversWhenResolved() {
    let gate = GenerationGate<String>()
    var received: String?
    gate.register(id: 1) { received = $0 }
    XCTAssertNil(received, "non deve consegnare nulla prima del resolve")

    gate.resolve(id: 1, value: "B")
    XCTAssertEqual(received, "B")
  }

  /// Il bug reale corretto in review: un secondo `resolve` per lo stesso id
  /// (es. il timeout di sicurezza dopo che il completion reale è già
  /// arrivato) non deve mai sovrascrivere né richiamare due volte.
  func testSecondResolveForSameIdIsIgnored() {
    let gate = GenerationGate<String>()
    var receivedCount = 0
    var lastValue: String?
    gate.register(id: 1) { value in
      receivedCount += 1
      lastValue = value
    }

    gate.resolve(id: 1, value: "first")
    gate.resolve(id: 1, value: "second")

    XCTAssertEqual(receivedCount, 1)
    XCTAssertEqual(lastValue, "first")
  }

  func testDifferentIdsAreIndependent() {
    let gate = GenerationGate<Int>()
    var receivedForOne: Int?
    var receivedForTwo: Int?
    gate.register(id: 1) { receivedForOne = $0 }
    gate.register(id: 2) { receivedForTwo = $0 }

    gate.resolve(id: 2, value: 200)
    XCTAssertNil(receivedForOne)
    XCTAssertEqual(receivedForTwo, 200)

    gate.resolve(id: 1, value: 100)
    XCTAssertEqual(receivedForOne, 100)
  }

  /// Riproduce esattamente lo scenario N167/N231 della review: una sessione
  /// A (id 1) si risolve; poi una sessione B (id 2, quella che interessa)
  /// non deve mai vedere il risultato di A.
  func testWaiterForNewCycleNeverSeesPreviousCycleResult() {
    let gate = GenerationGate<Int?>()
    gate.resolve(id: 1, value: 111) // workout della sessione precedente (A)

    var receivedForB: Int??
    gate.register(id: 2) { receivedForB = $0 } // sessione corrente (B), ancora vuota
    XCTAssertNil(receivedForB, "B non deve ricevere nulla finché non si risolve id 2")

    gate.resolve(id: 2, value: nil) // B non ha prodotto un workout
    XCTAssertEqual(receivedForB, .some(nil))
  }

  /// Più registrazioni sullo stesso id prima del resolve sono tutte
  /// consegnate (non solo l'ultima).
  func testMultipleRegistrationsBeforeResolveAllFire() {
    let gate = GenerationGate<Int>()
    var a: Int?
    var b: Int?
    gate.register(id: 1) { a = $0 }
    gate.register(id: 1) { b = $0 }

    gate.resolve(id: 1, value: 9)

    XCTAssertEqual(a, 9)
    XCTAssertEqual(b, 9)
  }
}
