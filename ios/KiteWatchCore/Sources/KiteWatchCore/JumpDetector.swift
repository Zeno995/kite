import Foundation

/// Rilevatore salti in tempo reale su stream 50Hz (vertG totale + quota baro).
/// Macchina a stati:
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
public struct JumpDetector {
  private enum State {
    case riding
    case takeoff(tMs: Int, baseAlt: Double)
    case airborne(tMs: Int, tFreefallMs: Int, baseAlt: Double, maxAlt: Double,
                  settledSinceMs: Int?, peakG: Double)
    case landing(tMs: Int, tFreefallMs: Int, tLandingMs: Int,
                 baseAlt: Double, maxAlt: Double, peakG: Double)
  }

  private var state: State = .riding

  /// Candidati buttati via perché il "volo" superava `jumpMaxAirtimeMs`.
  /// Esiste per rendere lo scarto osservabile (test e diagnostica di field
  /// test) invece che silenzioso: il payload non cambia forma.
  public private(set) var rejectedOverMaxAirtimeCount = 0

  public init() {}

  public mutating func add(vertG: Double, altM: Double, tMs: Int) -> Jump? {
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
      let newMax = max(maxAlt, altM)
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

  private func makeJump(t0: Int, tFreefall: Int, tLanding: Int,
                        baseAlt: Double, maxAlt: Double, peakG: Double) -> Jump? {
    let airtime = tLanding - tFreefall
    guard airtime >= WatchThresholds.jumpMinAirtimeMs else { return nil }
    return Jump(tTakeoffMs: t0, airtimeMs: airtime,
                heightM: max(0, maxAlt - baseAlt), landingPeakG: peakG)
  }
}
