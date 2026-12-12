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

    init() {
        let playback = PlaybackController()
        let project = EditingProject()
        let library = MediaLibraryStore(playback: playback)
        let captions = CaptionStore()
        let livePreview = LivePreviewCoordinator(library: library, project: project, playback: playback)
        self.playback = playback
        editProject = project
        libraryStore = library
        renderCoordinator = RenderCoordinator(library: library, project: project, playback: playback)
        self.captions = captions
        self.livePreview = livePreview
    }

    func importFile(_ url: URL) async {
        guard !renderCoordinator.isExporting && !libraryStore.isImporting && !renderCoordinator.isInspecting else { return }
        let previousSelection = libraryStore.selectedID
        await libraryStore.importFile(url)
        if libraryStore.isLoaded && libraryStore.selectedID != previousSelection {
            if let selectedID = libraryStore.selectedID {
                editProject.load(for: selectedID, duration: libraryStore.duration)
                captions.load(for: selectedID)
                livePreview.refresh()
            }
        }
        else if !libraryStore.isLoaded { editProject.reset(for: 0) }
        if !libraryStore.status.isEmpty { renderCoordinator.status = libraryStore.status }
    }

    func select(_ item: MediaItem) async {
        guard !renderCoordinator.isExporting && !renderCoordinator.isInspecting else { return }
        renderCoordinator.result = nil
        await libraryStore.select(item)
        if libraryStore.isLoaded {
            editProject.load(for: item.id, duration: libraryStore.duration)
            captions.load(for: item.id)
            livePreview.refresh()
        }
        else { editProject.reset(for: 0) }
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
    func generateCaptions() async { await captions.generate(from: libraryStore.sourceURL) }
}
