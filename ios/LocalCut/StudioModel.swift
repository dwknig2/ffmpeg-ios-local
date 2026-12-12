import AVFoundation
import Foundation
import Observation

/// Composition root for the app's independent library, edit, render, and playback state.
/// Views use this facade while feature screens migrate to their focused stores.
@MainActor
@Observable
final class StudioModel {
    static let shared = StudioModel()

    let playback: PlaybackController
    let editProject: EditingProject
    let libraryStore: MediaLibraryStore
    let renderCoordinator: RenderCoordinator
    let captions: CaptionStore
    let livePreview: LivePreviewCoordinator

    var loaded: Bool { libraryStore.isLoaded }
    var appleExportAvailable: Bool { libraryStore.appleExportAvailable }
    var exportEngine: String { get { editProject.exportEngine } set { editProject.exportEngine = newValue } }
    var livePreviewSettings: LivePreviewSettings {
        LivePreviewSettings(crop: editProject.crop, cropPosition: editProject.cropPosition,
                            exportEngine: exportEngine, options: editProject.ffmpeg)
    }
    var inspecting: Bool { renderCoordinator.isInspecting }
    var sourceInfo: String { libraryStore.sourceInfo }
    var status: String {
        get { renderCoordinator.status }
        set { renderCoordinator.status = newValue }
    }
    var exporting: Bool { renderCoordinator.isExporting }
    var progress: Float { renderCoordinator.progress }
    var result: URL? {
        get { renderCoordinator.result }
        set { renderCoordinator.result = newValue }
    }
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
        guard !exporting && !libraryStore.isImporting && !inspecting else { return }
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
        if !libraryStore.status.isEmpty { status = libraryStore.status }
    }

    func select(_ item: MediaItem) async {
        guard !exporting && !inspecting else { return }
        result = nil
        await libraryStore.select(item)
        if libraryStore.isLoaded {
            editProject.load(for: item.id, duration: libraryStore.duration)
            captions.load(for: item.id)
            livePreview.refresh()
        }
        else { editProject.reset(for: 0) }
        status = libraryStore.status
    }

    func markStart() {
        guard playback.selection == .source else {
            status = "Select Source in playback before marking trim points."
            return
        }
        editProject.markStart(at: playback.player.currentTime().seconds)
    }

    func markEnd() {
        guard playback.selection == .source else {
            status = "Select Source in playback before marking trim points."
            return
        }
        editProject.markEnd(at: playback.player.currentTime().seconds)
    }

    @discardableResult
    func export(test: Bool) async -> URL? { await renderCoordinator.export(test: test) }
    func cancelExport() { renderCoordinator.cancel() }
    func resetEdits() {
        guard loaded && !exporting && !inspecting else { return }
        editProject.resetCurrentRecipe()
        livePreview.refresh()
    }
    func refreshLivePreview() { livePreview.refresh() }
    func generateCaptions() async { await captions.generate(from: libraryStore.sourceURL) }
}
