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
    private(set) var activeJob: RenderJob?
    private(set) var completedJob: RenderJob?
    var result: URL? {
        didSet {
            if result == nil { completedJob = nil }
            playback.setOutput(result)
        }
    }

    private(set) var completedArtifact: RenderArtifact?
    enum TerminalOutcome: Equatable { case published, failed, cancelled }
    private(set) var lastOutcome: TerminalOutcome?
    @ObservationIgnored private let validator: any ArtifactValidating
    @ObservationIgnored private var preparation: Task<RenderJob, Error>?
    @ObservationIgnored private var validationTask: Task<RenderArtifact, Error>?
    @ObservationIgnored private static let recovery = Task.detached(priority: .utility) {
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Exports")
        ArtifactStorage.recover(in: folder)
    }
    @ObservationIgnored private let library: MediaLibraryStore
    @ObservationIgnored private let project: EditingProject
    @ObservationIgnored private let playback: PlaybackController
    @ObservationIgnored private let ffmpeg = FFmpegService()
    @ObservationIgnored private var exporter: AVAssetExportSession?
    @ObservationIgnored private var cancellationRequested = false
    @ObservationIgnored private var progressTask: Task<Void, Never>?

    init(library: MediaLibraryStore, project: EditingProject, playback: PlaybackController, validator: any ArtifactValidating = ArtifactValidator()) {
        self.validator = validator
        _ = Self.recovery
        self.library = library
        self.project = project
        self.playback = playback
    }

    /// Capture the selected recipe before either engine can suspend.
    func export(test: Bool) async -> URL? {
        guard library.isLoaded, !library.isLoading, !isExporting, !library.isImporting, !isInspecting else { return nil }
        guard let selection = library.currentSelection, let source = library.sourceURL else { return nil }
        do {
            let job = try RenderJob(selection: selection, source: source,
                                    proxyDuration: library.proxyDescriptor?.metadata.duration,
                                    recipe: RenderJob.Recipe(project: project), test: test, folder: exportsFolder(),
                                    descriptor: library.sourceDescriptor)
            try Task.checkCancellation()
            activeJob = job
            cancellationRequested = false
            isExporting = true
            lastOutcome = nil
            defer {
                lastOutcome = completedArtifact?.job.id == job.id ? .published : (cancellationRequested || Task.isCancelled ? .cancelled : .failed)
                activeJob = nil
                isExporting = false
                preparation = nil
                validationTask = nil
            }
            let output: URL?
            do {
                await Self.recovery.value
                try await Task.detached(priority: .utility) { try ArtifactStorage.prepare(job) }.value
                try checkOwnership(job)
                status = "Checking source timing and color…"
                let task = Task { try await RenderPolicy.prepare(job) }
                preparation = task
                let resolved = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
                try checkOwnership(job)
                activeJob = resolved
                guard let plan = resolved.executionPlan else { throw StudioError.message("Missing execution plan.") }
                switch plan.target {
                case .software, .videoToolbox, .expert:
                    output = await exportWithFFmpeg(resolved)
                case .apple:
                    guard library.appleExportAvailable, let asset = library.asset, asset.url == job.source else {
                        throw StudioError.message("Apple export requires the original recording.")
                    }
                    output = await exportWithApple(asset: asset, job: resolved)
                case .metal, .mps, .coreML:
                    throw StudioError.message("The selected backend has no qualified executor.")
                }
            } catch {
                if error is CancellationError { cancellationRequested = true }
                if job.backend == .ffmpeg && job.recipe.options.useCustom && !cancellationRequested {
                    result = nil
                    status = "FFmpeg failed: " + error.localizedDescription
                } else {
                    status = cancellationRequested ? "Export cancelled." : error.localizedDescription
                }
                output = nil
            }
            // Do not release ownership or permit a retry until cleanup completes.
            await Task.detached(priority: .utility) { ArtifactStorage.cleanup(job) }.value
            return output
        } catch {
            status = error is CancellationError ? "Export cancelled." : error.localizedDescription
            return nil
        }
    }

    private func checkOwnership(_ job: RenderJob) throws {
        try Task.checkCancellation()
        guard activeJob?.id == job.id, library.currentSelection == job.selection,
              !cancellationRequested else { throw CancellationError() }
        try job.verifySource()
    }

    private func publish(_ job: RenderJob) async throws {
        try checkOwnership(job)
        progressTask?.cancel()
        status = "Validating output…"
        let task = Task { try await validator.validate(job) }
        validationTask = task
        let artifact = try await withTaskCancellationHandler {
            try await task.value
        } onCancel: { task.cancel() }
        // No suspension from final ownership check through rename and UI commit.
        try checkOwnership(job)
        guard artifact.job.id == job.id else { throw StudioError.message("Validation belongs to another job.") }
        try ArtifactStorage.publish(artifact)
        completedArtifact = artifact
        completedJob = job
        result = job.destination
        progress = 1
    }

    func cancel() {
        if let job = activeJob { cancel(jobID: job.id) }
        else if isInspecting { ffmpeg.cancel() }
    }

    func cancel(jobID: UUID) {
        guard activeJob?.id == jobID else { return }
        cancellationRequested = true
        preparation?.cancel()
        validationTask?.cancel()
        if let exporter {
            exporter.cancelExport()
        }
        ffmpeg.cancel()
    }

    var commandPreview: String {
        guard let input = library.sourceURL else { return "Import a recording to build a command." }
        do {
            let recipe = RenderJob.Recipe(project: project)
            let output = URL(fileURLWithPath: "/output.mp4")
            if recipe.options.useCustom {
                return FFmpegOptions.display(try recipe.arguments(input: input, output: output, test: false))
            }
            if recipe.engine == "FFmpeg" {
                let graph = try OperationGraph(recipe: recipe, test: false)
                let target = try ExecutionPlan.select(recipe)
                _ = try ExecutionPlan.map(graph, target: target, hasAudio: library.sourceDescriptor?.audio != nil)
            }
            guard let video = library.sourceDescriptor?.video else { return "Waiting for original color metadata." }
            let plan = try ColorExecution.resolve(source: video.color, policy: recipe.options.colorPolicy,
                backend: .ffmpeg, options: recipe.options, hardware: activeJob?.policy?.hardware)
            return FFmpegOptions.display(try recipe.options.arguments(input: input, output: output,
                start: Double(recipe.trimStart?.ticks ?? 0) / 1_000_000, duration: recipe.renderDuration(test: false),
                crop: recipe.crop, position: recipe.cropPosition, color: plan, toneMapLUT: URL(fileURLWithPath: "/job/tone.cube")))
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

    private func exportWithApple(asset: AVAsset, job: RenderJob) async -> URL? {
        let recipe = job.recipe
        let test = job.test
        let url = job.stagedURL
        progress = 0
        result = nil
        playback.pause()
        UIApplication.shared.isIdleTimerDisabled = true
        defer {
            progressTask?.cancel()
            progressTask = nil
            exporter = nil
            UIApplication.shared.isIdleTimerDisabled = false
        }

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
            guard let plan = job.executionPlan, plan.target == .apple else { throw StudioError.message("Missing Apple execution plan.") }
            let nativeSettings = plan.graph.previewSettings(recipe)
            let composition = try await LivePreviewCoordinator.makeComposition(asset: asset, settings: nativeSettings, color: job.policy?.color)
            guard let rate = job.policy?.appleRate, let scale = Int32(exactly: rate.numerator) else { throw StudioError.message("Unresolved composition rate.") }
            composition.sourceTrackIDForFrameTiming = kCMPersistentTrackID_Invalid
            composition.frameDuration = CMTime(value: rate.denominator, timescale: scale)
            if cancellationRequested { throw CancellationError() }
            let renderSize = composition.renderSize

            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            session.outputURL = url
            session.outputFileType = .mp4
            session.videoComposition = composition
            session.shouldOptimizeForNetworkUse = true
            if let audioMix = try await Self.nativeAudioMix(asset: asset, gainDB: recipe.options.volume) {
                session.audioMix = audioMix
            }
            if cancellationRequested { throw CancellationError() }
            session.timeRange = CMTimeRange(
                start: CMTime(value: recipe.trimStart!.ticks, timescale: 1_000_000),
                duration: CMTime(value: recipe.renderTicks(test: test), timescale: 1_000_000)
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
                try await publish(job)
                let effects = nativeSettings.hasNativeEffects || recipe.options.volume < 0
                    ? "Apple native effects applied"
                    : "Apple export"
                status = "\(test ? "Test" : "Export") ready · \(Int(renderSize.width)) × \(Int(renderSize.height)) · \(effects). Saved in Files → Local Cut → Exports."
                return job.destination
            case .cancelled:
                throw CancellationError()
            default:
                throw session.error ?? StudioError.message("Export did not complete.")
            }
        } catch {
            if error is CancellationError { cancellationRequested = true }
            status = cancellationRequested || error is CancellationError
                ? "Export cancelled."
                : "Export failed: \(error.localizedDescription)"
            return nil
        }
    }

    private func exportWithFFmpeg(_ job: RenderJob) async -> URL? {
        let recipe = job.recipe
        let test = job.test
        let url = job.stagedURL
        progress = 0
        result = nil
        playback.pause()
        engineLog = ""
        UIApplication.shared.isIdleTimerDisabled = true
        defer {
            UIApplication.shared.isIdleTimerDisabled = false
        }

        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let seconds = recipe.renderDuration(test: test)
            guard let plan = job.policy else { throw StudioError.message("Unresolved output policy.") }
            let lut = job.stagingDirectory.appendingPathComponent("tone.cube")
            if plan.color?.policy == .toneMapPQ1000 {
                let writing = Task.detached { try PQToneMap.write(to: lut) }
                try await withTaskCancellationHandler { try await writing.value } onCancel: { writing.cancel() }
                try checkOwnership(job)
            }
            guard let arguments = job.executionPlan?.arguments, arguments.last == url.path else {
                throw StudioError.message("Missing or mismatched staged command.")
            }
            appendLog(FFmpegOptions.display(arguments))
            status = recipe.options.useCustom ? "FFmpeg expert export…" : "FFmpeg \(recipe.options.encoder) \(recipe.codec)… Keep Local Cut open."
            try await ffmpeg.execute(
                arguments,
                log: { [weak self] in self?.appendLog($0) },
                progress: { [weak self] elapsed in
                    self?.progress = Float(min(0.99, max(0, elapsed / seconds)))
                }
            )
            if plan.color?.policy == .toneMapPQ1000 { try FileManager.default.removeItem(at: lut) }
            try await publish(job)
            status = "FFmpeg \(test ? "test" : "export") ready. Saved in Files → Local Cut → Exports."
            return job.destination
        } catch {
            if error is CancellationError { cancellationRequested = true }
            status = cancellationRequested || error is CancellationError ? "Export cancelled." : "FFmpeg failed: \(error.localizedDescription)"
            return nil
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
