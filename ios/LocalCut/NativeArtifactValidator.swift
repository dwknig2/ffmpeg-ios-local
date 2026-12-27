import AVFoundation
import CoreVideo

/// The route is fixed from immutable input evidence. A native failure never
/// starts a second validator or authorizes a compatibility retry.
@MainActor
struct NativeArtifactValidator: ArtifactValidating {
    static func supports(_ job: RenderJob) -> Bool {
        var clock = job.policy?.appleRate != nil
        if job.policy?.timing == .preserve { clock = true }
        if let mode = job.recipe.writerTrial?.experiment {
            return clock && job.backend == .apple && job.recipe.codec == mode.codec &&
                job.descriptor.map(mode.matches) == true
        }
        return clock && supports(source: job.descriptor, engine: job.recipe.engine, codec: job.recipe.codec,
            color: job.policy?.color, removingAudio: job.removesAudio)
    }

    static func supports(source: SourceDescriptor?, engine: String, codec: String,
                         color: ColorExecution? = nil, removingAudio: Bool = false) -> Bool {
        guard engine == "Apple", ["H.264","HEVC"].contains(codec),
              let source, source.isNative, let v = source.video,
              ["h264","hevc"].contains(v.codec.value ?? ""), [8,10].contains(v.bitDepth.value ?? 0),
              v.color.chroma.value == "4:2:0",
              v.sideData.value == nil, v.decoded?.firstPTS == 0,
              removingAudio || source.audio == nil || source.audio?.codec.value == "aac" else { return false }
        // A resolved output contract can be validated natively even when source
        // color tags are absent. Unknown input remains unknown in provenance;
        // explicit interpretation is represented by ColorExecution and checked
        // against the actual output below.
        if let color {
            return ["yuv420p", "yuv420p10le"].contains(color.pixelFormat) &&
                ["bt709", "bt2020", "smpte432"].contains(color.primaries) &&
                ["bt709", "smpte2084", "arib-std-b67", "linear", "iec61966-2-1"].contains(color.transfer) &&
                ["bt709", "bt2020nc", "bt2020c"].contains(color.matrix) && ["pc", "tv"].contains(color.range)
        }
        // A coarse query without a resolved output policy cannot infer a color
        // conversion. It only recognizes directly tagged Rec.709 inputs.
        return ["pc","tv"].contains(v.range.value ?? "") &&
            v.primaries.value == "bt709" && v.transfer.value == "bt709" && v.matrix.value == "bt709"
    }

