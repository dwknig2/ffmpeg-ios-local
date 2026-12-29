import AVFoundation
import Foundation
import Observation
import UIKit

/// Owns render jobs and output artifacts. It reads an edit project and source library,
/// but neither the SwiftUI view nor the playback session performs export work.
@MainActor
@Observable
final class RenderCoordinator {
    var session:DiagnosticSession?
    var sampleValidation = ValidationDepth.standard
    var finalValidation = ValidationDepth.standard
    var recheck:ArtifactValidationReport?
    @ObservationIgnored var auditTask:Task<Void,Never>?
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
    private(set) var lastReportURL: URL?
    @ObservationIgnored private var validationFailure: ArtifactValidationError?
    @ObservationIgnored private var lastNativeExecutionFailure: NativeExecutionFailure?
    enum TerminalOutcome: Equatable { case published, failed, cancelled }
    private(set) var lastOutcome: TerminalOutcome?
    @ObservationIgnored private let validator: any ArtifactValidating
    @ObservationIgnored private var execution: Task<URL?, Never>?
    @ObservationIgnored var stageObserver: ((RenderTrace.Stage) -> Void)?
    private(set) var stage: RenderTrace.Stage = .staging
    private(set) var stageStarted = Date()
    private(set) var scanBytes = 0
    private(set) var lastPerformance: PerformanceSample?
    @ObservationIgnored private var activeTrace: RenderTrace?

    func reportScan(_ bytes: Int) { scanBytes = bytes }

    private(set) var cancellationRequested = false

    func entered(_ stage: RenderTrace.Stage) {
        session?.record("@stage",stage.rawValue,job:activeJob?.id)
        self.stage = stage
        scanBytes = 0
        stageStarted = Date()
        if stage != .cleanup { progress = 0 }
        stageObserver?(stage)
    }

    func report(_ fraction: Double) {
        if !cancellationRequested && fraction.isFinite { progress = Float(min(0.99, max(0, fraction))) }
    }

    @ObservationIgnored private static let recovery = Task.detached(priority: .utility) {
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Exports")
        ArtifactStorage.recover(in: folder)
    }
    @ObservationIgnored private let library: MediaLibraryStore
    @ObservationIgnored private let project: EditingProject
    @ObservationIgnored private let playback: PlaybackController
    @ObservationIgnored private let capabilities: EditorCapabilities?
    @ObservationIgnored private let ffmpeg = FFmpegService()

    init(library: MediaLibraryStore, project: EditingProject, playback: PlaybackController, validator: any ArtifactValidating = ArtifactValidator(), capabilities: EditorCapabilities? = nil) {
        self.capabilities = capabilities
        self.validator = validator
        _ = Self.recovery
        self.library = library
        self.project = project
        self.playback = playback
    }

    /// Capture the selected recipe before either engine can suspend.
    func export(test: Bool, requestID: UUID? = nil) async -> URL? {
        guard library.isLoaded, !library.isLoading, !isExporting, !library.isImporting, !isInspecting else { return nil }
        guard let selection = library.currentSelection, let source = library.sourceURL else { return nil }
        do {
            var job = try RenderJob(selection: selection, source: source,
                                    proxyDuration: library.proxyDescriptor?.metadata.duration,
                                    recipe: RenderJob.Recipe(project: project), test: test, folder: exportsFolder(),
                                    descriptor: library.sourceDescriptor)
            try Task.checkCancellation()
            job.validation = test ? sampleValidation : finalValidation
            try capabilities?.requireCurrent(job)
            activeJob = job
            lastReportURL = nil
            validationFailure = nil
            lastNativeExecutionFailure = nil
            cancellationRequested = false
            stage = .staging
            progress = 0
            status = "Preparing render…"
            isExporting = true
            lastOutcome = nil
            JobRecord.checkpoint(self,job:job,requestID:requestID,state:"running")
            defer {
                lastOutcome = completedArtifact?.job.id == job.id ? .published : (cancellationRequested || Task.isCancelled ? .cancelled : .failed)
                JobRecord.checkpoint(self,job:job,requestID:requestID,state:String(describing:lastOutcome!))
                activeJob = nil
                isExporting = false
                activeTrace = nil
                execution = nil
            }
            let trace = RenderTrace(job.id, owner: self)
            activeTrace = trace
            let task = Task { @MainActor in
                await RenderTrace.$current.withValue(trace) { await run(job, trace: trace) }
            }
            execution = task
            return await withTaskCancellationHandler {
                await task.value
            } onCancel: {
                task.cancel()
                Task { @MainActor in self.cancel(jobID: job.id) }
            }
        } catch {
            status = error is CancellationError ? "Export cancelled." : error.localizedDescription
            return nil
        }
    }

