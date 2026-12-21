#if DEBUG
import AVFoundation
import VideoToolbox

/// No UI or Release activation. Capture at recipe creation, never read
/// mutable editor state or a task-local while executing the frozen request.
enum WriterTrial {
    enum Quality: String, Codable, Sendable { case compact, balanced, detail }
    enum Control: Equatable, Codable, Sendable {
        case quality(Quality)
        case averageBitrate(Int)

        func bitrate(width: Int, height: Int, rate: MediaRatio) throws -> Int {
            switch self {
            case .averageBitrate(let bits):
                guard (64_000...80_000_000).contains(bits) else { throw StudioError.message("Unsupported target bitrate.") }
                return bits
            case .quality(let level):
                // Explicit bits-per-pixel tiers for AVC. No constant-quality promise.
                let bpp: Double = level == .compact ? 0.08 : (level == .balanced ? 0.2 : 0.5)
                let target = Double(width) * Double(height) * Double(rate.numerator) * bpp / Double(rate.denominator)
                guard target.isFinite, target <= 80_000_000 else { throw StudioError.message("Quality exceeds writer budget.") }
                return max(64_000, Int(target.rounded()))
            }
        }
    }
    @TaskLocal static var control: Control?

    static func resolve(_ control: Control, source: SourceDescriptor, recipe: RenderJob.Recipe,
                        rate: MediaRatio, test: Bool) throws -> Int {
        guard recipe.engine == "Apple", recipe.codec == "H.264", recipe.options.audio == "Remove",
              recipe.options.colorPolicy == .preserve, source.isNative, let video = source.video,
              video.codec.value == "h264", video.decoded?.firstPTS == 0, video.range.value == "tv",
              video.displayTransform == [1,0,0,1,0,0], let w = video.width.value, let h = video.height.value,
              w > 0, h > 0, w <= 4096, h <= 4096, recipe.timingPolicy == .preserve,
              recipe.trimStart?.ticks == 0, let duration = source.duration.value,
              abs(recipe.renderDuration(test: test) - duration) <= 0.000001 else {
            throw StudioError.message("Requires untrimmed identity AVC, original timing, limited Rec.709 and explicit audio removal.")
        }
        return try control.bitrate(width: w, height: h, rate: rate)
    }

    static func write(_ job: RenderJob, control: Control, progress: @escaping NativeInspection.Progress) async throws {
        guard let source = job.descriptor, let v = source.video, let width = v.width.value,
              let height = v.height.value, let rate = job.policy?.appleRate,
              let base = v.timeBase.value, let scale = Int32(exactly: base.denominator) else {
            throw StudioError.message("Missing writer contract.")
        }
        try Task.checkCancellation()
        try job.verifySource()
        let bps = try resolve(control, source: source, recipe: job.recipe, rate: rate, test: job.test)
        let asset = AVURLAsset(url: job.source)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw StudioError.message("Missing video.")
        }
        let reader = try AVAssetReader(asset: asset)
        let frames = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
        frames.alwaysCopiesSampleData = false
        guard reader.canAdd(frames) else { throw StudioError.message("Reader cannot decode AVC.") }
        reader.add(frames)
        let writer = try AVAssetWriter(outputURL: job.stagedURL, fileType: .mp4)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
            AVVideoCompressionPropertiesKey: [
                AVVideoProfileLevelKey: kVTProfileLevel_H264_High_AutoLevel as String,
                AVVideoAverageBitRateKey: bps, AVVideoAllowFrameReorderingKey: false]
        ]
        guard writer.canApply(outputSettings: settings, forMediaType: .video) else {
            throw StudioError.message("Unavailable AVC profile or rate control.")
        }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.mediaTimeScale = scale
        input.transform = try await track.load(.preferredTransform)
        guard writer.canAdd(input) else { throw StudioError.message("Cannot add video.") }
        writer.add(input)
        defer {
            if reader.status == .reading { reader.cancelReading() }
            if writer.status == .writing { writer.cancelWriting() }
        }
        guard reader.startReading() else { throw reader.error ?? StudioError.message("Reader failed.") }
        guard writer.startWriting() else { throw writer.error ?? StudioError.message("Writer failed.") }
        writer.startSession(atSourceTime: .zero)
        var count: Int64 = 0
        while true {
            try Task.checkCancellation()
            guard writer.status == .writing else { throw writer.error ?? StudioError.message("Writer stopped.") }
            if !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(2)); continue }
            let more: Bool = try autoreleasepool {
                guard let frame = frames.copyNextSampleBuffer() else { return false }
                guard input.append(frame) else { throw writer.error ?? StudioError.message("Frame append failed.") }
                return true
            }
            if !more { break }
            count += 1
            if count == 1 || count % 64 == 0 { await progress(Double(count) / Double(v.decoded?.count ?? 1)) }
        }
        guard reader.status == .completed, count == v.decoded?.count else {
            throw reader.error ?? StudioError.message("Incomplete source video.")
        }
        let end = CMTime(value: job.recipe.renderTicks(test: job.test), timescale: 1_000_000)
        writer.endSession(atSourceTime: end)
        input.markAsFinished()
        try Task.checkCancellation()
        await writer.finishWriting()
        try Task.checkCancellation()
        guard writer.status == .completed else { throw writer.error ?? StudioError.message("Incomplete writer output.") }
        await progress(1)
    }
}
#endif
