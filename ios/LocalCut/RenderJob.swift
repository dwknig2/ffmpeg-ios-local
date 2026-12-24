import Foundation

/// Immutable v1 request. Export reads the original even when the player uses a proxy.
/// A file stamp is a change detector for a local import, not a content digest.
struct RenderJob: Identifiable, Sendable, Codable {
    enum Backend: String, Sendable, Codable { case apple, ffmpeg }
    struct Revision: Equatable, Sendable, Codable {
        let bytes: Int
        let modified: Date

        init(source: URL) throws {
            let values = try URL(fileURLWithPath: source.path).resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            guard let bytes = values.fileSize, bytes > 0, let modified = values.contentModificationDate else {
                throw StudioError.message("Cannot verify the imported recording.")
            }
            self.bytes = bytes
            self.modified = modified
        }
    }

    let id: UUID
    let selection: MediaSelection
    let source: URL
    let revision: Revision
    let proxyDuration: Double?
    let policy: RenderPolicy?
    var executionPlan: ExecutionPlan? { policy?.plan }
    let descriptor: SourceDescriptor?
    var proxyTiming: ProxyTimingEvidence { proxyDuration == nil ? .originalTimeline : .approximateUnmapped }
    let recipe: Recipe
    let backend: Backend
    let test: Bool
    var validation: ValidationDepth?
    var depth: ValidationDepth { validation ?? .standard }
    var sourceCacheHit: Bool?
    var recheckRoot: URL?
    var encoderHashSeconds: Double?
    let destination: URL
    private(set) var encoderDigest: String?
    var motionSummary: MotionSummary?

    /// Capture the finished writer's bytes before handing staging to the validator.
    func recordingEncoderDigest() async throws -> Self {
        try Task.checkCancellation()
        var copy = self
        let start = ProcessInfo.processInfo.systemUptime
        copy.encoderDigest = try ArtifactStorage.digest(stagedURL).1
        copy.encoderHashSeconds = ProcessInfo.processInfo.systemUptime - start
        return copy
    }

    init(selection: MediaSelection, source: URL, proxyDuration: Double?,
         recipe: Recipe, test: Bool, folder: URL, descriptor: SourceDescriptor? = nil, id: UUID = UUID(), policy: RenderPolicy? = nil) throws {
        guard recipe.hasValidRange else { throw StudioError.message("Choose a valid start and end.") }
        self.policy = policy
        let backend: Backend
        switch recipe.engine {
        case "Apple": backend = .apple
        case "FFmpeg": backend = .ffmpeg
        default: throw StudioError.message("Unknown export engine.")
        }
        guard backend != .apple || proxyDuration == nil else {
            throw StudioError.message("Choose FFmpeg to export the original recording.")
        }
        self.id = id
        self.selection = selection
        self.source = source
        revision = try Revision(source: source)
        if policy != nil && descriptor?.revision != revision { throw StudioError.message("Original changed during inspection.") }
        if let descriptor, descriptor.selection == selection, descriptor.revision == revision {
            self.descriptor = descriptor
        } else {
            self.descriptor = nil
        }
        self.proxyDuration = proxyDuration
        self.recipe = recipe
        self.backend = backend
        self.test = test
        let prefix = backend == .ffmpeg ? "LocalCut-FFmpeg" : "LocalCut"
        destination = folder.appendingPathComponent("LocalCut-\(id.uuidString)", isDirectory: true).appendingPathComponent("\(prefix)-\(test ? "test" : "export")-\(id.uuidString).mp4")
    }

    var stagingDirectory: URL {
        (recheckRoot ?? destination.deletingLastPathComponent().deletingLastPathComponent())
            .appendingPathComponent(".lcut-staging-\(id.uuidString)", isDirectory: true)
    }
    var stagedURL: URL { stagingDirectory.appendingPathComponent(destination.lastPathComponent) }

    func verifySource() throws {
        guard try Revision(source: source) == revision else {
            throw StudioError.message("The imported recording changed during export.")
        }
    }

    struct Recipe: Sendable, Codable {
        let writerTrial: WriterTrial.Control?
        let engine: String
        let codec: String
        let trimStart: MediaRatio.Timestamp?
        let trimEnd: MediaRatio.Timestamp?
        let start: Double
        let end: Double
        let duration: Double
        let crop: CropMode
        let cropPosition: Double
        let options: FFmpegOptions
        let requested: ProcessingRecipe?
        let keyInterval: Int?
        let allowReordering:Bool?
        let effects: [FilterStep]?
        let motion: MotionSettings?
        var timingPolicy: TimingPolicy {
            if let motion, motion.method != .duplicate, case .constantRate(let rate) = options.timingPolicy {
                return .interpolate(rate)
            }
            return options.timingPolicy
        }

        @MainActor
        init(project: EditingProject, profile: EngineProfile? = nil, proposedCrop: CropMode? = nil) {
            var settings = profile ?? project.profile
            var writer: WriterTrial.Control?
            if settings.engine == "Apple" {
                if let override = project.development {
                    writer = override.control
                    if let width = override.outputWidth {
                        settings.options.width = width
                        settings.options.scaleFilter = "Lanczos"
                    }
                    settings.codec = override.control.experiment?.codec ?? "H.264"
                    settings.options.audio = "Remove"
                    settings.options.colorPolicy = override.control.experiment?.policy ?? .preserve
                    settings.setRate(override.rate)
                }
                #if DEBUG
                if writer == nil { writer = WriterTrial.control }
                #endif
            }
            keyInterval = writer == nil ? nil : project.development?.keyInterval
            allowReordering = writer == nil ? nil : project.development?.allowReordering
            var active = project.document()
            active.inactiveProfile = nil
            requested = active
            effects = project.bypass ? [] : project.effects
            writerTrial = writer
            motion = writer != nil && settings.rate != nil ? project.development?.motion ?? MotionSettings() : nil
            engine = settings.engine
            codec = settings.codec
            let clock = MediaRatio(1, 1_000_000)!
            // UI seconds are quantized once at capture to FFmpeg's microsecond clock.
            trimStart = Int64(exactly: (project.start * 1_000_000).rounded()).map { MediaRatio.Timestamp(ticks: $0, timeBase: clock) }
            trimEnd = Int64(exactly: (project.end * 1_000_000).rounded()).map { MediaRatio.Timestamp(ticks: $0, timeBase: clock) }
            start = project.start
            end = project.end
            duration = project.duration
            crop = proposedCrop ?? project.crop
            cropPosition = project.cropPosition
            var options = settings.options
            options.codec = codec
            self.options = options
        }

        var hasValidRange: Bool {
            guard let trimStart, let trimEnd, trimEnd.ticks > trimStart.ticks else { return false }
            return FrameGeometry.validRange(start: start, end: end, duration: duration)
        }

        func renderTicks(test: Bool) -> Int64 {
            guard let trimStart, let trimEnd, let delta = try? trimEnd.delta(from: trimStart) else { return 0 }
            return test ? min(10_000_000, delta.ticks) : delta.ticks
        }

        func renderDuration(test: Bool) -> Double { Double(renderTicks(test: test)) / 1_000_000 }

        func arguments(input: URL, output: URL, test: Bool) throws -> [String] {
            try options.arguments(input: input, output: output, start: Double(trimStart?.ticks ?? 0) / 1_000_000,
                                  duration: renderDuration(test: test), crop: crop, position: cropPosition)
        }
    }
}

extension RenderJob {
    var removesAudio: Bool {
        if recipe.writerTrial != nil { return recipe.options.audio == "Remove" }
        return backend == .ffmpeg && recipe.options.audio == "Remove"
    }
}
