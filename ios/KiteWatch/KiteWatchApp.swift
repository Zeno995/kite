import SwiftUI
import KiteWatchCore

@main
struct KiteWatchApp: App {
  @State private var model = AppModel()

  var body: some Scene {
    WindowGroup {
      Group {
        switch model.state {
        case .idle:
          StartView(model: model)
        case .recording:
          InSessionView(model: model)
        case .summary(let payload):
          SummaryView(model: model, payload: payload)
        }
      }
    }
  }
}
