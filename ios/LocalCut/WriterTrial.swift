import AVFoundation
import CoreImage
import VideoToolbox

/// Native video-only writer. Execution receives exclusively the frozen job settings.
enum WriterTrial {
    enum Quality: String, Codable, Sendable { case compact, balanced, detail }
    enum Control: Equatable, Codable, Sendable {
        case quality(Quality)
        case averageBitrate(Int)
        case color(ColorTrial, Int)
        case copyFullRange
        var experiment: ColorTrial? {
            if self == .copyFullRange { return .full }
            if case .color(let mode, _) = self { return mode }
            return nil
        }

        func bitrate(width: Int, height: Int, rate: MediaRatio) throws -> Int {
            switch self {
            case .copyFullRange: throw StudioError.message("Stream copy has no rate control.")
            case .averageBitrate(let bits), .color(_, let bits):
                guard (64_000...80_000_000).contains(bits) else { throw StudioError.message("Unsupported target bitrate. Enter 64 to 80000 kbit/s.") }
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
    #if DEBUG
    // Low-level regressions inject deliberately inconsistent recipes at capture only.
    @TaskLocal static var control: Control?
    #endif

    static func resolve(_ control: Control, source: SourceDescriptor, recipe: RenderJob.Recipe,
                        rate: MediaRatio?, test: Bool) throws -> Int? {
        if let mode = control.experiment {
            _ = try mode.plan(source, recipe: recipe)
        } else {
            guard recipe.codec == "H.264", recipe.options.colorPolicy == .preserve,
                  source.video?.codec.value == "h264", source.video?.range.value == "tv",
                  source.video?.bitDepth.value == 8, source.video?.decodedPixelFormat == "420v",
                  source.video?.primaries.value == "bt709", source.video?.matrix.value == "bt709",
                  source.video?.transfer.value == "bt709",
                  source.video?.decodedColor == ["primaries":"bt709", "matrix":"bt709", "transfer":"bt709"] else {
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
            throw StudioError.message("Preservation needs the entire source. Restore full trim and export the selected range, or choose AVC with explicit CFR.")
        }
        if control == .copyFullRange { return nil }
        let size = try dimensions(w,h,recipe:recipe)
        return try control.bitrate(width:size.0,height:size.1,rate:estimate)
    }

    static func dimensions(_ width:Int,_ height:Int,recipe:RenderJob.Recipe) throws -> (Int,Int) {
        let w = recipe.options.width
        guard w != 0 else { return (width,height) }
        guard width > 0, (16...3840).contains(w), w.isMultiple(of:2),
              recipe.writerTrial?.experiment == nil, recipe.options.scaleFilter == "Lanczos" else {
            throw StudioError.message("Choose an even AVC Lanczos width from 16–3840.")
        }
        let h = Int((Double(height)*Double(w)/Double(width)/2).rounded())*2
        guard (16...4096).contains(h) else { throw StudioError.message("Choose a width giving 16–4096 lines.") }
        return (w,h)
    }

    static func write(_ job: RenderJob, control: Control, progress: @escaping NativeInspection.Progress) async throws -> MotionSummary? {
        guard let source = job.descriptor, let v = source.video, let width = v.width.value,
              let height = v.height.value, let policy = job.policy,
              let base = v.timeBase.value, let scale = Int32(exactly: base.denominator) else {
            throw StudioError.message("Missing writer contract.")
        }
        try Task.checkCancellation()
        try job.verifySource()
        let rate = policy.appleRate
        let resolved = try resolve(control, source: source, recipe: job.recipe, rate: rate, test: job.test)
        let asset = AVURLAsset(url: job.source)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw StudioError.message("Missing video.")
        }
        if control == .copyFullRange {
            try await FullRangeTrial.copy(asset, track: track, job: job, progress: progress)
            return nil
        }
        guard let bps = resolved else { throw StudioError.message("Missing bitrate.") }
        let reader = try AVAssetReader(asset: asset)
        let frames = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            kCVPixelBufferPixelFormatTypeKey as String: control.experiment?.inputFormat ?? kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
        frames.alwaysCopiesSampleData = false
        guard reader.canAdd(frames) else { throw StudioError.message("Reader cannot decode the selected video format.") }
        reader.add(frames)
        let writer = try AVAssetWriter(outputURL: job.stagedURL, fileType: .mp4)
        writer.movieTimeScale = 1_000_000
        if control.experiment == .full {
            guard let rate, v.decoded?.minimumDelta == v.decoded?.maximumDelta else {
                throw StudioError.message("Full-range trial requires uniform timing.")
            }
            try await FullRangeTrial.write(reader, frames, writer, width: width, height: height,
                bitrate: bps, rate: rate, duration: job.recipe.renderTicks(test: job.test),
                expected: v.decoded?.count, progress: progress)
            return nil
        }
        let size = try dimensions(width,height,recipe:job.recipe)
        var settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.0, AVVideoHeightKey: size.1,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
            AVVideoCompressionPropertiesKey: [
                AVVideoProfileLevelKey: kVTProfileLevel_H264_High_AutoLevel as String,
                AVVideoAverageBitRateKey: bps, AVVideoAllowFrameReorderingKey: job.recipe.allowReordering ?? false]
        ]
        if let interval = job.recipe.keyInterval, var compression = settings[AVVideoCompressionPropertiesKey] as? [String:Any] {
            compression[AVVideoMaxKeyFrameIntervalKey] = interval
            settings[AVVideoCompressionPropertiesKey] = compression
        }
        control.experiment?.configure(&settings, bitrate: bps)
        guard writer.canApply(outputSettings: settings, forMediaType: .video) else {
            throw StudioError.message("Unavailable writer profile or rate control. Try a lower bitrate or another compatible source.")
        }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        let cfr: MediaRatio?
        switch policy.timing {
        case .constantRate(let requested), .interpolate(let requested): cfr = requested
        default: cfr = nil
        }
        let renderer = try job.recipe.motion.map {
            try MotionRenderer(width: width, height: height, settings: $0, directory: job.stagingDirectory)
        }
        input.mediaTimeScale = cfr.flatMap { Int32(exactly: $0.numerator) } ?? scale
        let adjustments = policy.plan.graph.previewSettings(job.recipe)
        let processor = adjustments.hasNativeEffects ? WriterEffects(settings:adjustments) : nil
        let attributes: [String:Any] = [kCVPixelBufferWidthKey as String:size.0,kCVPixelBufferHeightKey as String:size.1,
            kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA,
            kCVPixelBufferIOSurfacePropertiesKey as String:[String:Any]()]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:input,
            sourcePixelBufferAttributes:processor == nil ? nil : attributes)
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
            let processed: CVPixelBuffer
            if let processor {
                processed = try autoreleasepool { try processor.render(buffer,pool:adaptor.pixelBufferPool) }
            } else { processed = try control.experiment?.process(buffer) ?? buffer }
            guard adaptor.append(processed, withPresentationTime: position) else {
                throw writer.error ?? StudioError.message("Video append failed.")
            }
            emitted += 1
        }
        var left = CMTime.zero
        // Half-open presentation intervals. The next source owns equality.
        func drain(before next: CMTime, image: CVPixelBuffer? = nil) async throws {
            guard let cfr, let held, let hz = Int32(exactly: cfr.numerator) else { return }
            while true {
                let ticks = emitted.multipliedReportingOverflow(by: cfr.denominator)
                guard !ticks.overflow else { throw StudioError.message("CFR position overflow.") }
                let position = CMTime(value: ticks.partialValue, timescale: hz)
                guard position < end, CMTimeAdd(cut, position) < next else { return }
                guard let renderer else { throw StudioError.message("Missing output frame policy.") }
                let picture = try await renderer.render(held, image, left: left, right: next, target: CMTimeAdd(cut,position))
                try await append(picture.image, at: position)
                try renderer.record(picture, at: position, left: left, right: image == nil ? nil : next)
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
                try await drain(before: pts, image: image)
                left = pts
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
        return try renderer?.finish()
    }
}

private final class WriterEffects {
    let settings: LivePreviewSettings
    let space = CGColorSpace(name:CGColorSpace.itur_709)!
    let context = CIContext(options:[.cacheIntermediates:false,
        .workingColorSpace:CGColorSpace(name:CGColorSpace.extendedLinearSRGB)!,
        .workingFormat:CIFormat.RGBAh.rawValue])
    init(settings: LivePreviewSettings) { self.settings = settings }

    func render(_ input:CVPixelBuffer,pool:CVPixelBufferPool?) throws -> CVPixelBuffer {
        try Task.checkCancellation()
        var destination: CVPixelBuffer?
        let limits = [kCVPixelBufferPoolAllocationThresholdKey as String:12] as CFDictionary
        guard let pool, CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil,pool,limits,&destination) == kCVReturnSuccess,
              let destination else { throw StudioError.message("Writer effect pool exhausted.") }
        let source = CIImage(cvPixelBuffer:input,options:[.colorSpace:space])
        let result = try LivePreviewCoordinator.applyCoreImageAdjustments(source,settings:settings)
        let target = CIRenderDestination(pixelBuffer:destination)
        target.colorSpace = space
        let task = try context.startTask(toRender:result,to:target)
        _ = try task.waitUntilCompleted()
        try Task.checkCancellation()
        return destination
    }
}
