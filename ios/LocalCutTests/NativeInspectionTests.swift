import CoreMedia
import XCTest
@testable import LocalCut

@MainActor
final class NativeInspectionTests: XCTestCase {
    private func fixture(_ name: String) throws -> URL {
        try XCTUnwrap(Bundle(for: NativeInspectionTests.self).url(forResource: name+"22",
            withExtension: name == "delayed" ? "mov" : "mp4"))
    }

    private func inspect(_ name: String) async throws -> SourceDescriptor {
        #if DEBUG
        NativeFFmpegRunner.didStart = { XCTFail("Unexpected legacy worker \($0)") }
        defer { NativeFFmpegRunner.didStart = nil }
        #endif
        let selection = MediaSelection(mediaID: UUID(), generation: UUID())
        let descriptor = try await NativeInspection.read(fixture(name), selection: selection)
        XCTAssertTrue(descriptor.isNative)
        XCTAssertEqual(descriptor.selection, selection)
        return descriptor
    }

    func testCancelDuringDecodeAndRetry() async throws {
        #if DEBUG
        NativeFFmpegRunner.didStart = { XCTFail("Unexpected legacy worker \($0)") }
        defer { NativeFFmpegRunner.didStart = nil }
        #endif
        let selection = MediaSelection(mediaID: UUID(), generation: UUID())
        let url = try fixture("fractional")
        let task = Task {
            try await NativeInspection.read(url, selection: selection) { value in
                if value >= 0.5 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        do { _ = try await task.value; XCTFail("Cancelled scan returned evidence") }
        catch is CancellationError {}
        var progress = [Double]()
        let retry = try await NativeInspection.read(url, selection: selection) { progress.append($0) }
        XCTAssertEqual(progress, progress.sorted())
        XCTAssertEqual(progress.last, 1)
        XCTAssertEqual(retry.video?.decoded?.count, 30)
    }

    func testSignedClocksAndMalformedEvidence() {
        XCTAssertEqual(NativeInspection.ticks(CMTime(value: -1001, timescale: 30000), scale: 60000), -2002)
        XCTAssertNil(NativeInspection.ticks(.invalid, scale: 24000))
        XCTAssertNil(NativeInspection.ticks(CMTime(value: 1, timescale: 3), scale: 1000))
        var observations = CadenceEvidence(scope: .decodedWholeStream)
        for tick: Int64? in [0, 0, nil, 2002, 1001] { observations.consume(pts: tick, dts: nil) }
        XCTAssertEqual(observations.classification, .malformed)
        XCTAssertEqual(observations.duplicates, 1)
        XCTAssertEqual(observations.missingPTS, 1)
        XCTAssertEqual(observations.discontinuities, 1)
    }

    func testUnavailableOriginalNeverStartsProxyAutomatically() async throws {
        #if DEBUG
        NativeFFmpegRunner.didStart = { XCTFail("Unexpected legacy worker \($0)") }
        defer { NativeFFmpegRunner.didStart = nil }
        #endif
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MediaLibraryStore(playback: PlaybackController(), storage: root)
        let item = MediaItem(id: UUID(), filename: "missing.mov", title: "Unavailable", imported: Date())
        await store.select(item)
        XCTAssertFalse(store.isLoaded)
        XCTAssertEqual(store.pendingCompatibility?.id, item.id)
        XCTAssertNil(store.sourceDescriptor)
    }

    func testFractionalAndReorderedVideo() async throws {
        let source = try await inspect("fractional")
        let video = try XCTUnwrap(source.video)
        let decoded = try XCTUnwrap(video.decoded)
        XCTAssertEqual(video.timeBase.value, MediaRatio(1,30000))
        XCTAssertEqual(video.averageRate.value, MediaRatio(30000,1001))
        XCTAssertEqual(video.timing.scope, .compressedWholeStream)
        XCTAssertGreaterThan(video.timing.reordered, 0)
        XCTAssertEqual(decoded.count, 30)
        XCTAssertEqual(decoded.minimumDelta, 1001)
        XCTAssertEqual(decoded.maximumDelta, 1001)
        XCTAssertEqual(decoded.classification, .uniformWithinOneTick)
        XCTAssertEqual(video.width.value, 96)
        XCTAssertEqual(video.height.value, 64)
        XCTAssertEqual(video.color.classification, .sdr)
        XCTAssertEqual(video.bitDepth.value, 8)
        XCTAssertNil(source.audio)
    }

    func testGapAndOffsets() async throws {
        let source = try await inspect("variable")
        let frames = try XCTUnwrap(source.video?.decoded)
        XCTAssertEqual(frames.count, 21)
        XCTAssertEqual(frames.classification, .irregular)
        XCTAssertEqual(frames.maximumDelta, 3000)
        let delayed = try await inspect("delayed")
        let audio = try XCTUnwrap(delayed.audio)
        XCTAssertEqual(audio.channels.value, 1)
        XCTAssertEqual(audio.sampleRate.value, 48000)
        XCTAssertEqual(audio.startPTS.value, 12000)
        XCTAssertEqual(audio.decoded?.firstPTS, 12000, String(describing: audio))
        XCTAssertEqual(delayed.video?.decoded?.firstPTS, 0)
        let shifted = try await inspect("nonzero")
        XCTAssertEqual(shifted.video?.startPTS.value, 6000)
        XCTAssertEqual(shifted.video?.decoded?.firstPTS, 6000, String(describing: shifted.video))
    }

    func testHDRAndMissingTags() async throws {
        let missing = try await inspect("untagged")
        XCTAssertNil(missing.video?.transfer.value)
        XCTAssertNil(missing.video?.primaries.value)
        XCTAssertEqual(missing.video?.color.classification, .unknown)
        let rotated = try await inspect("rotated")
        XCTAssertEqual(abs(try XCTUnwrap(rotated.video?.rotation.value)), 90, accuracy: 0.001)
        for name in ["pq", "hlg"] {
            let source = try await inspect(name)
            let video = try XCTUnwrap(source.video)
            XCTAssertEqual(video.color.classification, name == "pq" ? .pq : .hlg)
            XCTAssertEqual(video.bitDepth.value, 10)
            XCTAssertEqual(video.primaries.value, "bt2020")
        }
    }

    func testNativeSelectionAndApplePreflightForbidLegacyWorkers() async throws {
        #if DEBUG
        NativeFFmpegRunner.didStart = { XCTFail("Unexpected legacy worker \($0)") }
        defer { NativeFFmpegRunner.didStart = nil }
        #endif
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = MediaLibraryStore(playback: PlaybackController(), storage: root)
        let project = EditingProject()
        let capabilities = EditorCapabilities(library: library, project: project)
        await library.importFile(try fixture("fractional"), onCommit: { _ in
            project.reset(for: library.duration)
            project.exportEngine = "Apple"
            capabilities.refresh()
        })
        await capabilities.waitForChecks()
        XCTAssertTrue(library.sourceDescriptor?.isNative == true, library.inspectionStatus)
        XCTAssertTrue(capabilities.choices.canRender, capabilities.choices.conflict ?? "")
        XCTAssertTrue(capabilities.evidence?.hardware.isEmpty == true)
        XCTAssertEqual(project.exportEngine, "Apple")
        let original = try XCTUnwrap(library.sourceURL)
        let selection = try XCTUnwrap(library.currentSelection)
        let request = try RenderJob(selection: selection, source: original, proxyDuration: nil,
            recipe: .init(project: project), test: false, folder: root, descriptor: library.sourceDescriptor)
        let prepared = try await RenderPolicy.prepare(request)
        XCTAssertTrue(prepared.descriptor?.isNative == true)
        XCTAssertEqual(prepared.policy?.appleRate, MediaRatio(30000,1001))
        try ArtifactStorage.prepare(prepared)
        defer { ArtifactStorage.cleanup(prepared) }
        try FileManager.default.copyItem(at: original, to: prepared.stagedURL)
        let staged = try await NativeInspection.read(prepared.stagedURL, selection: selection)
        XCTAssertEqual(staged.video?.decoded?.count, 30)
        XCTAssertEqual(staged.revision, try RenderJob.Revision(source: prepared.stagedURL))
        XCTAssertFalse(FileManager.default.fileExists(atPath: prepared.destination.path))
        let first = library.currentSelection
        let item = try XCTUnwrap(library.items.first)
        capabilities.invalidate()
        await library.select(item)
        await library.waitForInspection()
        XCTAssertNotEqual(library.currentSelection, first)
        XCTAssertEqual(library.sourceDescriptor?.selection, library.currentSelection)
    }
}
