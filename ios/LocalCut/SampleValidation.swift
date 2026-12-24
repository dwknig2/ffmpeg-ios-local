import AVFoundation

enum ValidationDepth:String, Codable, Sendable, CaseIterable {
    case quick, standard, exhaustive
}

enum SampleValidation {
    static func hash(_ url:URL) async throws -> String {
        try ArtifactStorage.digest(url).1
    }

    /// A native preservation check needs original presentation positions in
    /// display order. Limit the reader to the selected range, including GOP preroll.
    static func timeline(_ job:RenderJob,source:SourceDescriptor) async throws {
        let asset = AVURLAsset(url:job.source)
        guard let track = try await asset.loadTracks(withMediaType:.video).first,
              let base = source.video?.timeBase.value, base.numerator == 1,
              let scale = Int32(exactly:base.denominator), let start = job.recipe.trimStart else {
            throw StudioError.message("Original track clock unavailable for comparison.")
        }
        let reader = try AVAssetReader(asset:asset)
        let output = AVAssetReaderTrackOutput(track:track,outputSettings:[
            kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw StudioError.message("Original timing reader unavailable.") }
        reader.add(output)
        reader.timeRange = CMTimeRange(start:CMTime(value:start.ticks,timescale:1_000_000),
            duration:CMTime(value:job.recipe.renderTicks(test:job.test),timescale:1_000_000))
        let cursor = try TimelinePass.Cursor(TimelinePass(job:job,descriptor:source,output:false))
        defer { reader.cancelReading(); try? cursor.handle.close() }
        guard reader.startReading() else { throw reader.error ?? StudioError.message("Cannot read source segment.") }
        while let buffer = autoreleasepool(invoking:{output.copyNextSampleBuffer()}) {
            try Task.checkCancellation()
            guard let pts = NativeInspection.ticks(CMSampleBufferGetOutputPresentationTimeStamp(buffer),scale:scale) else {
                throw StudioError.message("Unrepresentable original PTS.")
            }
            try cursor.consume(pts)
        }
        guard reader.status == .completed, cursor.count > 0 else { throw StudioError.message("Incomplete original timeline.") }
        try cursor.finish()
        try job.verifySource()
    }

    static func pictures(_ url:URL,seconds:Double) async throws -> [Double] {
        let generator = AVAssetImageGenerator(asset:AVURLAsset(url:url))
        generator.requestedTimeToleranceBefore = CMTime(seconds:0.25,preferredTimescale:600)
        generator.requestedTimeToleranceAfter = generator.requestedTimeToleranceBefore
        generator.maximumSize = CGSize(width:480,height:480)
        defer { generator.cancelAllCGImageGeneration() }
        var observed = [Double]()
        for position in [0.0,0.5,0.95] {
            try Task.checkCancellation()
            let target = CMTime(seconds:position*seconds,preferredTimescale:60000)
            let (frame,actual) = try await generator.image(at:target)
            guard frame.width > 0, frame.height > 0, actual.isNumeric, abs(actual.seconds-target.seconds) <= 0.251 else {
                throw StudioError.message("Cannot decode sample near \(target.seconds) seconds.")
            }
            observed.append(actual.seconds)
        }
        return observed
    }

    @MainActor static func check(_ job:RenderJob,source:SourceDescriptor,policy:RenderPolicy) async throws -> RenderArtifact {
        let trace = RenderTrace.current
        try trace?.begin(.outputFrames)
        let begin = ProcessInfo.processInfo.systemUptime
        let descriptor = try await NativeInspection.read(job.stagedURL,selection:job.selection,sampleOnly:true)
        var report = ArtifactValidator.evaluate(job:job,source:source,output:descriptor)
        report.requested = .quick
        report.performed = .quick
        report.record("writer completion",job.encoderDigest == nil ? .failed : .passed,required:true,"Completed encoder and pre-validation digest")
        try policy.validateColor(descriptor.video,report:&report)
        report.seconds["streamChecks"] = ProcessInfo.processInfo.systemUptime-begin
        guard report.accepted,let seconds = descriptor.duration.value else { throw ArtifactValidationError(observed:descriptor,report:report) }
        let start = ProcessInfo.processInfo.systemUptime
        let samples = try await pictures(job.stagedURL,seconds:seconds)
        report.seconds["representativeDecode"] = ProcessInfo.processInfo.systemUptime-start
        report.record("sample PTS",.passed,required:true,String(describing:samples))
        report.notes = ["Quick samples omit complete A/V decode, NAL enumeration, frame cadence and decoded audio offsets. Use exhaustive audit for coverage."]
        report.record("complete A/V decode",.indeterminate,report.notes[0])
        return try await ArtifactValidator.finish(job,source:source,output:descriptor,report:report,
            provider:"Quick · AVFoundation metadata + AVAssetImageGenerator")
    }

    static func stage(_ old:RenderArtifact) async throws -> RenderJob {
        var job = old.job
        job.recheckRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        job.validation = .exhaustive
        try job.verifySource()
        let fm = FileManager.default
        do {
            try ArtifactStorage.prepare(job)
            try fm.linkItem(at:job.destination,to:job.stagedURL)
            guard try ArtifactStorage.digest(job.stagedURL).1 == old.sha256 else {
                throw StudioError.message("Published file differs from its recorded digest.")
            }
            if job.motionSummary != nil {
                try fm.linkItem(at:job.destination.deletingLastPathComponent().appendingPathComponent("frames.csv"),
                    to:job.stagingDirectory.appendingPathComponent("frames.csv"))
            }
            return job
        } catch {
            if let folder = job.recheckRoot { try? fm.removeItem(at:folder) }
            throw error
        }
    }
}
