import CryptoKit
import Darwin
import Foundation

struct ArtifactValidationReport: Codable, Sendable {
    enum Outcome: String, Codable, Sendable { case passed, failed, indeterminate, notApplicable }
    struct Criterion: Codable, Sendable {
        let name: String
        let outcome: Outcome
        let required: Bool
        let detail: String
    }
    var criteria: [Criterion] = []
    var requested, performed: ValidationDepth?
    var seconds: [String:Double] = [:]
    var notes:[String] = []
    var sourceCacheHit:Bool?
    var sourceRescans:Int?
    var accepted: Bool { !criteria.isEmpty && criteria.allSatisfy { $0.outcome != .failed && (!$0.required || $0.outcome == .passed) } }
    mutating func record(_ name: String, _ outcome: Outcome, required: Bool = false, _ detail: String) {
        criteria.append(Criterion(name: name, outcome: outcome, required: required, detail: detail))
    }
}

struct ArtifactValidationError: LocalizedError {
    var observed: SourceDescriptor? = nil
    let report: ArtifactValidationReport
    var errorDescription: String? {
        "Output validation failed: " + report.criteria.filter {
            $0.outcome == .failed || ($0.required && $0.outcome != .passed)
        }.map { "\($0.name): \($0.detail)" }.joined(separator: "; ")
    }
}

struct RenderArtifact: Codable, Sendable {
    let job: RenderJob
    let source: SourceDescriptor
    let output: SourceDescriptor
    let report: ArtifactValidationReport
    let bytes: Int
    let sha256: String
    let applicationVersion: String
    let processingEngineVersion: String
}

/// Filesystem work runs on a utility executor except the final bounded rename and
/// revision check, which form a non-suspending commit with coordinator ownership.
enum ArtifactStorage {
    static func prepare(_ job: RenderJob) throws {
        try FileManager.default.createDirectory(at: job.stagingDirectory, withIntermediateDirectories: true)
        try Data(job.id.uuidString.utf8).write(to: job.stagingDirectory.appendingPathComponent("owner"), options: .withoutOverwriting)
    }

    static func cleanup(_ job: RenderJob) {
        guard owns(job.stagingDirectory, id: job.id) else { return }
        try? FileManager.default.removeItem(at: job.stagingDirectory)
    }

    private static func owns(_ directory: URL, id: UUID) -> Bool {
        let values = try? directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values?.isDirectory == true, values?.isSymbolicLink == false else { return false }
        return (try? String(contentsOf: directory.appendingPathComponent("owner"), encoding: .utf8)) == id.uuidString
    }

    /// Called once before this process starts any exports. Only marked direct children
    /// of Exports with the exact application staging namespace are eligible.
    static func recover(in folder: URL) {
        for url in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
            let prefix = ".lcut-staging-"
            guard url.lastPathComponent.hasPrefix(prefix),
                  let id = UUID(uuidString: String(url.lastPathComponent.dropFirst(prefix.count))),
                  owns(url, id: id) else { continue }
            try? FileManager.default.removeItem(at: url)
        }
    }

    static func digest(_ url: URL, progress: ((Double) -> Void)? = nil) throws -> (Int, String) {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink == false, let size = values.fileSize, size > 0 else {
            throw StudioError.message("Output must be a nonempty regular file.")
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        var count = 0, percent = 0
        while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty {
            try Task.checkCancellation()
            count += chunk.count
            hash.update(data: chunk)
            let fraction = Double(count) / Double(size)
            if Int(fraction * 100) > percent {
                percent = Int(fraction * 100)
                progress?(fraction)
            }
        }
        guard count == size else { throw StudioError.message("Output changed while hashing.") }
        return (size, hash.finalize().map { String(format: "%02x", $0) }.joined())
    }

    static func seal(_ artifact: RenderArtifact) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        try encoder.encode(artifact).write(to: artifact.job.stagingDirectory.appendingPathComponent("provenance.json"), options: .atomic)
    }

    static func publish(_ artifact: RenderArtifact) throws {
        let job = artifact.job
        guard artifact.report.accepted, owns(job.stagingDirectory, id: job.id),
              try RenderJob.Revision(source: job.stagedURL) == artifact.output.revision else {
            throw StudioError.message("Staged artifact ownership or revision changed.")
        }
        // RENAME_EXCL is atomic and never replaces a pre-existing destination.
        let result = job.stagingDirectory.path.withCString { source in
            job.destination.deletingLastPathComponent().path.withCString { destination in
                renamex_np(source, destination, UInt32(RENAME_EXCL))
            }
        }
        guard result == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }
}

