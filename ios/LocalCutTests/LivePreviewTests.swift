import AVFoundation
import XCTest
@testable import LocalCut

@MainActor
final class LivePreviewTests: XCTestCase {
    func testNativeCompositionUsesSelectedCropAndStaysOnSourceItem() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let fixture = folder.appendingPathComponent("preview.mp4")
        try await FFmpegService().execute([
            "-y", "-f", "lavfi", "-i", "testsrc2=size=64x96:rate=12",
            "-t", "1", "-an", "-c:v", "libx264", "-threads", "1", "-pix_fmt", "yuv420p", fixture.path
        ])

        var options = FFmpegOptions()
        options.brightness = 0.05
        options.saturation = 1.2
        let settings = LivePreviewSettings(crop: .landscape, cropPosition: 0.5, exportEngine: "FFmpeg", options: options)
        let asset = AVURLAsset(url: fixture)
        let composition = try await LivePreviewCoordinator.makeComposition(asset: asset, settings: settings)

        XCTAssertEqual(composition.renderSize.width, 64, accuracy: 1)
        XCTAssertEqual(composition.renderSize.height, 36, accuracy: 1)

        let playback = PlaybackController()
        let sourceItem = AVPlayerItem(asset: asset)
        playback.setSource(sourceItem)
        playback.setSourceVideoComposition(composition)
        XCTAssertTrue(playback.player.currentItem === sourceItem)
        XCTAssertNotNil(sourceItem.videoComposition)

        let outputURL = folder.appendingPathComponent("output.mp4")
        playback.setOutput(outputURL)
        playback.select(.output)
        let outputItem = try XCTUnwrap(playback.player.currentItem)
        playback.setSourceVideoComposition(nil)
        XCTAssertNil(outputItem.videoComposition, "Source preview changes must not affect the rendered output item")
        XCTAssertNil(sourceItem.videoComposition)
    }

    func testCustomArgumentsDisableNativePreviewSettings() {
        var options = FFmpegOptions()
        options.useCustom = true
        options.brightness = 0.1
        let settings = LivePreviewSettings(crop: .portrait, cropPosition: 0.5, exportEngine: "FFmpeg", options: options)

        XCTAssertFalse(settings.hasNativeEffects)
    }
}
