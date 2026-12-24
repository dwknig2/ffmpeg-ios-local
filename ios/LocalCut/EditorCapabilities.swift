import AVFoundation
import Foundation
import Darwin
import Observation

/// The editor and writer use the same MP4 preset capability query. An editor
/// result never authorizes execution after the job has been captured.
enum AppleExport {
    static func preset(_ codec: String) -> String {
        codec == "HEVC" ? AVAssetExportPresetHEVCHighestQuality : AVAssetExportPresetHighestQuality
    }

    @MainActor
    static func available(_ codec: String, for asset: AVAsset) async throws -> Bool {
        try await ApplePreparation<Bool>().value { complete in
            AVAssetExportSession.determineCompatibility(ofExportPreset: preset(codec), with: asset, outputFileType: .mp4) {
                complete(.success($0))
            }
        }
    }
}

struct EditorEvidence {
    let source: SourceDescriptor
    let frames: [Int: CadenceEvidence]
    let originalPlayable: Bool
    let appleCodecs: Set<String>
    var hardware: [String: VideoToolboxEvidence] = [:]

    func matches(_ selection: MediaSelection?, _ revision: RenderJob.Revision?) -> Bool {
        source.selection == selection && source.revision == revision
    }

    func plan(_ recipe: RenderJob.Recipe, test: Bool = false) throws -> ExecutionPlan {
        let graph = try OperationGraph(recipe: recipe, test: test)
        let target = try ExecutionPlan.select(recipe)
        if target == .apple {
            guard originalPlayable else { throw StudioError.message("Apple needs a playable original. Use FFmpeg for this proxy.") }
            guard recipe.writerTrial != nil || appleCodecs.contains(recipe.codec) else {
                throw StudioError.message("Apple’s \(recipe.codec) preset is unavailable for this source. Select an available codec or FFmpeg.")
            }
        }
        if target == .videoToolbox && hardware[recipe.codec] == nil {
            throw StudioError.message("Check VideoToolbox in FFmpeg Export or select Software.")
        }
        return try ExecutionPlan.build(recipe: recipe, test: test, graph: graph, source: source,
            frames: frames, hardware: hardware[recipe.codec],
            input: URL(fileURLWithPath: "/original.mov"), output: URL(fileURLWithPath: "/job/output.mp4"))
    }
}

/// A value projection rebuilt from the current edit state. All proposed changes
/// go through the real planner with cached evidence, including individual tags.
@MainActor
struct EditorChoices {
    let project: EditingProject
    let evidence: EditorEvidence?
    let pending: String

    var hasAudio: Bool { evidence?.source.audio != nil }
    var expert: Bool { project.exportEngine == "FFmpeg" && project.ffmpeg.useCustom }
    var conflict: String? { problem(project.profile) }
    var canRender: Bool { conflict == nil }

    func problem(_ profile: EngineProfile, crop: CropMode? = nil) -> String? {
        guard let evidence else { return pending }
        do {
            let recipe = RenderJob.Recipe(project: project, profile: profile, proposedCrop: crop)
            _ = try evidence.plan(recipe)
            return nil
        } catch { return error.localizedDescription }
    }

    func allows(_ change: (inout EngineProfile) -> Void) -> Bool {
        var proposed = project.profile
        change(&proposed)
        return problem(proposed) == nil
    }

    func allows<T>(_ key: WritableKeyPath<FFmpegOptions, T>, _ value: T) -> Bool {
        !expert && allows { $0.options[keyPath: key] = value }
    }

    func canCrop(_ value: CropMode) -> Bool {
        !expert && problem(project.profile, crop: value) == nil
    }

    var canEditExpert: Bool {
        guard project.exportEngine == "FFmpeg" else { return false }
        // A blank or incomplete command is a draft. Test eligibility separately
        // so the user can correct it without enabling an invalid render.
        return allows {
            $0.options.useCustom = true
            $0.options.customInput = ""
            $0.options.custom = ExpertPreset.h264Silent.arguments
        }
    }

    func proposalProblem(_ proposal: EditRecipeProposal) -> String? {
        guard project.exportEngine == "FFmpeg", !expert else { return "Select standard FFmpeg controls first." }
        var proposed = project.profile
        proposed.options = EditingProject.applying(proposal, to: proposed.options)
        if proposal.audioDenoise && proposed.options.audio != "Encode" {
            return "Select AAC audio encoding before applying noise reduction."
        }
        return problem(proposed)
    }