    private func run(_ job: RenderJob, trace: RenderTrace) async -> URL? {
        trace.measure(job)
        let output: URL?
        var nativeExecutionFailure: NativeExecutionFailure?
        do {
            try trace.begin(.staging)
            await Self.recovery.value
            try Task.checkCancellation()
            try await Task.detached(priority: .utility) { try ArtifactStorage.prepare(job) }.value
            try checkOwnership(job)
            status = "Checking source timing and color…"
            let resolved = try await RenderPolicy.prepare(job)
            try checkOwnership(job)
            activeJob = resolved
            guard let plan = resolved.executionPlan else { throw StudioError.message("Missing execution plan.") }
            try trace.begin(.encoding)
            switch plan.target {
            case .software, .videoToolbox, .expert:
                output = await exportWithFFmpeg(resolved)
            case .apple:
                guard library.appleExportAvailable, let asset = library.asset, asset.url == job.source else {
                    throw StudioError.message("Apple export requires the original recording.")
                }
                output = await exportWithApple(asset: asset, job: resolved)
                nativeExecutionFailure = lastNativeExecutionFailure
            case .metal, .mps, .coreML:
                throw StudioError.message("No application execution adapter is registered for \(plan.target.rawValue).")
            }
        } catch {
            if error is CancellationError { cancellationRequested = true }
            nativeExecutionFailure = error as? NativeExecutionFailure
            if nativeExecutionFailure != nil { lastNativeExecutionFailure = nativeExecutionFailure }
            if job.backend == .ffmpeg && job.recipe.options.useCustom && !cancellationRequested {
                result = nil
                status = "FFmpeg failed: " + error.localizedDescription
            } else {
                status = cancellationRequested ? "Export cancelled." : error.localizedDescription
            }
            output = nil
        }
        // Do not release ownership or permit a retry until cleanup completes.
        if output == nil, !cancellationRequested, !Task.isCancelled {
            let origin: ProcessingFailure.Origin
            if nativeExecutionFailure != nil || lastNativeExecutionFailure != nil { origin = .appleFramework }
            else if validationFailure != nil { origin = .artifactValidation }
            else if job.backend == .apple { origin = .applicationAdapter }
            else if job.backend == .ffmpeg { origin = .legacyBackend }
            else { origin = .processing }
            let evidence = ProcessingFailure(outcome: "failed", origin: origin,
                build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown",
                system: ProcessInfo.processInfo.operatingSystemVersionString, stage: stage.rawValue,
                message: status, job: activeJob ?? job, audit: HEVCQualification.audit,
                validation: validationFailure?.report, observed: validationFailure?.observed,
                nativeExecutionFailure: nativeExecutionFailure ?? lastNativeExecutionFailure)
            do {
                lastReportURL = try await Task.detached(priority: .utility) { try evidence.save() }.value
            } catch {
                status += " Could not save processing report: " + error.localizedDescription
            }
        }
        trace.transition(.cleanup)
        await Task.detached(priority: .utility) { ArtifactStorage.cleanup(job) }.value
        trace.finish()
        lastPerformance = trace.complete()
        return output
    }

    private func checkOwnership(_ job: RenderJob) throws {
        try Task.checkCancellation()
        guard activeJob?.id == job.id, library.currentSelection == job.selection,
              !cancellationRequested else { throw CancellationError() }
        try job.verifySource()
    }

    private func publish(_ job: RenderJob) async throws {
        try checkOwnership(job)
        try RenderTrace.current?.begin(.validation)
        status = "Validating output…"
        let finished = NativeArtifactValidator.supports(job) ? try await job.recordingEncoderDigest() : job
        try checkOwnership(finished)
        activeJob = finished
        let artifact: RenderArtifact
        do { artifact = try await validator.validate(finished) }
        catch {
            validationFailure = error as? ArtifactValidationError
            throw error
        }
        try RenderTrace.current?.begin(.publication)
        // No suspension from final ownership check through rename and UI commit.
        try checkOwnership(job)
        guard artifact.job.id == job.id else { throw StudioError.message("Validation belongs to another job.") }
        try ArtifactStorage.publish(artifact)
        lastReportURL = job.destination.deletingLastPathComponent().appendingPathComponent("provenance.json")
        completedArtifact = artifact
        completedJob = artifact.job
        result = job.destination
        progress = 1
    }

