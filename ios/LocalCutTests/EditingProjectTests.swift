import AVFoundation
import Observation
import XCTest
@testable import LocalCut

@MainActor
final class EditingProjectTests: XCTestCase {
    func testAdvancedArgumentsPersistAcrossEngineSwitchAndReset() throws {
        let suite = "LocalCut.AdvancedRecipeTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let mediaID = UUID()
        let project = EditingProject(defaults: defaults)
        project.load(for: mediaID, duration: 20)
        let custom = "-vf \"scale=640:-2,setsar=1\"  -c:v libx264\n-an"
        project.ffmpeg.customInput = "-r  30000/1001"
        project.ffmpeg.custom = custom
        project.ffmpeg.useCustom = true
        project.exportEngine = "Apple"

        let reopened = EditingProject(defaults: defaults)
        reopened.load(for: mediaID, duration: 20)
        XCTAssertEqual(reopened.exportEngine, "Apple")
        reopened.exportEngine = "FFmpeg"
        XCTAssertTrue(reopened.ffmpeg.useCustom)
        XCTAssertEqual(reopened.ffmpeg.customInput, "-r  30000/1001")
        XCTAssertEqual(reopened.ffmpeg.custom, custom)

        reopened.ffmpeg.useCustom = false
        project.load(for: mediaID, duration: 20)
        XCTAssertFalse(project.ffmpeg.useCustom)
        XCTAssertEqual(project.ffmpeg.custom, custom, "Disabling custom arguments preserves the saved text")

        project.resetCurrentRecipe()
        reopened.load(for: mediaID, duration: 20)
        XCTAssertFalse(reopened.ffmpeg.useCustom)
        XCTAssertEqual(reopened.ffmpeg.customInput, "")
        XCTAssertEqual(reopened.ffmpeg.custom, "")
    }

    func testAssistantProposalAppliesSupportedSettingsAndPreservesOtherRecipeFields() throws {
        let suite = "LocalCut.AssistantRecipeTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let mediaID = UUID()
        let project = EditingProject(defaults: defaults)
        project.load(for: mediaID, duration: 30)
        project.setTrim(start: 3, end: 21)
        project.crop = .portrait
        project.codec = "H.264"
        project.exportEngine = "Apple"
        project.ffmpeg.useCustom = true
        project.ffmpeg.custom = "-c:v libx264 -metadata title=preserve"
        project.ffmpeg.audio = "Copy"
        project.ffmpeg.volume = -4

        let proposal = EditRecipeProposal(
            deinterlace: .bwdifTwoX,
            denoise: .nlmeans,
            deblock: true,
            deband: true,
            deflicker: false,
            stabilize: true,
            audioDenoise: true,
            width: .w1920,
            scaleFilter: .spline,
            sharpen: 1.4
        )
        project.applyAssistantProposal(proposal)

        XCTAssertEqual(project.exportEngine, "FFmpeg")
        XCTAssertFalse(project.ffmpeg.useCustom)
        XCTAssertEqual(project.ffmpeg.custom, "-c:v libx264 -metadata title=preserve")
        XCTAssertEqual(project.ffmpeg.deinterlace, "BWDIF 2x")
        XCTAssertEqual(project.ffmpeg.denoise, "NLMeans")
        XCTAssertTrue(project.ffmpeg.deblock)
        XCTAssertTrue(project.ffmpeg.deband)
        XCTAssertFalse(project.ffmpeg.deflicker)
        XCTAssertTrue(project.ffmpeg.stabilize)
        XCTAssertTrue(project.ffmpeg.audioDenoise)
        XCTAssertEqual(project.ffmpeg.width, 1920)
        XCTAssertEqual(project.ffmpeg.scaleFilter, "Spline")
        XCTAssertEqual(project.ffmpeg.sharpen, 1)
        XCTAssertEqual(project.start, 3)
        XCTAssertEqual(project.end, 21)
        XCTAssertEqual(project.crop, .portrait)
        XCTAssertEqual(project.codec, "H.264")
        XCTAssertEqual(project.ffmpeg.audio, "Copy")
        XCTAssertEqual(project.ffmpeg.volume, -4)

        let reopened = EditingProject(defaults: defaults)
        reopened.load(for: mediaID, duration: 30)
        XCTAssertEqual(reopened.exportEngine, "FFmpeg")
        XCTAssertFalse(reopened.ffmpeg.useCustom)
        XCTAssertEqual(reopened.ffmpeg.custom, "-c:v libx264 -metadata title=preserve")
        XCTAssertEqual(reopened.ffmpeg.deinterlace, "BWDIF 2x")
        XCTAssertEqual(reopened.ffmpeg.denoise, "NLMeans")
        XCTAssertEqual(reopened.ffmpeg.width, 1920)
        XCTAssertEqual(reopened.ffmpeg.scaleFilter, "Spline")
        XCTAssertEqual(reopened.ffmpeg.sharpen, 1)
        XCTAssertEqual(reopened.ffmpeg.audio, "Copy")
        XCTAssertEqual(reopened.ffmpeg.volume, -4)
    }

