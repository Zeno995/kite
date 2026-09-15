import Foundation

/// Correla un produttore asincrono a chiave intera (una singola callback che
/// arriverà più tardi, identificata da un id monotono assegnato al momento
/// giusto dal chiamante) con un consumatore che vuole il risultato di UN id
/// preciso — mai "l'ultimo risultato arrivato", che può ancora appartenere a
/// un ciclo precedente se quello che interessa non si è ancora concluso.
///
/// Nato per correggere un bug reale (review E3.6, round 1):
/// `WorkoutController.discardLastWorkout()` leggeva un `HKWorkout?`
/// condiviso subito dopo aver innescato la chiusura HealthKit della sessione
/// corrente, ma quella chiusura è asincrona — il campo condiviso conteneva
/// ancora il workout della sessione PRECEDENTE, portando a cancellare quella
/// sbagliata. `GenerationGate` rende esplicito "il risultato di QUALE ciclo"
/// si vuole, gestendo simmetricamente sia l'arrivo prima della richiesta sia
/// la richiesta prima dell'arrivo.
///
/// Non thread-safe di per sé (nessun lock interno): il chiamante deve
/// serializzare `resolve`/`await` sulla stessa coda (`WorkoutController` usa
/// la coda main per entrambi). Isolato in `KiteWatchCore` — nessuna
/// dipendenza da HealthKit o da altro framework di piattaforma — per essere
/// testabile con `swift test`.
public final class GenerationGate<T> {
  private enum Slot {
    case pending([(T) -> Void])
    case resolved(T)
  }

  private var slots: [Int: Slot] = [:]

  public init() {}

  /// Registra il risultato per `id`. Vince il primo `resolve` per un dato
  /// `id`: un arrivo tardivo duplicato (es. un timeout di sicurezza dopo che
  /// il completion reale è già arrivato, o viceversa) è ignorato — mai un
  /// valore stantio sovrascrive quello già consegnato, e chi era in attesa
  /// non viene mai richiamato due volte.
  public func resolve(id: Int, value: T) {
    switch slots[id] {
    case .resolved:
      return
    case .pending(let callbacks):
      slots[id] = .resolved(value)
      for callback in callbacks { callback(value) }
    case nil:
      slots[id] = .resolved(value)
    }
  }

  /// Consegna subito il risultato di `id` se è già arrivato (e libera la
  /// entry), altrimenti registra `then` per quando `resolve(id:value:)`
  /// arriverà. Pensato per un solo consumatore per `id` (uso reale:
  /// `WorkoutController` interroga il ciclo di una sessione esattamente una
  /// volta) — più registrazioni sullo stesso `id` sono comunque supportate
  /// finché non è ancora stato consumato. (Nome `register`, non `await`:
  /// `await` è una keyword del linguaggio, inutilizzabile come identificatore
  /// di metodo senza backtick e comunque fuorviante accanto a un vero
  /// `await` di Swift Concurrency.)
  public func register(id: Int, then: @escaping (T) -> Void) {
    switch slots[id] {
    case .resolved(let value):
      slots.removeValue(forKey: id)
      then(value)
    case .pending(let callbacks):
      slots[id] = .pending(callbacks + [then])
    case nil:
      slots[id] = .pending([then])
    }
  }
}