    func cancel() {
        if let job = activeJob { cancel(jobID: job.id) }
        else if let auditTask { auditTask.cancel(); status = "Cancelling audit…" }
        else if isInspecting { ffmpeg.cancel() }
    }

    func cancel(jobID: UUID) {
        guard activeJob?.id == jobID, !cancellationRequested, stage != .cleanup, completedArtifact?.job.id != jobID else { return }
        cancellationRequested = true
        status = "Cancelling… Waiting for the current stage to stop."
        activeTrace?.cancelRequested()
        activeTrace?.native("Cancellation requested")
        execution?.cancel()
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
                backend: .ffmpeg, options: recipe.options, hardware: activeJob?.policy?.hardware ?? capabilities?.evidence?.hardware[recipe.codec])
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
            UIApplication.shared.isIdleTimerDisabled = false
        }

        do {
            if let control = recipe.writerTrial {
                let trace = RenderTrace.current
                var completed = job
                completed.motionSummary = try await WriterTrial.write(job, control: control) { trace?.report($0, during: .encoding) }
                try checkOwnership(completed)
                try await publish(completed)
                status = "Video-only export ready. Native validation passed. " + HEVCQualification.audit
                if let summary = completed.motionSummary {
                    status += " · \(summary.synthesized) synthesized, \(summary.duplicated) held, \(summary.captured) original · \(Int(summary.fps)) fps"
                }
                return job.destination
            }
            let preset = AppleExport.preset(recipe.codec)
            let sourceVideo = job.descriptor?.video
            let sourceFormat = ["codec": sourceVideo?.codec.value ?? "unknown",
                "dimensions": "\(sourceVideo?.width.value.map { String($0) } ?? "unknown")x\(sourceVideo?.height.value.map { String($0) } ?? "unknown")",
                "pixelFormat": sourceVideo?.pixelFormat.value ?? "unknown",
                "bitDepth": sourceVideo?.bitDepth.value.map { String($0) } ?? "unknown",
                "range": sourceVideo?.range.value ?? "unknown",
                "primaries": sourceVideo?.primaries.value ?? "unknown",
                "transfer": sourceVideo?.transfer.value ?? "unknown",
                "matrix": sourceVideo?.matrix.value ?? "unknown"]
            let requestedSettings = ["preset": preset, "codec": recipe.codec, "container": "MP4"]
            let compatible: Bool
            do { compatible = try await AppleExport.available(recipe.codec, for: asset) }
            catch {
                if error is CancellationError || Task.isCancelled { throw CancellationError() }
                throw NativeExecutionFailure.failed(component: "AVAssetExportSession",
                    operation: "determineCompatibility(ofExportPreset:with:outputFileType:)",
                    stage: "writer capability", error: error,
                    requested: requestedSettings,
                    source: sourceFormat, destination: ["container": "MP4", "codec": recipe.codec, "preset": preset])
            }
            try checkOwnership(job)
            guard compatible else {
                throw NativeExecutionFailure.rejected(component: "AVAssetExportSession",
                    operation: "determineCompatibility(ofExportPreset:with:outputFileType:)",
                    stage: "writer capability", result: "returned false; the compatibility query provides no NSError",
                    requested: requestedSettings,
                    source: sourceFormat, destination: ["container": "MP4", "codec": recipe.codec, "preset": preset])
            }
            guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
                throw NativeExecutionFailure.rejected(component: "AVAssetExportSession",
                    operation: "init(asset:presetName:)", stage: "writer creation",
                    result: "returned nil; initializer provides no NSError",
                    requested: requestedSettings,
                    source: sourceFormat, destination: ["container": "MP4", "codec": recipe.codec, "preset": preset])
            }
            guard let plan = job.executionPlan, plan.target == .apple else { throw StudioError.message("Missing Apple execution plan.") }
            let nativeSettings = plan.graph.previewSettings(recipe)
            let composition = try await LivePreviewCoordinator.makeComposition(asset: asset, settings: nativeSettings, color: job.policy?.color)
            if let rate = job.policy?.appleRate, let scale = Int32(exactly: rate.numerator) {
                composition.sourceTrackIDForFrameTiming = kCMPersistentTrackID_Invalid
                composition.frameDuration = CMTime(value: rate.denominator, timescale: scale)
            } else if job.policy?.timing == .preserve {
                let tracks: [AVAssetTrack]
                do { tracks = try await asset.loadTracks(withMediaType:.video) }
                catch { throw NativeExecutionFailure.failed(component: "AVAsset", operation: "loadTracks(withMediaType:video)", stage: "composition timing setup", error: error) }
                guard let track = tracks.first else { throw StudioError.message("Application adapter precondition: source video track is absent.") }
                composition.sourceTrackIDForFrameTiming = track.trackID
            } else { throw StudioError.message("No source track or explicit output clock.") }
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
            try checkOwnership(job)
            let monitor = Task { @MainActor in
                for await state in session.states(updateInterval: 0.15) {
                    guard !Task.isCancelled else { return }
                    if case .exporting(let value) = state { self.report(Double(value.fractionCompleted)) }
                    if case .completed = state { return }
                    if case .failed = state { return }
                    if case .cancelled = state { return }
                }
            }
            do {
                try await session.export(to: url, as: .mp4)
                monitor.cancel()
                await monitor.value
            } catch {
                monitor.cancel()
                await monitor.value
                if Task.isCancelled || cancellationRequested { throw CancellationError() }
                throw NativeExecutionFailure.failed(component: "AVAssetExportSession",
                    operation: "export(to:as:)", stage: "encoding", error: error,
                    requested: requestedSettings,
                    source: sourceFormat, destination: ["container": "MP4", "codec": recipe.codec, "preset": preset])
            }
            try checkOwnership(job)
            switch session.status {
            case .completed:
                try await publish(job)
                let effects = nativeSettings.hasNativeEffects || recipe.options.volume < 0
                    ? "Apple native effects applied"
                    : "Apple export"
                status = "\(test ? "Test" : "Export") ready · \(Int(renderSize.width)) × \(Int(renderSize.height)) · \(effects). Saved in Files → Local Cut → Exports."
                if recipe.codec == "HEVC", NativeArtifactValidator.supports(job),
                   let source = job.descriptor, HEVCQualification.matches(source) {
                    status += " Native HEVC Main validated. " + HEVCQualification.audit
                }
                return job.destination
            case .cancelled:
                throw CancellationError()
            default:
                if let error = session.error {
                    throw NativeExecutionFailure.failed(component: "AVAssetExportSession",
                        operation: "export(to:as:)", stage: "encoding", error: error,
                        requested: requestedSettings,
                        source: sourceFormat, destination: ["container": "MP4", "codec": recipe.codec, "preset": preset])
                }
                throw NativeExecutionFailure.rejected(component: "AVAssetExportSession",
                    operation: "export(to:as:)", stage: "encoding",
                    result: "ended with status \(session.status.rawValue); session.error is nil",
                    requested: requestedSettings,
                    source: sourceFormat, destination: ["container": "MP4", "codec": recipe.codec, "preset": preset])
            }
        } catch {
            if error is CancellationError { cancellationRequested = true }
            lastNativeExecutionFailure = error as? NativeExecutionFailure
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
        guard gainDB.isFinite else { throw StudioError.message("Application precondition: native audio gain must be finite.") }
        let volume = pow(10, gainDB / 20)
        guard volume <= 1 else {
            throw StudioError.message("Application precondition: AVMutableAudioMixInputParameters.setVolume uses normalized volume in the documented 0...1 range; requested \(gainDB) dB maps to \(volume), above unity. No native amplification adapter is registered.")
        }
        guard gainDB < 0 else { return nil }
        let tracks: [AVAssetTrack]
        do { tracks = try await asset.loadTracks(withMediaType: .audio) }
        catch { throw NativeExecutionFailure.failed(component: "AVAsset", operation: "loadTracks(withMediaType:audio)", stage: "audio mix setup", error: error) }
        guard let track = tracks.first else { return nil }
        let parameters = AVMutableAudioMixInputParameters(track: track)
        parameters.setVolume(Float(volume), at: .zero)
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

extension RenderCoordinator {
    func auditPublished() {
        guard !isExporting, !isInspecting, let previous = completedArtifact else { return }
        isInspecting = true
        recheck = nil
        status = "Auditing published output…"
        auditTask = Task {
            defer { isInspecting = false; auditTask = nil }
            do {
                var job = try await SampleValidation.stage(previous)
                let root = job.recheckRoot
                defer { if let root { try? FileManager.default.removeItem(at:root) } }
                if job.backend == .ffmpeg {
                    job = try await RenderPolicy.prepare(job)
                }
                let checked = try await ArtifactValidator().validate(job)
                try Task.checkCancellation()
                guard checked.sha256 == previous.sha256 else { throw StudioError.message("Published digest mismatch.") }
                recheck = checked.report
                status = "Exhaustive audit passed. Published movie unchanged."
            } catch { status = Task.isCancelled ? "Audit cancelled" : error.localizedDescription }
        }
    }
}
