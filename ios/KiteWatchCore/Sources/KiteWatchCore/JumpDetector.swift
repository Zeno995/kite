import Foundation

/// Rilevatore salti in tempo reale su stream 50Hz (vertG totale + quota baro
/// opzionale). Macchina a stati:
/// `riding` → `takeoff` (spike) → `airborne` (caduta libera) → `landing`
/// (finestra di picco dell'impatto) → `Jump`.
///
/// Due contratti che valgono anche per il lato Dart:
/// - `airtimeMs` è il tempo di **volo**: dal primo campione in caduta libera
///   all'atterraggio. La latenza fra lo spike di stacco e l'inizio del
///   freefall (fino a `jumpFreefallWindowMs`) non è hangtime e non va né
///   mostrata né sommata in `total_airtime_s` (N227);
/// - `tTakeoffMs` resta l'istante dello spike: è l'ancora con cui il replay
///   e il refiner si allineano alla traccia GPS e alle finestre IMU.
///   Attenzione: proprio perché `airtimeMs` non include più la latenza,
///   `tTakeoffMs + airtimeMs` **non** è l'istante di atterraggio ma un suo
///   limite inferiore (l'atterraggio arriva fino a `jumpFreefallWindowMs`
///   più tardi). Chi ha bisogno dell'atterraggio deve tenerne conto.
///
/// Chi consuma il detector deve chiamare `flush()` quando lo stream finisce:
/// l'emissione di un salto è rinviata di 200-300 ms rispetto all'atterraggio
/// (finestra di picco / banda assestata) e senza flush l'ultimo salto della
/// sessione si perde.
public struct JumpDetector {
  private enum State {
    case riding
    case takeoff(tMs: Int, baseAlt: Double?)
    case airborne(tMs: Int, tFreefallMs: Int, baseAlt: Double?, maxAlt: Double?,
                  settledSinceMs: Int?, peakG: Double)
    case landing(tMs: Int, tFreefallMs: Int, tLandingMs: Int,
                 baseAlt: Double?, maxAlt: Double?, peakG: Double)
  }

  private var state: State = .riding

  /// Candidati buttati via perché il "volo" superava `jumpMaxAirtimeMs`.
  /// Esiste per rendere lo scarto osservabile (test e diagnostica di field
  /// test) invece che silenzioso: il payload non cambia forma.
  public private(set) var rejectedOverMaxAirtimeCount = 0

  public init() {}

  public mutating func add(vertG: Double, altM: Double?, tMs: Int) -> Jump? {
    switch state {
    case .riding:
      if vertG >= WatchThresholds.jumpTakeoffPeakG {
        state = .takeoff(tMs: tMs, baseAlt: altM)
      }
      return nil

    case .takeoff(let t0, let baseAlt):
      if tMs - t0 > WatchThresholds.jumpFreefallWindowMs {
        state = .riding // spike senza freefall in finestra: non era uno stacco
      } else if vertG <= WatchThresholds.jumpFreefallMaxG {
        state = .airborne(tMs: t0, tFreefallMs: tMs, baseAlt: baseAlt, maxAlt: altM,
                          settledSinceMs: nil, peakG: vertG)
      }
      return nil

    case .airborne(let t0, let tFree, let baseAlt, let maxAlt, let settledSince, let peakG):
      // `nil` propaga: se manca una delle due quote l'altezza non è
      // misurabile e vale 0 — il consumatore la scarta via
      // `SessionSummary.baroAvailable == false`, non la mostra.
      let newMax: Double? = [maxAlt, altM].compactMap { $0 }.max()
      let newPeak = max(peakG, vertG)
      if tMs - tFree > WatchThresholds.jumpMaxAirtimeMs {
        rejectedOverMaxAirtimeCount += 1
        state = .riding
        return nil
      }
      if vertG >= WatchThresholds.jumpLandingMinPeakG {
        // Non si chiude qui: il campione di attraversamento non è il picco.
        state = .landing(tMs: t0, tFreefallMs: tFree, tLandingMs: tMs,
                         baseAlt: baseAlt, maxAlt: newMax, peakG: newPeak)
        return nil
      }
      // Atterraggio morbido (< jumpLandingMinPeakG): il carico torna stabile
      // attorno a 1 g e ci resta. Senza questa uscita il salto restava "in
      // aria" fino al prossimo colpo di chop o veniva scartato dal cap.
      let settled = abs(vertG - 1.0) <= WatchThresholds.jumpSettledBandG
      let since: Int? = settled ? (settledSince ?? tMs) : nil
      if let since, tMs - since >= WatchThresholds.jumpSettledMs {
        state = .riding
        return makeJump(t0: t0, tFreefall: tFree, tLanding: since,
                        baseAlt: baseAlt, maxAlt: newMax, peakG: newPeak)
      }
      state = .airborne(tMs: t0, tFreefallMs: tFree, baseAlt: baseAlt, maxAlt: newMax,
                        settledSinceMs: since, peakG: newPeak)
      return nil

    case .landing(let t0, let tFree, let tLanding, let baseAlt, let maxAlt, let peakG):
      // La quota non si aggiorna più: il rider è sull'acqua, ogni salita
      // barometrica da qui in poi è deriva, non salto.
      let newPeak = max(peakG, vertG)
      if tMs - tLanding < WatchThresholds.jumpLandingPeakWindowMs {
        state = .landing(tMs: t0, tFreefallMs: tFree, tLandingMs: tLanding,
                         baseAlt: baseAlt, maxAlt: maxAlt, peakG: newPeak)
        return nil
      }
      state = .riding
      return makeJump(t0: t0, tFreefall: tFree, tLanding: tLanding,
                      baseAlt: baseAlt, maxAlt: maxAlt, peakG: newPeak)
    }
  }

