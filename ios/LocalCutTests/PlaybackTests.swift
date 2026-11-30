import AVFoundation
import XCTest
@testable import LocalCut

@MainActor
final class PlaybackTests: XCTestCase {
    func testSourceAndOutputShareOneExplicitSelection() {
        let playback = PlaybackController()
        playback.setSource(AVPlayerItem(url: URL(fileURLWithPath: "/source.mp4")))
        XCTAssertTrue(playback.activePlayer === playback.sourcePlayer)
        XCTAssertTrue(playback.sourcePlayer.allowsExternalPlayback)
        XCTAssertFalse(playback.outputPlayer.allowsExternalPlayback)
        playback.setOutput(URL(fileURLWithPath: "/output.mp4"))
        XCTAssertEqual(playback.selection, .source, "An export must not silently take over the source canvas")
        playback.select(.output)
        XCTAssertTrue(playback.activePlayer === playback.outputPlayer)
        XCTAssertFalse(playback.sourcePlayer.allowsExternalPlayback)
        XCTAssertTrue(playback.outputPlayer.allowsExternalPlayback)
        XCTAssertEqual(playback.sourcePlayer.rate, 0)
        playback.select(.source)
        XCTAssertEqual(playback.outputPlayer.rate, 0)
    }
    func testDedicatedCanvasPreventsCompetingStreamRoutes() {
        let playback = PlaybackController()
        playback.setSource(AVPlayerItem(url: URL(fileURLWithPath: "/source.mp4")))
        playback.setOutput(URL(fileURLWithPath: "/output.mp4"))
        playback.setCanvasConnected(true)
        playback.select(.output)
        XCTAssertTrue(playback.activePlayer === playback.outputPlayer)
        XCTAssertFalse(playback.sourcePlayer.allowsExternalPlayback)
        XCTAssertFalse(playback.outputPlayer.allowsExternalPlayback)
        playback.setCanvasConnected(false)
        XCTAssertEqual(playback.selection, .output, "Disconnecting the canvas preserves selected media")
        XCTAssertTrue(playback.outputPlayer.allowsExternalPlayback)
        XCTAssertFalse(playback.sourcePlayer.allowsExternalPlayback)
    }
    func testClearingOutputFallsBackToSourceAndDropsStaleItem() {
        let playback = PlaybackController()
        playback.setSource(AVPlayerItem(url: URL(fileURLWithPath: "/source.mp4")))
        playback.setOutput(URL(fileURLWithPath: "/first.mp4"))
        playback.select(.output)
        playback.setOutput(nil)
        XCTAssertEqual(playback.selection, .source)
        XCTAssertNil(playback.outputPlayer.currentItem)
        XCTAssertFalse(playback.hasOutput)
        playback.setOutput(URL(fileURLWithPath: "/second.mp4"))
        XCTAssertEqual(playback.selection, .source)
        playback.select(.output)
        let asset = playback.outputPlayer.currentItem?.asset as? AVURLAsset
        XCTAssertEqual(asset?.url.lastPathComponent, "second.mp4")
    }
    func testMuteAndVolumeApplyToBothPlayers() {
        let playback = PlaybackController()
        playback.volume = 0.25; playback.muted = true
        XCTAssertEqual(playback.sourcePlayer.volume, 0.25)
        XCTAssertEqual(playback.outputPlayer.volume, 0.25)
        XCTAssertTrue(playback.sourcePlayer.isMuted)
        XCTAssertTrue(playback.outputPlayer.isMuted)
        XCTAssertEqual(PlaybackController.timestamp(3661), "1:01:01")
        XCTAssertEqual(PlaybackController.timestamp(.nan), "0:00")
    }
}
