import AVFoundation
import Foundation
import Observation
import UIKit

/// Composition root for the app's independent library, edit, render, and playback state.
@MainActor
@Observable
final class StudioCompositionRoot {
    static let shared = StudioCompositionRoot()

    let session = DiagnosticSession()
    let playback: PlaybackController
    let capabilities: EditorCapabilities
    let editProject: EditingProject
    let libraryStore: MediaLibraryStore
    let renderCoordinator: RenderCoordinator
    let captions: CaptionStore
    let livePreview: LivePreviewCoordinator

    private(set) var canvasSessions: Set<String> = []
    var externalDisplays: Int { playback.route.canvasID == nil ? 0 : 1 }

    enum Destination:String { case automatic, device, independent, airPlay }
    private(set) var preferred = Destination.automatic
    private(set) var mirroredSessions:Set<String> = []
    @ObservationIgnored private var preferences:UserDefaults?

    var displayReport:[String:String] {
        ["preference":preferred.rawValue,"actual":playback.route.label,"canvas":playback.route.canvasID ?? "none",
         "independent":canvasSessions.sorted().joined(separator:","),
         "mirrored":mirroredSessions.sorted().joined(separator:","),
         "airPlayAudio":String(playback.route.airPlayAudio),"externalVideo":String(playback.route.externalVideo),
         "systemMirroring":String(playback.route.mirrored)]
    }

    func canvas(_ id:String,active:Bool,mirrored:Bool = false) {
        if active && mirrored { mirroredSessions.insert(id) } else { mirroredSessions.remove(id) }
        if active && !mirrored { canvasSessions.insert(id) } else { canvasSessions.remove(id) }
        reconcileDestination()
    }

    private func reconcileDestination() {
        let route = playback.route
        let candidate = route.canvasID.flatMap { canvasSessions.contains($0) ? $0 : nil } ?? canvasSessions.sorted().first
        let automatic = preferred == .automatic
        let available = !route.mirrored && !playback.prefersNativeRoute &&
            (preferred == .independent || (automatic && !route.externalVideo && !route.airPlayAudio))
        let selected = available ? candidate : nil
        if route.canvasID != selected { playback.selectCanvas(selected,automatic:automatic) }
    }

    func destination(_ value:Destination) {
        preferred = value
        preferences?.set(value.rawValue,forKey:"LocalCut.destination")
        if value == .airPlay { playback.prepareNativeRoute(); return }
        playback.clearNativePreference()
        playback.selectCanvas(value == .independent && !playback.route.mirrored ? canvasSessions.sorted().first : nil)
        if value == .device { playback.player.allowsExternalPlayback = false }
        reconcileDestination()
    }

    func toggleCanvas() { destination(playback.route.canvasID == nil ? .independent : .device) }

    func refreshDisplays() {
        playback.refresh()
        for scene in UIApplication.shared.connectedScenes where scene.session.role == .windowExternalDisplayNonInteractive {
            guard let scene = scene as? UIWindowScene, let delegate = scene.delegate as? ExternalSceneDelegate else { continue }
            delegate.sync(scene)
        }
        reconcileDestination()
    }

    private convenience init() {
        let playback = PlaybackController()
        let project = EditingProject()
        let library = MediaLibraryStore(playback: playback)
        library.removeOrphanedPreviewsAtLaunch()
        self.init(playback: playback, library: library, project: project, captions: CaptionStore())
        preferences = .standard
        if let key = preferences?.string(forKey:"LocalCut.destination"), let prior = Destination(rawValue:key) {
            destination(prior)
        }
    }

    init(playback: PlaybackController, library: MediaLibraryStore,
         project: EditingProject, captions: CaptionStore) {
        let livePreview = LivePreviewCoordinator(library: library, project: project, playback: playback)
        self.playback = playback
        editProject = project
        libraryStore = library
        let editor = EditorCapabilities(library: library, project: project)
        capabilities = editor
        renderCoordinator = RenderCoordinator(library: library, project: project, playback: playback, capabilities: editor)
        renderCoordinator.sampleValidation = .quick
        self.captions = captions
        self.livePreview = livePreview
        renderCoordinator.session = session
        playback.routeNotification = { [weak self] in self?.refreshDisplays() }
        playback.pickerPresented = { [weak self] in
            self?.preferred = .airPlay
            self?.preferences?.set(Destination.airPlay.rawValue,forKey:"LocalCut.destination")
        }
    }

    func importPhoto(load: () async throws -> PhotosMovie?) async {
        guard !renderCoordinator.isExporting, !renderCoordinator.isInspecting else { return }
        await libraryStore.importPhoto(load: load, onBegin: beginSelection, onCommit: commitSelection)
        renderCoordinator.status = libraryStore.status
    }

    func importFile(_ url: URL) async {
        guard !renderCoordinator.isExporting && !libraryStore.isImporting && !libraryStore.isLoading && !renderCoordinator.isInspecting else { return }
        await libraryStore.importFile(url, onBegin: beginSelection, onCommit: commitSelection)
        renderCoordinator.status = libraryStore.status
    }

    @discardableResult
    func select(_ item: MediaItem, allowCompatibility: Bool = false) async -> Bool {
        guard !renderCoordinator.isExporting && !renderCoordinator.isInspecting && !libraryStore.isImporting else { return false }
        let current = await libraryStore.select(item, allowCompatibility: allowCompatibility, onBegin: beginSelection, onCommit: commitSelection)
        if current { renderCoordinator.status = libraryStore.status }
        return current
    }

    private func beginSelection(_ selection: MediaSelection) {
        guard libraryStore.currentSelection == selection else { return }
        FrameStudy.Cache.shared.clear()
        livePreview.previewBypass = false
        livePreview.comparing = false
        capabilities.invalidate()
        renderCoordinator.result = nil
        editProject.reset(for: 0)
        captions.clearSelection()
        livePreview.refresh()
    }

    private func commitSelection(_ selection: MediaSelection) {
        guard libraryStore.currentSelection == selection, libraryStore.isLoaded else { return }
        editProject.load(for: selection.mediaID, duration: libraryStore.duration)
        editProject.beginDraft()
        captions.load(for: selection.mediaID)
        capabilities.refresh()
        livePreview.refresh()
        renderCoordinator.status = libraryStore.status
    }

    func markStart() {
        guard playback.selection == .source else {
            renderCoordinator.status = "Select Source in playback before marking trim points."
            return
        }
        editProject.markStart(at: playback.player.currentTime().seconds)
    }

    func markEnd() {
        guard playback.selection == .source else {
            renderCoordinator.status = "Select Source in playback before marking trim points."
            return
        }
        editProject.markEnd(at: playback.player.currentTime().seconds)
    }

    func resetEdits() {
        guard libraryStore.isLoaded && !renderCoordinator.isExporting && !renderCoordinator.isInspecting else { return }
        NativeOutput.configure(capabilities.choices,reset:true)
        livePreview.refresh()
    }
    func generateCaptions() async {
        guard libraryStore.isLoaded, !libraryStore.isLoading, !libraryStore.isImporting else { return }
        await captions.generate(from: libraryStore.sourceURL)
    }
}