    func testPlaybackTimeDoesNotInvalidateAssistantRecipeObservation() {
        let playback = PlaybackController()
        playback.setSource(AVPlayerItem(url: URL(fileURLWithPath: "/assistant-observation.mp4")))
        let project = EditingProject()
        var assistantSettingsChanged = false
        withObservationTracking {
            _ = project.exportEngine
            _ = project.ffmpeg.useCustom
            _ = project.ffmpeg.deinterlace
            _ = project.ffmpeg.denoise
            _ = project.ffmpeg.width
            _ = project.ffmpeg.scaleFilter
            _ = project.ffmpeg.sharpen
        } onChange: {
            assistantSettingsChanged = true
        }

        playback.seek(to: 0.5, exact: true)

        XCTAssertEqual(playback.time, 0.5)
        XCTAssertFalse(assistantSettingsChanged, "Playback seeks must not invalidate Assistant recipe observations")
    }

    func testPlaybackTimeDoesNotInvalidateAdvancedSettingsOrDiagnostics() {
        let playback = PlaybackController()
        playback.setSource(AVPlayerItem(url: URL(fileURLWithPath: "/advanced-observation.mp4")))
        let project = EditingProject()
        let renderer = RenderCoordinator(library: MediaLibraryStore(playback: playback), project: project, playback: playback)
        var changed = false
        withObservationTracking {
            _ = project.exportEngine
            _ = project.ffmpeg.useCustom
            _ = project.ffmpeg.custom
            _ = renderer.isExporting
            _ = renderer.isInspecting
            _ = renderer.commandPreview
            _ = renderer.engineLog
        } onChange: {
            changed = true
        }

        playback.seek(to: 0.5, exact: true)

        XCTAssertEqual(playback.time, 0.5)
        XCTAssertFalse(changed, "Playback seeks must not invalidate advanced settings or diagnostics")
    }

    func testExportRecipePersistsAcrossEngineSwitchAndReset() throws {
        let suite = "LocalCut.ExportRecipeTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let mediaID = UUID()
        let project = EditingProject(defaults: defaults)
        project.load(for: mediaID, duration: 30)
        project.codec = "H.264"
        project.ffmpeg.encoder = "VideoToolbox"
        project.ffmpeg.rateControl = "Bitrate"
        project.ffmpeg.bitrate = 3500
        project.ffmpeg.crf = 21
        project.ffmpeg.preset = "slow"
        project.ffmpeg.width = 1280
        project.ffmpeg.scaleFilter = "Bicubic"
        project.ffmpeg.fps = 30
        project.ffmpeg.stripMetadata = true
        project.exportEngine = "Apple"

        let reopened = EditingProject(defaults: defaults)
        reopened.load(for: mediaID, duration: 30)
        XCTAssertEqual(reopened.exportEngine, "Apple")
        reopened.exportEngine = "FFmpeg"
        XCTAssertEqual(reopened.codec, "H.264")
        XCTAssertEqual(reopened.ffmpeg.encoder, "VideoToolbox")
        XCTAssertEqual(reopened.ffmpeg.rateControl, "Bitrate")
        XCTAssertEqual(reopened.ffmpeg.bitrate, 3500)
        XCTAssertEqual(reopened.ffmpeg.crf, 21)
        XCTAssertEqual(reopened.ffmpeg.preset, "slow")
        XCTAssertEqual(reopened.ffmpeg.width, 1280)
        XCTAssertEqual(reopened.ffmpeg.scaleFilter, "Bicubic")
        XCTAssertEqual(reopened.ffmpeg.fps, 30)
        XCTAssertTrue(reopened.ffmpeg.stripMetadata)

        let args = try reopened.ffmpeg.arguments(
            input: URL(fileURLWithPath: "/source.mov"), output: URL(fileURLWithPath: "/output.mp4"),
            start: 0, duration: 1, crop: .original, position: 0.5
        )
        XCTAssertFalse(args.contains("-preset"), "VideoToolbox ignores the retained software preset")
        XCTAssertFalse(args.contains("-crf"), "VideoToolbox uses bitrate control")
        XCTAssertTrue(args.contains("3500k"))
        XCTAssertTrue(args.contains("scale=1280:-2:scaler=bicubic"))

        reopened.resetCurrentRecipe()
        project.load(for: mediaID, duration: 30)
        XCTAssertEqual(project.exportEngine, "FFmpeg")
        XCTAssertEqual(project.codec, "HEVC")
        XCTAssertEqual(project.ffmpeg.encoder, "Software")
        XCTAssertEqual(project.ffmpeg.rateControl, "Quality")
        XCTAssertEqual(project.ffmpeg.bitrate, 4000)
        XCTAssertEqual(project.ffmpeg.crf, 23)
        XCTAssertEqual(project.ffmpeg.preset, "veryfast")
        XCTAssertEqual(project.ffmpeg.width, 0)
        XCTAssertEqual(project.ffmpeg.scaleFilter, "Lanczos")
        XCTAssertEqual(project.ffmpeg.fps, 0)
        XCTAssertFalse(project.ffmpeg.stripMetadata)
    }

