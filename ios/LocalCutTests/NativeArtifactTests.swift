import XCTest
@testable import LocalCut

@MainActor
final class NativeArtifactTests: XCTestCase {
    private func fixture(_ name: String) throws -> URL {
        try XCTUnwrap(Bundle(for: Self.self).url(forResource: name + "22", withExtension: "mp4"))
    }

    func testAppleSelectionToPublicationAndCancelledValidationRetry() async throws {
        #if DEBUG
        NativeFFmpegRunner.didStart = { XCTFail("Legacy command \($0)") }
        FFmpegService.didReadVersion = { XCTFail("Legacy version lookup") }
        defer { NativeFFmpegRunner.didStart = nil; FFmpegService.didReadVersion = nil }
        #else
        XCTFail("This gate must run with worker instrumentation")
        #endif
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let playback = PlaybackController()
        let library = MediaLibraryStore(playback: playback, storage: root)
        let project = EditingProject()
        let editor = EditorCapabilities(library: library, project: project)
        await library.importFile(try fixture("fractional"), onCommit: { _ in
            project.reset(for: library.duration)
            project.exportEngine = "Apple"
            editor.refresh()
        })
        await editor.waitForChecks()
        let renderer = RenderCoordinator(library: library, project: project, playback: playback, capabilities: editor)
        let result = await renderer.export(test: false)
        let first = try XCTUnwrap(result, renderer.status)
        defer { try? FileManager.default.removeItem(at: first.deletingLastPathComponent()) }
        let artifact = try XCTUnwrap(renderer.completedArtifact)
        XCTAssertTrue(artifact.output.isNative)
        XCTAssertEqual(artifact.output.video?.decoded?.count, 30)
        XCTAssertNil(artifact.output.audio)
        XCTAssertEqual(artifact.source.video?.scanProfile?.video, library.sourceDescriptor?.video?.scanProfile?.video)
        XCTAssertEqual(artifact.sha256, try ArtifactStorage.digest(first).1)
        XCTAssertTrue(artifact.processingEngineVersion.contains("AVAssetReader"))
        XCTAssertFalse(artifact.processingEngineVersion.contains("FFmpeg"))
        XCTAssertTrue(artifact.report.criteria.contains { $0.name == "decoder concealment" && $0.outcome == .indeterminate })
        var cancelled: RenderJob?
        renderer.stageObserver = { [weak renderer] stage in
            if stage == .outputFrames { cancelled = renderer?.activeJob; renderer?.cancel() }
        }
        let second = await renderer.export(test: false)
        XCTAssertNil(second)
        XCTAssertEqual(renderer.lastOutcome, .cancelled)
        XCTAssertFalse(FileManager.default.fileExists(atPath: try XCTUnwrap(cancelled).stagingDirectory.path))
        XCTAssertEqual(artifact.sha256, try ArtifactStorage.digest(first).1)
        renderer.stageObserver = nil
        let retry = await renderer.export(test: false)
        let next = try XCTUnwrap(retry, renderer.status)
        defer { try? FileManager.default.removeItem(at: next.deletingLastPathComponent()) }
        XCTAssertNotEqual(first, next)
        XCTAssertEqual(renderer.lastOutcome, .published)
    }

    func testNativeCoverageRejectsGapsAndMissingClocks() throws {
        let rate = try XCTUnwrap(MediaRatio(30000, 1001))
        var timing = CadenceEvidence(scope: .decodedWholeStream)
        timing.consume(pts: 0, dts: nil)
        // Presentation grid supplies the position even if the video buffer
        // carries no individual duration. The track tail is checked separately.
        XCTAssertNoThrow(try NativeInspection.checkPosition(1001, duration: nil, scale: 30000,
            rate: rate, timing: timing, previousEnd: nil, video: true))
        XCTAssertThrowsError(try NativeInspection.checkPosition(nil, duration: 1001, scale: 30000,
            rate: rate, timing: timing, previousEnd: 1001, video: true))
        XCTAssertThrowsError(try NativeInspection.checkPosition(2002, duration: 1001, scale: 30000,
            rate: rate, timing: timing, previousEnd: nil, video: true))
        XCTAssertThrowsError(try NativeInspection.checkPosition(2048, duration: 1024, scale: 48000,
            rate: rate, timing: timing, previousEnd: 1024, video: false))
    }

