import AVFoundation
import Foundation
import Observation

/// Composition root for the app's independent library, edit, render, and playback state.
@MainActor
@Observable
final class StudioCompositionRoot {
    static let shared = StudioCompositionRoot()

    let playback: PlaybackController
    let capabilities: EditorCapabilities
    let editProject: EditingProject
    let libraryStore: MediaLibraryStore
    let renderCoordinator: RenderCoordinator
    let captions: CaptionStore
    let livePreview: LivePreviewCoordinator

    private(set) var canvasSessions: Set<String> = []
    var externalDisplays: Int { playback.route.canvasID == nil ? 0 : 1 }

    func canvas(_ id: String, active: Bool) {
        if active {
            guard canvasSessions.insert(id).inserted else { return }
        } else { canvasSessions.remove(id) }
        if let owner = playback.route.canvasID, !canvasSessions.contains(owner) {
            playback.selectCanvas(canvasSessions.sorted().first)
        } else if active && canvasSessions.count == 1 && playback.route.canvasID == nil &&
                    !playback.prefersNativeRoute && !playback.route.externalVideo && !playback.route.airPlayAudio && !playback.route.mirrored {
            playback.selectCanvas(id, automatic: true)
        }
    }

    func toggleCanvas() {
        playback.selectCanvas(playback.route.canvasID == nil ? canvasSessions.sorted().first : nil)
    }

    private convenience init() {
        let playback = PlaybackController()
        let project = EditingProject()
        let library = MediaLibraryStore(playback: playback)
        library.removeOrphanedPreviewsAtLaunch()
        self.init(playback: playback, library: library, project: project, captions: CaptionStore())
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
