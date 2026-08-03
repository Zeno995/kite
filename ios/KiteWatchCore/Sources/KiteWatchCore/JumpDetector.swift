import Foundation

/// Rilevatore salti in tempo reale su stream 50Hz (vertG totale + quota baro).
/// Macchina a stati: riding → takeoff (spike) → airborne (freefall) → Jump all'atterraggio.
public struct JumpDetector {
  private enum State {
    case riding
    case takeoff(tMs: Int, baseAlt: Double)
    case airborne(tMs: Int, baseAlt: Double, maxAlt: Double)
  }

  private var state: State = .riding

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
        state = .airborne(tMs: t0, baseAlt: baseAlt, maxAlt: altM)
      }
      return nil

    case .airborne(let t0, let baseAlt, let maxAlt):
      let newMax = max(maxAlt, altM)
      let airtime = tMs - t0
      if airtime > WatchThresholds.jumpMaxAirtimeMs {
        state = .riding
        return nil
      }
      if vertG >= WatchThresholds.jumpLandingMinPeakG {
        state = .riding
        guard airtime >= WatchThresholds.jumpMinAirtimeMs else { return nil }
        return Jump(tTakeoffMs: t0, airtimeMs: airtime,
                    heightM: max(0, newMax - baseAlt), landingPeakG: vertG)
      }
      state = .airborne(tMs: t0, baseAlt: baseAlt, maxAlt: newMax)
      return nil
    }
  }
}
