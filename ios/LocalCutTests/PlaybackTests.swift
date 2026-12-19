import AVFoundation
import Observation
import XCTest
@testable import LocalCut

@MainActor
final class PlaybackTests: XCTestCase {
    func testNativeVideoAudioMirrorAndIndependentSessionsDoNotReplaceTransport() {
        let playback = PlaybackController()
        let root = StudioCompositionRoot(playback: playback, library: MediaLibraryStore(playback: playback),
                                         project: EditingProject(), captions: CaptionStore())
        let player = playback.player
        let item = AVPlayerItem(url: URL(fileURLWithPath: "/source.mp4"))
        playback.setSource(item)
        playback.updateRoute(video: false, audio: true, mirrored: false)
        XCTAssertFalse(playback.isExternalPlayback)
        root.canvas("receiver", active: true)
        XCTAssertNil(playback.route.canvasID)
        XCTAssertTrue(player.allowsExternalPlayback)
        playback.updateRoute(video: true, audio: true, mirrored: false)
        XCTAssertTrue(playback.isExternalPlayback)
        root.canvas("receiver", active: false)
        playback.updateRoute(video: false, audio: false, mirrored: true)
        root.canvas("mirror", active: true)
        XCTAssertTrue(playback.route.mirrored)
        XCTAssertNil(playback.route.canvasID)
        root.canvas("mirror", active: false)
        playback.updateRoute(video: false, audio: false, mirrored: false)
        root.canvas("a", active: true)
        root.canvas("b", active: true)
        XCTAssertEqual(playback.route.canvasID, "a")
        root.canvas("a", active: false)
        root.canvas("a", active: false)
        XCTAssertEqual(playback.route.canvasID, "b")
        playback.prepareNativeRoute()
        root.canvas("b", active: true)
        XCTAssertTrue(player.allowsExternalPlayback)
        XCTAssertNil(playback.route.canvasID)
        root.canvas("c", active: true)
        root.canvas("c", active: false)
        XCTAssertNil(playback.route.canvasID)
        root.toggleCanvas()
        XCTAssertEqual(playback.route.canvasID, "b")
        root.canvas("b", active: false)
        XCTAssertTrue(player.allowsExternalPlayback)
        XCTAssertTrue(playback.player === player)
        XCTAssertTrue(player.currentItem === item)
    }

    func testAirPlayNotificationWinsOverAutomaticCanvasInEitherOrder() {
        let playback = PlaybackController()
        let root = StudioCompositionRoot(playback: playback, library: MediaLibraryStore(playback: playback),
                                         project: EditingProject(), captions: CaptionStore())
        root.canvas("first", active: true)
        XCTAssertFalse(playback.player.allowsExternalPlayback)
        playback.updateRoute(video: false, audio: true, mirrored: false)
        XCTAssertTrue(playback.player.allowsExternalPlayback)
        XCTAssertNil(playback.route.canvasID)
        root.canvas("first", active: false)
        playback.prepareNativeRoute()
        playback.updateRoute(video: false, audio: false, mirrored: false)
        root.canvas("second", active: true)
        XCTAssertNil(playback.route.canvasID)
        root.toggleCanvas()
        XCTAssertEqual(playback.route.canvasID, "second")
        playback.updateRoute(video: false, audio: false, mirrored: true)
        XCTAssertTrue(playback.player.allowsExternalPlayback)
        XCTAssertNil(playback.route.canvasID)
    }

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

    func testPlaybackVolumeIsIndependentFromRecipeAudioGain() {
        let playback = PlaybackController()
        let project = EditingProject()
        playback.volume = 0.25
        project.ffmpeg.volume = -6

        XCTAssertEqual(playback.volume, 0.25)
        XCTAssertEqual(playback.player.volume, 0.25)
        XCTAssertEqual(project.ffmpeg.volume, -6)
    }

    func testPlaybackTimeObservationDoesNotInvalidateEditRecipeObservation() {
        let playback = PlaybackController()
        playback.setSource(AVPlayerItem(url: URL(fileURLWithPath: "/timeline-observation.mp4")))
        let project = EditingProject()
        project.reset(for: 20)

        var editRecipeChanged = false
        withObservationTracking {
            _ = project.start
            _ = project.end
        } onChange: {
            editRecipeChanged = true
        }

        playback.seek(to: 4, exact: true)

        XCTAssertEqual(playback.time, 4)
        XCTAssertFalse(editRecipeChanged, "Advancing or seeking playback must not invalidate edit recipe observations")
    }

    func testPlaybackTimeObservationDoesNotInvalidateViewerRouteState() {
        let playback = PlaybackController()
        playback.setSource(AVPlayerItem(url: URL(fileURLWithPath: "/viewer-observation.mp4")))

        var viewerRouteStateChanged = false
        withObservationTracking {
            _ = playback.selection
            _ = playback.hasSelection
            _ = playback.hasOutput
            _ = playback.error
        } onChange: {
            viewerRouteStateChanged = true
        }

        playback.seek(to: 0.5, exact: true)

        XCTAssertEqual(playback.time, 0.5)
        XCTAssertFalse(viewerRouteStateChanged, "Playhead updates must not invalidate viewer selection and route state")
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

        playback.beginScrub()
        XCTAssertTrue(playback.isScrubbing)
        XCTAssertFalse(playback.isPlaying, "Scrubbing pauses transport while the user moves the playhead")
        playback.endScrub(at: 0.8)
        let resumed = await waitUntil(timeout: 2) { playback.phase == .playing && playback.time >= 0.7 }
        XCTAssertTrue(resumed, "Finishing a scrub must resume playback when playback was active before the scrub")

        let ended = await waitUntil(timeout: 4) { playback.phase == .ended }
        XCTAssertTrue(ended, "End of item must be reflected in the shared playback phase")
    }

    func testFailedItemCanBeReopenedWithAPlayableSource() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let fixture = folder.appendingPathComponent("reopened.mp4")
        try await FFmpegService().execute([
            "-y", "-f", "lavfi", "-i", "testsrc2=size=64x96:rate=12",
            "-t", "1", "-an", "-c:v", "libx264", "-threads", "1", "-pix_fmt", "yuv420p", fixture.path
        ])

        let playback = PlaybackController()
        playback.setSource(AVPlayerItem(url: folder.appendingPathComponent("missing.mp4")))
        let failed = await waitUntil(timeout: 5) {
            if case .failed = playback.phase { return true }
            return false
        }
        XCTAssertTrue(failed, "An unreadable local item must report a failed playback phase")
        XCTAssertNotNil(playback.error)

        playback.setSource(AVPlayerItem(url: fixture))
        let reopened = await waitUntil(timeout: 5) { playback.phase == .ready || playback.phase == .paused }
        XCTAssertTrue(reopened, "Opening a valid source after a failure must leave the failed phase")
        XCTAssertNil(playback.error, "Opening a new item must clear the old failure")

        playback.play()
        let started = await waitUntil(timeout: 2) { playback.phase == .playing }
        XCTAssertTrue(started, "A reopened source must be playable without recreating the playback controller")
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
