import WatchKit

/// watchOS rilancia l'app dopo un crash con workout attivo e chiama questo
/// hook (N151): l'AppModel è un singleton di processo esposto da KiteWatchApp.
final class WatchAppDelegate: NSObject, WKApplicationDelegate {
  func handleActiveWorkoutRecovery() {
    KiteWatchApp.sharedModel?.resumeAfterCrash()
  }
}
