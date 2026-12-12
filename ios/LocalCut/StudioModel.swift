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

    var player: AVPlayer { playback.player }
    var library: [MediaItem] { libraryStore.items }
    var selectedID: UUID? { libraryStore.selectedID }
    var importing: Bool { libraryStore.isImporting }
    var loaded: Bool { libraryStore.isLoaded }
    var appleExportAvailable: Bool { libraryStore.appleExportAvailable }
    var duration: Double { editProject.duration }
    var start: Double { get { editProject.start } set { editProject.start = newValue } }
    var end: Double { get { editProject.end } set { editProject.end = newValue } }
    var crop: CropMode { get { editProject.crop } set { editProject.crop = newValue } }
    var cropPosition: Double { get { editProject.cropPosition } set { editProject.cropPosition = newValue } }
    var codec: String { get { editProject.codec } set { editProject.codec = newValue } }
    var exportEngine: String { get { editProject.exportEngine } set { editProject.exportEngine = newValue } }
    var ffmpeg: FFmpegOptions { get { editProject.ffmpeg } set { editProject.ffmpeg = newValue } }
    var livePreviewSettings: LivePreviewSettings {
        LivePreviewSettings(crop: crop, cropPosition: cropPosition, exportEngine: exportEngine, options: ffmpeg)
    }
    var engineLog: String { renderCoordinator.engineLog }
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
        guard !exporting && !importing && !inspecting else { return }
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
        editProject.markStart(at: player.currentTime().seconds)
    }

    func markEnd() {
        guard playback.selection == .source else {
            status = "Select Source in playback before marking trim points."
            return
        }
        editProject.markEnd(at: player.currentTime().seconds)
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
    var commandPreview: String { renderCoordinator.commandPreview }
    func inspectFFmpeg() async { await renderCoordinator.inspectFFmpeg() }
}
