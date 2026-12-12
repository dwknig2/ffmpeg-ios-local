import AVFoundation
import Foundation
import Observation
import UIKit

/// Owns render jobs and output artifacts. It reads an edit project and source library,
/// but neither the SwiftUI view nor the playback session performs export work.
@MainActor
@Observable
final class RenderCoordinator {
    private(set) var isExporting = false
    private(set) var isInspecting = false
    private(set) var progress: Float = 0
    private(set) var engineLog = ""
    var status = "Ready"
    var result: URL? { didSet { playback.setOutput(result) } }

    @ObservationIgnored private let library: MediaLibraryStore
    @ObservationIgnored private let project: EditingProject
    @ObservationIgnored private let playback: PlaybackController
    @ObservationIgnored private let ffmpeg = FFmpegService()
    @ObservationIgnored private var exporter: AVAssetExportSession?
    @ObservationIgnored private var appleCancellationRequested = false
    @ObservationIgnored private var progressTask: Task<Void, Never>?

    init(library: MediaLibraryStore, project: EditingProject, playback: PlaybackController) {
        self.library = library
        self.project = project
        self.playback = playback
    }

    /// Capture the selected recipe before either engine can suspend.
    func export(test: Bool) async -> URL? {
        guard library.isLoaded, !library.isLoading, !isExporting, !library.isImporting, !isInspecting else { return nil }
        let recipe = Recipe(project: project)
        if recipe.engine == "FFmpeg" {
            guard let input = library.sourceURL else { return nil }
            return await exportWithFFmpeg(input: input, recipe: recipe, test: test)
        }
        guard library.appleExportAvailable, let asset = library.asset else { return nil }
        return await exportWithApple(asset: asset, recipe: recipe, test: test)
    }

    func cancel() {
        if let exporter {
            appleCancellationRequested = true
            exporter.cancelExport()
        }
        ffmpeg.cancel()
    }

    var commandPreview: String {
        guard let input = library.sourceURL else { return "Import a recording to build a command." }
        do {
            return FFmpegOptions.display(try Recipe(project: project).arguments(
                input: input, output: URL(fileURLWithPath: "/output.mp4"), test: false
            ))
        } catch {
            return error.localizedDescription
        }
    }

    func inspectFFmpeg() async {
        guard !isExporting && !library.isImporting && !library.isLoading && !isInspecting else { return }
        isInspecting = true
        engineLog = "Native FFmpeg \(FFmpegService.version)\n"
        defer { isInspecting = false }
        do {
            try await ffmpeg.execute(["-hide_banner", "-filters"], log: { [weak self] in self?.appendLog($0) })
            try await ffmpeg.execute(["-hide_banner", "-encoders"], log: { [weak self] in self?.appendLog($0) })
            status = "Native filters and encoders listed below."
        } catch {
            status = "Inspection: \(error.localizedDescription)"
        }
    }

