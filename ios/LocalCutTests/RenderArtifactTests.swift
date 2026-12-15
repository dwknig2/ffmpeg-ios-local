import XCTest
@testable import LocalCut

@MainActor
final class RenderArtifactTests: XCTestCase {
    private func fixture(engine: String = "FFmpeg", custom: Bool = false, arguments: String = "") throws -> (RenderJob, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = folder.appendingPathComponent("original.mp4")
        try Data([1, 2, 3]).write(to: source)
        let project = EditingProject()
        project.reset(for: 1)
        project.exportEngine = engine
        project.codec = "H.264"
        project.ffmpeg.useCustom = custom
        project.ffmpeg.custom = arguments
        return (try RenderJob(selection: MediaSelection(mediaID: UUID(), generation: UUID()), source: source,
            proxyDuration: nil, recipe: RenderJob.Recipe(project: project), test: false, folder: folder), folder)
    }

    private func descriptor(_ job: RenderJob, duration: String = "1", codec: String = "h264", width: Int = 64,
                            video: Bool = true, metadata: Bool = true) throws -> SourceDescriptor {
        let json = """
        {"format":{"format_name":"mov,mp4","duration":"\(duration)"},"streams":[
        {"index":0,"codec_type":"\(video ? "video" : "audio")","codec_name":"\(codec)","width":\(width),"height":96\(metadata ? ",\"pix_fmt\":\"yuv420p\",\"avg_frame_rate\":\"24/1\"" : "")}]}
        """
        return try SourceDescriptor(data: Data(json.utf8), selection: job.selection, revision: job.revision)
    }

    func testCustomArgumentsCannotEscapeOwnedOutput() throws {
        for arguments in [["-y"], ["/tmp/source.mp4"], ["-passlogfile", "/tmp/log"],
                          ["-filter_script:v", "/tmp/script"], ["-vf", "metadata=mode=print:file=out"],
                          ["-f", "segment"], ["-i", "input"], ["-vf", "movie=source.mp4"],
                          ["-vf", "deshake=filename=/tmp/source.mp4"]] {
            XCTAssertThrowsError(try FFmpegOptions.validateCustomOutput(arguments))
        }
        XCTAssertNoThrow(try FFmpegOptions.validateCustomOutput(["-map", "0:v:0", "-vf", "scale=32:48,setsar=1", "-c:v", "libx264", "-an"]))
    }

    func testBothBackendPoliciesAcceptExpectedStreams() throws {
        for engine in ["Apple", "FFmpeg"] {
            let (job, folder) = try fixture(engine: engine)
            defer { try? FileManager.default.removeItem(at: folder) }
            let source = try descriptor(job)
            XCTAssertTrue(ArtifactValidator.evaluate(job: job, source: source, output: source).accepted)
        }
    }

    func testMissingVideoWrongCodecDimensionsAndDurationFail() throws {
        let (job, folder) = try fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = try descriptor(job)
        for output in [try descriptor(job, duration: "0"), try descriptor(job, duration: "nan"),
                       try descriptor(job, duration: "5"), try descriptor(job, codec: "hevc"),
                       try descriptor(job, width: 32), try descriptor(job, video: false)] {
            XCTAssertFalse(ArtifactValidator.evaluate(job: job, source: source, output: output).accepted)
        }
    }

    func testUnknownMetadataIsNotVerified() throws {
        let (job, folder) = try fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = try descriptor(job, metadata: false)
        let report = ArtifactValidator.evaluate(job: job, source: source, output: source)
        XCTAssertTrue(report.accepted)
        XCTAssertEqual(report.criteria.first { $0.name == "color" }?.outcome, .indeterminate)
        XCTAssertEqual(report.criteria.first { $0.name == "bit depth" }?.outcome, .indeterminate)
        XCTAssertEqual(report.criteria.first { $0.name == "profile" }?.outcome, .notApplicable)
    }

    func testCustomDoesNotInheritRecipeCodecDimensionsOrTrim() throws {
        let (job, folder) = try fixture(custom: true, arguments: "-c:a aac -an")
        defer { try? FileManager.default.removeItem(at: folder) }
        let report = ArtifactValidator.evaluate(job: job, source: try descriptor(job),
            output: try descriptor(job, duration: "4", codec: "hevc", width: 32))
        XCTAssertTrue(report.accepted)
        XCTAssertEqual(report.criteria.first { $0.name == "trim" }?.outcome, .notApplicable)
        XCTAssertFalse(ArtifactValidator.evaluate(job: job, source: try descriptor(job), output: try descriptor(job, video: false)).accepted)
    }

    func testExplicitCustomCodecAndUnknownRequestedProfileFailClosed() throws {
        let (job, folder) = try fixture(custom: true, arguments: "-c:v libx265 -profile:v main")
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = try descriptor(job)
        let report = ArtifactValidator.evaluate(job: job, source: source, output: source)
        XCTAssertFalse(report.accepted)
        XCTAssertEqual(report.criteria.first { $0.name == "codec" }?.outcome, .failed)
        XCTAssertEqual(report.criteria.first { $0.name == "profile" }?.outcome, .indeterminate)
    }

