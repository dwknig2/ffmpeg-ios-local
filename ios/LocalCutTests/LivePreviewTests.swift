import AVFoundation
import CoreImage
import XCTest
@testable import LocalCut

@MainActor
final class LivePreviewTests: XCTestCase {
    func testAudioGainStaysOutOfImagePreviewProcessing() {
        var options = FFmpegOptions()
        options.volume = -6

        let appleSettings = LivePreviewSettings(crop: .original, cropPosition: 0.5, exportEngine: "Apple", options: options)
        let ffmpegSettings = LivePreviewSettings(crop: .original, cropPosition: 0.5, exportEngine: "FFmpeg", options: options)

        XCTAssertFalse(appleSettings.hasNativeEffects, "Audio gain is applied by AVAudioMix, not the video composition")
        XCTAssertFalse(ffmpegSettings.hasNativeEffects, "FFmpeg audio gain is not applied to the source video preview")
        XCTAssertTrue(ffmpegSettings.hasUnpreviewedEffects, "FFmpeg audio processing remains marked for export review")
    }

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

    func testNativeRotationAndMirrorAreIncludedInAppleComposition() throws {
        var options = FFmpegOptions()
        options.rotation = "90°"
        options.flip = "Horizontal"
        let settings = LivePreviewSettings(crop: .landscape, cropPosition: 0.5, exportEngine: "Apple", options: options)

        XCTAssertTrue(settings.hasNativeEffects)
        XCTAssertFalse(settings.hasUnpreviewedEffects)
        XCTAssertEqual(LivePreviewCoordinator.outputSize(CGSize(width: 1920, height: 1080), rotation: "90°"), CGSize(width: 1080, height: 1920))

        let image = CIImage(color: CIColor(red: 1, green: 0, blue: 0))
            .cropped(to: CGRect(x: 20, y: 30, width: 80, height: 40))
        let oriented = LivePreviewCoordinator.orient(image, rotation: "90°", flip: "Horizontal")
        XCTAssertEqual(oriented.extent.minX, 0, accuracy: 0.001)
        XCTAssertEqual(oriented.extent.minY, 0, accuracy: 0.001)
        XCTAssertEqual(oriented.extent.width, 40, accuracy: 0.001)
        XCTAssertEqual(oriented.extent.height, 80, accuracy: 0.001)
    }

    func testAppleExportRendersCoreImageAdjustments() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let fixture = folder.appendingPathComponent("native-export-source.mp4")
        try await FFmpegService().execute([
            "-y", "-f", "lavfi", "-i", "testsrc2=size=64x96:rate=12",
            "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000",
            "-t", "1", "-c:v", "libx264", "-threads", "1", "-c:a", "aac", "-b:a", "128k", "-pix_fmt", "yuv420p", fixture.path
        ])

        var options = FFmpegOptions()
        options.brightness = 0.1
        options.denoise = "HQDN3D"
        options.sharpen = 0.5
        options.volume = -6
        options.rotation = "90°"
        options.flip = "Horizontal"
        let settings = LivePreviewSettings(crop: .landscape, cropPosition: 0.5, exportEngine: "Apple", options: options)
        XCTAssertTrue(settings.appliesNativeImageAdjustments)
        XCTAssertTrue(settings.hasNativeEffects)
        XCTAssertFalse(settings.hasUnpreviewedEffects)

        let asset = AVURLAsset(url: fixture)
        let composition = try await LivePreviewCoordinator.makeComposition(asset: asset, settings: settings)
        XCTAssertEqual(composition.renderSize.width, 36, accuracy: 1)
        XCTAssertEqual(composition.renderSize.height, 64, accuracy: 1)
        let audioMix = try await RenderCoordinator.nativeAudioMix(asset: asset, gainDB: options.volume)
        XCTAssertNotNil(audioMix, "Apple export should apply native volume reduction")
        let unityAudioMix = try await RenderCoordinator.nativeAudioMix(asset: asset, gainDB: 0)
        do {
            _ = try await RenderCoordinator.nativeAudioMix(asset: asset, gainDB: 6)
            XCTFail("The AVAudioMix setVolume API cannot represent a value above unity.")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("AVMutableAudioMixInputParameters.setVolume"), error.localizedDescription)
            XCTAssertTrue(error.localizedDescription.contains("0...1"), error.localizedDescription)
        }
        XCTAssertNil(unityAudioMix, "Unity gain does not need an audio mix")
        let session = try XCTUnwrap(AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality))
        let output = folder.appendingPathComponent("native-export-result.mp4")
        session.outputURL = output
        session.outputFileType = .mp4
        session.videoComposition = composition
        session.audioMix = audioMix
        session.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: 1, preferredTimescale: 600))
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            session.exportAsynchronously { continuation.resume() }
        }

        XCTAssertEqual(session.status, .completed, session.error?.localizedDescription ?? "Native AVFoundation export failed")
        XCTAssertGreaterThan((try output.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0, 0)
    }
}
