import AVFoundation
import XCTest
@testable import LocalCut

@MainActor
final class SourceDescriptorTests: XCTestCase {
    func testNativeInspectionReadsOriginalThroughProxyAndFreezesJob() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let item = MediaItem(id: UUID(), filename: "clip with spaces.mp4", title: "A", imported: Date())
        let original = folder.appendingPathComponent(item.filename)
        try await FFmpegService().execute([
            "-y", "-f", "lavfi", "-i", "testsrc2=size=64x96:rate=30000/1001",
            "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000",
            "-t", "1", "-c:v", "libx264", "-threads", "1", "-c:a", "aac", original.path
        ])
        let store = MediaLibraryStore(playback: PlaybackController(), storage: folder, nativeProbe: { asset in
            if asset.url == original { throw StudioError.message("Use proxy") }
            return MediaProbe(duration: 2, width: 32, height: 48)
        }, proxyEncoder: { _, dest in try Data([1]).write(to: dest) })
        await store.select(item)
        await store.waitForInspection()
        let source = try XCTUnwrap(store.sourceDescriptor, store.inspectionStatus)
        XCTAssertEqual(source.selection, store.currentSelection)
        XCTAssertEqual(store.proxyDescriptor?.metadata.width, 32)
        let video = try XCTUnwrap(source.streams.first { $0.kind.value == "video" })
        XCTAssertEqual(video.codec.value, "h264")
        XCTAssertEqual(video.width.value, 64)
        XCTAssertEqual(video.averageRate.value, MediaRatio("30000/1001"))
        XCTAssertNotNil(video.cadence.value)
        let audio = try XCTUnwrap(source.streams.first { $0.kind.value == "audio" })
        XCTAssertEqual(audio.codec.value, "aac")
        XCTAssertEqual(audio.sampleRate.value, 48000)
        XCTAssertEqual(audio.channels.value, 1)
        let project = EditingProject()
        project.reset(for: 2)
        let job = try RenderJob(selection: source.selection, source: original, proxyDuration: 2,
                                recipe: RenderJob.Recipe(project: project), test: true, folder: folder, descriptor: source)
        XCTAssertEqual(job.descriptor?.selection, source.selection)
        await store.select(MediaItem(id: UUID(), filename: "missing.mov", title: "B", imported: Date()))
        await store.waitForInspection()
        XCTAssertNil(store.sourceDescriptor)
        XCTAssertTrue(store.isLoaded)
        XCTAssertEqual(job.descriptor?.selection, source.selection)
    }

    func testMissingMetadataAndHDRInference() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data([1]).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let revision = try RenderJob.Revision(source: url)
        let selection = MediaSelection(mediaID: UUID(), generation: UUID())
        let json = """
        {"format":{"start_time":"-0.021","duration":"N/A"},"streams":[
          {"index":0,"codec_type":"video","avg_frame_rate":"0/0","time_base":"1/1000",
           "pix_fmt":"yuv420p10le","color_transfer":"smpte2084","color_primaries":"bt2020",
           "side_data_list":[{"side_data_type":"Content light level metadata","max_content":800}]},
          {"index":1,"codec_type":"audio","channels":2}]}
        """
        let source = try SourceDescriptor(data: Data(json.utf8), selection: selection, revision: revision)
        XCTAssertEqual(source.start.value, -0.021)
        XCTAssertNil(source.duration.value)
        let video = source.streams[0]
        XCTAssertNil(video.averageRate.value)
        XCTAssertEqual(video.timeBase.value, MediaRatio("1/1000"))
        XCTAssertEqual(video.bitDepth.label, "10 (inferred)")
        XCTAssertEqual(video.hdr.label, "PQ (inferred)")
        XCTAssertTrue(video.sideData.label.contains("max_content=800"))
        XCTAssertNil(source.streams[1].layout.value)
        XCTAssertThrowsError(try SourceDescriptor(data: Data("{}".utf8), selection: selection, revision: revision))
    }

    func testReorderedTimestampsVariationAndUncertainCadence() async {
        let cadence = SourceDescriptor.Stream.sampleCadence
        XCTAssertNil(cadence([0, 1]).value)
        XCTAssertNil(cadence([0, 1, 2, 3, 4, 4, 5, 6]).value)
        XCTAssertEqual(cadence([0, 100, 33, 67, 133, 166, 200, 233]).label, "Uniform within one tick in sample")
        XCTAssertEqual(cadence([0, 33, 66, 132, 165, 198, 231, 264]).label, "Possible VFR or timing gap (inferred)")
    }
}
