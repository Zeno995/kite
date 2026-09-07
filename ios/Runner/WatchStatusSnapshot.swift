import Foundation
import WatchConnectivity

/// Fotografia dello stato `WCSession` verso Dart (C1). Tipo a parte, così la
/// forma del map sul canale è dichiarata in un posto solo.
struct WatchStatusSnapshot: Equatable {
  let supported: Bool
  let isPaired: Bool
  let isWatchAppInstalled: Bool
  let activationState: String

  static let unsupported = WatchStatusSnapshot(
    supported: false, isPaired: false, isWatchAppInstalled: false, activationState: "notActivated")

  var asDictionary: [String: Any] {
    [
      "supported": supported,
      "isPaired": isPaired,
      "isWatchAppInstalled": isWatchAppInstalled,
      "activationState": activationState,
    ]
  }

  static func name(of state: WCSessionActivationState) -> String {
    switch state {
    case .notActivated: return "notActivated"
    case .inactive: return "inactive"
    case .activated: return "activated"
    @unknown default: return "unknown"
    }
  }
}