    private func exportWithApple(asset: AVAsset, recipe: Recipe, test: Bool) async -> URL? {
        guard recipe.hasValidRange else {
            status = "Choose a valid start and end."
            return nil
        }

        isExporting = true
        progress = 0
        result = nil
        playback.pause()
        UIApplication.shared.isIdleTimerDisabled = true
        defer {
            progressTask?.cancel()
            progressTask = nil
            exporter = nil
            appleCancellationRequested = false
            isExporting = false
            UIApplication.shared.isIdleTimerDisabled = false
        }

        var output: URL?
        do {
            let preset = recipe.codec == "HEVC" ? AVAssetExportPresetHEVCHighestQuality : AVAssetExportPresetHighestQuality
            let compatible = AVAssetExportSession.exportPresets(compatibleWith: asset)
            guard compatible.contains(preset) else {
                throw StudioError.message("This encoder preset is unavailable for the source. Try H.264.")
            }
            guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
                throw StudioError.message("Could not create export session.")
            }
            exporter = session
            let nativeSettings = LivePreviewSettings(
                crop: recipe.crop,
                cropPosition: recipe.cropPosition,
                exportEngine: "Apple",
                options: recipe.options
            )
            let composition = try await LivePreviewCoordinator.makeComposition(asset: asset, settings: nativeSettings)
            if appleCancellationRequested { throw CancellationError() }
            let renderSize = composition.renderSize

            let folder = exportsFolder()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent("LocalCut-\(test ? "test" : "export")-\(UUID().uuidString.prefix(8)).mp4")
            output = url
            session.outputURL = url
            session.outputFileType = .mp4
            session.videoComposition = composition
            session.shouldOptimizeForNetworkUse = true
            if let audioMix = try await Self.nativeAudioMix(asset: asset, gainDB: recipe.options.volume) {
                session.audioMix = audioMix
            }
            if appleCancellationRequested { throw CancellationError() }
            session.timeRange = CMTimeRange(
                start: CMTime(seconds: recipe.start, preferredTimescale: 60000),
                duration: CMTime(seconds: recipe.renderDuration(test: test), preferredTimescale: 60000)
            )
            status = "Exporting \(recipe.codec)… Keep Local Cut open."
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
                result = url
                progress = 1
                let effects = nativeSettings.hasNativeEffects || recipe.options.volume < 0
                    ? "Apple native effects applied"
                    : "Apple export"
                let omitted = nativeSettings.hasUnpreviewedEffects ? " · FFmpeg-only options omitted" : ""
                status = "\(test ? "Test" : "Export") ready · \(Int(renderSize.width)) × \(Int(renderSize.height)) · \(effects)\(omitted). Saved in Files → Local Cut → Exports."
                return url
            case .cancelled:
                throw CancellationError()
            default:
                throw session.error ?? StudioError.message("Export did not complete.")
            }
        } catch {
            if let output { try? FileManager.default.removeItem(at: output) }
            status = appleCancellationRequested || error is CancellationError
                ? "Export cancelled."
                : "Export failed: \(error.localizedDescription)"
            return nil
        }
    }

    private func exportWithFFmpeg(input: URL, recipe: Recipe, test: Bool) async -> URL? {
        guard recipe.hasValidRange else {
            status = "Choose a valid start and end."
            return nil
        }

        isExporting = true
        progress = 0
        result = nil
        playback.pause()
        engineLog = ""
        UIApplication.shared.isIdleTimerDisabled = true
        defer {
            isExporting = false
            UIApplication.shared.isIdleTimerDisabled = false
        }

        var destination: URL?
        do {
            let folder = exportsFolder()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent("LocalCut-FFmpeg-\(test ? "test" : "export")-\(UUID().uuidString.prefix(8)).mp4")
            destination = url
            let seconds = recipe.renderDuration(test: test)
            let arguments = try recipe.arguments(input: input, output: url, test: test)
            appendLog(FFmpegOptions.display(arguments))
            status = "FFmpeg \(recipe.options.encoder) \(recipe.codec)… Keep Local Cut open."
            try await ffmpeg.execute(
                arguments,
                log: { [weak self] in self?.appendLog($0) },
                progress: { [weak self] elapsed in
                    self?.progress = Float(min(0.99, max(0, elapsed / seconds)))
                }
            )
            let fileSize = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard FileManager.default.fileExists(atPath: url.path), fileSize > 0 else {
                throw StudioError.message("FFmpeg produced no output.")
            }
            result = url
            progress = 1
            status = "FFmpeg \(test ? "test" : "export") ready. Saved in Files → Local Cut → Exports."
            return url
        } catch {
            if let destination { try? FileManager.default.removeItem(at: destination) }
            status = error is CancellationError ? "Export cancelled." : "FFmpeg failed: \(error.localizedDescription)"
            return nil
        }
    }

    private struct Recipe {
        let engine: String
        let codec: String
        let start: Double
        let end: Double
        let duration: Double
        let crop: CropMode
        let cropPosition: Double
        let options: FFmpegOptions

        @MainActor
        init(project: EditingProject) {
            engine = project.exportEngine
            codec = project.codec
            start = project.start
            end = project.end
            duration = project.duration
            crop = project.crop
            cropPosition = project.cropPosition
            var options = project.ffmpeg
            options.codec = codec
            self.options = options
        }

        var hasValidRange: Bool {
            FrameGeometry.validRange(start: start, end: end, duration: duration)
        }

        func renderDuration(test: Bool) -> Double {
            let selected = end - start
            return test ? min(10, selected) : selected
        }

        func arguments(input: URL, output: URL, test: Bool) throws -> [String] {
            try options.arguments(input: input, output: output, start: start,
                                  duration: renderDuration(test: test), crop: crop, position: cropPosition)
        }
    }

    static func nativeAudioMix(asset: AVAsset, gainDB: Double) async throws -> AVMutableAudioMix? {
        let clampedGain = min(0, max(-24, gainDB.isFinite ? gainDB : 0))
        guard clampedGain < 0 else { return nil }
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        guard let track = tracks.first else { return nil }
        let parameters = AVMutableAudioMixInputParameters(track: track)
        parameters.setVolume(Float(pow(10, clampedGain / 20)), at: .zero)
        let mix = AVMutableAudioMix()
        mix.inputParameters = [parameters]
        return mix
    }

    private func exportsFolder() -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Exports", isDirectory: true)
    }

    private func appendLog(_ text: String) {
        engineLog = String((engineLog + text + "\n").suffix(60000))
    }
}