    func validate(_ job: RenderJob) async throws -> RenderArtifact {
        try Task.checkCancellation()
        try job.verifySource()
        guard Self.supports(job), let source = job.descriptor, let policy = job.policy,
              job.encoderDigest != nil else {
            throw StudioError.message("Missing native validation contract or writer digest.")
        }
        let rate = policy.appleRate
        let trace = RenderTrace.current
        if job.depth == .quick && (rate != nil || job.recipe.writerTrial != nil) && job.recipe.writerTrial?.experiment == nil && job.motionSummary == nil {
            return try await SampleValidation.check(job,source:source,policy:policy)
        }
        var times = [String:Double]()
        if rate == nil && (job.recipe.writerTrial == nil || job.recheckRoot != nil) {
            try trace?.begin(.sourceFrames)
            let t = ProcessInfo.processInfo.systemUptime
            try await SampleValidation.timeline(job,source:source)
            times["sourceRange"] = ProcessInfo.processInfo.systemUptime-t
        }
        let began = ProcessInfo.processInfo.systemUptime
        try trace?.begin(.outputFrames)
        let output = try await NativeInspection.read(job.stagedURL, selection: job.selection, validating: rate, preserving: rate == nil ? job : nil, main10: job.recipe.writerTrial?.experiment?.outputTen == true) {
            trace?.report($0, during: .outputFrames)
        }
        times["outputReadAndDecode"] = ProcessInfo.processInfo.systemUptime-began
        let checks = ProcessInfo.processInfo.systemUptime
        try trace?.begin(.integrity)
        var report = ArtifactValidator.evaluate(job: job, source: source, output: output)
        try policy.validateColor(output.video, report: &report)
        if job.recipe.writerTrial != nil {
            report.record("Experimental Apple writer", .notApplicable, HEVCQualification.audit)
        }
        let hevcMain = job.recipe.codec == "HEVC" && HEVCQualification.matches(source) && policy.timing == .preserve
        if hevcMain {
            // The lifetime count can include earlier user-requested compatibility
            // work. It is evidence for a clean-launch trial, not a per-job verdict.
            report.record("Phase 3A process audit", .notApplicable, HEVCQualification.audit)
            report.record("HEVC Main", HEVCQualification.matches(output) ? .passed : .failed,
                          required: true, "Phase 3A requires silent HEVC Main 8-bit 4:2:0 limited Rec.709 SDR, unchanged clock and identity transform")
        }
        guard let video = output.video, let decoded = video.decoded, let clock = video.timeBase.value,
              let first = decoded.firstPTS, let finalPTS = decoded.lastPTS, let spanTicks = video.durationTicks.value,
              video.startPTS.value == 0 else {
            throw StudioError.message("Incomplete decoded video evidence.")
        }
        let expected = try TimelinePass.nanos(job.recipe.renderTicks(test: job.test), MediaRatio(1, 1_000_000)!)
        let period = try rate.map { try TimelinePass.nanos(1, $0.frameDuration) }
        let tick = try TimelinePass.nanos(1, clock)
        let coverage = try rate.map { try TimelinePass.nanos(decoded.count, $0.frameDuration) }
        // Some decompressed video buffers have no duration. Observe each
        // interval via its next PTS and close the last one at the media edit end.
        let end = try TimelinePass.nanos(spanTicks, clock)
        let finalStart = try TimelinePass.nanos(finalPTS, clock)
        let finalEnd = try video.scanProfile?.endPTS.map { try TimelinePass.nanos($0, clock) }
        let tailOK = end > finalStart && (period.map { end - finalStart <= $0 + tick + 1_000_000 } ?? true) &&
            (finalEnd.map { abs($0 - end) <= tick + 1_000_000 } ?? true)
        var positionsOK = policy.timing == .preserve && (job.recipe.writerTrial == nil || decoded.count == source.video?.decoded?.count)
        if let coverage, let period { positionsOK = abs(coverage - expected) <= period + 1000 }
        let valid = tailOK && first == 0 && decoded.classification != .malformed &&
            decoded.count == video.timing.count && decoded.count == video.scanProfile?.decodedUnits &&
            video.timing.missingPTS == 0 && video.timing.discontinuities == 0 && video.timing.duplicates == 0 &&
            video.timing.minimumFrameDuration != nil &&
            positionsOK && abs(end - expected) <= tick + 1_000_000
        report.record("decoded timeline", valid ? .passed : .failed, required: true,
            "Compressed/decoded \(video.timing.count)/\(decoded.count), start \(first), end \(end) ns vs \(expected), grid \(rate?.description ?? "original PTS")")
        if policy.timing == .preserve, let rate {
            guard let original = source.video?.decoded, original.minimumDelta == original.maximumDelta,
                  original.classification == .uniformWithinOneTick, let trim = job.recipe.trimStart else {
                throw StudioError.message("Missing constant source cadence.")
            }
            // First source frame at or after a half-open trim boundary. Reuse the
            // verified uniform source clock instead of building a second timeline.
            func lowerBound(_ time: Int64) throws -> Int64 {
                var low: Int64 = 0, high = original.count
                while low < high {
                    let mid = low + (high - low) / 2
                    if try TimelinePass.nanos(mid, rate.frameDuration) < time { low = mid + 1 }
                    else { high = mid }
                }
                return low
            }
            let start = try TimelinePass.nanos(trim.ticks, trim.timeBase)
            let count = try lowerBound(start + expected) - lowerBound(start)
            report.record("selected frames", decoded.count == count ? .passed : .failed, required: true,
                "Expected \(count) source presentations, decoded \(decoded.count)")
        }
        report.record("last buffer duration", finalEnd == nil ? .indeterminate : .passed,
            "Missing video durations use adjacent grid positions and the track end")
        if job.recipe.motion != nil {
            guard let motion = job.motionSummary else { throw StudioError.message("Missing frame manifest.") }
            let url = job.stagingDirectory.appendingPathComponent("frames.csv")
            let check = Task.detached { try ArtifactStorage.digest(url).1 }
            let digest = try await withTaskCancellationHandler { try await check.value } onCancel: { check.cancel() }
            report.record("frame provenance", motion.count == decoded.count && digest == motion.manifestSHA256 ? .passed : .failed,
                          required: true, "Verified manifest and decoded count. Synthesized \(motion.synthesized), held \(motion.duplicated), captured \(motion.captured)")
        }
        let tags = video.decodedColor
        var expectedTags = ["primaries": "bt709", "transfer": "bt709", "matrix": "bt709"]
        let tenBit = policy.color?.pixelFormat == "yuv420p10le"
        let fullRange = policy.color?.range == "pc"
        var expectedFormat = NativeInspection.fourCC(tenBit
            ? (fullRange ? kCVPixelFormatType_420YpCbCr10BiPlanarFullRange : kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange)
            : (fullRange ? kCVPixelFormatType_420YpCbCr8BiPlanarFullRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange))
        if let mode = job.recipe.writerTrial?.experiment {
            expectedTags = mode.tags
            expectedFormat = NativeInspection.fourCC(mode.outputFormat)
        }
        let observed = tags == expectedTags
        report.record("decoded format", observed && video.decodedPixelFormat == expectedFormat && video.sideData.value == nil
            ? .passed : .indeterminate, required: true, "Expected \(expectedFormat) \(expectedTags), got \(video.decodedPixelFormat ?? "unknown") \(tags ?? [:])")
        let expectedTransform = job.recipe.writerTrial == nil ? [1,0,0,1,0,0] : (source.video?.displayTransform ?? [1,0,0,1,0,0])
        report.record("display transform", video.displayTransform == expectedTransform ? .passed : .failed,
            required: true, "Expected the transform applied by the selected native writer adapter")
        report.record("audio presence", (job.removesAudio || source.audio == nil) == (output.audio == nil) ? .passed : .failed,
            required: true, "Match requested audio presence")
        if let audio = output.audio {
            guard let audioClock = audio.timeBase.value, let hz = audio.sampleRate.value,
                  let channels = audio.channels.value, let start = audio.decoded?.firstPTS,
                  let tail = audio.scanProfile?.endPTS, let units = audio.scanProfile?.decodedUnits,
                  let pcmBase = MediaRatio(1, Int64(hz)) else {
                throw StudioError.message("Missing PCM coverage.")
            }
            let a = try TimelinePass.nanos(start, audioClock)
            let b = try TimelinePass.nanos(tail, audioClock)
            let span = try TimelinePass.nanos(units, pcmBase)
            let padding = try TimelinePass.nanos(2048, pcmBase)
            let packets = audio.timing
            let ok = audio.codec.value == "aac" && channels > 0 && audio.decoded?.classification != .malformed &&
                packets.missingPTS == 0 && packets.duplicates == 0 && packets.discontinuities == 0 &&
                packets.reordered == 0 && packets.minimumFrameDuration != nil &&
                abs(b - expected) <= padding && abs(b - a - span) <= padding
            report.record("PCM coverage", ok ? .passed : .failed, required: true,
                "AAC \(hz) Hz, \(channels) channels, PCM \(units) samples, \(a)...\(b) ns, expected end \(expected)")
        }
        try policy.validateOffset(job, source: source, output: output, sourceFrames: policy.sourceFrames,
                                  frames: output.decodedFrames, report: &report)
        report.record("decode integrity", .passed, required: true, "All compressed and decoded readers completed with sample data")
        report.record("decoder concealment", .indeterminate,
            "AVAssetReader cannot certify absence of concealed errors. Check framing, coverage and writer digest separately.")
        times["policyChecks"] = ProcessInfo.processInfo.systemUptime-checks
        report.seconds = times
        report.performed = job.depth == .quick ? .standard : job.depth
        if job.depth == .quick { report.notes = ["Full validation required for frame provenance, irregular source-track timing or color experiment"] }
        return try await ArtifactValidator.finish(job, source: source, output: output, report: report,
            provider: hevcMain ? HEVCQualification.provider : "NativeArtifactValidator / AVAssetReader / Core Media / Core Video")
    }
}

