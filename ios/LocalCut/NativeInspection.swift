import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation

/// Inspection, not the artifact integrity validator. No command runner or scratch report.
enum NativeInspection {
    typealias Progress = @MainActor @Sendable (Double) -> Void

    static func read(_ url: URL, selection: MediaSelection, validating rate: MediaRatio? = nil, preserving job: RenderJob? = nil, main10: Bool = false, sampleOnly: Bool = false,
                     progress: @escaping Progress = { _ in }) async throws -> SourceDescriptor {
        try Task.checkCancellation()
        guard url.isFileURL else { throw StudioError.message("Expected a local recording.") }
        let revision = try RenderJob.Revision(source: url)
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let validating = rate != nil || job != nil
        let stage = validating ? "artifact validation" : "source inspection"
        let duration: CMTime
        do { duration = try await asset.load(.duration) }
        catch { throw NativeExecutionFailure.failed(component: "AVURLAsset", operation: "load(duration)", stage: stage, error: error) }
        let tracks: [AVAssetTrack]
        do { tracks = try await asset.load(.tracks) }
        catch { throw NativeExecutionFailure.failed(component: "AVURLAsset", operation: "load(tracks)", stage: stage, error: error) }
        let video = tracks.filter { $0.mediaType == .video }
        let audio = tracks.filter { $0.mediaType == .audio }
        guard video.count == 1, audio.count <= 1 else {
            throw StudioError.message("Native inspection requires one video and at most one audio track.")
        }
        let selected = video + audio
        let container = try MovieBoxes.inspect(url)
        if validating || sampleOnly { try validateContainer(url, container: container) }
        var streams: [SourceDescriptor.Stream] = []
        for (index, track) in selected.enumerated() {
            try Task.checkCancellation()
            let formats: [CMFormatDescription]
            do { formats = try await track.load(.formatDescriptions) }
            catch { throw NativeExecutionFailure.failed(component: "AVAssetTrack", operation: "load(formatDescriptions)", stage: stage, error: error) }
            guard formats.count == 1, let format = formats.first else {
                throw StudioError.message("Ambiguous track format.")
            }
            let scale: CMTimeScale
            do { scale = try await track.load(.naturalTimeScale) }
            catch { throw NativeExecutionFailure.failed(component: "AVAssetTrack", operation: "load(naturalTimeScale)", stage: stage, error: error) }
            guard scale > 0 else { throw StudioError.message("Missing track clock.") }
            let trackRange: CMTimeRange
            do { trackRange = try await track.load(.timeRange) }
            catch { throw NativeExecutionFailure.failed(component: "AVAssetTrack", operation: "load(timeRange)", stage: stage, error: error) }
            // An empty leading edit is not recorded content. Reading the entire
            // movie can synthesize silence or hold the first picture from zero.
            let segments: [AVAssetTrackSegment]
            do { segments = try await track.load(.segments) }
            catch { throw NativeExecutionFailure.failed(component: "AVAssetTrack", operation: "load(segments)", stage: stage, error: error) }
            let media = segments.lazy.filter { !$0.isEmpty }
            guard media.dropFirst().first == nil else {
                throw StudioError.message("Multiple presentation edits require compatibility inspection.")
            }
            let range = media.first?.timeMapping.target ?? trackRange
            guard range.start.isNumeric, range.duration.isNumeric, range.duration > .zero else {
                throw StudioError.message("Unknown track presentation range.")
            }
            let transform: CGAffineTransform?
            if track.mediaType == .video {
                do { transform = try await track.load(.preferredTransform) }
                catch { throw NativeExecutionFailure.failed(component: "AVAssetTrack", operation: "load(preferredTransform)", stage: stage, error: error) }
            } else { transform = nil }
            let info = try TrackInfo(format, container: container, transform: transform)
            if sampleOnly {
                streams.append(SourceDescriptor.Stream(native:info,index:index,trackID:track.trackID,
                    scale:scale,range:range,samples:CadenceEvidence(scope:.packetSample)))
                continue
            }
            let total = Double(selected.count * 2)
            let compressed = try await scan(asset, track, decoded: false, rate: rate, validating: validating, main10: main10, cursor: nil,
                scale: scale, range: range, info: info) { fraction in
                progress((Double(index * 2) + fraction) / total)
            }
            var stream = SourceDescriptor.Stream(native: info, index: index, trackID: track.trackID,
                scale: scale, range: range, samples: compressed.timing)
            var cursor: TimelinePass.Cursor?
            if let job, index == 0 {
                let partial = SourceDescriptor(selection: selection, revision: revision, format: container.format,
                    duration: .unknown, start: .unknown, streams: [stream])
                cursor = try TimelinePass.Cursor(TimelinePass(job: job, descriptor: partial, output: true))
            }
            let decoded = try await scan(asset, track, decoded: true, rate: rate, validating: validating, main10: main10, cursor: cursor,
                scale: scale, range: range, info: info) { fraction in
                progress((Double(index * 2 + 1) + fraction) / total)
            }
            if let cursor {
                try cursor.finish()
                try FileManager.default.removeItem(at: cursor.pass.url)
            }
            stream.scanProfile = Profile(compressed: compressed.elapsed,
                video: index == 0 ? decoded.elapsed - decoded.attachments : 0,
                pcm: index == 0 ? 0 : decoded.elapsed, attachments: decoded.attachments,
                decodedUnits: decoded.units, endPTS: decoded.end)
            stream.decoded = decoded.timing
            stream.decodedPixelFormat = decoded.pixel
            stream.decodedColor = decoded.color
            stream.describeCadence()
            streams.append(stream)
        }
        try Task.checkCancellation()
        guard try RenderJob.Revision(source: url) == revision else {
            throw StudioError.message("Original changed during native inspection.")
        }
        let starts = streams.compactMap { item -> Double? in
            guard let ticks = item.startPTS.value, let clock = item.timeBase.value else { return nil }
            return Double(ticks) / Double(clock.denominator)
        }
        return SourceDescriptor(selection: selection, revision: revision, format: container.format,
            duration: duration.isNumeric && duration.seconds > 0 ? .observed(duration.seconds) : .unknown,
            start: starts.count == streams.count ? starts.min().map(Evidence.inferred) ?? .unknown : .unknown,
            streams: streams)
    }

