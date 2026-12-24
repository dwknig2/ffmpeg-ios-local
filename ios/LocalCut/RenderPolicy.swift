import CoreMedia
import Foundation

/// Only a resolved snapshot can enter an encoder. The request owns staging during inspection.
struct RenderPolicy: Codable, Sendable {
    let sourceColor: MediaColor
    let sourceFrames: [Int: CadenceEvidence]
    let plan: ExecutionPlan
    var timing: TimingPolicy? { plan.timing }
    var appleRate: MediaRatio? { plan.appleRate }
    var color: ColorExecution? { plan.color }
    let hardware: VideoToolboxEvidence?
    let requirements: [String]
    let limitations: [String]
    let inspectionSeconds: Double

    @MainActor
    static func prepare(_ request: RenderJob) async throws -> RenderJob {
        let start = ProcessInfo.processInfo.systemUptime
        let graph = try OperationGraph(recipe: request.recipe, test: request.test)
        let target = try ExecutionPlan.select(request.recipe)
        try RenderTrace.current?.begin(.sourceInspection)
        var reused = false
        let source: SourceDescriptor
        let trace = RenderTrace.current
        if request.recipe.writerTrial != nil && request.descriptor?.isNative == false {
            throw StudioError.message("Reinspect the original with Apple before using the native writer.")
        }
        if target == .apple && request.descriptor?.isNative != false {
            try request.verifySource()
            if let cached = request.descriptor, cached.selection == request.selection,
               cached.revision == request.revision, cached.streams.allSatisfy({ $0.scanProfile != nil && $0.decoded?.scope == .decodedWholeStream }) {
                reused = true
                source = cached
            } else {
                source = try await NativeInspection.read(request.source, selection: request.selection) {
                    trace?.report($0, during: .sourceInspection)
                }
            }
        } else {
            source = try await SourceInspection.read(request.source, selection: request.selection)
        }
        guard source.revision == request.revision, let video = source.video else {
            throw StudioError.message("Original video is missing or changed.")
        }
        // Reject unsupported operations before any legacy encoder probe.
        _ = try ExecutionPlan.map(graph, target: target, hasAudio: source.audio != nil)
        try RenderTrace.current?.begin(.capability)
        let hardware = target == .videoToolbox ? try await VideoToolboxEvidence.probe(codec: request.recipe.codec) : nil
        try RenderTrace.current?.begin(.sourceFrames)
        let frames = source.isNative ? source.decodedFrames : try await SourceInspection.analyzeFrames(request.source, timeline: TimelinePass(job: request, descriptor: source, output: false))
        try RenderTrace.current?.begin(.planning)
        let plan = try ExecutionPlan.resolve(request, graph: graph, source: source, frames: frames, hardware: hardware)
        let policy = Self(sourceColor: video.color, sourceFrames: frames, plan: plan, hardware: hardware,
            requirements: [request.depth == .quick ? "sample or stronger" : "full decode", "SHA-256", "stream and file integrity"] +
                (target == .expert ? [] : ["decoded video timeline", "applicable audio offset", "color and depth", "applicable profile and static metadata"]),
            limitations: plan.diagnostics + (request.proxyDuration == nil ? [] : ["Proxy trim mapping is approximate."]),
            inspectionSeconds: ProcessInfo.processInfo.systemUptime - start)
        try Task.checkCancellation()
        var resolved = try RenderJob(selection: request.selection, source: request.source, proxyDuration: request.proxyDuration,
            recipe: request.recipe, test: request.test, folder: request.stagingDirectory.deletingLastPathComponent(),
            descriptor: source, id: request.id, policy: policy)
        resolved.validation = request.depth
        resolved.recheckRoot = request.recheckRoot
        resolved.sourceCacheHit = reused
        return resolved
    }
}

extension SourceDescriptor {
    var video: Stream? { streams.first { $0.kind.value == "video" } }
    var audio: Stream? { streams.first { $0.kind.value == "audio" } }
}

/// One signed nanosecond value per selected video frame on disk. All conversion uses
/// checked integer clocks. Compare each position to the original or to the CFR grid.
struct TimelinePass: Sendable {
    let job: RenderJob
    let descriptor: SourceDescriptor
    let output: Bool
    var url: URL { job.stagingDirectory.appendingPathComponent("presentation.bin") }
    static func nanos(_ ticks: Int64, _ base: MediaRatio) throws -> Int64 {
        let product = ticks.multipliedReportingOverflow(by: base.numerator)
        guard !product.overflow, let scale = Int32(exactly: base.denominator) else { throw MediaRatio.ArithmeticError.overflow }
        let value = CMTimeConvertScale(CMTime(value: product.partialValue, timescale: scale), timescale: 1_000_000_000, method: .roundHalfAwayFromZero)
        guard value.isNumeric, value.value.magnitude < UInt64(Int64.max / 4) else { throw MediaRatio.ArithmeticError.overflow }
        return value.value
    }

