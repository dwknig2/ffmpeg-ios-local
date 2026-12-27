import AVFoundation
import VideoToolbox

/// Full-range AVC requires a range-aware encoder. Mux its original compressed
/// samples, preserving its own bitstream and format description without retagging.
enum FullRangeTrial {
    /// Only explicit, whole-file, no-effects video copy can select this path.
    /// Forward encoded samples directly. Never substitute this for a rate request.
    static func copy(_ asset: AVAsset, track: AVAssetTrack, job: RenderJob,
                     progress: @escaping NativeInspection.Progress) async throws {
        let reader: AVAssetReader
        do { reader = try AVAssetReader(asset: asset) }
        catch { throw NativeExecutionFailure.failed(component: "AVAssetReader", operation: "init(asset:)", stage: "compressed sample copy setup", error: error) }
        let frames = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        frames.alwaysCopiesSampleData = false
        guard reader.canAdd(frames) else {
            throw NativeExecutionFailure.rejected(component: "AVAssetReader", operation: "canAdd(compressed video output)",
                stage: "compressed sample copy", result: "returned false; AVAssetReader.canAdd does not provide NSError",
                requested: ["output": "compressed samples", "codec": job.descriptor?.video?.codec.value ?? "unknown"])
        }
        let formats: [CMFormatDescription]
        do { formats = try await track.load(.formatDescriptions) }
        catch { throw NativeExecutionFailure.failed(component: "AVAssetTrack", operation: "load(formatDescriptions)", stage: "compressed sample copy setup", error: error) }
        guard let format = formats.first else {
            throw StudioError.message("Application adapter precondition: compressed copy needs a source format description.")
        }
        reader.add(frames)
        let writer: AVAssetWriter
        do { writer = try AVAssetWriter(outputURL: job.stagedURL, fileType: .mp4) }
        catch { throw NativeExecutionFailure.failed(component: "AVAssetWriter", operation: "init(outputURL:fileType:)", stage: "compressed sample copy setup", error: error,
            requested: ["container": "MP4", "codec": job.recipe.codec], destination: ["container": "MP4", "codec": job.recipe.codec]) }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: format)
        do { input.mediaTimeScale = try await track.load(.naturalTimeScale) }
        catch { throw NativeExecutionFailure.failed(component: "AVAssetTrack", operation: "load(naturalTimeScale)", stage: "compressed sample copy setup", error: error) }
        do { input.transform = try await track.load(.preferredTransform) }
        catch { throw NativeExecutionFailure.failed(component: "AVAssetTrack", operation: "load(preferredTransform)", stage: "compressed sample copy setup", error: error) }
        guard writer.canAdd(input) else {
            throw NativeExecutionFailure.rejected(component: "AVAssetWriter", operation: "canAdd(compressed input)",
                stage: "compressed sample copy", result: "returned false; AVAssetWriter.canAdd does not provide NSError",
                requested: ["format": String(describing: format), "container": "MP4"])
        }
        writer.add(input)
        defer {
            if reader.status == .reading { reader.cancelReading() }
            if writer.status == .writing { writer.cancelWriting() }
        }
        guard reader.startReading() else {
            if let error = reader.error { throw NativeExecutionFailure.failed(component: "AVAssetReader", operation: "startReading()", stage: "compressed sample copy", error: error) }
            throw NativeExecutionFailure.rejected(component: "AVAssetReader", operation: "startReading()", stage: "compressed sample copy", result: "returned false; reader.error is nil")
        }
        guard writer.startWriting() else {
            if let error = writer.error { throw NativeExecutionFailure.failed(component: "AVAssetWriter", operation: "startWriting()", stage: "compressed sample copy", error: error, destination: ["container": "MP4"]) }
            throw NativeExecutionFailure.rejected(component: "AVAssetWriter", operation: "startWriting()", stage: "compressed sample copy", result: "returned false; writer.error is nil", destination: ["container": "MP4"])
        }
        writer.startSession(atSourceTime: .zero)
        var count: Int64 = 0
        let expected = job.descriptor?.video?.timing.count
        while let sample = autoreleasepool(invoking: { frames.copyNextSampleBuffer() }) {
            try Task.checkCancellation()
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing else { throw writer.error ?? StudioError.message("Mux failed.") }
                try await Task.sleep(for: .milliseconds(2))
            }
            guard input.append(sample) else {
                if let error = writer.error { throw NativeExecutionFailure.failed(component: "AVAssetWriter", operation: "append(compressed sample)", stage: "compressed sample copy", error: error) }
                throw NativeExecutionFailure.rejected(component: "AVAssetWriter", operation: "append(compressed sample)", stage: "compressed sample copy", result: "returned false; writer.error is nil")
            }
            count += Int64(CMSampleBufferGetNumSamples(sample))
            if count == 1 || count % 64 == 0 { await progress(Double(count) / Double(expected ?? 1)) }
        }
        guard reader.status == .completed, count == expected else {
            if let error = reader.error { throw NativeExecutionFailure.failed(component: "AVAssetReader", operation: "compressed sample enumeration", stage: "compressed sample copy", error: error) }
            throw StudioError.message("Application adapter completeness check failed: enumerated \(count) compressed samples, expected \(expected.map { String($0) } ?? "unknown").")
        }
        writer.endSession(atSourceTime: CMTime(value: job.recipe.renderTicks(test: job.test), timescale: 1_000_000))
        input.markAsFinished()
        try Task.checkCancellation()
        await writer.finishWriting()
        try Task.checkCancellation()
        guard writer.status == .completed else {
            if let error = writer.error { throw NativeExecutionFailure.failed(component: "AVAssetWriter", operation: "finishWriting()", stage: "compressed sample copy", error: error) }
            throw NativeExecutionFailure.rejected(component: "AVAssetWriter", operation: "finishWriting()", stage: "compressed sample copy", result: "ended with status \(writer.status.rawValue); writer.error is nil")
        }
    }

    private final class Slot {
        private let lock = NSLock()
        private var frame: CMSampleBuffer?
        private var failed = false

        func receive(_ sample: CMSampleBuffer?) {
            lock.lock()
            defer { lock.unlock() }
            if frame != nil || sample == nil { failed = true }
            frame = sample
        }
        func take() throws -> CMSampleBuffer {
            lock.lock()
            defer { lock.unlock() }
            guard !failed, let sample = frame else { throw StudioError.message("Missing or duplicated compressed frame.") }
            frame = nil
            return sample
        }
    }

    static func write(_ reader: AVAssetReader, _ frames: AVAssetReaderTrackOutput, _ writer: AVAssetWriter,
                      width: Int, height: Int, bitrate: Int, rate: MediaRatio, duration: Int64,
                      expected: Int64?, progress: @escaping NativeInspection.Progress) async throws {
        let slot = Slot()
        let pointer = Unmanaged.passRetained(slot).toOpaque()
        defer { Unmanaged<Slot>.fromOpaque(pointer).release() }
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height]
        var created: VTCompressionSession?
        let status = VTCompressionSessionCreate(allocator: nil, width: Int32(width), height: Int32(height),
            codecType: kCMVideoCodecType_H264, encoderSpecification: nil, imageBufferAttributes: attributes as CFDictionary,
            compressedDataAllocator: nil, outputCallback: { opaque, _, status, flags, frame in
                guard let opaque else { return }
                let target = Unmanaged<Slot>.fromOpaque(opaque).takeUnretainedValue()
                target.receive(status == noErr && !flags.contains(.frameDropped) ? frame : nil)
            }, refcon: pointer, compressionSessionOut: &created)
        guard status == noErr, let session = created else {
            throw NativeExecutionFailure.rejected(component: "VideoToolbox", operation: "VTCompressionSessionCreate",
                stage: "encoder creation", result: "returned OSStatus \(status) and session \(created == nil ? "nil" : "non-nil")",
                requested: ["codec": "H.264", "width": String(width), "height": String(height), "pixelFormat": "420f"])
        }
        defer {
            VTCompressionSessionInvalidate(session)
            if reader.status == .reading { reader.cancelReading() }
            if writer.status == .writing { writer.cancelWriting() }
        }
        let properties: [String: Any] = [
            kVTCompressionPropertyKey_ProfileLevel as String: kVTProfileLevel_H264_High_AutoLevel,
            kVTCompressionPropertyKey_AverageBitRate as String: bitrate,
            kVTCompressionPropertyKey_AllowFrameReordering as String: false,
            kVTCompressionPropertyKey_ColorPrimaries as String: kCVImageBufferColorPrimaries_ITU_R_709_2,
            kVTCompressionPropertyKey_TransferFunction as String: kCVImageBufferTransferFunction_ITU_R_709_2,
            kVTCompressionPropertyKey_YCbCrMatrix as String: kCVImageBufferYCbCrMatrix_ITU_R_709_2]
        let propertyStatus = VTSessionSetProperties(session, propertyDictionary: properties as CFDictionary)
        guard propertyStatus == noErr else {
            throw NativeExecutionFailure.rejected(component: "VideoToolbox", operation: "VTSessionSetProperties",
                stage: "encoder configuration", result: "returned OSStatus \(propertyStatus)",
                requested: ["codec": "H.264", "profile": "High", "bitrate": String(bitrate), "pixelFormat": "420f"])
        }
        let prepareStatus = VTCompressionSessionPrepareToEncodeFrames(session)
        guard prepareStatus == noErr else {
            throw NativeExecutionFailure.rejected(component: "VideoToolbox", operation: "VTCompressionSessionPrepareToEncodeFrames",
                stage: "encoder configuration", result: "returned OSStatus \(prepareStatus)",
                requested: ["codec": "H.264", "profile": "High", "bitrate": String(bitrate), "pixelFormat": "420f"])
        }
        guard reader.startReading() else {
            if let error = reader.error { throw NativeExecutionFailure.failed(component: "AVAssetReader", operation: "startReading()", stage: "source decoding", error: error) }
            throw NativeExecutionFailure.rejected(component: "AVAssetReader", operation: "startReading()", stage: "source decoding", result: "returned false; reader.error is nil")
        }
        var input: AVAssetWriterInput?
        var count: Int64 = 0
        let interval = CMTime(value: rate.denominator, timescale: Int32(rate.numerator))
        while let frame = autoreleasepool(invoking: { frames.copyNextSampleBuffer() }) {
            try Task.checkCancellation()
            let pts = CMSampleBufferGetOutputPresentationTimeStamp(frame)
            guard let image = CMSampleBufferGetImageBuffer(frame) else { throw StudioError.message("Application adapter precondition: AVAssetReader returned a compressed sample without a decoded image buffer.") }
            guard CVPixelBufferGetPixelFormatType(image) == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange else {
                throw NativeExecutionFailure.rejected(component: "AVAssetReader", operation: "decoded pixel-format inspection", stage: "source decoding",
                    result: "returned \(NativeInspection.fourCC(CVPixelBufferGetPixelFormatType(image))); requested 420f",
                    requested: ["pixelFormat": "420f"], resolved: ["pixelFormat": NativeInspection.fourCC(CVPixelBufferGetPixelFormatType(image))])
            }
            let encodeStatus = VTCompressionSessionEncodeFrame(session, imageBuffer: image, presentationTimeStamp: pts,
                duration: interval, frameProperties: nil, sourceFrameRefcon: nil, infoFlagsOut: nil)
            guard encodeStatus == noErr else {
                throw NativeExecutionFailure.rejected(component: "VideoToolbox", operation: "VTCompressionSessionEncodeFrame",
                    stage: "encoding", result: "returned OSStatus \(encodeStatus)", requested: ["codec": "H.264", "pixelFormat": "420f", "presentationTime": pts.seconds.description])
            }
            let completeStatus = VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: pts)
            guard completeStatus == noErr else {
                throw NativeExecutionFailure.rejected(component: "VideoToolbox", operation: "VTCompressionSessionCompleteFrames",
                    stage: "encoding", result: "returned OSStatus \(completeStatus)", requested: ["presentationTime": pts.seconds.description])
            }
            let compressed = try slot.take()
            if input == nil {
                guard let format = CMSampleBufferGetFormatDescription(compressed) else { throw StudioError.message("Missing AVC format.") }
                let track = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: format)
                track.mediaTimeScale = pts.timescale
                guard writer.canAdd(track) else {
                    throw NativeExecutionFailure.rejected(component: "AVAssetWriter", operation: "canAdd(compressed AVC input)",
                        stage: "mux configuration", result: "returned false; AVAssetWriter.canAdd does not provide NSError",
                        requested: ["codec": "H.264", "container": "MP4", "profile": String(describing: CMSampleBufferGetFormatDescription(compressed) as Any)])
                }
                writer.add(track)
                guard writer.startWriting() else {
                    if let error = writer.error { throw NativeExecutionFailure.failed(component: "AVAssetWriter", operation: "startWriting()", stage: "mux configuration", error: error) }
                    throw NativeExecutionFailure.rejected(component: "AVAssetWriter", operation: "startWriting()", stage: "mux configuration", result: "returned false; writer.error is nil")
                }
                writer.startSession(atSourceTime: .zero)
                input = track
            }
            guard let input else { throw StudioError.message("No writer input.") }
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing else { throw writer.error ?? StudioError.message("Mux stopped.") }
                try await Task.sleep(for: .milliseconds(2))
            }
            guard input.append(compressed) else {
                if let error = writer.error { throw NativeExecutionFailure.failed(component: "AVAssetWriter", operation: "append(compressed AVC sample)", stage: "mux", error: error) }
                throw NativeExecutionFailure.rejected(component: "AVAssetWriter", operation: "append(compressed AVC sample)", stage: "mux", result: "returned false; writer.error is nil")
            }
            count += 1
            if count == 1 || count % 64 == 0 { await progress(Double(count) / Double(expected ?? 1)) }
        }
        guard reader.status == .completed, count == expected, let input else {
            if let error = reader.error { throw NativeExecutionFailure.failed(component: "AVAssetReader", operation: "compressed sample enumeration", stage: "source decoding", error: error) }
            throw StudioError.message("Application adapter completeness check failed: encoded \(count) pictures, expected \(expected.map { String($0) } ?? "unknown").")
        }
        writer.endSession(atSourceTime: CMTime(value: duration, timescale: 1_000_000))
        input.markAsFinished()
        try Task.checkCancellation()
        await writer.finishWriting()
        try Task.checkCancellation()
        guard writer.status == .completed else {
            if let error = writer.error { throw NativeExecutionFailure.failed(component: "AVAssetWriter", operation: "finishWriting()", stage: "mux", error: error) }
            throw NativeExecutionFailure.rejected(component: "AVAssetWriter", operation: "finishWriting()", stage: "mux", result: "ended with status \(writer.status.rawValue); writer.error is nil")
        }
        await progress(1)
    }
}
