import AVFoundation
import Foundation
import Observation

/// Composition root for the app's independent library, edit, render, and playback state.
@MainActor
@Observable
final class StudioCompositionRoot {
    static let shared = StudioCompositionRoot()

    let playback: PlaybackController
    let editProject: EditingProject
    let libraryStore: MediaLibraryStore
    let renderCoordinator: RenderCoordinator
    let captions: CaptionStore
    let livePreview: LivePreviewCoordinator

    var externalDisplays = 0 { didSet { playback.setCanvasConnected(externalDisplays > 0) } }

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
        renderCoordinator = RenderCoordinator(library: library, project: project, playback: playback)
        self.captions = captions
        self.livePreview = livePreview
    }

    func importFile(_ url: URL) async {
        guard !renderCoordinator.isExporting && !libraryStore.isImporting && !libraryStore.isLoading && !renderCoordinator.isInspecting else { return }
        await libraryStore.importFile(url, onBegin: beginSelection, onCommit: commitSelection)
        renderCoordinator.status = libraryStore.status
    }

    @discardableResult
    func select(_ item: MediaItem) async -> Bool {
        guard !renderCoordinator.isExporting && !renderCoordinator.isInspecting && !libraryStore.isImporting else { return false }
        let current = await libraryStore.select(item, onBegin: beginSelection, onCommit: commitSelection)
        if current { renderCoordinator.status = libraryStore.status }
        return current
    }

    private func beginSelection(_ selection: MediaSelection) {
        guard libraryStore.currentSelection == selection else { return }
        renderCoordinator.result = nil
        editProject.reset(for: 0)
        captions.clearSelection()
        livePreview.refresh()
    }

    private func commitSelection(_ selection: MediaSelection) {
        guard libraryStore.currentSelection == selection, libraryStore.isLoaded else { return }
        editProject.load(for: selection.mediaID, duration: libraryStore.duration)
        captions.load(for: selection.mediaID)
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
        editProject.resetCurrentRecipe()
        livePreview.refresh()
    }
    func generateCaptions() async {
        guard libraryStore.isLoaded, !libraryStore.isLoading, !libraryStore.isImporting else { return }
        await captions.generate(from: libraryStore.sourceURL)
    }
}