    func testMissingRequiredAudioAndMismatchedTimingFail() throws {
        let (job, folder) = try fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        let json = """
        {"format":{"format_name":"mp4","duration":"1"},"streams":[
        {"index":0,"codec_type":"video","codec_name":"h264","width":64,"height":96,"time_base":"1/1000","start_pts":0,"duration_ts":1000},
        {"index":1,"codec_type":"audio","time_base":"1/1000","start_pts":500,"duration_ts":1000}]}
        """
        let av = try SourceDescriptor(data: Data(json.utf8), selection: job.selection, revision: job.revision)
        let missing = ArtifactValidator.evaluate(job: job, source: av, output: try descriptor(job))
        XCTAssertEqual(missing.criteria.first { $0.name == "audio" }?.outcome, .failed)
        let mismatch = ArtifactValidator.evaluate(job: job, source: av, output: av)
        XCTAssertEqual(mismatch.criteria.first { $0.name == "A/V bounds" }?.outcome, .failed)
    }

    func testRequestedAudioCodecMustMatch() throws {
        let (job, folder) = try fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        let json = """
        {"format":{"format_name":"mp4","duration":"1"},"streams":[
        {"index":0,"codec_type":"video","codec_name":"h264","width":64,"height":96},
        {"index":1,"codec_type":"audio","codec_name":"aac"}]}
        """
        let source = try SourceDescriptor(data: Data(json.utf8), selection: job.selection, revision: job.revision)
        let output = try SourceDescriptor(data: Data(json.replacingOccurrences(of: "aac", with: "mp3").utf8), selection: job.selection, revision: job.revision)
        let report = ArtifactValidator.evaluate(job: job, source: source, output: output)
        XCTAssertFalse(report.accepted)
        XCTAssertEqual(report.criteria.first { $0.name == "audio codec" }?.outcome, .failed)
    }

    func testStreamingHashRejectsMissingEmptyDirectoryAndSymlink() throws {
        let (job, folder) = try fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        XCTAssertThrowsError(try ArtifactStorage.digest(job.stagedURL))
        try ArtifactStorage.prepare(job)
        try Data().write(to: job.stagedURL)
        XCTAssertThrowsError(try ArtifactStorage.digest(job.stagedURL))
        try FileManager.default.removeItem(at: job.stagedURL)
        try FileManager.default.createSymbolicLink(at: job.stagedURL, withDestinationURL: job.source)
        XCTAssertThrowsError(try ArtifactStorage.digest(job.stagedURL))
        XCTAssertThrowsError(try ArtifactStorage.digest(folder))
        let (size, hash) = try ArtifactStorage.digest(job.source)
        XCTAssertEqual(size, 3)
        XCTAssertEqual(hash, "039058c6f2c0cb492c533b0a4d14ef77cc0f78abccced5287d84a1a2011cfb81")
    }

    func testRecoveryOnlyRemovesMarkedStagingDirectories() throws {
        let (job, folder) = try fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        try ArtifactStorage.prepare(job)
        try Data([4]).write(to: job.stagedURL)
        let unrelated = folder.appendingPathComponent(".lcut-staging-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: unrelated, withIntermediateDirectories: true)
        ArtifactStorage.recover(in: folder)
        XCTAssertFalse(FileManager.default.fileExists(atPath: job.stagingDirectory.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: unrelated.path))
        XCTAssertEqual(try Data(contentsOf: job.source), Data([1, 2, 3]))
    }

    func testExclusiveAtomicPublicationAndRetryPreservePriorArtifact() throws {
        let (job, folder) = try fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        try ArtifactStorage.prepare(job)
        try Data([1, 2, 3]).write(to: job.stagedURL)
        let output = try SourceDescriptor(data: Data("{\"streams\":[{\"index\":0,\"codec_type\":\"video\"}]}".utf8),
            selection: job.selection, revision: RenderJob.Revision(source: job.stagedURL))
        var report = ArtifactValidationReport()
        report.record("fixture", .passed, required: true, "Test-only validation")
        let artifact = RenderArtifact(job: job, source: try descriptor(job), output: output, report: report,
            bytes: 3, sha256: try ArtifactStorage.digest(job.stagedURL).1, applicationVersion: "test", processingEngineVersion: "test")
        try ArtifactStorage.seal(artifact)
        let finalFolder = job.destination.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: finalFolder, withIntermediateDirectories: true)
        XCTAssertThrowsError(try ArtifactStorage.publish(artifact))
        XCTAssertTrue(FileManager.default.fileExists(atPath: job.stagedURL.path))
        try FileManager.default.removeItem(at: finalFolder)
        try ArtifactStorage.publish(artifact)
        XCTAssertTrue(FileManager.default.fileExists(atPath: job.destination.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: finalFolder.appendingPathComponent("provenance.json").path))
        XCTAssertThrowsError(try ArtifactStorage.publish(artifact))
        ArtifactStorage.cleanup(job)
        ArtifactStorage.recover(in: folder)
        XCTAssertEqual(try Data(contentsOf: job.destination), Data([1, 2, 3]))
    }
}
