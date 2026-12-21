#if DEBUG
import AVFoundation
import VideoToolbox

/// Full-range AVC requires a range-aware encoder. Mux its original compressed
/// samples, preserving its own bitstream and format description without retagging.
enum FullRangeTrial {
    /// Only explicit, whole-file, no-effects video copy can select this path.
    /// Forward encoded samples directly. Never substitute this for a rate request.
    static func copy(_ asset: AVAsset, track: AVAssetTrack, job: RenderJob,
                     progress: @escaping NativeInspection.Progress) async throws {
        let reader = try AVAssetReader(asset: asset)
        let frames = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        frames.alwaysCopiesSampleData = false
        guard reader.canAdd(frames), let format = try await track.load(.formatDescriptions).first else {
            throw StudioError.message("Compressed source unavailable.")
        }
        reader.add(frames)
        let writer = try AVAssetWriter(outputURL: job.stagedURL, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: format)
        input.mediaTimeScale = try await track.load(.naturalTimeScale)
        input.transform = try await track.load(.preferredTransform)
        guard writer.canAdd(input) else { throw StudioError.message("Compressed copy unavailable.") }
        writer.add(input)
        defer {
            if reader.status == .reading { reader.cancelReading() }
            if writer.status == .writing { writer.cancelWriting() }
        }
        guard reader.startReading(), writer.startWriting() else { throw StudioError.message("Cannot start compressed copy.") }
        writer.startSession(atSourceTime: .zero)
        var count: Int64 = 0
        let expected = job.descriptor?.video?.timing.count
        while let sample = autoreleasepool(invoking: { frames.copyNextSampleBuffer() }) {
            try Task.checkCancellation()
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing else { throw writer.error ?? StudioError.message("Mux failed.") }
                try await Task.sleep(for: .milliseconds(2))
            }
            guard input.append(sample) else { throw writer.error ?? StudioError.message("Copy failed.") }
            count += Int64(CMSampleBufferGetNumSamples(sample))
            if count == 1 || count % 64 == 0 { await progress(Double(count) / Double(expected ?? 1)) }
        }
        guard reader.status == .completed, count == expected else { throw StudioError.message("Incomplete compressed copy.") }
        writer.endSession(atSourceTime: CMTime(value: job.recipe.renderTicks(test: job.test), timescale: 1_000_000))
        input.markAsFinished()
        try Task.checkCancellation()
        await writer.finishWriting()
        try Task.checkCancellation()
        guard writer.status == .completed else { throw writer.error ?? StudioError.message("Copy incomplete.") }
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
        guard status == noErr, let session = created else { throw StudioError.message("No full-range AVC encoder.") }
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
        guard VTSessionSetProperties(session, propertyDictionary: properties as CFDictionary) == noErr,
              VTCompressionSessionPrepareToEncodeFrames(session) == noErr, reader.startReading() else {
            throw StudioError.message("Unavailable full-range compression settings.")
        }
        var input: AVAssetWriterInput?
        var count: Int64 = 0
        let interval = CMTime(value: rate.denominator, timescale: Int32(rate.numerator))
        while let frame = autoreleasepool(invoking: { frames.copyNextSampleBuffer() }) {
            try Task.checkCancellation()
            let pts = CMSampleBufferGetOutputPresentationTimeStamp(frame)
            guard let image = CMSampleBufferGetImageBuffer(frame),
                  CVPixelBufferGetPixelFormatType(image) == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                  VTCompressionSessionEncodeFrame(session, imageBuffer: image, presentationTimeStamp: pts,
                    duration: interval, frameProperties: nil, sourceFrameRefcon: nil, infoFlagsOut: nil) == noErr,
                  VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: pts) == noErr else {
                throw StudioError.message("Cannot encode full-range picture.")
            }
            let compressed = try slot.take()
            if input == nil {
                guard let format = CMSampleBufferGetFormatDescription(compressed) else { throw StudioError.message("Missing AVC format.") }
                let track = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: format)
                track.mediaTimeScale = pts.timescale
                guard writer.canAdd(track) else { throw StudioError.message("Cannot mux AVC.") }
                writer.add(track)
                guard writer.startWriting() else { throw writer.error ?? StudioError.message("Writer failed.") }
                writer.startSession(atSourceTime: .zero)
                input = track
            }
            guard let input else { throw StudioError.message("No writer input.") }
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing else { throw writer.error ?? StudioError.message("Mux stopped.") }
                try await Task.sleep(for: .milliseconds(2))
            }
            guard input.append(compressed) else { throw writer.error ?? StudioError.message("Mux failed.") }
            count += 1
            if count == 1 || count % 64 == 0 { await progress(Double(count) / Double(expected ?? 1)) }
        }
        guard reader.status == .completed, count == expected, let input else {
            throw StudioError.message("Full-range source coverage failed.")
        }
        writer.endSession(atSourceTime: CMTime(value: duration, timescale: 1_000_000))
        input.markAsFinished()
        try Task.checkCancellation()
        await writer.finishWriting()
        try Task.checkCancellation()
        guard writer.status == .completed else { throw writer.error ?? StudioError.message("Writer incomplete.") }
        await progress(1)
    }
}
#endif