    func testNativeValidationInterruptsReaderAndRejectsStaleRevision() async throws {
        #if DEBUG
        NativeFFmpegRunner.didStart = { XCTFail("Legacy command \($0)") }
        defer { NativeFFmpegRunner.didStart = nil }
        #endif
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let input = root.appendingPathComponent("test-copy.mp4")
        try FileManager.default.copyItem(at: fixture("fractional"), to: input)
        let selection = MediaSelection(mediaID: UUID(), generation: UUID())
        let project = EditingProject()
        project.reset(for: 1.001)
        project.exportEngine = "Apple"
        project.codec = "H.264"
        let job = try await RenderPolicy.prepare(RenderJob(selection: selection, source: input, proxyDuration: nil,
            recipe: .init(project: project), test: false, folder: root))
        try ArtifactStorage.prepare(job)
        defer { ArtifactStorage.cleanup(job) }
        try FileManager.default.copyItem(at: input, to: job.stagedURL)
        let frozen = try await job.recordingEncoderDigest()
        var completedPackets = false
        let task = Task {
            try await NativeInspection.read(job.stagedURL, selection: selection, validating: job.policy?.appleRate) { fraction in
                if completedPackets && fraction < 1 { withUnsafeCurrentTask { $0?.cancel() } }
                if fraction == 0.5 { completedPackets = true }
            }
        }
        do { _ = try await task.value; XCTFail("Reader returned after cancellation") }
        catch is CancellationError {}
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 100)], ofItemAtPath: input.path)
        do { _ = try await ArtifactValidator().validate(frozen); XCTFail("Stale source accepted") }
        catch { XCTAssertTrue(error.localizedDescription.contains("changed")) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: job.destination.path))
    }

    func testGroundTruthComparison() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let original = try fixture("fractional")
        let selection = MediaSelection(mediaID: UUID(), generation: UUID())
        let descriptor = try await NativeInspection.read(original, selection: selection)
        let project = EditingProject()
        project.reset(for: 1.001)
        project.exportEngine = "Apple"
        project.codec = "H.264"
        let originalBytes = try Data(contentsOf: original)
        // Fixed tiny test-only bytes. First IDR length starts at 737 after SEI.
        XCTAssertEqual(originalBytes[741], 0x65)
        var corrupt = originalBytes
        corrupt[741] |= 0x80
        var broken = originalBytes
        broken[737] = 0x7f
        var altered = originalBytes
        altered[100] ^= 1 // SEI text, no effect on reconstructed pixels
        var wrongColor = originalBytes
        let index = try XCTUnwrap(originalBytes.range(of: Data("nclx".utf8))).upperBound
        wrongColor[index + 3] = 16
        var missingTags = originalBytes
        for offset in [1,3,5] { missingTags[index + offset] = 2 }
        let rotated = try Data(contentsOf: fixture("rotated"))
        var wrongTransform = originalBytes
        func matrix(_ bytes: Data) throws -> Range<Int> {
            let start = try XCTUnwrap(bytes.range(of: Data("tkhd".utf8))).upperBound + 40
            return start..<(start+36)
        }
        wrongTransform.replaceSubrange(try matrix(originalBytes), with: rotated[try matrix(rotated)])
        let cases: [(String, Data)] = [
            ("valid", originalBytes), ("truncated", Data(originalBytes.dropLast(40))),
            ("forbidden-bit", corrupt), ("oversize-NAL", broken), ("post-write", altered),
            ("tags", wrongColor), ("rotation", wrongTransform),
            ("VFR", try Data(contentsOf: fixture("variable"))),
            ("missing-tags", missingTags),
            ("malformed", Data(repeating: 0, count: 512))
        ]
        for (name, bytes) in cases {
            let request = try RenderJob(selection: selection, source: original, proxyDuration: nil,
                recipe: .init(project: project), test: false, folder: root, descriptor: descriptor)
            let job = try await RenderPolicy.prepare(request)
            try ArtifactStorage.prepare(job)
            defer { ArtifactStorage.cleanup(job) }
            try (name == "post-write" ? originalBytes : bytes).write(to: job.stagedURL)
            let frozen = try await job.recordingEncoderDigest()
            if name == "post-write" { try bytes.write(to: job.stagedURL) }
            var accepted = false
            var reason = ""
            do { _ = try await NativeArtifactValidator().validate(frozen); accepted = true }
            catch { reason = error.localizedDescription }
            XCTAssertEqual(accepted, name == "valid", name + " " + reason)
            if name == "post-write" { XCTAssertTrue(reason.contains("encoder bytes"), reason) }
            // Only the test harness runs both validators. Build 22 had no writer digest.
            let legacy = (try? await ArtifactValidator().validateCompatibility(job)) != nil
            print("LCUT23 case=\(name) native=\(accepted) legacy=\(legacy) reason=\(reason)")
            XCTAssertFalse(FileManager.default.fileExists(atPath: job.destination.path))
        }
    }
}
