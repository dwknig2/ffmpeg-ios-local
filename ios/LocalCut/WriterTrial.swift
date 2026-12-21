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
        case color(ColorTrial, Int)
        var experiment: ColorTrial? {
            if case .color(let mode, _) = self { return mode }
            return nil
        }

        func bitrate(width: Int, height: Int, rate: MediaRatio) throws -> Int {
            switch self {
            case .averageBitrate(let bits), .color(_, let bits):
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
                        rate: MediaRatio?, test: Bool) throws -> Int {
        if let mode = control.experiment {
            _ = try mode.plan(source, recipe: recipe)
        } else {
            guard recipe.codec == "H.264", recipe.options.colorPolicy == .preserve,
                  source.video?.codec.value == "h264", source.video?.range.value == "tv" else {
                throw StudioError.message("Writer requires limited AVC Rec.709.")
            }
        }
        guard recipe.engine == "Apple", recipe.options.audio == "Remove",
              source.isNative, let video = source.video, video.decoded?.firstPTS == 0,
              video.displayTransform == [1,0,0,1,0,0], let w = video.width.value, let h = video.height.value,
              w > 0, h > 0, w <= 4096, h <= 4096, let estimate = rate ?? video.averageRate.value,
              let duration = source.duration.value, recipe.end <= duration + 0.000001 else {
            throw StudioError.message("Requires an identity transform, qualified source format, known clock and explicit audio removal.")
        }
        if recipe.timingPolicy == .preserve && (recipe.trimStart?.ticks != 0 || abs(recipe.renderDuration(test: test) - duration) > 0.000001) {
            throw StudioError.message("This writer trial preserves only whole-source timing. Use explicit CFR for a trim.")
        }
        return try control.bitrate(width: w, height: h, rate: estimate)
    }

    static func write(_ job: RenderJob, control: Control, progress: @escaping NativeInspection.Progress) async throws {
        guard let source = job.descriptor, let v = source.video, let width = v.width.value,
              let height = v.height.value, let policy = job.policy,
              let base = v.timeBase.value, let scale = Int32(exactly: base.denominator) else {
            throw StudioError.message("Missing writer contract.")
        }
        try Task.checkCancellation()
        try job.verifySource()
        let rate = policy.appleRate
        let bps = try resolve(control, source: source, recipe: job.recipe, rate: rate, test: job.test)
        let asset = AVURLAsset(url: job.source)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw StudioError.message("Missing video.")
        }
        let reader = try AVAssetReader(asset: asset)
        let frames = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: control.experiment?.inputFormat ?? kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
        frames.alwaysCopiesSampleData = false
        guard reader.canAdd(frames) else { throw StudioError.message("Reader cannot decode AVC.") }
        reader.add(frames)
        let writer = try AVAssetWriter(outputURL: job.stagedURL, fileType: .mp4)
        writer.movieTimeScale = 1_000_000
        var settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
            AVVideoCompressionPropertiesKey: [
                AVVideoProfileLevelKey: kVTProfileLevel_H264_High_AutoLevel as String,
                AVVideoAverageBitRateKey: bps, AVVideoAllowFrameReorderingKey: false]
        ]
        control.experiment?.configure(&settings, bitrate: bps)
        guard writer.canApply(outputSettings: settings, forMediaType: .video) else {
            throw StudioError.message("Unavailable AVC profile or rate control.")
        }
        var hint: CMFormatDescription?
        var attributes: [String: Any]?
        if control.experiment == .full {
            let format = kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
            attributes = [kCVPixelBufferPixelFormatTypeKey as String: format,
                          kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height]
            let extensions: [String: Any] = [
                kCMFormatDescriptionExtension_FullRangeVideo as String: true,
                kCMFormatDescriptionExtension_ColorPrimaries as String: AVVideoColorPrimaries_ITU_R_709_2,
                kCMFormatDescriptionExtension_TransferFunction as String: AVVideoTransferFunction_ITU_R_709_2,
                kCMFormatDescriptionExtension_YCbCrMatrix as String: AVVideoYCbCrMatrix_ITU_R_709_2]
            guard CMVideoFormatDescriptionCreate(allocator: nil, codecType: format, width: Int32(width), height: Int32(height),
                extensions: extensions as CFDictionary, formatDescriptionOut: &hint) == noErr, hint != nil else {
                throw StudioError.message("Cannot establish full-range source format.")
            }
        }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings, sourceFormatHint: hint)
        let cfr: MediaRatio?
        if case .constantRate(let requested) = policy.timing { cfr = requested } else { cfr = nil }
        input.mediaTimeScale = cfr.flatMap { Int32(exactly: $0.numerator) } ?? scale
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: attributes)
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
        let cut = CMTime(value: job.recipe.trimStart!.ticks, timescale: 1_000_000)
        let end = CMTime(value: job.recipe.renderTicks(test: job.test), timescale: 1_000_000)
        let timeline = try rate == nil ? TimelinePass.Cursor(TimelinePass(job: job, descriptor: source, output: false)) : nil
        var decoded: Int64 = 0, emitted: Int64 = 0
        var held: CVPixelBuffer?
        func append(_ buffer: CVPixelBuffer, at position: CMTime) async throws {
            while !input.isReadyForMoreMediaData {
                try Task.checkCancellation()
                guard writer.status == .writing else { throw writer.error ?? StudioError.message("Writer stopped.") }
                try await Task.sleep(for: .milliseconds(2))
            }
            try Task.checkCancellation()
            let processed = try control.experiment?.process(buffer) ?? buffer
            guard adaptor.append(processed, withPresentationTime: position) else {
                throw writer.error ?? StudioError.message("Video append failed.")
            }
            emitted += 1
        }
        // Sample-and-hold. A grid point at exactly the next PTS belongs
        // to the next frame. No input reinterpretation or interpolation.
        func drain(before next: CMTime) async throws {
            guard let cfr, let held, let hz = Int32(exactly: cfr.numerator) else { return }
            while true {
                let ticks = emitted.multipliedReportingOverflow(by: cfr.denominator)
                guard !ticks.overflow else { throw StudioError.message("CFR position overflow.") }
                let position = CMTime(value: ticks.partialValue, timescale: hz)
                guard position < end, CMTimeAdd(cut, position) < next else { return }
                try await append(held, at: position)
            }
        }
        while let frame = autoreleasepool(invoking: { frames.copyNextSampleBuffer() }) {
            try Task.checkCancellation()
            let pts = CMSampleBufferGetOutputPresentationTimeStamp(frame)
            guard let ticks = NativeInspection.ticks(pts, scale: scale), let image = CMSampleBufferGetImageBuffer(frame) else {
                throw StudioError.message("Missing source picture or exact presentation time.")
            }
            try timeline?.consume(ticks)
            if cfr != nil {
                try await drain(before: pts)
                held = image
            } else {
                try await append(image, at: pts)
            }
            decoded += 1
            if decoded == 1 || decoded % 64 == 0 { await progress(Double(decoded) / Double(v.decoded?.count ?? 1)) }
        }
        guard reader.status == .completed, decoded == v.decoded?.count else {
            throw reader.error ?? StudioError.message("Incomplete source video.")
        }
        try await drain(before: CMTimeAdd(cut, end))
        try timeline?.finish()
        guard emitted > 0 else { throw StudioError.message("No selected frames.") }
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