    func testPlaybackTimeDoesNotInvalidateExportSettingsObservation() {
        let playback = PlaybackController()
        playback.setSource(AVPlayerItem(url: URL(fileURLWithPath: "/export-observation.mp4")))
        let project = EditingProject()
        var exportSettingsChanged = false
        withObservationTracking {
            _ = project.exportEngine
            _ = project.codec
            _ = project.ffmpeg
        } onChange: {
            exportSettingsChanged = true
        }

        playback.seek(to: 0.5, exact: true)

        XCTAssertEqual(playback.time, 0.5)
        XCTAssertFalse(exportSettingsChanged, "Playback seeks must not invalidate export settings")
    }

    func testResetStartsWithFullSourceAndDefaultEditSettings() {
        let project = EditingProject()
        project.reset(for: 37.5)

        XCTAssertEqual(project.duration, 37.5)
        XCTAssertEqual(project.start, 0)
        XCTAssertEqual(project.end, 37.5)
        XCTAssertEqual(project.crop, .original)
        XCTAssertEqual(project.cropPosition, 0.5)
        XCTAssertEqual(project.codec, "HEVC")
        XCTAssertEqual(project.exportEngine, "FFmpeg")
    }

    func testTrimAndMarkersStayWithinSelectedRange() {
        let project = EditingProject()
        project.reset(for: 20)
        project.setTrim(start: 3, end: 12)
        project.markStart(at: 18)
        XCTAssertEqual(project.start, 11.9, accuracy: 0.001)

        project.markEnd(at: 1)
        XCTAssertEqual(project.end, 12)

        project.setTrim(start: -1, end: 15)
        XCTAssertEqual(project.start, 11.9, accuracy: 0.001, "Invalid trim updates must not partially change state")
        XCTAssertEqual(project.end, 12)
    }

    func testPlaybackTimeDoesNotInvalidateCropConfigurationObservation() {
        let playback = PlaybackController()
        playback.setSource(AVPlayerItem(url: URL(fileURLWithPath: "/crop-observation.mp4")))
        let project = EditingProject()
        project.reset(for: 20)

        var cropConfigurationChanged = false
        withObservationTracking {
            _ = project.crop
            _ = project.cropPosition
            _ = project.ffmpeg.rotation
            _ = project.ffmpeg.flip
        } onChange: {
            cropConfigurationChanged = true
        }

        playback.seek(to: 0.5, exact: true)

        XCTAssertEqual(playback.time, 0.5)
        XCTAssertFalse(cropConfigurationChanged, "Playback seeks must not invalidate crop configuration observations")
    }

