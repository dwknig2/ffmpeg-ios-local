import AVFoundation
import XCTest
@testable import LocalCut

@MainActor
final class PlaybackTests: XCTestCase {
    func testSourceAndOutputUseOnePlayerAndSelectionSwapsItems() {
        let playback = PlaybackController()
        let sharedPlayer = playback.player
        let source = AVPlayerItem(url: URL(fileURLWithPath: "/source.mp4"))

        playback.setSource(source)
        XCTAssertTrue(playback.player === sharedPlayer)
        XCTAssertTrue(playback.player.currentItem === source)
        XCTAssertEqual(playback.selection, .source)

        playback.setOutput(URL(fileURLWithPath: "/output.mp4"))
        XCTAssertTrue(playback.player.currentItem === source, "Adding a result must not interrupt source playback")
        XCTAssertEqual(playback.selection, .source)

        playback.select(.output)
        XCTAssertTrue(playback.player === sharedPlayer)
        XCTAssertEqual((playback.player.currentItem?.asset as? AVURLAsset)?.url.lastPathComponent, "output.mp4")
        XCTAssertEqual(playback.selection, .output)

        playback.select(.source)
        XCTAssertTrue(playback.player.currentItem === source)
    }

    func testExternalCanvasChangesRouteOnTheSharedPlayer() {
        let playback = PlaybackController()
        let source = AVPlayerItem(url: URL(fileURLWithPath: "/source.mp4"))
        playback.setSource(source)
        playback.setOutput(URL(fileURLWithPath: "/output.mp4"))

        XCTAssertTrue(playback.player.allowsExternalPlayback)
        playback.setCanvasConnected(true)
        XCTAssertFalse(playback.player.allowsExternalPlayback)
        playback.select(.output)
        XCTAssertEqual(playback.selection, .output)
        XCTAssertFalse(playback.player.allowsExternalPlayback)

        playback.setCanvasConnected(false)
        XCTAssertTrue(playback.player.allowsExternalPlayback)
        XCTAssertEqual(playback.selection, .output)
    }

    func testClearingOutputFallsBackToSource() {
        let playback = PlaybackController()
        let source = AVPlayerItem(url: URL(fileURLWithPath: "/source.mp4"))
        playback.setSource(source)
        playback.setOutput(URL(fileURLWithPath: "/output.mp4"))
        playback.select(.output)

        playback.setOutput(nil)

        XCTAssertEqual(playback.selection, .source)
        XCTAssertTrue(playback.player.currentItem === source)
        XCTAssertFalse(playback.hasOutput)
    }

    func testPlaybackSettingsApplyToTheSingleTransport() {
        let playback = PlaybackController()
        playback.volume = 0.25
        playback.muted = true

        XCTAssertEqual(playback.player.volume, 0.25)
        XCTAssertTrue(playback.player.isMuted)
        XCTAssertEqual(PlaybackController.timestamp(3661), "1:01:01")
        XCTAssertEqual(PlaybackController.timestamp(.nan), "0:00")
    }

    func testLocalFixtureMovesThroughReadyPlayingAndEndedStates() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let fixture = folder.appendingPathComponent("playback.mp4")
        try await FFmpegService().execute([
            "-y", "-f", "lavfi", "-i", "testsrc2=size=64x96:rate=12",
            "-t", "2", "-an", "-c:v", "libx264", "-threads", "1", "-pix_fmt", "yuv420p", fixture.path
        ])

        let playback = PlaybackController()
        playback.setSource(AVPlayerItem(url: fixture))
        let ready = await waitUntil(timeout: 5) { playback.phase == .ready || playback.phase == .paused }
        XCTAssertTrue(ready, "A local movie must leave loading when AVPlayerItem becomes ready")
        XCTAssertEqual(playback.duration, 2, accuracy: 0.25)

        playback.seek(to: 0.3, exact: true)
        let sought = await waitUntil(timeout: 2) { playback.time >= 0.2 && playback.time <= 0.5 }
        XCTAssertTrue(sought, "Seeking must update the shared playhead")

        playback.play()
        let started = await waitUntil(timeout: 2) { playback.phase == .playing }
        XCTAssertTrue(started, "Play must move the shared player into the playing state")
        let ended = await waitUntil(timeout: 4) { playback.phase == .ended }
        XCTAssertTrue(ended, "End of item must be reflected in the shared playback phase")
    }

    private func waitUntil(timeout: TimeInterval, predicate: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if predicate() { return true }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return predicate()
    }
}
