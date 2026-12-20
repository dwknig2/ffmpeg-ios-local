import AVFoundation
import CoreVideo
import Foundation

/// Inspection, not the artifact integrity validator. No command runner or scratch report.
enum NativeInspection {
    typealias Progress = @MainActor @Sendable (Double) -> Void

    static func read(_ url: URL, selection: MediaSelection, timeline: RenderJob? = nil,
                     progress: @escaping Progress = { _ in }) async throws -> SourceDescriptor {
        try Task.checkCancellation()
        let revision = try RenderJob.Revision(source: url)
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let duration = try await asset.load(.duration)
        let tracks = try await asset.load(.tracks)
        let video = tracks.filter { $0.mediaType == .video }
        let audio = tracks.filter { $0.mediaType == .audio }
        guard video.count == 1, audio.count <= 1 else {
            throw StudioError.message("Native inspection requires one video and at most one audio track.")
        }
        let selected = video + audio
        let container = try MovieBoxes.inspect(url)
        var streams: [SourceDescriptor.Stream] = []
        for (index, track) in selected.enumerated() {
            try Task.checkCancellation()
            let formats = try await track.load(.formatDescriptions)
            guard formats.count == 1, let format = formats.first else {
                throw StudioError.message("Ambiguous track format.")
            }
            let scale = try await track.load(.naturalTimeScale)
            guard scale > 0 else { throw StudioError.message("Missing track clock.") }
            let range = try await track.load(.timeRange)
            let transform = track.mediaType == .video ? try await track.load(.preferredTransform) : nil
            let info = try TrackInfo(format, container: container, transform: transform)
            let total = Double(selected.count * 2)
            let compressed = try await scan(asset, track, format: format, decoded: false,
                scale: scale, range: range, info: info, cursor: nil) { fraction in
                progress((Double(index * 2) + fraction) / total)
            }
            var stream = SourceDescriptor.Stream(native: info, index: index, trackID: track.trackID,
                scale: scale, range: range, samples: compressed.timing)
            var cursor: TimelinePass.Cursor?
            if let timeline, index == 0 {
                guard timeline.selection == selection, timeline.revision == revision else {
                    throw StudioError.message("Native timeline belongs to a different source.")
                }
                let interim = SourceDescriptor(selection: selection, revision: revision, format: container.format,
                    duration: .unknown, start: .unknown, streams: [stream])
                cursor = try TimelinePass.Cursor(TimelinePass(job: timeline, descriptor: interim, output: false))
            }
            let decoded = try await scan(asset, track, format: format, decoded: true,
                scale: scale, range: range, info: info, cursor: cursor) { fraction in
                progress((Double(index * 2 + 1) + fraction) / total)
            }
            try cursor?.finish()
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

    private struct Scan {
        var timing: CadenceEvidence
        var pixel: String?
        var color: [String: String]?
    }

    private static func scan(_ asset: AVAsset, _ track: AVAssetTrack, format: CMFormatDescription,
                             decoded: Bool, scale: Int32, range: CMTimeRange, info: TrackInfo,
                             cursor: TimelinePass.Cursor?, progress: @escaping Progress) async throws -> Scan {
        try Task.checkCancellation()
        let reader = try AVAssetReader(asset: asset)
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
        guard reader.canAdd(output) else { throw StudioError.message("Native track reader unavailable.") }
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? StudioError.message("Cannot start native reader.") }
        return try await withTaskCancellationHandler {
            defer { if reader.status == .reading { reader.cancelReading() } }
            var result = Scan(timing: CadenceEvidence(scope: decoded ? .decodedWholeStream : .compressedWholeStream))
            var buffers = 0
            var lastProgress = 0.0
            while true {
                try Task.checkCancellation()
                let more: Bool = try autoreleasepool {
                    guard let sample = output.copyNextSampleBuffer() else { return false }
                    guard CMSampleBufferDataIsReady(sample) else { throw StudioError.message("Sample data unavailable.") }
                    if decoded && video {
                        guard let image = CMSampleBufferGetImageBuffer(sample) else {
                            throw StudioError.message("Missing decoded image.")
                        }
                        let pixel = fourCC(CVPixelBufferGetPixelFormatType(image))
                        let tags = colorTags { key in
                            CVBufferCopyAttachment(image, key, nil) as? String
                        }
                        if let previous = result.pixel, previous != pixel || result.color != tags {
                            throw StudioError.message("Decoded pixel format or color attachments changed.")
                        }
                        result.pixel = pixel
                        result.color = tags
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
                        let pts = ticks(timing.presentationTimeStamp, scale: scale)
                        guard pts != nil || !timing.presentationTimeStamp.isNumeric else {
                            throw StudioError.message("Track clock cannot exactly express sample time.")
                        }
                        let dts = decoded ? nil : ticks(timing.decodeTimeStamp, scale: scale)
                        result.timing.consume(pts: pts, dts: dts, duration: ticks(timing.duration, scale: scale))
                        if let pts { try cursor?.consume(pts) }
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
                throw reader.error ?? StudioError.message("Incomplete native scan.")
            }
            await progress(1)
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