    func testPlaybackTimeDoesNotInvalidateCleanupConfigurationObservation() {
        let playback = PlaybackController()
        playback.setSource(AVPlayerItem(url: URL(fileURLWithPath: "/cleanup-observation.mp4")))
        let project = EditingProject()
        project.reset(for: 20)

        var cleanupConfigurationChanged = false
        withObservationTracking {
            _ = project.ffmpeg
        } onChange: {
            cleanupConfigurationChanged = true
        }

        playback.seek(to: 0.5, exact: true)

        XCTAssertEqual(playback.time, 0.5)
        XCTAssertFalse(cleanupConfigurationChanged, "Playback seeks must not invalidate cleanup configuration observations")
    }

    func testPlaybackTimeDoesNotInvalidateColorConfigurationObservation() {
        let playback = PlaybackController()
        playback.setSource(AVPlayerItem(url: URL(fileURLWithPath: "/color-observation.mp4")))
        let project = EditingProject()
        project.reset(for: 20)

        var colorConfigurationChanged = false
        withObservationTracking {
            _ = project.ffmpeg
        } onChange: {
            colorConfigurationChanged = true
        }

        playback.seek(to: 0.5, exact: true)

        XCTAssertEqual(playback.time, 0.5)
        XCTAssertFalse(colorConfigurationChanged, "Playback seeks must not invalidate color configuration observations")
    }

    func testPlaybackTimeDoesNotInvalidateAudioConfigurationObservation() {
        let playback = PlaybackController()
        playback.setSource(AVPlayerItem(url: URL(fileURLWithPath: "/audio-observation.mp4")))
        let project = EditingProject()
        project.reset(for: 20)

        var audioConfigurationChanged = false
        withObservationTracking {
            _ = project.ffmpeg.audio
            _ = project.ffmpeg.audioBitrate
            _ = project.ffmpeg.audioDenoise
            _ = project.ffmpeg.audioNoiseReduction
            _ = project.ffmpeg.volume
            _ = project.ffmpeg.normalize
            _ = project.ffmpeg.channels
        } onChange: {
            audioConfigurationChanged = true
        }

        playback.seek(to: 0.5, exact: true)

        XCTAssertEqual(playback.time, 0.5)
        XCTAssertFalse(audioConfigurationChanged, "Playback seeks must not invalidate audio recipe observations")
    }

    func testAudioRecipeMutationsPersistAcrossEngineSwitchAndReset() {
        let suite = "LocalCut.AudioRecipeTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let mediaID = UUID()

        let project = EditingProject(defaults: defaults)
        project.load(for: mediaID, duration: 30)
        project.exportEngine = "Apple"
        project.ffmpeg.audio = "Encode"
        project.ffmpeg.audioBitrate = 192
        project.ffmpeg.audioDenoise = true
        project.ffmpeg.audioNoiseReduction = 18
        project.ffmpeg.volume = -6
        project.ffmpeg.normalize = true
        project.ffmpeg.channels = 2
        project.exportEngine = "FFmpeg"
        project.ffmpeg.volume = 6

        let reopened = EditingProject(defaults: defaults)
        reopened.load(for: mediaID, duration: 30)
        XCTAssertEqual(reopened.exportEngine, "FFmpeg")
        XCTAssertEqual(reopened.ffmpeg.audio, "Encode")
        XCTAssertEqual(reopened.ffmpeg.audioBitrate, 192)
        XCTAssertTrue(reopened.ffmpeg.audioDenoise)
        XCTAssertEqual(reopened.ffmpeg.audioNoiseReduction, 18)
        XCTAssertEqual(reopened.ffmpeg.volume, 6, "Engine switching must preserve the one recipe gain value")
        XCTAssertTrue(reopened.ffmpeg.normalize)
        XCTAssertEqual(reopened.ffmpeg.channels, 2)

        reopened.resetCurrentRecipe()
        XCTAssertEqual(reopened.ffmpeg.audio, "Encode")
        XCTAssertEqual(reopened.ffmpeg.audioBitrate, 128)
        XCTAssertFalse(reopened.ffmpeg.audioDenoise)
        XCTAssertEqual(reopened.ffmpeg.audioNoiseReduction, 12)
        XCTAssertEqual(reopened.ffmpeg.volume, 0)
        XCTAssertFalse(reopened.ffmpeg.normalize)
        XCTAssertEqual(reopened.ffmpeg.channels, 0)

        let resetRecipe = EditingProject(defaults: defaults)
        resetRecipe.load(for: mediaID, duration: 30)
        XCTAssertEqual(resetRecipe.ffmpeg.audio, "Encode")
        XCTAssertEqual(resetRecipe.ffmpeg.audioBitrate, 128)
        XCTAssertFalse(resetRecipe.ffmpeg.audioDenoise)
        XCTAssertEqual(resetRecipe.ffmpeg.audioNoiseReduction, 12)
        XCTAssertEqual(resetRecipe.ffmpeg.volume, 0)
        XCTAssertFalse(resetRecipe.ffmpeg.normalize)
        XCTAssertEqual(resetRecipe.ffmpeg.channels, 0)
    }