    func defaults(for engine: String) -> EngineProfile {
        // Preserve the source clock and color. Never infer SDR from absent tags.
        let originalH264 = evidence?.source.video?.codec.value == "h264" && evidence?.source.video?.bitDepth.value == 8
        let preferred = originalH264 ? "H.264" : "HEVC"
        var profile = EngineProfile(engine: engine, codec: preferred, options: FFmpegOptions())
        if engine == "Apple", let codecs = evidence?.appleCodecs, !codecs.contains(preferred),
           let available = codecs.sorted().first { profile.codec = available }
        return profile
    }

    /// Suggest only changes that actually produce an executable plan.
    var resolutions: [(String, EngineProfile)] {
        guard project.development == nil, evidence != nil, !canRender else { return [] }
        var results: [(String, EngineProfile)] = []
        func add(_ label: String, _ modify: (inout EngineProfile) -> Void) {
            var next = project.profile
            modify(&next)
            if problem(next) == nil { results.append((label, next)) }
        }
        if expert {
            add("Return to standard FFmpeg") { $0.options.useCustom = false }
            return results
        }
        if project.exportEngine == "FFmpeg" {
            add("Use software encoding") { $0.options.encoder = "Software" }
        }
        for codec in ["H.264", "HEVC"] { add("Use " + codec) { $0.codec = codec } }
        for policy in OutputColorPolicy.allCases { add(policy.rawValue) { $0.options.colorPolicy = policy } }
        add("Keep original timing") { $0.setRate(nil) }
        for rate in EngineProfile.rates { add("Convert to " + rate.description + " fps") { $0.setRate(rate) } }
        return results
    }

    var resetProfile: EngineProfile {
        var candidate = defaults(for: project.exportEngine)
        // Reset must not manufacture a CFR decision for a variable-rate source.
        if problem(candidate) != nil {
            candidate.options.fps = project.ffmpeg.fps
            candidate.options.fractionalRate = project.ffmpeg.fractionalRate
            if problem(candidate) != nil { candidate.options.colorPolicy = project.ffmpeg.colorPolicy }
        }
        return candidate
    }

    /// First switch carries forward compatible settings. Incompatible settings
    /// stay parked and the user reviews the destination profile before switching.
    func destination(_ engine: String) -> EngineProfile {
        if engine == project.exportEngine { return project.profile }
        if let stored = project.inactiveProfile, stored.engine == engine { return stored }
        var candidate = project.profile
        candidate.engine = engine
        if !expert {
            if engine == "Apple", let codecs = evidence?.appleCodecs, !codecs.contains(candidate.codec),
               project.origins["codec"] == .source { candidate.codec = defaults(for:engine).codec }
            return candidate
        }
        candidate = defaults(for: engine)
        if expert { return candidate }
        candidate.options.fps = project.ffmpeg.fps
        candidate.options.fractionalRate = project.ffmpeg.fractionalRate
        candidate.options.colorPolicy = project.ffmpeg.colorPolicy
        return candidate
    }
}

/// One bounded cache entry for the currently selected original. Invalidated on
/// generation changes, source writes and replacement. No frames are kept.
@MainActor
@Observable
final class EditorCapabilities {
    private let library: MediaLibraryStore
    private let project: EditingProject
    private(set) var evidence: EditorEvidence?
    private(set) var status = "Checking original media…"
    private(set) var checking = false
    private(set) var needsReselection = false
    typealias Scan = @MainActor (URL, SourceDescriptor) async throws -> [Int: CadenceEvidence]
    @ObservationIgnored private let scan: Scan
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var monitor: DispatchSourceFileSystemObject?
    @ObservationIgnored private var token = UUID()

    init(library: MediaLibraryStore, project: EditingProject, scan: @escaping Scan = {
        if $1.isNative { return $1.decodedFrames }
        return try await SourceInspection.analyzeFrames($0, inspecting: $1)
    }) {
        self.scan = scan
        self.library = library
        self.project = project
    }

    var choices: EditorChoices {
        let current = !checking && evidence?.source.selection == library.currentSelection ? evidence : nil
        return EditorChoices(project: project, evidence: current, pending: checking && library.inspectionProgress != nil ? library.inspectionStatus : status)
    }

    func invalidate() {
        token = UUID()
        task?.cancel()
        task = nil
        monitor?.cancel()
        monitor = nil
        evidence = nil
        checking = false
        needsReselection = false
        status = "Checking original media…"
    }

    func stop() {
        library.cancelInspection()
        invalidate()
        status = "Source checks stopped. Retry to enable rendering."
    }

