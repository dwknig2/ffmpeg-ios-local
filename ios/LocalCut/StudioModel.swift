import AVFoundation
import Combine
import Foundation
import UIKit

struct MediaItem: Codable, Identifiable {
    let id: UUID
    let filename: String
    let title: String
    let imported: Date
}

enum StudioError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case let .message(text) = self { return text }; return nil }
}

@MainActor
final class StudioModel: ObservableObject {
    static let shared = StudioModel()
    let player = AVPlayer()
    @Published var library: [MediaItem] = []
    @Published var selectedID: UUID?
    @Published var importing = false
    @Published var loaded = false
    @Published var duration: Double = 0
    @Published var start: Double = 0
    @Published var end: Double = 0
    @Published var crop: CropMode = .original
    @Published var cropPosition: Double = 0.5
    @Published var codec = "HEVC"
    @Published var sourceInfo = "Import a recording to begin."
    @Published var status = "Ready"
    @Published var exporting = false
    @Published var progress: Float = 0
    @Published var result: URL?
    @Published var externalDisplays = 0
    private var asset: AVURLAsset?
    private var selectionToken = UUID()
    private var exporter: AVAssetExportSession?
    private var progressTask: Task<Void, Never>?
    private let storage: URL
    private let manifest: URL

    init() {
        storage = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Media", isDirectory: true)
        manifest = storage.appendingPathComponent("library.json")
        do {
            try FileManager.default.createDirectory(at: storage, withIntermediateDirectories: true)
            if let data = try? Data(contentsOf: manifest) { library = try JSONDecoder().decode([MediaItem].self, from: data) }
        } catch { status = "Library setup: \(error.localizedDescription)" }
        player.allowsExternalPlayback = false // A separate app scene owns the external canvas.
    }

    func importFile(_ url: URL) async {
        guard !exporting && !importing else { return }
        importing = true
        defer { importing = false }
        status = "Copying recording into the library…"
        let filename = UUID().uuidString + "." + (url.pathExtension.isEmpty ? "mov" : url.pathExtension)
        let destination = storage.appendingPathComponent(filename)
        do {
            try await Task.detached(priority: .userInitiated) {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                var coordinationError: NSError?
                var copyError: Error?
                NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { source in
                    do { try FileManager.default.copyItem(at: source, to: destination) } catch { copyError = error }
                }
                if let error = coordinationError ?? (copyError as NSError?) { throw error }
            }.value
            let item = MediaItem(id: UUID(), filename: filename, title: url.lastPathComponent, imported: Date())
            var updated = library
            updated.insert(item, at: 0)
            do { try JSONEncoder().encode(updated).write(to: manifest, options: .atomic) }
            catch { try? FileManager.default.removeItem(at: destination); throw error }
            library = updated
            await select(item)
        } catch { status = "Import failed: \(error.localizedDescription)" }
    }

    func select(_ item: MediaItem) async {
        guard !exporting else { return }
        let token = UUID(); selectionToken = token
        selectedID = item.id; loaded = false; result = nil
        player.pause(); player.replaceCurrentItem(with: nil)
        let next = AVURLAsset(url: storage.appendingPathComponent(item.filename))
        asset = nil
        status = "Reading recording…"
        do {
            let time = try await next.load(.duration)
            guard token == selectionToken else { return }
            guard time.seconds.isFinite && time.seconds > 0 else { throw StudioError.message("No finite playable duration.") }
            let tracks = try await next.loadTracks(withMediaType: .video)
            guard let track = tracks.first else { throw StudioError.message("This first version requires a video track.") }
            let natural = try await track.load(.naturalSize)
            let preferred = try await track.load(.preferredTransform)
            guard token == selectionToken else { return }
            let oriented = CGRect(origin: .zero, size: natural).applying(preferred).standardized.size
            sourceInfo = "\(Int(oriented.width)) × \(Int(oriented.height)) · \(Int(time.seconds)) seconds"
            duration = time.seconds; start = 0; end = duration
            crop = .original; cropPosition = 0.5
            asset = next
            player.replaceCurrentItem(with: AVPlayerItem(asset: next))
            loaded = true; status = "Source ready. Preview shows the original; export a test to see the crop."
        } catch { if token == selectionToken { status = "Cannot open: \(error.localizedDescription)" } }
    }

