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
        let external = session.role == .windowExternalDisplayNonInteractive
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
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-exercise-menus") {
            let project = EditingProject()
            project.ffmpeg.useCustom = true
            window.rootViewController = UIHostingController(rootView: Form {
                AdvancedFFmpegControls(project: project, isFFmpegSelected: true, hasAudio: true, canEditCustomArguments: true,
                    canInspect: false, isInspecting: false, commandPreview: { "" }, engineLog: { "" }, onInspect: {})
            })
        }
        #endif
        window.makeKeyAndVisible()
        #if DEBUG && targetEnvironment(simulator)
        let openEditor = ProcessInfo.processInfo.arguments.contains("-exercise-editor")
        if openEditor || ProcessInfo.processInfo.arguments.contains("-exercise-render") {
            Task { try await self.exerciseRender(openEditor: openEditor) }
        }
        #endif
    }

    #if DEBUG && targetEnvironment(simulator)
    private var editorFixture: URL?
    func sceneDidDisconnect(_ scene: UIScene) {
        if let editorFixture { try? FileManager.default.removeItem(at: editorFixture) }
        editorFixture = nil
    }
    private func exerciseRender(openEditor: Bool) async throws {
        let studio = StudioCompositionRoot.shared
        let name = "ui-\(UUID().uuidString).mp4"
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Media").appendingPathComponent(name)
        defer { if editorFixture == nil { try? FileManager.default.removeItem(at: url) } }
        try await FFmpegService().execute(["-v", "error", "-f", "lavfi", "-i", "testsrc2=size=320x180:rate=12",
            "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000", "-t", openEditor ? "2" : "45",
            "-vf", "setparams=range=limited:color_primaries=bt709:color_trc=bt709:colorspace=bt709",
            "-fps_mode", "passthrough", "-c:v", "libx264", "-threads", "1", "-pix_fmt", "yuv420p",
            "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709", "-color_range", "tv",
            "-c:a", "aac", url.path])
        let item = MediaItem(id: UUID(), filename: name, title: name, imported: Date())
        guard await studio.select(item) else { return }
        await studio.capabilities.waitForChecks()
        if openEditor {
            editorFixture = url
            return
        }
        studio.editProject.reset(for: studio.libraryStore.duration)
        studio.editProject.codec = "H.264"
        studio.editProject.ffmpeg.denoise = "NLMeans"
        _ = await studio.renderCoordinator.export(test: false)
        NSLog("Simulator render ended with %@", studio.renderCoordinator.status)
    }
    #endif
}

@MainActor
final class ExternalSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private let connection = UUID().uuidString
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: ExternalCanvas(playback: StudioCompositionRoot.shared.playback, connection: connection))
        self.window = window
        window.isHidden = false
        sync(scene)
    }
    func sync(_ scene:UIWindowScene) {
        let active = scene.activationState == .foregroundActive || scene.activationState == .foregroundInactive
        StudioCompositionRoot.shared.canvas(connection,active:active,mirrored:scene.screen.mirrored != nil)
    }
    func sceneDidBecomeActive(_ scene:UIScene) {
        if let display = scene as? UIWindowScene { sync(display) }
    }
    func sceneWillEnterForeground(_ scene: UIScene) {
        guard let display = scene as? UIWindowScene else { return }
        StudioCompositionRoot.shared.playback.refresh()
        StudioCompositionRoot.shared.canvas(connection, active:true,mirrored:display.screen.mirrored != nil)
    }
    func sceneDidEnterBackground(_ scene: UIScene) {
        StudioCompositionRoot.shared.canvas(connection, active: false)
    }
    func sceneDidDisconnect(_ scene: UIScene) {
        StudioCompositionRoot.shared.canvas(connection, active: false)
        window = nil
    }
}