    func testColorRecipeMutationsPersistAndReset() {
        let suite = "LocalCut.ColorRecipeTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let mediaID = UUID()

        let project = EditingProject(defaults: defaults)
        project.load(for: mediaID, duration: 30)
        project.ffmpeg.brightness = 0.12
        project.ffmpeg.contrast = 1.25
        project.ffmpeg.gamma = 1.1
        project.ffmpeg.saturation = 1.4

        let reopened = EditingProject(defaults: defaults)
        reopened.load(for: mediaID, duration: 30)
        XCTAssertEqual(reopened.ffmpeg.brightness, 0.12)
        XCTAssertEqual(reopened.ffmpeg.contrast, 1.25)
        XCTAssertEqual(reopened.ffmpeg.gamma, 1.1)
        XCTAssertEqual(reopened.ffmpeg.saturation, 1.4)

        reopened.resetCurrentRecipe()
        XCTAssertEqual(reopened.ffmpeg.brightness, 0)
        XCTAssertEqual(reopened.ffmpeg.contrast, 1)
        XCTAssertEqual(reopened.ffmpeg.gamma, 1)
        XCTAssertEqual(reopened.ffmpeg.saturation, 1)
    }

    func testCleanupRecipeMutationsPersistAndReset() {
        let suite = "LocalCut.CleanupRecipeTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let mediaID = UUID()

        let project = EditingProject(defaults: defaults)
        project.load(for: mediaID, duration: 30)
        project.ffmpeg.deinterlace = "BWDIF 2x"
        project.ffmpeg.denoise = "Combined"
        project.ffmpeg.strength = 4
        project.ffmpeg.temporalWindow = 17
        project.ffmpeg.deblock = true
        project.ffmpeg.deband = true
        project.ffmpeg.deflicker = true
        project.ffmpeg.stabilize = true
        project.ffmpeg.sharpen = 1.2

        let reopened = EditingProject(defaults: defaults)
        reopened.load(for: mediaID, duration: 30)
        XCTAssertEqual(reopened.ffmpeg.deinterlace, "BWDIF 2x")
        XCTAssertEqual(reopened.ffmpeg.denoise, "Combined")
        XCTAssertEqual(reopened.ffmpeg.strength, 4)
        XCTAssertEqual(reopened.ffmpeg.temporalWindow, 17)
        XCTAssertTrue(reopened.ffmpeg.deblock)
        XCTAssertTrue(reopened.ffmpeg.deband)
        XCTAssertTrue(reopened.ffmpeg.deflicker)
        XCTAssertTrue(reopened.ffmpeg.stabilize)
        XCTAssertEqual(reopened.ffmpeg.sharpen, 1.2)

        reopened.resetCurrentRecipe()
        XCTAssertEqual(reopened.ffmpeg.deinterlace, "Off")
        XCTAssertEqual(reopened.ffmpeg.denoise, "Off")
        XCTAssertEqual(reopened.ffmpeg.strength, 2)
        XCTAssertEqual(reopened.ffmpeg.temporalWindow, 5)
        XCTAssertFalse(reopened.ffmpeg.deblock)
        XCTAssertFalse(reopened.ffmpeg.deband)
        XCTAssertFalse(reopened.ffmpeg.deflicker)
        XCTAssertFalse(reopened.ffmpeg.stabilize)
        XCTAssertEqual(reopened.ffmpeg.sharpen, 0)
    }

