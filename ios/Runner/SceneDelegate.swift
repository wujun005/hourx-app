import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    // With UIScene, a cold launch delivers URLs here, before Dart may be listening.
    if let app = UIApplication.shared.delegate as? AppDelegate {
      for context in connectionOptions.urlContexts {
        if app.receiveReferral(context.url) { break }
      }
    }
    super.scene(scene, willConnectTo: session, options: connectionOptions)
  }

  override func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
    let app = UIApplication.shared.delegate as? AppDelegate
    let remaining = contexts.filter { app?.receiveReferral($0.url) != true }
    if !remaining.isEmpty {
      super.scene(scene, openURLContexts: remaining)
    }
  }
}