    final class Cursor {
        let pass: TimelinePass
        let handle: FileHandle
        let base: MediaRatio
        let start: Int64
        let duration: Int64
        var count: Int64 = 0
        var first: Int64?
        var matches = true
        init(_ pass: TimelinePass) throws {
            self.pass = pass
            guard let base = pass.descriptor.video?.timeBase.value, let trim = pass.job.recipe.trimStart,
                  let origin = Int64(exactly: ((pass.descriptor.start.value ?? 0) * 1_000_000).rounded()) else {
                throw StudioError.message("Missing video clock.")
            }
            self.base = base
            start = pass.output ? 0 : try TimelinePass.nanos(trim.ticks, trim.timeBase) + TimelinePass.nanos(origin, trim.timeBase)
            duration = try TimelinePass.nanos(pass.job.recipe.renderTicks(test: pass.job.test), trim.timeBase)
            if pass.output { handle = try FileHandle(forReadingFrom: pass.url) }
            else {
                guard FileManager.default.createFile(atPath: pass.url.path, contents: nil) else { throw StudioError.message("Cannot stage timing evidence.") }
                handle = try FileHandle(forWritingTo: pass.url)
            }
        }
        static func checkColor(_ fields: [String: String], video: SourceDescriptor.Stream) throws {
            if fields["stream_index"] == String(video.index) {
                for (key, expected) in [("color_transfer", video.transfer.value), ("color_primaries", video.primaries.value),
                                        ("color_space", video.matrix.value), ("color_range", video.range.value),
                                        ("pix_fmt", video.pixelFormat.value)] {
                    if let value = SourceDescriptor.text(fields[key]), value != expected {
                        throw StudioError.message("Changing frame color or format: " + key)
                    }
                }
            }
            let name = fields["side_data_type"]
            if name == "Mastering display metadata" || name == "Content light level metadata" {
                let expected = name == "Mastering display metadata" ? video.color.mastering.value : video.color.contentLight.value
                guard let expected, !expected.isEmpty, expected.allSatisfy({ fields[$0.key] == $0.value }) else {
                    throw StudioError.message("Changing or unrecognized static HDR metadata.")
                }
            }
        }
        func consume(_ pts: Int64) throws {
            let t = try TimelinePass.nanos(pts, base)
            if !pass.output && (t < start || t - start >= duration) { return }
            if first == nil { first = t }
            var offset = t - first!
            if !pass.output {
                try withUnsafeBytes(of: &offset) { try handle.write(contentsOf: Data($0)) }
            } else if let policy = pass.job.policy?.timing {
                let expected: Int64
                switch policy {
                case .preserve:
                    guard let bytes = try handle.read(upToCount: 8), bytes.count == 8 else { matches = false; return }
                    expected = bytes.withUnsafeBytes { $0.loadUnaligned(as: Int64.self) }
                case .constantRate(let rate): expected = try TimelinePass.nanos(count, rate.frameDuration)
                default: throw StudioError.message("Unsupported timing operation.")
                }
                let tick = try TimelinePass.nanos(1, base)
                if abs(offset - expected) > tick + 1 { matches = false }
            }
            count += 1
        }
        func finish() throws {
            defer { try? handle.close() }
            guard pass.output, let policy = pass.job.policy?.timing else { return }
            if policy == .preserve, !(try handle.read(upToCount: 1) ?? Data()).isEmpty { matches = false }
            if case .constantRate(let rate) = policy {
                let coverage = try TimelinePass.nanos(count, rate.frameDuration)
                let period = try TimelinePass.nanos(1, rate.frameDuration)
                if abs(duration - coverage) > period + 1000 { matches = false }
            }
            guard matches && count > 0 else { throw StudioError.message("Decoded frame positions or count violate requested timing.") }
        }
    }
}