    func testRecipesPersistPerVideoAndRestoreOnReopen() {
        let suite = "LocalCut.EditProjectTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let mediaID = UUID()

        let firstSession = EditingProject(defaults: defaults)
        firstSession.load(for: mediaID, duration: 40)
        firstSession.setTrim(start: 4, end: 19)
        firstSession.crop = .portrait
        firstSession.cropPosition = 0.72
        firstSession.codec = "H.264"
        firstSession.ffmpeg.denoise = "NLMeans"
        firstSession.ffmpeg.strength = 3.5
        firstSession.ffmpeg.deinterlace = "BWDIF 2x"
        firstSession.ffmpeg.scaleFilter = "Spline"
        firstSession.ffmpeg.deband = true
        firstSession.ffmpeg.audioDenoise = true

        let reopened = EditingProject(defaults: defaults)
        reopened.load(for: mediaID, duration: 40)
        XCTAssertEqual(reopened.start, 4)
        XCTAssertEqual(reopened.end, 19)
        XCTAssertEqual(reopened.crop, .portrait)
        XCTAssertEqual(reopened.cropPosition, 0.72)
        XCTAssertEqual(reopened.codec, "H.264")
        XCTAssertEqual(reopened.ffmpeg.denoise, "NLMeans")
        XCTAssertEqual(reopened.ffmpeg.strength, 3.5)
        XCTAssertEqual(reopened.ffmpeg.deinterlace, "BWDIF 2x")
        XCTAssertEqual(reopened.ffmpeg.scaleFilter, "Spline")
        XCTAssertTrue(reopened.ffmpeg.deband)
        XCTAssertTrue(reopened.ffmpeg.audioDenoise)

        let otherVideo = EditingProject(defaults: defaults)
        otherVideo.load(for: UUID(), duration: 40)
        XCTAssertEqual(otherVideo.start, 0)
        XCTAssertEqual(otherVideo.end, 40)
        XCTAssertEqual(otherVideo.crop, .original)
    }

    func testResetCurrentRecipeRestoresAndPersistsDefaultsForThatVideo() {
        let suite = "LocalCut.EditProjectResetTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let mediaID = UUID()

        let project = EditingProject(defaults: defaults)
        project.load(for: mediaID, duration: 42)
        project.setTrim(start: 5, end: 16)
        project.crop = .portrait
        project.cropPosition = 0.8
        project.codec = "H.264"
        project.exportEngine = "Apple"
        project.ffmpeg.denoise = "NLMeans"
        project.ffmpeg.width = 1920
        project.ffmpeg.audioDenoise = true

        project.resetCurrentRecipe()

        XCTAssertEqual(project.start, 0)
        XCTAssertEqual(project.end, 42)
        XCTAssertEqual(project.crop, .original)
        XCTAssertEqual(project.cropPosition, 0.5)
        XCTAssertEqual(project.codec, "HEVC")
        XCTAssertEqual(project.exportEngine, "FFmpeg")
        XCTAssertEqual(project.ffmpeg.denoise, "Off")
        XCTAssertEqual(project.ffmpeg.width, 0)
        XCTAssertFalse(project.ffmpeg.audioDenoise)

        let reopened = EditingProject(defaults: defaults)
        reopened.load(for: mediaID, duration: 42)
        XCTAssertEqual(reopened.start, 0)
        XCTAssertEqual(reopened.end, 42)
        XCTAssertEqual(reopened.crop, .original)
        XCTAssertEqual(reopened.codec, "HEVC")
        XCTAssertEqual(reopened.exportEngine, "FFmpeg")
        XCTAssertEqual(reopened.ffmpeg.denoise, "Off")
        XCTAssertEqual(reopened.ffmpeg.width, 0)
        XCTAssertFalse(reopened.ffmpeg.audioDenoise)
    }

    func testRestoredTrimIsClampedToChangedSourceDuration() {
        let suite = "LocalCut.EditProjectTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let mediaID = UUID()
        let project = EditingProject(defaults: defaults)
        project.load(for: mediaID, duration: 40)
        project.setTrim(start: 25, end: 35)

        let reopened = EditingProject(defaults: defaults)
        reopened.load(for: mediaID, duration: 30)
        XCTAssertEqual(reopened.start, 25)
        XCTAssertEqual(reopened.end, 30)
        XCTAssertTrue(FrameGeometry.validRange(start: reopened.start, end: reopened.end, duration: reopened.duration))
    }
}
