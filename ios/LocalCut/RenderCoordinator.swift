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
    @ObservationIgnored private var progressTask: Task<Void, Never>?

    init(library: MediaLibraryStore, project: EditingProject, playback: PlaybackController) {
        self.library = library
        self.project = project
        self.playback = playback
    }

    func export(test: Bool) async {
        if project.exportEngine == "FFmpeg" {
            await exportWithFFmpeg(test: test)
        } else {
            await exportWithApple(test: test)
        }
    }

    func cancel() {
        exporter?.cancelExport()
        ffmpeg.cancel()
    }

    var commandPreview: String {
        guard let input = library.sourceURL else { return "Import a recording to build a command." }
        do {
            var options = project.ffmpeg
            options.codec = project.codec
            return FFmpegOptions.display(try options.arguments(
                input: input,
                output: URL(fileURLWithPath: "/output.mp4"),
                start: project.start,
                duration: project.end - project.start,
                crop: project.crop,
                position: project.cropPosition
            ))
        } catch {
            return error.localizedDescription
        }
    }

    func inspectFFmpeg() async {
        guard !isExporting && !library.isImporting && !isInspecting else { return }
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

    private func exportWithApple(test: Bool) async {
        guard let asset = library.asset,
              library.appleExportAvailable,
              library.isLoaded,
              !isExporting,
              !library.isImporting,
              !isInspecting else { return }
        guard FrameGeometry.validRange(start: project.start, end: project.end, duration: project.duration) else {
            status = "Choose a valid start and end."
            return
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
            isExporting = false
            UIApplication.shared.isIdleTimerDisabled = false
        }

        var output: URL?
        do {
            let preset = project.codec == "HEVC" ? AVAssetExportPresetHEVCHighestQuality : AVAssetExportPresetHighestQuality
            let compatible = AVAssetExportSession.exportPresets(compatibleWith: asset)
            guard compatible.contains(preset) else {
                throw StudioError.message("This encoder preset is unavailable for the source. Try H.264.")
            }
            guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
                throw StudioError.message("Could not create export session.")
            }
            exporter = session
            let nativeSettings = LivePreviewSettings(
                crop: project.crop,
                cropPosition: project.cropPosition,
                exportEngine: "Apple",
                options: project.ffmpeg
            )
            let composition = try await LivePreviewCoordinator.makeComposition(asset: asset, settings: nativeSettings)
            let renderSize = composition.renderSize

            let folder = exportsFolder()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent("LocalCut-\(test ? "test" : "export")-\(UUID().uuidString.prefix(8)).mp4")
            output = url
            session.outputURL = url
            session.outputFileType = .mp4
            session.videoComposition = composition
            session.shouldOptimizeForNetworkUse = true
            if let audioMix = try await Self.nativeAudioMix(asset: asset, gainDB: project.ffmpeg.volume) {
                session.audioMix = audioMix
            }
            session.timeRange = CMTimeRange(
                start: CMTime(seconds: project.start, preferredTimescale: 60000),
                duration: CMTime(seconds: renderDuration(test: test), preferredTimescale: 60000)
            )
            status = "Exporting \(project.codec)… Keep Local Cut open."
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
                let effects = nativeSettings.hasNativeEffects || project.ffmpeg.volume < 0
                    ? "Apple native effects applied"
                    : "Apple export"
                let omitted = nativeSettings.hasUnpreviewedEffects ? " · FFmpeg-only options omitted" : ""
                status = "\(test ? "Test" : "Export") ready · \(Int(renderSize.width)) × \(Int(renderSize.height)) · \(effects)\(omitted). Saved in Files → Local Cut → Exports."
            case .cancelled:
                try? FileManager.default.removeItem(at: url)
                status = "Export cancelled."
            default:
                throw session.error ?? StudioError.message("Export did not complete.")
            }
        } catch {
            if let output { try? FileManager.default.removeItem(at: output) }
            status = "Export failed: \(error.localizedDescription)"
        }
    }

    private func exportWithFFmpeg(test: Bool) async {
        guard let input = library.sourceURL, library.isLoaded,
              !isExporting, !library.isImporting, !isInspecting else { return }
        guard FrameGeometry.validRange(start: project.start, end: project.end, duration: project.duration) else {
            status = "Choose a valid start and end."
            return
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
            let seconds = renderDuration(test: test)
            var options = project.ffmpeg
            options.codec = project.codec
            let arguments = try options.arguments(
                input: input,
                output: url,
                start: project.start,
                duration: seconds,
                crop: project.crop,
                position: project.cropPosition
            )
            appendLog(FFmpegOptions.display(arguments))
            status = "FFmpeg \(options.encoder) \(project.codec)… Keep Local Cut open."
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
        } catch {
            if let destination { try? FileManager.default.removeItem(at: destination) }
            status = error is CancellationError ? "Export cancelled." : "FFmpeg failed: \(error.localizedDescription)"
        }
    }

    private func renderDuration(test: Bool) -> Double {
        let selected = project.end - project.start
        return test ? min(10, selected) : selected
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
