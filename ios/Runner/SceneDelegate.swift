import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  /// N154: con `UIApplicationSceneManifest` dichiarato (Runner/Info.plist)
  /// `applicationDidBecomeActive` sull'AppDelegate non viene MAI chiamato.
  /// Il drain al ritorno in foreground — file spoolati mentre l'engine non
  /// era pronto, o consegne fallite in modo transitorio — vive qui.
  override func sceneDidBecomeActive(_ scene: UIScene) {
    super.sceneDidBecomeActive(scene)
    (UIApplication.shared.delegate as? AppDelegate)?.drainInbox()
  }
}
