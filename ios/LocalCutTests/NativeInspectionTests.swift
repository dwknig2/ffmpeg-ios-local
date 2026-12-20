import XCTest
@testable import LocalCut

@MainActor
final class NativeInspectionTests: XCTestCase {
    private func fixture(_ name: String) throws -> URL {
        try XCTUnwrap(Bundle(for: NativeInspectionTests.self).url(forResource: name+"22",
            withExtension: name == "delayed" ? "mov" : "mp4"))
    }

    private func inspect(_ name: String) async throws -> SourceDescriptor {
        let selection = MediaSelection(mediaID: UUID(), generation: UUID())
        let descriptor = try await NativeInspection.read(fixture(name), selection: selection)
        XCTAssertTrue(descriptor.isNative)
        XCTAssertEqual(descriptor.selection, selection)
        return descriptor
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
        XCTAssertEqual(audio.decoded?.firstPTS, 12000)
        XCTAssertEqual(delayed.video?.decoded?.firstPTS, 0)
        let shifted = try await inspect("nonzero")
        XCTAssertEqual(shifted.video?.decoded?.firstPTS, 6000)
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
        let first = library.currentSelection
        let item = try XCTUnwrap(library.items.first)
        capabilities.invalidate()
        await library.select(item)
        await library.waitForInspection()
        XCTAssertNotEqual(library.currentSelection, first)
        XCTAssertEqual(library.sourceDescriptor?.selection, library.currentSelection)
    }
}