  /// Chiude il salto rimasto in sospeso quando lo stream finisce (fine
  /// sessione), come `ImuAggregator.flush()` fa con il secondo parziale.
  /// Serve perché l'emissione è **rinviata**: dopo l'atterraggio il detector
  /// aspetta ancora `jumpLandingPeakWindowMs` (200 ms) per trovare il massimo
  /// dell'impatto, o `jumpSettledMs` (300 ms) per confermare un atterraggio
  /// morbido. Il rider che atterra l'ultimo salto e ferma subito il workout
  /// cade esattamente in quei millisecondi: senza flush quel salto non
  /// esisterebbe da nessuna parte (né payload, né `.jump` su store, né
  /// `onJump`).
  ///
  /// Emette solo se l'atterraggio è già stato osservato:
  /// - `.landing`: l'impatto c'è, manca solo il resto della finestra di picco
  ///   — si emette con il massimo visto finora;
  /// - `.airborne` con un assestamento già iniziato: il carico è tornato
  ///   nella banda attorno a 1 g, cioè il rider è di nuovo sull'acqua; si
  ///   emette con `tLanding` = primo campione assestato, la stessa ancora
  ///   dell'uscita normale;
  /// - `.riding`, `.takeoff`, e `.airborne` senza nemmeno un campione
  ///   assestato: nessun atterraggio osservato, quindi nessun airtime
  ///   misurabile. Inventarne uno sarebbe un numero non misurato.
  ///
  /// I gate restano quelli di `makeJump` (`jumpMinAirtimeMs`), quindi il
  /// flush non fa passare candidati che lo stream normale avrebbe scartato.
  public mutating func flush() -> Jump? {
    let pending = state
    state = .riding
    switch pending {
    case .riding, .takeoff:
      return nil
    case .airborne(let t0, let tFree, let baseAlt, let maxAlt, let settledSince, let peakG):
      guard let since = settledSince else { return nil }
      return makeJump(t0: t0, tFreefall: tFree, tLanding: since,
                      baseAlt: baseAlt, maxAlt: maxAlt, peakG: peakG)
    case .landing(let t0, let tFree, let tLanding, let baseAlt, let maxAlt, let peakG):
      return makeJump(t0: t0, tFreefall: tFree, tLanding: tLanding,
                      baseAlt: baseAlt, maxAlt: maxAlt, peakG: peakG)
    }
  }

  private func makeJump(t0: Int, tFreefall: Int, tLanding: Int,
                        baseAlt: Double?, maxAlt: Double?, peakG: Double) -> Jump? {
    let airtime = tLanding - tFreefall
    guard airtime >= WatchThresholds.jumpMinAirtimeMs else { return nil }
    let height: Double
    if let base = baseAlt, let peak = maxAlt {
      height = max(0, peak - base)
    } else {
      height = 0
    }
    return Jump(tTakeoffMs: t0, airtimeMs: airtime, heightM: height, landingPeakG: peakG)
  }
}
