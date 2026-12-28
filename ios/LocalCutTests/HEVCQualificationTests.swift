#if DEBUG
import XCTest
@testable import LocalCut

@MainActor
final class HEVCQualificationTests: XCTestCase {
    private func movie(_ name: String = "main24") throws -> URL {
        try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "mp4"))
    }

    override func setUp() async throws {
        try await super.setUp()
        await MainActor.run {
            NativeFFmpegRunner.didStart = { XCTFail("Unexpected legacy worker \($0)") }
            FFmpegService.didReadVersion = { XCTFail("Unexpected legacy metadata query") }
        }
    }

    override func tearDown() async throws {
        await MainActor.run {
            NativeFFmpegRunner.didStart = nil
            FFmpegService.didReadVersion = nil
        }
        try await super.tearDown()
    }

    func testNativeValidatorRoutingDoesNotEncodeTheBuild28QualificationMatrix() async throws {
        let selection = MediaSelection(mediaID: UUID(), generation: UUID())
        let source = try await NativeInspection.read(movie(), selection: selection)
        XCTAssertTrue(NativeArtifactValidator.supports(source: source, engine: "Apple", codec: "HEVC"))
        XCTAssertFalse(NativeArtifactValidator.supports(source: source, engine: "FFmpeg", codec: "HEVC"))
        XCTAssertTrue(NativeArtifactValidator.supports(source: source, engine: "Apple", codec: "H.264"))
        for name in ["pq22", "hlg22", "main1027", "pq27", "hlg27"] {
            let hdr = try await NativeInspection.read(movie(name), selection: selection)
            XCTAssertTrue(NativeArtifactValidator.supports(source: hdr, engine: "Apple", codec: "HEVC"),
                "The native validator inspects actual output; maturity and color combination are reported separately.")
        }
    }

    func testHEVCDeviceScopeAndExperimentalComposition() async throws {
        let selection = MediaSelection(mediaID: UUID(), generation: UUID())
        let source = try await NativeInspection.read(movie(), selection: selection)
        let evidence = EditorEvidence(source: source, frames: source.decodedFrames,
            originalPlayable: true, appleCodecs: ["HEVC"])
        let project = EditingProject()
        project.reset(for: 1)
        project.exportEngine = "Apple"
        project.codec = "HEVC"
        XCTAssertNoThrow(try evidence.plan(.init(project: project)))
        project.ffmpeg.fps = 30
        XCTAssertNoThrow(try evidence.plan(.init(project: project)))
        project.ffmpeg.fps = 0
        project.ffmpeg.sharpen = 0.5
        XCTAssertNoThrow(try evidence.plan(.init(project: project)))
    }

    func testHEVCMainSelectionToPublication() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let baseline = HEVCQualification.audit
        let playback = PlaybackController()
        let library = MediaLibraryStore(playback: playback, storage: root)
        let project = EditingProject()
        let editor = EditorCapabilities(library: library, project: project)
        await library.importFile(try movie(), onCommit: { _ in
            project.reset(for: library.duration)
            project.exportEngine = "Apple"
            editor.refresh()
        })
        await editor.waitForChecks()
        XCTAssertEqual(project.codec, "HEVC")
        XCTAssertTrue(editor.choices.canRender, editor.choices.conflict ?? "")
        let renderer = RenderCoordinator(library: library, project: project, playback: playback, capabilities: editor)
        renderer.stageObserver = { [weak renderer] stage in
            if stage == .outputFrames { renderer?.cancel() }
        }
        let cancelled = await renderer.export(test: false)
        XCTAssertNil(cancelled)
        XCTAssertEqual(renderer.lastOutcome, .cancelled, renderer.status)
        XCTAssertNil(renderer.completedArtifact)
        renderer.stageObserver = nil
        let result = await renderer.export(test: false)
        let file = try XCTUnwrap(result, renderer.status)
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let artifact = try XCTUnwrap(renderer.completedArtifact)
        XCTAssertEqual(renderer.lastOutcome, .published)
        XCTAssertEqual(artifact.job.encoderDigest, try ArtifactStorage.digest(file).1)
        XCTAssertTrue(artifact.report.accepted)
        XCTAssertTrue(artifact.output.isNative)
        let record = file.deletingLastPathComponent().appendingPathComponent("provenance.json")
        let saved = try JSONDecoder().decode(RenderArtifact.self, from: Data(contentsOf: record))
        XCTAssertTrue(saved.processingEngineVersion.contains(HEVCQualification.provider))
        XCTAssertTrue(saved.report.criteria.contains { $0.name == "HEVC Main" && $0.required && $0.outcome == .passed })
        XCTAssertEqual(HEVCQualification.audit, baseline)
        XCTAssertTrue(saved.report.criteria.contains { $0.name == "Phase 3A process audit" && $0.detail == baseline })
        XCTAssertTrue(renderer.status.contains(baseline))
        XCTAssertEqual(saved.sha256, artifact.sha256)
        XCTAssertEqual(saved.job.id, artifact.job.id)
        XCTAssertNil(saved.output.audio)
        for descriptor in [artifact.source, artifact.output] {
            let v = try XCTUnwrap(descriptor.video)
            XCTAssertEqual(v.codec.value, "hevc")
            XCTAssertEqual(v.profile.value, "Main")
            XCTAssertEqual(v.bitDepth.value, 8)
            XCTAssertEqual(v.range.value, "tv")
            XCTAssertEqual(v.color.classification, .sdr)
            XCTAssertEqual(v.width.value, 320)
            XCTAssertEqual(v.height.value, 192)
            XCTAssertEqual(v.decoded?.count, 24)
            XCTAssertEqual(v.averageRate.value, MediaRatio(24, 1))
        }
    }

    func testHEVCConfirmedAndDamagedSamples() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let selection = MediaSelection(mediaID: UUID(), generation: UUID())
        let project = EditingProject()
        project.reset(for: 1)
        project.exportEngine = "Apple"
        project.codec = "HEVC"
        let url = try movie()
        let source = try await NativeInspection.read(url, selection: selection)
        let bytes = try Data(contentsOf: url)
        let first = try XCTUnwrap(bytes.range(of: Data("mdat".utf8))).upperBound
        XCTAssertEqual(Array(bytes[first+4...first+5]), [0x28, 1])
        let cases: [(String, Int, UInt8)] = [
            ("reference", 0, 0), ("forbidden", 4, 128), ("layer", 5, 8),
            ("temporal", 5, 1), ("oversize", 0, 127), ("no first slice", 6, 128),
            ("reserved", 4, 0x54), ("truncated", 0, 0), ("after encoding", 12, 1)
        ]
        for (name, index, mask) in cases {
            let request = try RenderJob(selection: selection, source: url, proxyDuration: nil,
                recipe: .init(project: project), test: false, folder: root, descriptor: source)
            let job = try await RenderPolicy.prepare(request)
            try ArtifactStorage.prepare(job)
            defer { ArtifactStorage.cleanup(job) }
            var copy = bytes
            copy[first + index] ^= mask
            if name == "truncated" { copy.removeLast(48) }
            try (name == "after encoding" ? bytes : copy).write(to: job.stagedURL)
            let signed = try await job.recordingEncoderDigest()
            if name == "after encoding" { try copy.write(to: job.stagedURL) }
            do {
                let artifact = try await NativeArtifactValidator().validate(signed)
                XCTAssertEqual(name, "reference")
                XCTAssertTrue(artifact.report.accepted)
            } catch {
                XCTAssertNotEqual(name, "reference", error.localizedDescription)
                print("LCUT3A \(name) rejected \(error.localizedDescription)")
            }
            XCTAssertFalse(FileManager.default.fileExists(atPath: job.destination.path))
        }
    }
}
#endif