@MainActor
protocol ArtifactValidating {
    func validate(_ job: RenderJob) async throws -> RenderArtifact
}

@MainActor
struct ArtifactValidator: ArtifactValidating {
    nonisolated init() {}
    func validate(_ job: RenderJob) async throws -> RenderArtifact {
        try Task.checkCancellation()
        if NativeArtifactValidator.supports(job) { return try await NativeArtifactValidator().validate(job) }
        if job.backend == .apple {
            var report = ArtifactValidationReport()
            report.requested = job.depth
            report.record("Apple-native validator coverage", .indeterminate, required: true,
                job.recipe.writerTrial != nil
                    ? "No matching AVAssetReader validation adapter is registered for this native writer contract. No FFprobe or FFmpeg compatibility validator was invoked; staged output remains unpublished."
                    : "No matching AVAssetReader validation adapter is registered for this source/output contract. No FFprobe or FFmpeg compatibility validator was invoked; staged output remains unpublished.")
            throw ArtifactValidationError(report: report)
        }
        return try await validateCompatibility(job)
    }

    func validateCompatibility(_ job: RenderJob) async throws -> RenderArtifact {
        let began = ProcessInfo.processInfo.systemUptime
        let source:SourceDescriptor
        if let cached = job.descriptor { source = cached }
        else { source = try await SourceInspection.read(job.source, selection:job.selection) }
        guard source.revision == job.revision,source.selection == job.selection else { throw StudioError.message("Source revision changed.") }
        let output = try await SourceInspection.read(job.stagedURL, selection: job.selection)
        var report = Self.evaluate(job: job, source: source, output: output)
        report.seconds["streamChecks"] = ProcessInfo.processInfo.systemUptime-began
        report.performed = job.depth == .quick ? .standard : job.depth
        report.notes.append("Compatibility validator · legacy backend or stream outside Apple coverage. Full decode required.")
        if let policy = job.policy {
            try policy.validateColor(output.video, report: &report)
            guard report.accepted else { throw ArtifactValidationError(observed: output, report: report) }
            let validationFrames = policy.sourceFrames
            if source.isNative {
                try RenderTrace.current?.begin(.sourceFrames)
                let start = ProcessInfo.processInfo.systemUptime
                if policy.timing == .preserve {
                    try await SampleValidation.timeline(job,source:source)
                } else {
                    try Data().write(to:TimelinePass(job:job,descriptor:source,output:false).url)
                }
                report.seconds["sourceRange"] = ProcessInfo.processInfo.systemUptime-start
            }
            try RenderTrace.current?.begin(.outputFrames)
            let scan = ProcessInfo.processInfo.systemUptime
            try await policy.validateFrames(job, source: source, output: output,
                validationSourceFrames: validationFrames, report: &report)
            report.seconds["outputTimeline"] = ProcessInfo.processInfo.systemUptime-scan
        }
        guard report.accepted else { throw ArtifactValidationError(observed: output, report: report) }
        // Decode every mapped A/V stream to a null sink. Metadata alone cannot detect
        // truncated packet payloads or decoder errors. This does not prove visual fidelity.
        let trace = RenderTrace.current
        try trace?.begin(.integrity)
        let decode = ProcessInfo.processInfo.systemUptime
        try await FFmpegService().execute(["-v", "error", "-xerror", "-err_detect", "explode",
            "-protocol_whitelist", "file", "-i", job.stagedURL.path,
            "-map", "0:v?", "-map", "0:a?", "-f", "null", "-"], progress: { elapsed in
                trace?.report(elapsed / job.recipe.renderDuration(test: job.test), during: .integrity)
            })
        report.seconds["legacyDecode"] = ProcessInfo.processInfo.systemUptime-decode
        report.record("decode integrity", .passed, required: true, "Complete A/V decode without reported errors; not a fidelity comparison")
        return try await Self.finish(job, source: source, output: output, report: report,
            provider: "FFprobe/FFmpeg " + FFmpegService.version)
    }