    func retry(compatibility: Bool = false) {
        guard !checking, !needsReselection else { return }
        invalidate()
        library.retryInspection(compatibility: compatibility)
        refresh()
    }

    func refresh() {
        guard !needsReselection, let selection = library.currentSelection, let url = library.sourceURL else { return }
        if checking { return }
        if let evidence, evidence.source.selection == selection {
            if !evidence.matches(selection, try? RenderJob.Revision(source: url)) { originalChanged() }
            return
        }
        invalidate()
        checking = true
        let current = token
        watch(url, token: current)
        task = Task { [weak self] in
            guard let self else { return }
            defer {
                if token == current { checking = false; task = nil }
            }
            do {
                let measurementStart = ProcessInfo.processInfo.systemUptime
                defer { PerformanceSample.logDuration("editor preflight", from: measurementStart) }
                await library.waitForInspection()
                try Task.checkCancellation()
                let revision = try RenderJob.Revision(source: url)
                let source: SourceDescriptor
                if let cached = library.sourceDescriptor, cached.selection == selection, cached.revision == revision {
                    source = cached
                } else {
                    throw StudioError.message(library.inspectionStatus)
                }
                guard source.video != nil else { throw StudioError.message("No video stream. Select a video recording.") }
                status = "Checking source timing and color…"
                let frames = try await scan(url, source)
                try Task.checkCancellation()
                let original = library.appleExportAvailable && library.asset?.url == url
                var available = Set<String>()
                status = "Checking Apple export presets…"
                if original, let asset = library.asset {
                    for codec in ["H.264", "HEVC"] {
                        if try await AppleExport.available(codec, for: asset) { available.insert(codec) }
                    }
                }
                try Task.checkCancellation()
                guard token == current, library.currentSelection == selection else { return }
                guard try RenderJob.Revision(source: url) == source.revision else {
                    throw StudioError.message("Original changed during inspection. Select it again.")
                }
                evidence = EditorEvidence(source: source, frames: frames, originalPlayable: original, appleCodecs: available)
                checking = false
                if project.ownsMediaRecipe {
                    NativeOutput.configure(choices,reset:false)
                } else if !project.hasSavedRecipe {
                    // An isolated client chooses its own engine. Derive the matching
                    // source codec without resetting that choice or any adjustments.
                    let defaults = choices.defaults(for:project.exportEngine)
                    if project.origins["codec"] == .source { project.codec = defaults.codec }
                }
                // Hardware via FFmpeg requires an explicit compatibility check.
                status = "Source checks complete."
            } catch {
                guard token == current else { return }
                status = error.localizedDescription
            }
        }
    }

    func checkLegacyEncoder() {
        guard !checking, project.exportEngine == "FFmpeg", evidence != nil else { return }
        status = "Checking encoder with FFmpeg and FFprobe…"
        let codec = project.codec
        let current = token
        checking = true
        task = Task { [weak self] in
            guard let self else { return }
            defer { if token == current { checking = false; task = nil } }
            let result: VideoToolboxEvidence
            do { result = try await VideoToolboxEvidence.probe(codec: codec) }
            catch is CancellationError { return }
            catch { result = VideoToolboxEvidence(codec: codec, decodedLuma: nil, diagnostic: error.localizedDescription) }
            guard !Task.isCancelled, token == current, evidence?.source.selection == library.currentSelection else { return }
            evidence?.hardware[codec] = result
        }
    }

    func originalChanged() {
        library.cancelInspection()
        invalidate()
        needsReselection = true
        status = "Recording changed. Reselect it in the library to refresh timing and playback."
    }

    func waitForChecks() async { await task?.value }

    func requireCurrent(_ job: RenderJob) throws {
        if let evidence, evidence.source.selection == job.selection, evidence.source.revision != job.revision {
            originalChanged()
        }
        guard let evidence, evidence.matches(job.selection, job.revision) else {
            throw StudioError.message("Source checks are incomplete or stale. Reselect the recording.")
        }
        _ = try evidence.plan(job.recipe, test: job.test)
    }

    private func watch(_ url: URL, token current: UUID) {
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let events = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
            eventMask: [.write, .extend, .rename, .delete, .revoke, .attrib], queue: .main)
        events.setEventHandler { [weak self] in
            Task { @MainActor in
                guard let self, self.token == current else { return }
                self.originalChanged()
            }
        }
        events.setCancelHandler { close(fd) }
        monitor = events
        events.resume()
    }
}
