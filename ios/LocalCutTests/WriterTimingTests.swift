#if DEBUG
import AVFoundation
import XCTest
@testable import LocalCut

@MainActor
final class WriterTimingTests: XCTestCase {
    // Tiny fixed reference only. Do not derive expected times from the output.
    private func check(_ url: URL, positions: [Int], scale: Int32) async throws {
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: try XCTUnwrap(tracks.first), outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
        reader.add(output)
        XCTAssertTrue(reader.startReading())
        for index in positions {
            let frame = try XCTUnwrap(output.copyNextSampleBuffer())
            let actual = CMSampleBufferGetOutputPresentationTimeStamp(frame)
            XCTAssertEqual(CMTimeCompare(actual, CMTime(value: Int64(index), timescale: scale)), 0)
        }
        XCTAssertNil(output.copyNextSampleBuffer())
        XCTAssertEqual(reader.status, .completed)
    }

    func testVariablePreservationThenFractionalTrimAndCFR() async throws {
        NativeFFmpegRunner.didStart = { XCTFail("Legacy worker \($0)") }
        defer { NativeFFmpegRunner.didStart = nil }
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "variable22", withExtension: "mp4"))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let playback = PlaybackController()
        let library = MediaLibraryStore(playback: playback, storage: root)
        let project = EditingProject()
        await library.importFile(url)
        await library.waitForInspection()
        project.reset(for: library.duration)
        project.exportEngine = "Apple"
        project.codec = "H.264"
        project.ffmpeg.audio = "Remove"
        let renderer = RenderCoordinator(library: library, project: project, playback: playback)
        try await WriterTrial.$control.withValue(.averageBitrate(250_000)) {
            let full = await renderer.export(test: false)
            let vfr = try XCTUnwrap(full, renderer.status)
            defer { try? FileManager.default.removeItem(at: vfr.deletingLastPathComponent()) }
            XCTAssertNil(renderer.completedJob?.policy?.appleRate)
            XCTAssertEqual(renderer.completedArtifact?.output.video?.decoded?.classification, .irregular)
            try await check(vfr, positions: (0..<24).filter { ![3,4,14].contains($0) }, scale: 24)
            XCTAssertFalse(FileManager.default.fileExists(atPath: vfr.deletingLastPathComponent().appendingPathComponent("presentation.bin").path))
            project.ffmpeg.fractionalRate = MediaRatio(30000, 1001)
            project.setTrim(start: 0.125, end: 0.6255)
            let converted = await renderer.export(test: false)
            let cfr = try XCTUnwrap(converted, renderer.status)
            defer { try? FileManager.default.removeItem(at: cfr.deletingLastPathComponent()) }
            XCTAssertEqual(renderer.completedJob?.recipe.renderTicks(test: false), 500_500)
            try await check(cfr, positions: (0..<15).map { $0 * 1001 }, scale: 30000)
            let duration = try XCTUnwrap(renderer.completedArtifact?.output.duration.value)
            XCTAssertEqual(duration, 0.5005, accuracy: 0.00005)
        }
    }
}
#endif
