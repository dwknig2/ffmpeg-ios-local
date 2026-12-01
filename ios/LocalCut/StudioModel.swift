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
    let playback = PlaybackController()
    var player: AVPlayer { playback.sourcePlayer }
    @Published var library: [MediaItem] = []
    @Published var selectedID: UUID?
    @Published var importing = false
    @Published var loaded = false
    @Published private(set) var appleExportAvailable = true
    @Published var duration: Double = 0
    @Published var start: Double = 0
    @Published var end: Double = 0
    @Published var crop: CropMode = .original
    @Published var cropPosition: Double = 0.5
    @Published var codec = "HEVC"
    @Published var exportEngine = "FFmpeg"
    @Published var ffmpeg = FFmpegOptions()
    @Published var engineLog = ""
    @Published var inspecting = false
    private let nativeFFmpeg = FFmpegService()
    private var cancelRequested = false
    @Published var sourceInfo = "Import a recording to begin."
    @Published var status = "Ready"
    @Published var exporting = false
    @Published var progress: Float = 0
    @Published var result: URL? { didSet { playback.setOutput(result) } }
    @Published var externalDisplays = 0 { didSet { playback.setCanvasConnected(externalDisplays > 0) } }
    private var asset: AVURLAsset?
    private var inputURL: URL?
    private var previewURL: URL?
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
    }

    func importFile(_ url: URL) async {
        guard !exporting && !importing && !inspecting else { return }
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
        guard !exporting && !inspecting else { return }
        let token = UUID(); selectionToken = token
        selectedID = item.id; loaded = false; result = nil
        if let previewURL { try? FileManager.default.removeItem(at: previewURL); self.previewURL = nil }
        playback.setSource(nil)
        let sourceURL = storage.appendingPathComponent(item.filename)
        inputURL = sourceURL
        let next = AVURLAsset(url: sourceURL)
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
            appleExportAvailable = true
            playback.setSource(AVPlayerItem(asset: next))
            loaded = true; status = "Source ready. Preview shows the original; export a test to see the crop."
        } catch {
            guard token == selectionToken else { return }
            do {
                status = "Preparing an FFmpeg preview copy…"
                let preview = try await makePreviewProxy(from: sourceURL)
                previewURL = preview
                guard token == selectionToken else { return }
                let previewAsset = AVURLAsset(url: preview)
                let time = try await previewAsset.load(.duration)
                let tracks = try await previewAsset.loadTracks(withMediaType: .video)
                guard time.seconds.isFinite, time.seconds > 0, let track = tracks.first else {
                    throw StudioError.message("FFmpeg created no playable video preview.")
                }
                let size = try await track.load(.naturalSize)
                duration = time.seconds; start = 0; end = duration
                crop = .original; cropPosition = 0.5
                sourceInfo = "FFmpeg preview · \(Int(size.width)) × \(Int(size.height)) · \(Int(duration)) seconds"
                asset = previewAsset; appleExportAvailable = false
                playback.setSource(AVPlayerItem(asset: previewAsset))
                loaded = true
                status = "Preview uses a temporary compatibility transcode. FFmpeg export reads the original file."
            } catch { status = "Cannot preview this file: \(error.localizedDescription)" }
        }
    }

    private func makePreviewProxy(from source: URL) async throws -> URL {
        let folder = storage.appendingPathComponent("Previews", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let proxy = folder.appendingPathComponent("preview-\(UUID().uuidString).mp4")
        try await nativeFFmpeg.execute(["-y", "-i", source.path, "-map", "0:v:0", "-map", "0:a:0?", "-vf", "scale='min(1280,iw)':-2", "-c:v", "libx264", "-preset", "ultrafast", "-crf", "28", "-c:a", "aac", "-b:a", "96k", "-movflags", "+faststart", proxy.path], log: { [weak self] in self?.appendLog($0) })
        guard FileManager.default.fileExists(atPath: proxy.path), (try proxy.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) > 0 else {
            throw StudioError.message("FFmpeg could not decode this media into a preview.")
        }
        return proxy
    }

    func markStart() { guard playback.selection == .source else { status = "Select Source in playback before marking trim points."; return }; start = max(0, min(player.currentTime().seconds.isFinite ? player.currentTime().seconds : 0, end - 0.1)) }
    func markEnd() { guard playback.selection == .source else { status = "Select Source in playback before marking trim points."; return }; end = min(duration, max(start + 0.1, player.currentTime().seconds.isFinite ? player.currentTime().seconds : duration)) }

    func export(test: Bool) async {
        if exportEngine == "FFmpeg" { await exportFFmpeg(test: test); return }
        guard let asset, appleExportAvailable, loaded, !exporting && !importing && !inspecting else { return }
        guard FrameGeometry.validRange(start: start, end: end, duration: duration) else { status = "Choose a valid start and end."; return }
        exporting = true; progress = 0; result = nil; playback.pauseAll()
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
    func cancelExport() { cancelRequested = true; exporter?.cancelExport(); nativeFFmpeg.cancel() }

    var commandPreview: String {
        guard let inputURL else { return "Import a recording to build a command." }
        do {
            var options = ffmpeg; options.codec = codec
            return FFmpegOptions.display(try options.arguments(input: inputURL, output: URL(fileURLWithPath: "/output.mp4"), start: start, duration: end - start, crop: crop, position: cropPosition))
        } catch { return error.localizedDescription }
    }
    func inspectFFmpeg() async {
        guard !exporting && !importing && !inspecting else { return }
        inspecting = true; engineLog = "Native FFmpeg " + FFmpegService.version + "\n"
        defer { inspecting = false }
        do {
            try await nativeFFmpeg.execute(["-hide_banner", "-filters"], log: { [weak self] in self?.appendLog($0) })
            try await nativeFFmpeg.execute(["-hide_banner", "-encoders"], log: { [weak self] in self?.appendLog($0) })
            status = "Native filters and encoders listed below."
        } catch { status = "Inspection: \(error.localizedDescription)" }
    }
    private func appendLog(_ text: String) { engineLog = String((engineLog + text + "\n").suffix(60000)) }
    private func exportFFmpeg(test: Bool) async {
        guard let inputURL, loaded, !exporting && !importing && !inspecting else { return }
        guard FrameGeometry.validRange(start: start, end: end, duration: duration) else { status = "Choose a valid start and end."; return }
        exporting = true; cancelRequested = false; progress = 0; result = nil; playback.pauseAll(); engineLog = ""
        UIApplication.shared.isIdleTimerDisabled = true
        defer { exporting = false; UIApplication.shared.isIdleTimerDisabled = false }
        var destination: URL?
        do {
            let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Exports", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent("LocalCut-FFmpeg-\(test ? "test" : "export")-\(UUID().uuidString.prefix(8)).mp4")
            destination = url
            let seconds = test ? min(10, end - start) : end - start
            var options = ffmpeg; options.codec = codec
            let args = try options.arguments(input: inputURL, output: url, start: start, duration: seconds, crop: crop, position: cropPosition)
            appendLog(FFmpegOptions.display(args))
            status = "FFmpeg \(options.encoder) \(codec)… Keep Local Cut open."
            try await nativeFFmpeg.execute(args, log: { [weak self] in self?.appendLog($0) }, progress: { [weak self] elapsed in
                self?.progress = Float(min(0.99, max(0, elapsed / seconds)))
            })
            guard FileManager.default.fileExists(atPath: url.path), (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) > 0 else {
                throw StudioError.message("FFmpeg produced no output.")
            }
            result = url; progress = 1; status = "FFmpeg \(test ? "test" : "export") ready. Saved in Files → Local Cut → Exports."
        } catch {
            if let destination { try? FileManager.default.removeItem(at: destination) }
            status = error is CancellationError ? "Export cancelled." : "FFmpeg failed: \(error.localizedDescription)"
        }
    }
}
