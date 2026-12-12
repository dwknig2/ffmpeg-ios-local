import SwiftUI
import UIKit
import AVFAudio

@main
@MainActor
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Explicit playback audio session for AVPlayerLayer + route picker, without hidden player controllers.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        return true
    }
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let external = session.role != .windowApplication
        let config = UISceneConfiguration(name: external ? "External Canvas" : "Studio", sessionRole: session.role)
        config.delegateClass = external ? ExternalSceneDelegate.self : StudioSceneDelegate.self
        return config
    }
}

@MainActor
final class StudioSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: StudioView(composition: .shared))
        self.window = window
        window.makeKeyAndVisible()
    }
}

@MainActor
final class ExternalSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var connected = false
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        connected = true
        StudioCompositionRoot.shared.externalDisplays += 1
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: ExternalCanvas(playback: StudioCompositionRoot.shared.playback))
        self.window = window
        window.isHidden = false
    }
    func sceneDidDisconnect(_ scene: UIScene) {
        if connected { StudioCompositionRoot.shared.externalDisplays = max(0, StudioCompositionRoot.shared.externalDisplays - 1) }
        connected = false
        window = nil
    }
}