    static func finish(_ job: RenderJob, source: SourceDescriptor, output: SourceDescriptor,
                       report initial: ArtifactValidationReport, provider: String) async throws -> RenderArtifact {
        let trace = RenderTrace.current
        var report = initial
        report.requested = job.depth
        report.sourceCacheHit = job.sourceCacheHit
        report.sourceRescans = job.sourceCacheHit == true ? 0 : 1
        report.record("validator provider", .passed, required: true, provider)
        let usesNativeAppleValidator = provider.contains("NativeArtifactValidator") || provider.hasPrefix("Quick ·")
        if job.backend == .apple, usesNativeAppleValidator, let trace {
            let legacy = trace.legacyInvocations
            report.record("Apple-native isolation", legacy.isEmpty ? .passed : .failed, required: true,
                legacy.isEmpty ? "No FFmpeg or FFprobe worker/version request during this render." : legacy.joined(separator: ", "))
        } else if job.backend == .apple, usesNativeAppleValidator {
            report.record("Apple-native isolation", .indeterminate, "No render-scoped invocation trace was available.")
        } else if job.backend == .apple {
            report.record("Apple-native isolation", .notApplicable,
                "Compatibility validator selected: \(provider). Calls: \(trace?.legacyInvocations.joined(separator: ", ") ?? "unobserved")")
        } else {
            report.record("Apple-native isolation", .notApplicable, "Selected backend: \(job.backend.rawValue)")
        }
        guard report.accepted else { throw ArtifactValidationError(observed: output, report: report) }
        try trace?.begin(.hashing)
        let hashStart = ProcessInfo.processInfo.systemUptime
        report.seconds["sourcePreparation"] = job.policy?.inspectionSeconds
        report.seconds["encoderDigest"] = job.encoderHashSeconds
        let hashing = Task.detached(priority: .utility) {
            try ArtifactStorage.digest(job.stagedURL) { portion in
                Task { @MainActor in trace?.report(portion, during: .hashing) }
            }
        }
        let (bytes, hash) = try await withTaskCancellationHandler {
            try await hashing.value
        } onCancel: { hashing.cancel() }
        try Task.checkCancellation()
        try job.verifySource()
        guard try RenderJob.Revision(source: job.stagedURL) == output.revision else {
            throw StudioError.message("Staged output changed during validation.")
        }
        if let digest = job.encoderDigest {
            report.record("encoder bytes", digest == hash ? .passed : .failed, required: true,
                "Compare SHA-256 at writer completion and after decoding")
            guard report.accepted else { throw ArtifactValidationError(observed: output, report: report) }
        }
        report.seconds["publicationDigest"] = ProcessInfo.processInfo.systemUptime-hashStart
        if job.depth == .exhaustive {
            let start = ProcessInfo.processInfo.systemUptime
            let sourceHash = try await SampleValidation.hash(job.source)
            try job.verifySource()
            report.record("source SHA-256",.passed,required:true,sourceHash)
            report.seconds["sourceDigest"] = ProcessInfo.processInfo.systemUptime-start
        }
        report.record("file and SHA-256", .passed, required: true, "Nonempty regular file; streaming SHA-256")
        let artifact = RenderArtifact(job: job, source: source, output: output, report: report, bytes: bytes, sha256: hash,
            applicationVersion: "\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") ?? "unknown") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") ?? "unknown"))",
            processingEngineVersion: "\(job.backend.rawValue); inspection \(job.descriptor?.isNative == true ? "AVAssetReader" : "FFprobe"); validation \(provider); OS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        try trace?.begin(.sealing)
        try await Task.detached(priority: .utility) { try ArtifactStorage.seal(artifact) }.value
        try Task.checkCancellation()
        return artifact
    }

    /// Pure policy evaluation is independently testable without an encoder or filesystem.
    static func evaluate(job: RenderJob, source: SourceDescriptor, output: SourceDescriptor) -> ArtifactValidationReport {
        var report = ArtifactValidationReport()
        let custom = job.backend == .ffmpeg && job.recipe.options.useCustom
        let video = output.streams.first { $0.kind.value == "video" }
        let audio = output.streams.first { $0.kind.value == "audio" }
        let sourceVideo = source.streams.first { $0.kind.value == "video" }
        let sourceAudio = source.streams.first { $0.kind.value == "audio" }
        report.record("container", output.format.value == nil ? .indeterminate : .passed, required: true, output.format.label)
        report.record("video", video == nil ? .failed : .passed, required: true, "Editor output requires video, including custom output")
        let removeAudio = job.removesAudio
        let audioOK = removeAudio ? audio == nil : (sourceAudio == nil || audio != nil)
        report.record("audio", custom ? .notApplicable : (audioOK ? .passed : .failed), required: !custom, "Standard recipe stream policy; custom stream selection is not inferred")
        let duration = output.duration.value
        report.record("duration", duration.map { $0.isFinite && $0 > 0 } == true ? .passed : .failed, required: true, output.duration.label)
        // Two frame periods or 150 ms, capped at 500 ms. Allows encoder/audio padding
        // without silently accepting substantial trim errors. Custom timing is not inferred.
        let rate = video?.averageRate.value
        let frame = rate.map { Double($0.denominator) / Double($0.numerator) } ?? 0
        let tolerance = min(0.5, max(0.15, 2 * frame))
        let trimOK = duration.map { abs($0 - job.recipe.renderDuration(test: job.test)) <= tolerance } == true
        report.record("trim", custom ? .notApplicable : (trimOK ? .passed : .failed), required: !custom, "Tolerance \(tolerance) seconds")
        var requested: [String: String] = [:]
        if custom, let arguments = try? FFmpegOptions.tokenize(job.recipe.options.custom) {
            let flags: Set<String> = ["-an", "-vn", "-sn", "-dn", "-shortest"]
            var index = 0
            while index < arguments.count {
                if flags.contains(arguments[index]) { index += 1; continue }
                guard index + 1 < arguments.count else { break }
                let option = arguments[index].replacingOccurrences(of: "-codec:", with: "-c:")
                requested[option] = arguments[index + 1]
                index += 2
            }
        }
        let encoder = requested["-c:v"] ?? requested["-codec:v"]
        let knownCodecs = ["libx264": "h264", "h264_videotoolbox": "h264", "libx265": "hevc", "hevc_videotoolbox": "hevc"]
        let customCodec = encoder == "copy" ? sourceVideo?.codec.value : encoder.flatMap { knownCodecs[$0] }
        let expectedCodec = custom ? customCodec : (job.recipe.codec == "HEVC" ? "hevc" : "h264")
        if let expectedCodec {
            report.record("codec", video?.codec.value == expectedCodec ? .passed : .failed, required: true, "Expected \(expectedCodec); reported \(video?.codec.label ?? "Unknown")")
        } else { report.record("codec", .notApplicable, "No reliably mapped custom encoder requirement; reported \(video?.codec.label ?? "Unknown")") }
        if let profile = requested["-profile:v"] {
            func normalized(_ value: String) -> String { value.lowercased().replacingOccurrences(of: " ", with: "") }
            let actual = video?.profile.value.map(normalized)
            let expected = normalized(profile)
            let matches = actual == expected || (expected == "baseline" && actual == "constrainedbaseline")
            report.record("profile", actual == nil ? .indeterminate : (matches ? .passed : .failed), required: true, "Requested \(profile); reported \(video?.profile.label ?? "Unknown")")
        } else { report.record("profile", .notApplicable, "No requested profile; reported \(video?.profile.label ?? "Unknown")") }
        let requestedAudio = requested["-c:a"] ?? requested["-codec:a"]
        let audioCodecs = ["aac": "aac", "libmp3lame": "mp3", "libopus": "opus", "ac3": "ac3", "alac": "alac", "flac": "flac"]
        let customAudioCodec = requestedAudio == "copy" ? sourceAudio?.codec.value : requestedAudio.flatMap { audioCodecs[$0] }
        let standardAudioCodec = job.recipe.options.audio == "Copy" ? sourceAudio?.codec.value : "aac"
        let expectedAudioCodec = custom ? (audio == nil ? nil : customAudioCodec) : (job.backend == .ffmpeg && !removeAudio && sourceAudio != nil ? standardAudioCodec : nil)
        if let expectedAudioCodec {
            report.record("audio codec", audio?.codec.value == nil ? .indeterminate : (audio?.codec.value == expectedAudioCodec ? .passed : .failed), required: true,
                "Expected \(expectedAudioCodec); reported \(audio?.codec.label ?? "Unknown")")
        } else { report.record("audio codec", .notApplicable, "No reliably established audio codec request") }
        if !custom, let input = sourceVideo, let w = input.width.value, let h = input.height.value,
           let rotation = input.rotation.value, rotation.truncatingRemainder(dividingBy: 90) == 0 {
            var width = Double(w), height = Double(h)
            if abs(rotation.truncatingRemainder(dividingBy: 180)) == 90 { swap(&width, &height) }
            let orientedWidth = width
            if let ratio = job.recipe.crop.aspect {
                width = floor(min(width, height * Double(ratio)) / 2) * 2
                height = floor(min(height, orientedWidth / Double(ratio)) / 2) * 2
            }
            if ["90°", "270°"].contains(job.recipe.options.rotation) { swap(&width, &height) }
            if (job.backend == .ffmpeg || job.recipe.writerTrial != nil) && job.recipe.options.width > 0 {
                height = (height * Double(job.recipe.options.width) / width / 2).rounded() * 2
                width = Double(job.recipe.options.width)
            }
            width = floor(width / 2) * 2
            height = floor(height / 2) * 2
            let matches = video?.width.value == Int(width) && video?.height.value == Int(height)
            report.record("dimensions", matches ? .passed : .failed, required: true, "Expected \(Int(width)) × \(Int(height))")
        } else {
            report.record("dimensions", custom ? .notApplicable : .indeterminate, required: !custom, "Custom layout or source display transform requires separate geometry evidence")
        }
        report.record("orientation", custom ? .notApplicable : (video?.rotation.value == 0 ? .passed : .failed), required: !custom, "Standard pipeline bakes display rotation into pixels; container rotation must be zero. Pixel content is not compared")
        if job.policy == nil {
        report.record("bit depth", .indeterminate, "Reported/inferred: \(video?.bitDepth.label ?? "Unknown"); no preservation policy")
        report.record("color", .indeterminate, "Primaries \(video?.primaries.label ?? "Unknown"), transfer \(video?.transfer.label ?? "Unknown"); HDR preservation not verified")
        }
        if let video, let audio {
            func bounds(_ stream: SourceDescriptor.Stream) -> (Double, Double)? {
                guard let base = stream.timeBase.value, let start = stream.startPTS.value, let ticks = stream.durationTicks.value else { return nil }
                let unit = Double(base.numerator) / Double(base.denominator)
                return (Double(start) * unit, (Double(start) + Double(ticks)) * unit)
            }
            if let v = bounds(video), let a = bounds(audio) {
                let consistent = (job.policy != nil || abs(v.0 - a.0) <= tolerance) && abs(v.1 - a.1) <= tolerance
                report.record("A/V bounds", consistent ? .passed : .failed, "Container start/end agreement only; not perceptual synchronization")
            } else { report.record("A/V bounds", .indeterminate, "Missing stream timing") }
        } else { report.record("A/V bounds", .notApplicable, "No A/V pair") }
        report.record("identity", source.selection == job.selection && source.revision == job.revision ? .passed : .failed, required: true, "Original selection and revision; checked again at commit")
        return report
    }
}
