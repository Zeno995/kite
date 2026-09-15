import SwiftUI
import KiteWatchCore

@main
struct KiteWatchApp: App {
  @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var delegate
  @State private var model: AppModel
  /// Riferimento di processo all'unico AppModel: serve al delegate di sistema
  /// (`handleActiveWorkoutRecovery`, N151), che vive fuori dalla gerarchia
  /// delle view. `weak`: la proprietà di `model` resta di `@State`.
  static private(set) weak var sharedModel: AppModel?

  init() {
    let m = AppModel()
    _model = State(initialValue: m)
    Self.sharedModel = m
  }

  var body: some Scene {
    WindowGroup {
      Group {
        switch model.state {
        case .idle:
          StartView(model: model)
        case .requestingPermissions:
          ProgressView("Permessi…")
        case .recording:
          InSessionView(model: model)
        case .saving:
          ProgressView("Salvataggio…")
        case .summary(let payload):
          SummaryView(model: model, payload: payload)
        }
      }
    }
  }
}
