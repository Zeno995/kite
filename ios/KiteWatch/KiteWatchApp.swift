import SwiftUI
import KiteWatchCore

@main
struct KiteWatchApp: App {
  var body: some Scene {
    WindowGroup { Text("Kite v\(KiteWatchCore.schemaVersion)") }
  }
}
