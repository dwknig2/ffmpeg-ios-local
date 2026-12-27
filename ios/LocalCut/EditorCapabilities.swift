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

/// A value projection rebuilt from current draft state. It never runs the export planner while editing.
@MainActor
struct EditorChoices {
    let project: EditingProject
    let evidence: EditorEvidence?
    let pending: String

    var hasAudio: Bool { evidence?.source.audio != nil }
    var expert: Bool { project.exportEngine == "FFmpeg" && project.ffmpeg.useCustom }
    var conflict: String? { problem(project.profile) }
    /// A loaded source makes rendering available as an action. The executor reports plan errors after the user requests it.
    var canRender: Bool { evidence != nil }

    func problem(_ profile: EngineProfile, crop: CropMode? = nil) -> String? {
        guard let evidence else { return pending }
        do {
            let recipe = RenderJob.Recipe(project: project, profile: profile, proposedCrop: crop)
            _ = try evidence.plan(recipe)
            return nil
        } catch { return error.localizedDescription }
    }

    /// Editor controls describe a draft. Capability checks happen on preview or execution requests.
    func allows(_ change: (inout EngineProfile) -> Void) -> Bool { true }

    func allows<T>(_ key: WritableKeyPath<FFmpegOptions, T>, _ value: T) -> Bool { true }

    func canCrop(_ value: CropMode) -> Bool { true }

    var canEditExpert: Bool {
        // A blank or incomplete command is a draft. Test eligibility separately
        // so the user can correct it without enabling an invalid render. Parked
        // engine-specific settings remain editable for later restoration.
        return true
    }

    func proposalProblem(_ proposal: EditRecipeProposal) -> String? {
        guard proposal.sharpen.isFinite, (0...1).contains(proposal.sharpen) else {
            return "Sharpen must be a finite value from zero through one."
        }
        return nil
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
        guard project.development == nil, evidence != nil, conflict != nil else { return [] }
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
        var next = defaults(for: project.exportEngine)
        // Reset other values to source-aware defaults without discarding a rate
        // the owner deliberately selected for this source.
        next.setRate(project.profile.rate)
        return next
    }

    /// First switch carries forward compatible settings. Incompatible settings
    /// stay parked and the user reviews the destination profile before switching.
    func destination(_ engine: String) -> EngineProfile {
        if engine == project.exportEngine { return project.profile }
        if let stored = project.inactiveProfile, stored.engine == engine { return stored }
        var candidate = defaults(for:engine)
        // Keep common choices the owner made. Leave backend-specific controls in
        // the parked profile until that backend becomes active again.
        let current = project.profile
        if project.origins["codec"] == .explicit || project.origins["codec"] == .imported || project.origins["codec"] == .assistant {
            candidate.codec = current.codec
        }
        let timingOrigin = project.origins["timing"]
        if timingOrigin == .explicit || timingOrigin == .imported || timingOrigin == .assistant {
            candidate.setRate(current.rate)
        }
        let colorOrigin = project.origins["color"]
        if colorOrigin == .explicit || colorOrigin == .imported || colorOrigin == .assistant {
            candidate.options.colorPolicy = current.options.colorPolicy
        }
        for key:WritableKeyPath<FFmpegOptions,Double> in [\.brightness,\.contrast,\.gamma,\.saturation,\.sharpen] {
            candidate.options[keyPath:key] = current.options[keyPath:key]
        }
        candidate.options.width = current.options.width
        candidate.options.scaleFilter = current.options.scaleFilter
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
