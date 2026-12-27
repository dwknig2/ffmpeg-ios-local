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

        func bitrate(width: Int, height: Int, rate: MediaRatio?) throws -> Int {
            switch self {
            case .copyFullRange: throw StudioError.message("Stream copy has no rate control.")
            case .averageBitrate(let bits), .color(_, let bits):
                guard bits > 0 else { throw StudioError.message("AVAssetWriter bitrate must be a positive integer number of bits per second.") }
                return bits
            case .quality(let level):
                guard let rate else { throw StudioError.message("Quality-derived bitrate needs a known rational output rate. Choose bitrate control or establish output timing.") }
                // Explicit bits-per-pixel tiers for AVC. No constant-quality promise.
                let bpp: Double = level == .compact ? 0.08 : (level == .balanced ? 0.2 : 0.5)
                let target = Double(width) * Double(height) * Double(rate.numerator) * bpp / Double(rate.denominator)
                guard target.isFinite, target >= 1, target < Double(Int.max) else { throw StudioError.message("The requested quality-derived bitrate is outside the representable AVAssetWriter setting range.") }
                return max(1, Int(target.rounded()))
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
                  source.video?.range.value == "tv",
                  source.video?.bitDepth.value == 8, source.video?.decodedPixelFormat == "420v",
                  source.video?.primaries.value == "bt709", source.video?.matrix.value == "bt709",
                  source.video?.transfer.value == "bt709",
                  source.video?.decodedColor == ["primaries":"bt709", "matrix":"bt709", "transfer":"bt709"] else {
                throw StudioError.message("The current native writer adapter requests decoded 8-bit limited-range Rec.709 frames and writes AVC. The source codec is left to AVAssetReader.")
            }
        }
        guard recipe.engine == "Apple" else { throw StudioError.message("This writer adapter is registered for Apple execution only.") }
        guard recipe.options.audio == "Remove" else { throw StudioError.message("The current AVAssetWriter adapter has no audio input adapter; choose audio removal or use the standard Apple export adapter.") }
        guard source.isNative, let video = source.video else { throw StudioError.message("The current writer adapter requires an Apple-inspected original video track.") }
        guard video.decoded?.firstPTS == 0 else { throw StudioError.message("The current writer adapter writes source presentation times directly and requires source presentation to begin at zero. The configuration is retained for adjustment.") }
        guard let w = video.width.value, let h = video.height.value, w > 0, h > 0 else {
            throw StudioError.message("The current writer adapter needs known source dimensions to construct its pixel-buffer path.")
        }
        guard let duration = source.duration.value, recipe.end <= duration + 0.000001 else {
            throw StudioError.message("The requested range exceeds the measured source duration.")
        }
        if recipe.timingPolicy == .preserve && (recipe.trimStart?.ticks != 0 || abs(recipe.renderDuration(test: test) - duration) > 0.000001) {
            throw StudioError.message("Preservation needs the entire source. Restore full trim and export the selected range, or choose AVC with explicit CFR.")
        }
        if control == .copyFullRange { return nil }
        let size = try dimensions(w,h,recipe:recipe)
        return try control.bitrate(width:size.0,height:size.1,rate:rate ?? video.averageRate.value)
    }

    static func dimensions(_ width:Int,_ height:Int,recipe:RenderJob.Recipe) throws -> (Int,Int) {
        let w = recipe.options.width
        guard w != 0 else { return (width,height) }
        guard width > 0, w > 0, recipe.writerTrial?.experiment == nil,
              recipe.options.scaleFilter == "Lanczos" else {
            throw StudioError.message("The current scaling adapter needs a positive output width and Lanczos selection.")
        }
        let heightValue = (Double(height) * Double(w) / Double(width)).rounded()
        guard heightValue.isFinite, heightValue >= 1, heightValue < Double(Int.max) else {
            throw StudioError.message("The aspect-preserving output height is outside the representable pixel-buffer range.")
        }
        let h = Int(heightValue)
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
        let tracks: [AVAssetTrack]
        do { tracks = try await asset.loadTracks(withMediaType: .video) }
        catch { throw NativeExecutionFailure.failed(component: "AVURLAsset", operation: "loadTracks(withMediaType:video)", stage: "source preparation", error: error) }
        guard let track = tracks.first else {
            throw StudioError.message("Missing video.")
        }
        if control == .copyFullRange {
            try await FullRangeTrial.copy(asset, track: track, job: job, progress: progress)
            return nil
        }
        guard let bps = resolved else { throw StudioError.message("Missing bitrate.") }
        let reader: AVAssetReader
        do { reader = try AVAssetReader(asset: asset) }
        catch { throw NativeExecutionFailure.failed(component: "AVAssetReader", operation: "init(asset:)", stage: "source decoding setup", error: error,
            source: ["codec": v.codec.value ?? "unknown", "dimensions": "\(width)x\(height)"]) }
        let frames = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            kCVPixelBufferPixelFormatTypeKey as String: control.experiment?.inputFormat ?? kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
        frames.alwaysCopiesSampleData = false
        guard reader.canAdd(frames) else {
            throw NativeExecutionFailure.rejected(component: "AVAssetReader", operation: "canAdd(video output)",
                stage: "source decoding", result: "returned false; AVAssetReader.canAdd does not provide NSError",
                requested: ["output": "decoded CVPixelBuffer", "pixelFormat": "\(control.experiment?.inputFormat ?? kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)"],
                source: ["codec": v.codec.value ?? "unknown", "dimensions": "\(width)x\(height)", "pixelFormat": v.pixelFormat.value ?? "unknown"])
        }
        reader.add(frames)
        let writer: AVAssetWriter
        do { writer = try AVAssetWriter(outputURL: job.stagedURL, fileType: .mp4) }
        catch { throw NativeExecutionFailure.failed(component: "AVAssetWriter", operation: "init(outputURL:fileType:)", stage: "writer creation", error: error,
            requested: ["container": "MP4", "codec": control.experiment?.codec ?? "H.264"],
            source: ["codec": v.codec.value ?? "unknown", "dimensions": "\(width)x\(height)"],
            destination: ["container": "MP4", "codec": control.experiment?.codec ?? "H.264"]) }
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
        control.experiment?.configure(&settings, bitrate: bps)
        if let interval = job.recipe.keyInterval, var compression = settings[AVVideoCompressionPropertiesKey] as? [String:Any] {
            compression[AVVideoMaxKeyFrameIntervalKey] = interval
            settings[AVVideoCompressionPropertiesKey] = compression
        }
        let requestedSettings = ["codec": control.experiment?.codec ?? "H.264",
            "profile": control.experiment?.outputTen == true ? kVTProfileLevel_HEVC_Main10_AutoLevel as String : kVTProfileLevel_H264_High_AutoLevel as String,
            "width": String(size.0), "height": String(size.1), "bitrate": String(bps),
            "frameReordering": String(job.recipe.allowReordering ?? false)]
        guard writer.canApply(outputSettings: settings, forMediaType: .video) else {
            throw NativeExecutionFailure.rejected(component: "AVAssetWriter", operation: "canApply(outputSettings:forMediaType:)",
                stage: "writer configuration", result: "returned false; AVAssetWriter.canApply does not provide NSError",
                requested: requestedSettings,
                source: ["codec": v.codec.value ?? "unknown", "dimensions": "\(width)x\(height)", "decodedPixelFormat": v.decodedPixelFormat ?? "unknown"],
                destination: ["container": "MP4", "codec": control.experiment?.codec ?? "H.264", "dimensions": "\(size.0)x\(size.1)", "pixelFormat": control.experiment.map { NativeInspection.fourCC($0.outputFormat) } ?? "framework-selected"])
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
        do { input.transform = try await track.load(.preferredTransform) }
        catch { throw NativeExecutionFailure.failed(component: "AVAssetTrack", operation: "load(preferredTransform)", stage: "writer configuration", error: error,
            requested: requestedSettings, source: ["dimensions": "\(width)x\(height)"]) }
        guard writer.canAdd(input) else {
            throw NativeExecutionFailure.rejected(component: "AVAssetWriter", operation: "canAdd(video input)",
                stage: "writer configuration", result: "returned false; AVAssetWriter.canAdd does not provide NSError",
                requested: requestedSettings,
                source: ["codec": v.codec.value ?? "unknown", "dimensions": "\(width)x\(height)"],
                destination: ["container": "MP4", "codec": control.experiment?.codec ?? "H.264", "dimensions": "\(size.0)x\(size.1)"])
        }
        writer.add(input)
        defer {
            if reader.status == .reading { reader.cancelReading() }
            if writer.status == .writing { writer.cancelWriting() }
        }
        guard reader.startReading() else {
            if let error = reader.error { throw NativeExecutionFailure.failed(component: "AVAssetReader", operation: "startReading()", stage: "source decoding", error: error, requested: requestedSettings, source: ["codec": v.codec.value ?? "unknown"]) }
            throw NativeExecutionFailure.rejected(component: "AVAssetReader", operation: "startReading()", stage: "source decoding", result: "returned false; reader.error is nil", requested: requestedSettings, source: ["codec": v.codec.value ?? "unknown"])
        }
        guard writer.startWriting() else {
            if let error = writer.error { throw NativeExecutionFailure.failed(component: "AVAssetWriter", operation: "startWriting()", stage: "encoding", error: error, requested: requestedSettings, destination: ["container": "MP4", "codec": "H.264"]) }
            throw NativeExecutionFailure.rejected(component: "AVAssetWriter", operation: "startWriting()", stage: "encoding", result: "returned false; writer.error is nil", requested: requestedSettings, destination: ["container": "MP4", "codec": "H.264"])
        }
        writer.startSession(atSourceTime: .zero)
        let cut = CMTime(value: job.recipe.trimStart!.ticks, timescale: 1_000_000)
        let end = CMTime(value: job.recipe.renderTicks(test: job.test), timescale: 1_000_000)
        let timeline = try rate == nil ? TimelinePass.Cursor(TimelinePass(job: job, descriptor: source, output: false)) : nil
        var decoded: Int64 = 0, emitted: Int64 = 0
        var held: CVPixelBuffer?
        func append(_ buffer: CVPixelBuffer, at position: CMTime) async throws {
            while !input.isReadyForMoreMediaData {
                try Task.checkCancellation()
                guard writer.status == .writing else {
                    if let error = writer.error { throw NativeExecutionFailure.failed(component: "AVAssetWriter", operation: "readyForMoreMediaData", stage: "encoding", error: error, requested: requestedSettings) }
                    throw NativeExecutionFailure.rejected(component: "AVAssetWriter", operation: "readyForMoreMediaData", stage: "encoding",
                        result: "writer status is \(writer.status.rawValue); writer.error is nil", requested: requestedSettings)
                }
                try await Task.sleep(for: .milliseconds(2))
            }
            try Task.checkCancellation()
            let processed: CVPixelBuffer
            if let processor {
                processed = try autoreleasepool { try processor.render(buffer,pool:adaptor.pixelBufferPool) }
            } else { processed = try control.experiment?.process(buffer) ?? buffer }
            guard adaptor.append(processed, withPresentationTime: position) else {
                if let error = writer.error { throw NativeExecutionFailure.failed(component: "AVAssetWriter", operation: "append(_:withPresentationTime:)", stage: "encoding", error: error, requested: requestedSettings, destination: ["container": "MP4", "codec": "H.264"]) }
                throw NativeExecutionFailure.rejected(component: "AVAssetWriter", operation: "append(_:withPresentationTime:)", stage: "encoding", result: "returned false; writer.error is nil", requested: requestedSettings, destination: ["container": "MP4", "codec": "H.264"])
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
            if let error = reader.error { throw NativeExecutionFailure.failed(component: "AVAssetReader", operation: "decoded sample enumeration", stage: "source decoding", error: error, requested: requestedSettings) }
            throw NativeExecutionFailure.rejected(component: "AVAssetReader", operation: "decoded sample enumeration", stage: "source decoding",
                result: "ended with status \(reader.status.rawValue) after \(decoded) decoded samples; expected \(v.decoded.map { String($0.count) } ?? "unknown"); reader.error is nil",
                requested: requestedSettings)
        }
        try await drain(before: CMTimeAdd(cut, end))
        try timeline?.finish()
        guard emitted > 0 else { throw StudioError.message("No selected frames.") }
        writer.endSession(atSourceTime: end)
        input.markAsFinished()
        try Task.checkCancellation()
        await writer.finishWriting()
        try Task.checkCancellation()
        guard writer.status == .completed else {
            if let error = writer.error { throw NativeExecutionFailure.failed(component: "AVAssetWriter", operation: "finishWriting()", stage: "encoding", error: error, requested: requestedSettings, destination: ["container": "MP4", "codec": "H.264"]) }
            throw NativeExecutionFailure.rejected(component: "AVAssetWriter", operation: "finishWriting()", stage: "encoding", result: "completed with status \(writer.status.rawValue); writer.error is nil", requested: requestedSettings, destination: ["container": "MP4", "codec": "H.264"])
        }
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
        guard let pool else { throw StudioError.message("Application adapter precondition: writer effect pixel-buffer pool is absent.") }
        let poolStatus = CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil,pool,limits,&destination)
        guard poolStatus == kCVReturnSuccess, let destination else {
            throw NativeExecutionFailure.rejected(component: "Core Video", operation: "CVPixelBufferPoolCreatePixelBufferWithAuxAttributes",
                stage: "Core Image frame processing", result: "returned CVReturn \(poolStatus)",
                requested: ["outputWidth": String(settings.outputWidth), "pixelFormat": "32BGRA"])
        }
        let source = CIImage(cvPixelBuffer:input,options:[.colorSpace:space])
        let result = try LivePreviewCoordinator.applyCoreImageAdjustments(source,settings:settings)
        let target = CIRenderDestination(pixelBuffer:destination)
        target.colorSpace = space
        let task: CIRenderTask
        do { task = try context.startTask(toRender:result,to:target) }
        catch { throw NativeExecutionFailure.failed(component: "Core Image", operation: "CIContext.startTask(toRender:to:)", stage: "Core Image frame processing", error: error) }
        do { _ = try task.waitUntilCompleted() }
        catch { throw NativeExecutionFailure.failed(component: "Core Image", operation: "CIRenderTask.waitUntilCompleted()", stage: "Core Image frame processing", error: error,
            requested: ["outputWidth": String(settings.outputWidth), "effects": String(settings.effects.count)]) }
        try Task.checkCancellation()
        return destination
    }
}