    func markStart() { start = max(0, min(player.currentTime().seconds.isFinite ? player.currentTime().seconds : 0, end - 0.1)) }
    func markEnd() { end = min(duration, max(start + 0.1, player.currentTime().seconds.isFinite ? player.currentTime().seconds : duration)) }

    func export(test: Bool) async {
        guard let asset, loaded, !exporting && !importing else { return }
        guard FrameGeometry.validRange(start: start, end: end, duration: duration) else { status = "Choose a valid start and end."; return }
        exporting = true; progress = 0; result = nil; player.pause()
        UIApplication.shared.isIdleTimerDisabled = true
        defer {
            progressTask?.cancel(); progressTask = nil; exporter = nil; exporting = false
            UIApplication.shared.isIdleTimerDisabled = false
        }
        var output: URL?
        do {
            let preset = codec == "HEVC" ? AVAssetExportPresetHEVCHighestQuality : AVAssetExportPresetHighestQuality
            let compatible = AVAssetExportSession.exportPresets(compatibleWith: asset)
            guard compatible.contains(preset) else { throw StudioError.message("This encoder preset is unavailable for the source. Try H.264.") }
            guard let session = AVAssetExportSession(asset: asset, presetName: preset) else { throw StudioError.message("Could not create export session.") }
            exporter = session
            let tracks = try await asset.loadTracks(withMediaType: .video)
            guard let track = tracks.first else { throw StudioError.message("No video track.") }
            let geometry = FrameGeometry(natural: try await track.load(.naturalSize), preferred: try await track.load(.preferredTransform), crop: crop, verticalPosition: cropPosition)
            let composition = AVMutableVideoComposition()
            composition.renderSize = geometry.size
            let rate = try await track.load(.nominalFrameRate)
            let fps = rate > 0 && rate.isFinite ? Double(rate) : 30
            composition.frameDuration = CMTime(seconds: 1 / fps, preferredTimescale: 60000)
            let instruction = AVMutableVideoCompositionInstruction()
            instruction.timeRange = CMTimeRange(start: .zero, duration: try await asset.load(.duration))
            let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
            layer.setTransform(geometry.transform, at: .zero)
            instruction.layerInstructions = [layer]; composition.instructions = [instruction]
            let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Exports", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent("LocalCut-\(test ? "test" : "export")-\(UUID().uuidString.prefix(8)).mp4")
            output = url
            session.outputURL = url; session.outputFileType = .mp4
            session.videoComposition = composition; session.shouldOptimizeForNetworkUse = true
            session.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 60000), duration: CMTime(seconds: test ? min(10, end - start) : end - start, preferredTimescale: 60000))
            status = "Exporting \(codec)… Keep Local Cut open."
            progressTask = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    self?.progress = session.progress
                    try? await Task.sleep(nanoseconds: 250_000_000)
                }
            }
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                session.exportAsynchronously { continuation.resume() }
            }
            switch session.status {
            case .completed:
                result = url; progress = 1
                status = "\(test ? "Test" : "Export") ready · \(Int(geometry.size.width)) × \(Int(geometry.size.height)). Saved in Files → Local Cut → Exports."
            case .cancelled:
                try? FileManager.default.removeItem(at: url); status = "Export cancelled."
            default: throw session.error ?? StudioError.message("Export did not complete.")
            }
        } catch {
            if let output { try? FileManager.default.removeItem(at: output) }
            status = "Export failed: \(error.localizedDescription)"
        }
    }
    func cancelExport() { exporter?.cancelExport() }
}