extension RenderPolicy {
    func validateColor(_ video: SourceDescriptor.Stream?, report: inout ArtifactValidationReport) throws {
        guard let color else {
            report.record("color policy", .notApplicable, "Custom output has no standard color contract")
            return
        }
        func check(_ name: String, _ observed: String?, _ expected: String) {
            report.record(name, observed == nil ? .indeterminate : (observed == expected ? .passed : .failed),
                          required: true, "Expected \(expected), observed \(observed ?? "unknown")")
        }
        check("primaries", video?.primaries.value, color.primaries)
        check("transfer", video?.transfer.value, color.transfer)
        check("matrix", video?.matrix.value, color.matrix)
        check("range", video?.range.value, color.range)
        check("chroma", video?.color.chroma.value, "4:2:0")
        check("output depth", video?.bitDepth.value.map { String($0) }, color.pixelFormat == "yuv420p10le" ? "10" : "8")
        if let profile = color.profile {
            // FFprobe can return the HEVC general_profile_idc when built without profile names.
            let raw = video?.profile.value?.lowercased().replacingOccurrences(of: " ", with: "")
            check("encoder profile", video?.codec.value == "hevc" && raw == "2" ? "main10" : raw, profile)
        }
        if let video {
            let actual = video.color
            let expected = try color.x265Metadata()
            let observed = try color.x265Metadata(mastering: actual.mastering.value, contentLight: actual.contentLight.value)
            report.record("HDR metadata", expected != nil && observed == nil ? .indeterminate :
                (expected == observed && !actual.dynamicMetadataDetected ? .passed : .failed), required: true,
                "Compare observed static metadata in encoder units. Dynamic metadata unsupported.")
        }
    }

    func validateFrames(_ job: RenderJob, source: SourceDescriptor, output: SourceDescriptor,
                        validationSourceFrames: [Int: CadenceEvidence]? = nil,
                        report: inout ArtifactValidationReport) async throws {
        let sourceFrames = validationSourceFrames ?? self.sourceFrames
        let start = ProcessInfo.processInfo.systemUptime
        let pass = TimelinePass(job: job, descriptor: output, output: true)
        let frames: [Int: CadenceEvidence]
        do { frames = try await SourceInspection.analyzeFrames(job.stagedURL, timeline: pass) }
        catch is CancellationError { throw CancellationError() }
        catch {
            report.record("decoded timeline", .failed, required: true, error.localizedDescription)
            throw ArtifactValidationError(report: report)
        }
        try FileManager.default.removeItem(at: pass.url)
        let video = output.video.flatMap { frames[$0.index] }
        let elapsed = ProcessInfo.processInfo.systemUptime - start
        report.record("decoded timeline", timing == nil ? .notApplicable : (video == nil ? .indeterminate :
            (video?.classification == .malformed ? .failed : .passed)), required: timing != nil,
            "\(video?.count ?? 0) frames. Source inspection \(inspectionSeconds)s, output scan \(elapsed)s. One output tick plus 1 ns rounding.")
        try validateOffset(job, source: source, output: output, sourceFrames: sourceFrames, frames: frames, report: &report)
    }

    func validateOffset(_ job: RenderJob, source: SourceDescriptor, output: SourceDescriptor,
                        sourceFrames: [Int: CadenceEvidence], frames: [Int: CadenceEvidence],
                        report: inout ArtifactValidationReport) throws {
        guard timing != nil, let audio = output.audio, let original = source.audio else {
            report.record("decoded A/V offset", .notApplicable, "No standard A/V pair")
            return
        }
        func first(_ stream: SourceDescriptor.Stream?, _ evidence: [Int: CadenceEvidence]) throws -> Int64? {
            guard let stream, let pts = evidence[stream.index]?.firstPTS, let clock = stream.timeBase.value else { return nil }
            return try TimelinePass.nanos(pts, clock)
        }
        guard let a = try first(original, sourceFrames), let v = try first(source.video, sourceFrames),
              let oa = try first(audio, frames), let ov = try first(output.video, frames),
              let trim = job.recipe.trimStart, let origin = Int64(exactly: ((source.start.value ?? 0) * 1_000_000).rounded()) else {
            report.record("decoded A/V offset", .indeterminate, required: true, "Missing first frame clock")
            return
        }
        let cut = try TimelinePass.nanos(trim.ticks, trim.timeBase) + TimelinePass.nanos(origin, trim.timeBase)
        let offset = max(a, cut) - max(v, cut)
        let frame = try output.video?.averageRate.value.map { try TimelinePass.nanos(1, $0.frameDuration) } ?? 0
        let tolerance = min(150_000_000, frame + 25_000_000)
        report.record("decoded A/V offset", abs((oa - ov) - offset) <= tolerance ? .passed : .failed, required: true,
                      "First decoded timestamps within one frame plus 25 ms audio padding, capped at 150 ms. No signal synchronization claim.")
    }
}