extension NativeInspection {
    static func checkPosition(_ pts: Int64?, duration: Int64?, scale: Int32, rate: MediaRatio?,
                              timing: CadenceEvidence, previousEnd: Int64?, video: Bool) throws {
        guard let pts, (video ? (duration ?? 0) >= 0 : (duration ?? 0) > 0), let clock = MediaRatio(1, Int64(scale)) else {
            throw StudioError.message("Missing decoded \(video ? "video" : "PCM") position or duration at buffer \(timing.count).")
        }
        let actual = try TimelinePass.nanos(pts, clock)
        let tick = try TimelinePass.nanos(1, clock)
        if video, let rate {
            let grid = try TimelinePass.nanos(timing.count, rate.frameDuration)
            guard abs(actual - grid) <= tick + 1 else {
                throw StudioError.message("Frame \(timing.count) off grid: \(actual) vs \(grid) ns.")
            }
        }
        if let previousEnd {
            let previous = try TimelinePass.nanos(previousEnd, clock)
            guard abs(actual - previous) <= tick + 1 else {
                throw StudioError.message("Decoded \(video ? "video" : "audio") discontinuity: \(actual) vs \(previous) ns.")
            }
        }
    }

    static func validatePayload(_ sample: CMSampleBuffer, decoded: Bool, video: Bool, info: TrackInfo, main10: Bool = false) throws {
        if decoded && video {
            guard let image = CMSampleBufferGetImageBuffer(sample),
                  CVPixelBufferGetWidth(image) == info.width.value, CVPixelBufferGetHeight(image) == info.height.value,
                  CVPixelBufferGetPlaneCount(image) == 2, CMSampleBufferGetNumSamples(sample) == 1 else {
                throw StudioError.message("Missing or inconsistent decoded video planes.")
            }
            return
        }
        guard let data = CMSampleBufferGetDataBuffer(sample), CMBlockBufferGetDataLength(data) > 0 else {
            throw StudioError.message("Missing media payload.")
        }
        if !video {
            if !decoded {
                for index in 0..<CMSampleBufferGetNumSamples(sample) {
                    if index % 256 == 0 { try Task.checkCancellation() }
                    guard CMSampleBufferGetSampleSize(sample, at: index) > 0 else {
                        throw StudioError.message("Empty coded audio packet.")
                    }
                }
            }
            if decoded {
                guard let format = CMSampleBufferGetFormatDescription(sample),
                      let pcm = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee,
                      pcm.mFormatID == kAudioFormatLinearPCM, pcm.mBytesPerFrame > 0,
                      Int(exactly: pcm.mSampleRate) == info.sampleRate.value,
                      Int(pcm.mChannelsPerFrame) == info.channels.value,
                      CMBlockBufferGetDataLength(data) / Int(pcm.mBytesPerFrame) >= CMSampleBufferGetNumSamples(sample)
                else { throw StudioError.message("Incomplete decoded PCM payload.") }
            }
            return
        }
        let ten = main10
        if info.codec == "hevc" {
            guard info.codec == "hevc", info.profile.value == (ten ? "Main 10" : "Main"), info.depth.value == (ten ? 10 : 8),
                  let width = info.nalLength, CMSampleBufferGetNumSamples(sample) == 1 else {
                throw StudioError.message("Missing HEVC Main sample framing.")
            }
            return try HEVCQualification.check(data, length: width)
        }
        guard info.codec == "h264", let length = info.nalLength, [1,2,4].contains(length), CMSampleBufferGetNumSamples(sample) == 1 else {
            throw StudioError.message("Unknown AVC sample framing.")
        }
        let size = CMBlockBufferGetDataLength(data)
        var offset = 0, slice = false
        var header = [UInt8](repeating: 0, count: length + 1)
        while offset < size {
            try Task.checkCancellation()
            guard size - offset > length, header.withUnsafeMutableBytes({ bytes in
                CMBlockBufferCopyDataBytes(data, atOffset: offset, dataLength: length + 1, destination: bytes.baseAddress!)
            }) == noErr else { throw StudioError.message("Truncated AVC header.") }
            let bytes = header.prefix(length).reduce(0) { ($0 << 8) | Int($1) }
            let type = header[length] & 31
            guard bytes > 0, bytes <= size - offset - length, header[length] & 128 == 0,
                  [1,5,6,7,8,9,12].contains(type) else { throw StudioError.message("Invalid AVC unit.") }
            if type == 1 || type == 5 {
                guard bytes > 1 else { throw StudioError.message("Empty AVC slice.") }
                slice = true
            }
            offset += length + bytes
        }
        guard slice else { throw StudioError.message("AVC picture has no coded slice.") }
    }

    static func validateContainer(_ url: URL, container: MovieBoxes) throws {
        guard container.format.value != nil else { throw StudioError.message("Missing MP4 file type.") }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let end = try file.seekToEnd()
        var offset: UInt64 = 0
        var movies = 0, media = 0
        while offset < end {
            try Task.checkCancellation()
            try file.seek(toOffset: offset)
            guard let head = try file.read(upToCount: 8), head.count == 8 else { throw StudioError.message("Short MP4 header.") }
            let type = String(decoding: head.suffix(4), as: UTF8.self)
            var size = head.prefix(4).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            if size == 1 {
                guard let more = try file.read(upToCount: 8), more.count == 8 else { throw StudioError.message("Short large MP4 box.") }
                size = more.reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
                guard size >= 16 else { throw StudioError.message("Invalid large MP4 box.") }
            }
            guard size >= 8, size <= end - offset, type != "moof" else { throw StudioError.message("Invalid or truncated MP4 box.") }
            if type == "moov" { movies += 1 }
            if type == "mdat" { media += 1 }
            offset += size
        }
        guard movies == 1, media > 0 else { throw StudioError.message("Missing media or ambiguous movie header.") }
    }
}
