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
}