    static func ticks(_ time: CMTime, scale: Int32) -> Int64? {
        guard time.isNumeric, time.epoch == 0, time.timescale > 0, scale > 0 else { return nil }
        let value = CMTimeConvertScale(time, timescale: scale, method: .roundTowardZero)
        return value.isNumeric && CMTimeCompare(time, value) == 0 ? value.value : nil
    }

    // AVAssetReader supports cancellation from another thread. No other reader
    // operations escape the single scanning task.
    private final class Interrupt: @unchecked Sendable {
        let reader: AVAssetReader
        init(_ reader: AVAssetReader) { self.reader = reader }
        func cancel() { reader.cancelReading() }
    }

    struct Profile: Codable, Sendable {
        let compressed, video, pcm, attachments: Double
        let decodedUnits: Int64
        let endPTS: Int64?
    }

    private struct Scan {
        var elapsed = 0.0
        var attachments = 0.0
        var units: Int64 = 0
        var end: Int64?
        var timing: CadenceEvidence
        var pixel: String?
        var color: [String: String]?
    }

    private static func scan(_ asset: AVAsset, _ track: AVAssetTrack,
                             decoded: Bool, rate: MediaRatio?, validating: Bool, main10: Bool, cursor: TimelinePass.Cursor?, scale: Int32, range: CMTimeRange, info: TrackInfo,
                             progress: @escaping Progress) async throws -> Scan {
        try Task.checkCancellation()
        let stage = validating ? "artifact validation" : "source inspection"
        let started = ProcessInfo.processInfo.systemUptime
        let reader: AVAssetReader
        do { reader = try AVAssetReader(asset: asset) }
        catch { throw NativeExecutionFailure.failed(component: "AVAssetReader", operation: "init(asset:)", stage: stage, error: error,
            source: ["codec": info.codec, "pixelFormat": info.pixel.value ?? "unknown"]) }
        let interrupt = Interrupt(reader)
        let video = track.mediaType == .video
        var settings: [String: Any]?
        if decoded {
            if video {
                let full = info.range.value == "pc"
                let pixel: OSType = info.depth.value == 10
                    ? (full ? kCVPixelFormatType_420YpCbCr10BiPlanarFullRange : kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange)
                    : (full ? kCVPixelFormatType_420YpCbCr8BiPlanarFullRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
                settings = [kCVPixelBufferPixelFormatTypeKey as String: pixel]
            } else { settings = [AVFormatIDKey: kAudioFormatLinearPCM] }
        }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        let requestedPixelFormat = settings.flatMap { $0[kCVPixelBufferPixelFormatTypeKey as String] }
            .map { String(describing: $0) } ?? "compressed/default"
        guard reader.canAdd(output) else {
            throw NativeExecutionFailure.rejected(component: "AVAssetReader", operation: "canAdd(track output)",
                stage: stage, result: "returned false; AVAssetReader.canAdd does not provide NSError",
                requested: ["mediaType": video ? "video" : "audio", "decoded": String(decoded),
                            "pixelFormat": requestedPixelFormat],
                source: ["codec": info.codec, "dimensions": "\(info.width.value.map(String.init) ?? "unknown")x\(info.height.value.map(String.init) ?? "unknown")",
                         "pixelFormat": info.pixel.value ?? "unknown"])
        }
        reader.add(output)
        if range.start > .zero { reader.timeRange = range }
        guard reader.startReading() else {
            if let error = reader.error {
                throw NativeExecutionFailure.failed(component: "AVAssetReader", operation: "startReading()", stage: stage,
                    error: error, requested: ["mediaType": video ? "video" : "audio", "decoded": String(decoded)],
                    source: ["codec": info.codec, "pixelFormat": info.pixel.value ?? "unknown"])
            }
            throw NativeExecutionFailure.rejected(component: "AVAssetReader", operation: "startReading()", stage: stage,
                result: "returned false; reader.error is nil", requested: ["mediaType": video ? "video" : "audio", "decoded": String(decoded)],
                source: ["codec": info.codec, "pixelFormat": info.pixel.value ?? "unknown"])
        }
        return try await withTaskCancellationHandler {
            defer { if reader.status == .reading { reader.cancelReading() } }
            var result = Scan(timing: CadenceEvidence(scope: decoded ? .decodedWholeStream : .compressedWholeStream))
            var buffers = 0
            var lastProgress = 0.0
            while true {
                try Task.checkCancellation()
                let more: Bool = try autoreleasepool {
                    guard let sample = output.copyNextSampleBuffer() else { return false }
                    if CMSampleBufferGetNumSamples(sample) == 0 { return true }
                    guard CMSampleBufferDataIsReady(sample) else {
                        throw NativeExecutionFailure.rejected(component: "Core Media", operation: "CMSampleBufferDataIsReady",
                            stage: stage, result: "returned false for a sample buffer; this API provides no NSError",
                            requested: ["mediaType": video ? "video" : "audio", "decoded": String(decoded)],
                            source: ["codec": info.codec, "pixelFormat": info.pixel.value ?? "unknown"])
                    }
                    if validating {
                        try validatePayload(sample, decoded: decoded, video: video, info: info, main10: main10)
                    }
                    if decoded && !video && validating && CMSampleBufferGetOutputDuration(sample) == .zero {
                        // A fully trimmed AAC priming buffer contains no presented PCM.
                        // Its payload was still required and decoded above.
                        guard CMSampleBufferGetDuration(sample) > .zero,
                              CMGetAttachment(sample, key: kCMSampleBufferAttachmentKey_TrimDurationAtStart,
                                              attachmentModeOut: nil) != nil ||
                              CMGetAttachment(sample, key: kCMSampleBufferAttachmentKey_TrimDurationAtEnd,
                                              attachmentModeOut: nil) != nil else {
                            throw StudioError.message("Zero duration PCM without trim evidence.")
                        }
                        return true
                    }
                    if decoded { result.units += Int64(CMSampleBufferGetNumSamples(sample)) }
                    if decoded && video {
                        guard let image = CMSampleBufferGetImageBuffer(sample) else {
                            throw StudioError.message("Missing decoded image.")
                        }
                        let pixel = fourCC(CVPixelBufferGetPixelFormatType(image))
                        let before = ProcessInfo.processInfo.systemUptime
                        let tags = colorTags { key in
                            CVBufferCopyAttachment(image, key, nil) as? String
                        }
                        for (field, encoded) in info.tags {
                            if let observed = tags[field], observed != encoded, !encoded.hasPrefix("code-") {
                                throw StudioError.message("Decoded color contradicts the encoded " + field + ".")
                            }
                        }
                        if let previous = result.pixel, previous != pixel || result.color != tags {
                            throw StudioError.message("Decoded pixel format or color attachments changed.")
                        }
                        result.pixel = pixel
                        result.color = tags
                        result.attachments += ProcessInfo.processInfo.systemUptime - before
                    }
                    // PCM is delivered in buffers. Encoded packets may share one
                    // CMSampleBuffer, so visit each timing entry individually.
                    let count = decoded ? 1 : CMSampleBufferGetNumSamples(sample)
                    for i in 0..<count {
                        if i % 256 == 0 { try Task.checkCancellation() }
                        var timing = CMSampleTimingInfo(duration: CMSampleBufferGetDuration(sample),
                            presentationTimeStamp: CMSampleBufferGetPresentationTimeStamp(sample),
                            decodeTimeStamp: CMSampleBufferGetDecodeTimeStamp(sample))
                        if count > 1 {
                            guard CMSampleBufferGetSampleTimingInfo(sample, at: i, timingInfoOut: &timing) == noErr else {
                                throw StudioError.message("Cannot read packet timing.")
                            }
                        }
                        // Output PTS includes the presentation trim of a decoded
                        // buffer. Compressed evidence retains original sample timing.
                        if decoded {
                            timing.presentationTimeStamp = CMSampleBufferGetOutputPresentationTimeStamp(sample)
                            timing.duration = CMSampleBufferGetOutputDuration(sample)
                        }
                        let pts = ticks(timing.presentationTimeStamp, scale: scale)
                        guard pts != nil || !timing.presentationTimeStamp.isNumeric else {
                            throw StudioError.message("Track clock cannot exactly express sample time.")
                        }
                        let dts = decoded ? nil : ticks(timing.decodeTimeStamp, scale: scale)
                        var duration = ticks(timing.duration, scale: scale)
                        if decoded && validating && duration == nil {
                            if video {
                                duration = ticks(CMSampleBufferGetDuration(sample), scale: scale)
                            } else if let hz = info.sampleRate.value, let sampleScale = Int32(exactly: hz) {
                                duration = ticks(CMTime(value: Int64(CMSampleBufferGetNumSamples(sample)),
                                                       timescale: sampleScale), scale: scale)
                            }
                        }
                        if (!decoded && timing.decodeTimeStamp.isNumeric && dts == nil)
                            || (timing.duration.isNumeric && duration == nil) {
                            throw StudioError.message("Track clock cannot exactly express decode time or duration.")
                        }
                        if decoded {
                            if validating {
                                if let cursor, let pts { try cursor.consume(pts) }
                                try checkPosition(pts, duration: duration, scale: scale, rate: rate,
                                    timing: result.timing, previousEnd: result.end, video: video)
                            }
                            result.end = nil
                            if let pts, let duration, duration > 0 {
                                let sum = pts.addingReportingOverflow(duration)
                                guard !sum.overflow else { throw StudioError.message("Invalid sample end.") }
                                result.end = sum.partialValue
                            }
                        }
                        result.timing.consume(pts: pts, dts: dts, duration: duration)
                    }
                    return true
                }
                if !more { break }
                buffers += 1
                if buffers == 1 || buffers % 128 == 0 {
                    if let pts = result.timing.lastPTS, range.duration.seconds > 0 {
                        let fraction = (Double(pts) / Double(scale) - range.start.seconds) / range.duration.seconds
                        if fraction.isFinite { lastProgress = max(lastProgress, min(0.999, fraction)) }
                    }
                    await progress(lastProgress)
                }
            }
            try Task.checkCancellation()
            guard reader.status == .completed, result.timing.count > 0 else {
                if let error = reader.error {
                    throw NativeExecutionFailure.failed(component: "AVAssetReader", operation: "copyNextSampleBuffer()", stage: stage,
                        error: error, requested: ["mediaType": video ? "video" : "audio", "decoded": String(decoded)],
                        source: ["codec": info.codec, "pixelFormat": info.pixel.value ?? "unknown"])
                }
                throw NativeExecutionFailure.rejected(component: "AVAssetReader", operation: "copyNextSampleBuffer()", stage: stage,
                    result: "ended with status \(reader.status.rawValue) after \(result.timing.count) samples; reader.error is nil",
                    requested: ["mediaType": video ? "video" : "audio", "decoded": String(decoded)],
                    source: ["codec": info.codec, "pixelFormat": info.pixel.value ?? "unknown"])
            }
            result.elapsed = ProcessInfo.processInfo.systemUptime - started
            await progress(1)
            try Task.checkCancellation()
            return result
        } onCancel: { interrupt.cancel() }
    }

    static func fourCC(_ code: FourCharCode) -> String {
        String(decoding: withUnsafeBytes(of: code.bigEndian) { Array($0) }, as: UTF8.self)
    }

    static func colorTags(_ get: (CFString) -> String?) -> [String: String] {
        let values = ["ITU_R_709_2": "bt709", "ITU_R_2020": "bt2020", "SMPTE_ST_2084_PQ": "smpte2084",
                      "ITU_R_2100_HLG": "arib-std-b67", "P3_D65": "smpte432", "sRGB": "iec61966-2-1"]
        var result: [String: String] = [:]
        for (key, field) in [(kCVImageBufferColorPrimariesKey, "primaries"),
                            (kCVImageBufferTransferFunctionKey, "transfer"), (kCVImageBufferYCbCrMatrixKey, "matrix")] {
            if let tag = get(key) {
                result[field] = field == "matrix" && tag == "ITU_R_2020" ? "bt2020nc" : values[tag] ?? tag
            }
        }
        return result
    }
}
