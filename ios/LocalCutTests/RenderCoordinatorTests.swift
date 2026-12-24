import AVFoundation
import Observation
import XCTest
@testable import LocalCut

@MainActor
final class RenderCoordinatorTests: XCTestCase {
    func testJobFreezesOriginalRevisionDestinationAndProxyTiming() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("original.mkv")
        try Data([1, 2]).write(to: source)
        let selection = MediaSelection(mediaID: UUID(), generation: UUID())
        let project = EditingProject()
        project.reset(for: 20)
        project.setTrim(start: 1, end: 15)
        project.ffmpeg.fps = 24
        let job = try RenderJob(selection: selection, source: source, proxyDuration: 20,
                                recipe: RenderJob.Recipe(project: project), test: true, folder: folder)
        project.exportEngine = "Apple"
        project.ffmpeg.fps = 60
        XCTAssertEqual(job.selection, selection)
        XCTAssertEqual(job.backend, .ffmpeg)
        XCTAssertEqual(job.source, source)
        XCTAssertEqual(job.proxyDuration, 20)
        XCTAssertEqual(job.recipe.options.fps, 24)
        XCTAssertEqual(job.recipe.renderDuration(test: job.test), 10)
        XCTAssertTrue(job.destination.lastPathComponent.contains(job.id.uuidString))
        XCTAssertThrowsError(try RenderJob(selection: selection, source: source, proxyDuration: 20,
                                            recipe: RenderJob.Recipe(project: project), test: false, folder: folder))
        try job.verifySource()
        try Data([1, 2, 3]).write(to: source)
        XCTAssertThrowsError(try job.verifySource())
    }

    func testAppleExportUsesStartingRecipeDuringEditsAndPublishesPlayableOutput() async throws {
        let (renderer, project, playback, source) = try await makeEditor()
        defer { try? FileManager.default.removeItem(at: source) }
        project.exportEngine = "Apple"
        project.codec = "H.264"
        project.setTrim(start: 0.25, end: 1.25)
        project.crop = .landscape
        project.ffmpeg.volume = -6
        project.ffmpeg.useCustom = true
        project.ffmpeg.custom = "-vf \"unfinished"
        XCTAssertEqual(renderer.commandPreview, "Close all quotes and remove trailing backslashes.")

        withObservationTracking {
            _ = renderer.isExporting
        } onChange: {
            Task { @MainActor in
                XCTAssertTrue(renderer.isExporting)
                renderer.cancel(jobID: UUID()) // A stale cancel must not stop this job.
                project.exportEngine = "FFmpeg"
                project.codec = "HEVC"
                project.setTrim(start: 0, end: 2)
                project.crop = .original
                project.ffmpeg.volume = 0
            }
        }

        let exported = await renderer.export(test: false)
        let output = try XCTUnwrap(exported, renderer.status)
        defer { try? FileManager.default.removeItem(at: output) }
        XCTAssertNil(renderer.activeJob)
        XCTAssertEqual(renderer.completedJob?.backend, .apple)
        XCTAssertEqual(renderer.completedJob?.destination, output)
        XCTAssertEqual(renderer.completedJob?.recipe.end, 1.25)
        XCTAssertEqual(project.exportEngine, "FFmpeg")
        XCTAssertEqual(project.end, 2)
        XCTAssertTrue(project.ffmpeg.useCustom, "Apple export leaves saved FFmpeg arguments alone")
        XCTAssertEqual(renderer.result, output)
        XCTAssertFalse(renderer.isExporting)
        XCTAssertEqual(renderer.progress, 1)
        XCTAssertEqual(output.pathExtension, "mp4")
        XCTAssertEqual(playback.selection, .source)
        XCTAssertTrue(playback.hasOutput)

        let asset = AVURLAsset(url: output)
        let duration = try await asset.load(.duration)
        XCTAssertEqual(duration.seconds, 1, accuracy: 0.15)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let video = try XCTUnwrap(videoTracks.first)
        let size = try await video.load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 64, height: 36))
        let formats = try await video.load(.formatDescriptions)
        let format = try XCTUnwrap(formats.first)
        XCTAssertEqual(CMFormatDescriptionGetMediaSubType(format), kCMVideoCodecType_H264)

        playback.select(.output)
        XCTAssertEqual((playback.player.currentItem?.asset as? AVURLAsset)?.url, output,
                       "Watch result selects the same file published for sharing")
    }

    func testCancellingApplePreparationLeavesNoResultAndAllowsRetry() async throws {
        let (renderer, project, playback, source) = try await makeEditor()
        defer { try? FileManager.default.removeItem(at: source) }
        project.exportEngine = "Apple"
        project.codec = "H.264"

        withObservationTracking {
            _ = renderer.isExporting
        } onChange: {
            Task { @MainActor in renderer.cancel() }
        }
        let cancelled = await renderer.export(test: true)
        XCTAssertNil(cancelled)
        XCTAssertNil(renderer.result)
        XCTAssertEqual(renderer.status, "Export cancelled.")
        XCTAssertFalse(renderer.isExporting)
        XCTAssertFalse(playback.hasOutput)

        let retried = await renderer.export(test: true)
        let output = try XCTUnwrap(retried, renderer.status)
        defer { try? FileManager.default.removeItem(at: output) }
        XCTAssertEqual(renderer.result, output)
        XCTAssertTrue(playback.hasOutput)
    }

    func testFFmpegTestRenderMatchesPreviewAndFailureClearsPublishedOutput() async throws {
        let (renderer, project, playback, source) = try await makeEditor()
        defer { try? FileManager.default.removeItem(at: source) }
        project.codec = "H.264"
        project.setTrim(start: 0.25, end: 1.25)
        project.crop = .landscape
        project.ffmpeg.encoder = "Software"
        project.ffmpeg.preset = "ultrafast"
        project.ffmpeg.threads = 1
        project.ffmpeg.scaleFilter = "Bicubic"
        project.ffmpeg.fps = 24
        project.ffmpeg.stripMetadata = true

        var options = project.ffmpeg
        options.codec = "H.264"
        let previewArguments = try options.arguments(
            input: source, output: URL(fileURLWithPath: "/output.mp4"),
            start: 0.25, duration: 1, crop: .landscape, position: 0.5,
            color: try ColorExecution.resolve(source: MediaColorTests.source(), policy: .preserve, backend: .ffmpeg, options: options)
        )
        XCTAssertEqual(renderer.commandPreview, FFmpegOptions.display(previewArguments))
        let exported = await renderer.export(test: true)
        let output = try XCTUnwrap(exported, renderer.status)
        defer { try? FileManager.default.removeItem(at: output) }
        XCTAssertNil(renderer.activeJob)
        XCTAssertEqual(renderer.completedJob?.backend, .ffmpeg)
        XCTAssertEqual(renderer.completedJob?.source, source)
        XCTAssertEqual(renderer.completedJob?.destination, output)
        let resolved = try XCTUnwrap(renderer.completedJob)
        let expectedCommand = FFmpegOptions.display(try options.arguments(input: source, output: resolved.stagedURL,
            start: 0.25, duration: 1, crop: .landscape, position: 0.5, color: try XCTUnwrap(resolved.policy?.color)))
        XCTAssertEqual(renderer.engineLog.split(separator: "\n").first.map { String($0) }, expectedCommand)
        XCTAssertTrue(renderer.engineLog.contains("libx264"))
        XCTAssertTrue(renderer.engineLog.contains("scaler=bicubic"))
        XCTAssertEqual(renderer.result, output)
        XCTAssertEqual(renderer.progress, 1)
        XCTAssertFalse(renderer.isExporting)
        playback.select(.output)
        XCTAssertEqual((playback.player.currentItem?.asset as? AVURLAsset)?.url, output)

        project.ffmpeg.useCustom = true
        project.ffmpeg.custom = "-c:v missing_encoder"
        let failure = await renderer.export(test: false)
        XCTAssertNil(failure)
        XCTAssertNil(renderer.completedJob)
        XCTAssertNil(renderer.result)
        XCTAssertTrue(renderer.status.hasPrefix("FFmpeg failed:"), renderer.status)
        XCTAssertFalse(renderer.isExporting)
        XCTAssertFalse(playback.hasOutput)
        XCTAssertEqual(playback.selection, .source)
        XCTAssertTrue(FileManager.default.fileExists(atPath: output.path),
                      "A later failure must leave the prior successful file available")
    }

    func testVideoOnlyPresetReclocksVariableSourceWithoutDroppingFrames() async throws {
        let (renderer, project, _, source) = try await makeEditor(variable: true)
        defer { try? FileManager.default.removeItem(at: source) }
        project.ffmpeg.useCustom = true
        project.ffmpeg = try ExpertOption.inputRate.setting("24", in: project.ffmpeg)
        project.ffmpeg.custom = ExpertPreset.highQuality.arguments
        let rendered = await renderer.export(test: false)
        let output = try XCTUnwrap(rendered, renderer.status)
        defer { try? FileManager.default.removeItem(at: output.deletingLastPathComponent()) }
        let artifact = try XCTUnwrap(renderer.completedArtifact)
        let original = try XCTUnwrap(artifact.job.policy?.sourceFrames[0])
        XCTAssertEqual(original.classification, .irregular)
        XCTAssertNil(artifact.output.audio)
        let decoded = try await SourceInspection.analyzeFrames(output)
        let evidence = try XCTUnwrap(decoded[0])
        XCTAssertEqual(evidence.count, original.count)
        XCTAssertEqual(evidence.minimumDelta, evidence.maximumDelta)
        let base = try XCTUnwrap(artifact.output.video?.timeBase.value)
        let delta = try XCTUnwrap(evidence.minimumDelta)
        XCTAssertEqual(try TimelinePass.nanos(delta, base), 41_666_667, accuracy: 1)
    }

    func testInputRateReinterpretsRealFramesAndIsFrozenInProvenance() async throws {
        let (renderer, project, _, source) = try await makeEditor()
        defer { try? FileManager.default.removeItem(at: source) }
        project.ffmpeg.useCustom = true
        project.ffmpeg.customInput = "-r 24"
        project.ffmpeg.custom = "-c:v libx264 -threads 1 -an"
        let preview = renderer.commandPreview
        renderer.stageObserver = { stage in
            if stage == .encoding { project.ffmpeg.customInput = "-r 60" }
        }
        let rendered = await renderer.export(test: true)
        let output = try XCTUnwrap(rendered, renderer.status)
        defer { try? FileManager.default.removeItem(at: output.deletingLastPathComponent()) }
        let saved = try XCTUnwrap(renderer.completedArtifact)
        let plan = try XCTUnwrap(saved.job.executionPlan)
        XCTAssertEqual(saved.job.recipe.options.customInput, "-r 24")
        XCTAssertTrue(plan.diagnostics.contains { $0.contains("Input -r") })
        let args = try XCTUnwrap(plan.arguments)
        XCTAssertEqual(FFmpegOptions.display(args), preview.replacingOccurrences(of: "/output.mp4", with: saved.job.stagedURL.path))
        let video = try XCTUnwrap(saved.output.video)
        let frames = try await SourceInspection.analyzeFrames(output)
        let evidence = try XCTUnwrap(frames[video.index])
        XCTAssertEqual(evidence.count, 24)
        XCTAssertEqual(evidence.minimumDelta, evidence.maximumDelta)
        let delta = try XCTUnwrap(evidence.minimumDelta)
        let clock = try XCTUnwrap(video.timeBase.value)
        XCTAssertEqual(try TimelinePass.nanos(delta, clock), 41_666_667, accuracy: 1)
        XCTAssertEqual(try XCTUnwrap(saved.output.duration.value), 1, accuracy: 0.05)
    }

    func testActiveCustomRenderKeepsItsArgumentsWhileDiagnosticsFollowEdits() async throws {
        let (renderer, project, _, source) = try await makeEditor()
        defer { try? FileManager.default.removeItem(at: source) }
        project.setTrim(start: 0.25, end: 1.25)
        project.ffmpeg.useCustom = true
        project.ffmpeg.custom = #"-map 0:v:0 -vf "scale=32:48,setsar=1" -c:v libx264 -threads 1 -an"#

        let preview = renderer.commandPreview
        withObservationTracking {
            _ = renderer.isExporting
        } onChange: {
            Task { @MainActor in
                XCTAssertTrue(renderer.isExporting)
                project.ffmpeg.custom = "-vf \"unfinished"
                await renderer.inspectFFmpeg()
                XCTAssertFalse(renderer.isInspecting)
            }
        }

        let exported = await renderer.export(test: true)
        let output = try XCTUnwrap(exported, renderer.status)
        defer { try? FileManager.default.removeItem(at: output) }
        XCTAssertEqual(renderer.commandPreview, "Close all quotes and remove trailing backslashes.")
        let expectedCommand = preview.replacingOccurrences(of: "/output.mp4", with: try XCTUnwrap(renderer.completedJob).stagedURL.path)
        XCTAssertEqual(renderer.engineLog.split(separator: "\n").first.map { String($0) }, expectedCommand)
        let tracks = try await AVURLAsset(url: output).loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let size = try await track.load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 32, height: 48))

        let malformedExport = await renderer.export(test: true)
        XCTAssertNil(malformedExport)
        XCTAssertNil(renderer.result)
        XCTAssertEqual(renderer.status, "FFmpeg failed: Close all quotes and remove trailing backslashes.")
    }

    func testFFmpegInspectionStillRunsWhenAppleIsSelected() async {
        let project = EditingProject()
        project.exportEngine = "Apple"
        let playback = PlaybackController()
        let renderer = RenderCoordinator(library: MediaLibraryStore(playback: playback), project: project, playback: playback)

        await renderer.inspectFFmpeg()

        XCTAssertEqual(project.exportEngine, "Apple")
        XCTAssertFalse(renderer.isInspecting)
        XCTAssertEqual(renderer.status, "Native filters and encoders listed below.")
        XCTAssertFalse(renderer.engineLog.isEmpty)
    }

    func testCancellationDuringValidationCannotPublishAndRetrySucceeds() async throws {
        let gate = ValidationGate()
        let (renderer, _, _, source) = try await makeEditor(validator: gate)
        defer { try? FileManager.default.removeItem(at: source) }
        let task = Task {
            defer { gate.exportEnded() }
            return await renderer.export(test: true)
        }
        await gate.waitUntilEntered()
        let job = try XCTUnwrap(renderer.activeJob, renderer.status)
        XCTAssertFalse(FileManager.default.fileExists(atPath: job.destination.path))
        renderer.cancel(jobID: UUID())
        renderer.cancel(jobID: job.id)
        gate.release()
        let cancelled = await task.value
        XCTAssertNil(cancelled)
        XCTAssertFalse(FileManager.default.fileExists(atPath: job.stagingDirectory.path))
        XCTAssertEqual(renderer.lastOutcome, .cancelled)
        XCTAssertNil(renderer.activeJob)
        XCTAssertFalse(FileManager.default.fileExists(atPath: job.destination.path))
        gate.suspend = false
        let retried = await renderer.export(test: true)
        let output = try XCTUnwrap(retried, renderer.status)
        defer { try? FileManager.default.removeItem(at: output.deletingLastPathComponent()) }
        XCTAssertEqual(renderer.lastOutcome, .published)
        renderer.cancel(jobID: job.id)
        XCTAssertEqual(renderer.lastOutcome, .published, "Late cancellation cannot change a terminal outcome")
    }

    func testSourceRevisionChangeDuringValidationRejectsPublication() async throws {
        let gate = ValidationGate()
        let (renderer, _, _, source) = try await makeEditor(validator: gate)
        defer { try? FileManager.default.removeItem(at: source) }
        let task = Task {
            defer { gate.exportEnded() }
            return await renderer.export(test: true)
        }
        await gate.waitUntilEntered()
        let job = try XCTUnwrap(renderer.activeJob, renderer.status)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)], ofItemAtPath: source.path)
        gate.release()
        let output = await task.value
        XCTAssertNil(output)
        XCTAssertEqual(renderer.lastOutcome, .failed)
        XCTAssertFalse(FileManager.default.fileExists(atPath: job.destination.path))
    }

    func testSelectionGenerationChangeDuringValidationRejectsPublication() async throws {
        let gate = ValidationGate()
        var library: MediaLibraryStore?
        let (renderer, _, _, source) = try await makeEditor(validator: gate, capture: { library = $0 })
        defer { try? FileManager.default.removeItem(at: source) }
        let task = Task {
            defer { gate.exportEnded() }
            return await renderer.export(test: true)
        }
        await gate.waitUntilEntered()
        let job = try XCTUnwrap(renderer.activeJob, renderer.status)
        let item = MediaItem(id: job.selection.mediaID, filename: source.lastPathComponent, title: "Reselected", imported: Date())
        await library?.select(item)
        gate.release()
        let output = await task.value
        XCTAssertNil(output)
        XCTAssertNil(renderer.activeJob)
        XCTAssertFalse(FileManager.default.fileExists(atPath: job.destination.path))
    }

    func testMissingEmptyAndUnreadableEncodedArtifactsNeverPublish() async throws {
        for damage in [0, 1, 2] {
            let validator = DamagedOutputValidator(damage: damage)
            let (renderer, _, playback, source) = try await makeEditor(validator: validator)
            defer { try? FileManager.default.removeItem(at: source) }
            let result = await renderer.export(test: true)
            XCTAssertNil(result)
            XCTAssertNil(renderer.completedJob)
            XCTAssertFalse(playback.hasOutput)
            XCTAssertEqual(renderer.lastOutcome, .failed)
        }
    }

    func testFractionalCFRBothEnginesWithRationalTrim() async throws {
        let (renderer, project, _, source) = try await makeEditor()
        defer { try? FileManager.default.removeItem(at: source) }
        for engine in ["Apple", "FFmpeg"] {
            project.exportEngine = engine
            project.codec = "H.264"
            project.ffmpeg.fractionalRate = MediaRatio(30000, 1001)
            project.setTrim(start: 0.25, end: 1.251)
            let result = await renderer.export(test: true)
            let url = try XCTUnwrap(result, renderer.status)
            defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
            let artifact = try XCTUnwrap(renderer.completedArtifact)
            XCTAssertEqual(artifact.job.policy?.timing, .constantRate(MediaRatio(30000, 1001)!))
            XCTAssertEqual(artifact.job.recipe.renderTicks(test: true), 1_001_000)
            XCTAssertTrue(artifact.report.criteria.contains { $0.name == "decoded timeline" && $0.outcome == .passed })
            XCTAssertTrue(artifact.report.criteria.contains { $0.name == "decoded A/V offset" && $0.outcome == .passed })
            XCTAssertEqual(artifact.output.video?.color.classification, .sdr)
            print("LCUT inspection", engine, artifact.report.criteria.first { $0.name == "decoded timeline" }?.detail ?? "")
        }
    }

    func testPreserveVariablePresentationAndVerifyExperimentalAppleClock() async throws {
        let (renderer, project, _, source) = try await makeEditor(variable: true)
        defer { try? FileManager.default.removeItem(at: source) }
        project.codec = "H.264"
        project.exportEngine = "Apple"
        if let native = await renderer.export(test:true) {
            defer { try? FileManager.default.removeItem(at:native.deletingLastPathComponent()) }
            let result = try XCTUnwrap(renderer.completedArtifact)
            XCTAssertEqual(result.job.policy?.timing,.preserve)
            XCTAssertEqual(result.output.video?.decoded?.classification,.irregular)
            XCTAssertEqual(result.output.video?.decoded?.count,result.source.video?.decoded?.count)
        } else {
            XCTAssertNil(renderer.completedArtifact)
            XCTAssertTrue(["timing","timestamp","timeline","variable","grid","discontinuity"].contains(where:renderer.status.lowercased().contains), renderer.status)
        }
        project.exportEngine = "FFmpeg"
        let result = await renderer.export(test: true)
        let url = try XCTUnwrap(result, renderer.status)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        XCTAssertEqual(renderer.completedJob?.policy?.sourceFrames[0]?.classification, .irregular)
        project.ffmpeg.colorPolicy = .hdrPQ
        let invalid = await renderer.export(test: true)
        XCTAssertNil(invalid)
        XCTAssertEqual(renderer.lastOutcome, .failed)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    func testSoftwarePQPublishAndExplicitToneMap() async throws {
        let (renderer, project, _, source) = try await makeEditor(pq: true)
        defer { try? FileManager.default.removeItem(at: source) }
        project.exportEngine = "FFmpeg"
        project.ffmpeg.threads = 1
        project.ffmpeg.preset = "ultrafast"
        for policy in [OutputColorPolicy.hdrPQ, .toneMapPQ1000] {
            project.codec = policy == .hdrPQ ? "HEVC" : "H.264"
            project.ffmpeg.colorPolicy = policy
            let result = await renderer.export(test: true)
            let url = try XCTUnwrap(result, renderer.status)
            defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
            let artifact = try XCTUnwrap(renderer.completedArtifact)
            XCTAssertEqual(artifact.output.video?.color.classification, policy == .hdrPQ ? .pq : .sdr)
            XCTAssertEqual(artifact.output.video?.bitDepth.value, policy == .hdrPQ ? 10 : 8)
            XCTAssertEqual(artifact.output.video?.color.contentLight.value?["max_content"], policy == .hdrPQ ? "1000" : nil)
            XCTAssertFalse(FileManager.default.fileExists(atPath: url.deletingLastPathComponent().appendingPathComponent("tone.cube").path))
            XCTAssertTrue(artifact.report.criteria.contains { $0.name == "decode integrity" && $0.outcome == .passed })
        }
    }

    func testColorAndTimingTamperingPreventPublication() async throws {
        for color in [true, false] {
            let (renderer, project, _, source) = try await makeEditor(validator: AlteredMediaValidator(color: color))
            defer { try? FileManager.default.removeItem(at: source) }
            project.codec = "H.264"
            let output = await renderer.export(test: true)
            XCTAssertNil(output)
            XCTAssertNil(renderer.completedArtifact)
            XCTAssertEqual(renderer.lastOutcome, .failed)
            XCTAssertTrue(renderer.status.contains(color ? "primaries" : "decoded timeline"), renderer.status)
        }
    }

    func testDecodedFlashAndToneOffsetAcrossBothBackends() async throws {
        let (renderer, project, _, source) = try await makeEditor(markers: true)
        defer { try? FileManager.default.removeItem(at: source) }
        for engine in ["Apple", "FFmpeg"] {
            project.exportEngine = engine
            project.codec = "H.264"
            let result = await renderer.export(test: true)
            let url = try XCTUnwrap(result, renderer.status)
            defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
            let raw = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: raw) }
            try await FFmpegService().execute(["-y", "-i", url.path, "-an", "-vf", "scale=2:2,format=gray", "-f", "rawvideo", raw.path])
            let samples = try Data(contentsOf: raw)
            let flash = try XCTUnwrap(samples.firstIndex { $0 > 180 }) / 4
            XCTAssertEqual(flash, 6)
            try await FFmpegService().execute(["-y", "-i", url.path, "-vn", "-ar", "48000", "-ac", "1", "-f", "s16le", raw.path])
            let pcm = try Data(contentsOf: raw)
            let tone = try XCTUnwrap(stride(from: 0, to: pcm.count - 1, by: 2).first { index in
                let sample = UInt16(pcm[index]) | (UInt16(pcm[index + 1]) << 8)
                return Int16(bitPattern: sample).magnitude > 1500
            }) / 2
            XCTAssertEqual(Double(tone) / 48000 - Double(flash) / 12, 0.125, accuracy: 0.025)
        }
    }

    func testFrozenBuild10FilterFixtureAndPublishedPlan() async throws {
        let (renderer, project, _, source) = try await makeEditor()
        defer { try? FileManager.default.removeItem(at: source) }
        project.setTrim(start: 0.25, end: 1.25)
        project.codec = "H.264"
        project.ffmpeg.rotation = "90°"
        project.ffmpeg.flip = "Horizontal"
        project.ffmpeg.denoise = "HQDN3D"
        project.ffmpeg.brightness = 0.05
        project.ffmpeg.sharpen = 0.3
        project.ffmpeg.threads = 1
        project.ffmpeg.audio = "Remove"
        let result = await renderer.export(test: false)
        let output = try XCTUnwrap(result, renderer.status)
        let directory = output.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: directory) }
        let saved = try JSONDecoder().decode(RenderArtifact.self, from: Data(contentsOf: directory.appendingPathComponent("provenance.json")))
        let plan = try XCTUnwrap(saved.job.executionPlan)
        try plan.graph.validate(against: saved.job.recipe, test: false)
        XCTAssertEqual(plan.target, .software)
        XCTAssertEqual(plan.arguments?.last, saved.job.stagedURL.path)
        XCTAssertEqual(saved.sha256, try ArtifactStorage.digest(output).1)
        XCTAssertTrue(saved.report.accepted)
        XCTAssertFalse(FileManager.default.fileExists(atPath: saved.job.stagingDirectory.path))

        // Frozen Build 10 command, independent of the new planner and argument builder.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let reference = folder.appendingPathComponent("baseline.mp4")
        let filters = "transpose=1,hflip,hqdn3d=2.0:1.5:3.0:2.25,eq=brightness=0.05:contrast=1.0:gamma=1.0:saturation=1.0,scale=trunc(iw/2)*2:trunc(ih/2)*2:scaler=lanczos,unsharp=5:5:0.3:5:5:0,setparams=range=tv:color_primaries=bt709:color_trc=bt709:colorspace=bt709"
        try await FFmpegService().execute(["-y", "-ss", "0.25", "-i", source.path, "-t", "1.0",
            "-map", "0:v:0", "-map", "0:a:0?", "-vf", filters, "-fps_mode", "passthrough", "-enc_time_base:v", "demux",
            "-c:v", "libx264", "-pix_fmt", "yuv420p", "-color_primaries", "bt709", "-color_trc", "bt709",
            "-colorspace", "bt709", "-color_range", "tv", "-crf", "23", "-preset", "veryfast", "-threads", "1",
            "-an", "-movflags", "+faststart", reference.path])
        var digests: [String] = []
        for movie in [reference, output] {
            let raw = folder.appendingPathComponent("frames.raw")
            try await FFmpegService().execute(["-y", "-i", movie.path, "-fps_mode", "passthrough", "-pix_fmt", "yuv420p", "-f", "rawvideo", raw.path])
            let (bytes, hash) = try ArtifactStorage.digest(raw)
            XCTAssertEqual(bytes, 96 * 64 * 3 / 2 * 12)
            digests.append(hash)
        }
        XCTAssertEqual(digests.first, digests.last)
    }

    func testAppleIncompatibleOperationFailsBeforeEncodingAndRetryPreservesPriorFile() async throws {
        let (renderer, project, _, source) = try await makeEditor()
        defer { try? FileManager.default.removeItem(at: source) }
        project.exportEngine = "Apple"
        project.codec = "H.264"
        project.ffmpeg.rotation = "90°"
        project.ffmpeg.flip = "Horizontal"
        project.ffmpeg.saturation = 0.75
        project.ffmpeg.sharpen = 0.2
        let first = await renderer.export(test: true)
        let previous = try XCTUnwrap(first, renderer.status)
        defer { try? FileManager.default.removeItem(at: previous.deletingLastPathComponent()) }
        let job = try XCTUnwrap(renderer.completedJob)
        let plan = try XCTUnwrap(job.executionPlan)
        XCTAssertEqual(plan.target, .apple)
        XCTAssertEqual(plan.graph.previewSettings(job.recipe), LivePreviewSettings(crop: project.crop,
            cropPosition: project.cropPosition, exportEngine: "Apple", options: project.ffmpeg))
        let original = try ArtifactStorage.digest(previous).1
        project.ffmpeg.deband = true
        let blocked = await renderer.export(test: true)
        XCTAssertNil(blocked)
        XCTAssertEqual(renderer.lastOutcome, .failed)
        XCTAssertTrue(renderer.status.contains("deband"), renderer.status)
        XCTAssertNil(renderer.activeJob)
        XCTAssertEqual(try ArtifactStorage.digest(previous).1, original)
        project.ffmpeg.deband = false
        let retry = await renderer.export(test: true)
        let next = try XCTUnwrap(retry, renderer.status)
        defer { try? FileManager.default.removeItem(at: next.deletingLastPathComponent()) }
        XCTAssertNotEqual(next, previous)
        XCTAssertEqual(renderer.lastOutcome, .published)
    }

    func testEveryCancellableRenderBoundaryAcknowledgesAndCleansBeforeRetry() async throws {
        let (renderer, project, _, source) = try await makeEditor()
        defer { try? FileManager.default.removeItem(at: source) }
        project.exportEngine = "FFmpeg"
        project.codec = "H.264"
        for target in RenderTrace.Stage.allCases where target != .cleanup && target != .queue {
            var transaction: RenderJob?
            var cleaned = false
            renderer.stageObserver = { [weak renderer] stage in
                guard let renderer else { return }
                if stage == target {
                    transaction = renderer.activeJob
                    renderer.cancel()
                    XCTAssertTrue(renderer.cancellationRequested)
                    XCTAssertTrue(renderer.status.contains("Cancelling"))
                }
                if stage == .cleanup {
                    cleaned = true
                    XCTAssertTrue(renderer.isExporting)
                    XCTAssertNotNil(renderer.activeJob)
                }
            }
            let result = await renderer.export(test: true)
            let latency = try XCTUnwrap(renderer.lastPerformance?.cancellationToCleanup)
            print("LCUT008A cancel=\(target.rawValue) seconds=\(latency)")
            let job = try XCTUnwrap(transaction, "Did not reach \(target) · \(renderer.status)")
            XCTAssertNil(result)
            XCTAssertTrue(cleaned)
            XCTAssertFalse(renderer.isExporting)
            XCTAssertEqual(renderer.lastOutcome, .cancelled)
            XCTAssertFalse(FileManager.default.fileExists(atPath: job.stagingDirectory.path))
            XCTAssertFalse(FileManager.default.fileExists(atPath: job.destination.path))
        }
        renderer.stageObserver = nil
        let retry = await renderer.export(test: true)
        let output = try XCTUnwrap(retry, renderer.status)
        defer { try? FileManager.default.removeItem(at: output.deletingLastPathComponent()) }
        XCTAssertEqual(renderer.lastOutcome, .published)
    }

    func testCachedSourceChecksGateRealExportsAndRejectChangedRevision() async throws {
        var selected: MediaLibraryStore?
        let (_, project, playback, source) = try await makeEditor(variable: true, capture: { selected = $0 })
        defer { try? FileManager.default.removeItem(at: source) }
        let library = try XCTUnwrap(selected)
        var scans = 0
        let editor = EditorCapabilities(library: library, project: project) { url, descriptor in
            scans += 1
            return try await SourceInspection.analyzeFrames(url, inspecting: descriptor)
        }
        let renderer = RenderCoordinator(library: library, project: project, playback: playback, capabilities: editor)
        let blocked = await renderer.export(test: true)
        XCTAssertNil(blocked)
        XCTAssertFalse(renderer.isExporting)
        editor.refresh()
        editor.refresh()
        await editor.waitForChecks()
        let choices = editor.choices
        XCTAssertTrue(choices.canRender, choices.conflict ?? "")
        XCTAssertNotNil(choices.problem(choices.destination("Apple")))
        for _ in 0..<10 {
            XCTAssertTrue(choices.allows(\.brightness, 0.05))
            XCTAssertFalse(choices.allows(\.deinterlace, "BWDIF 2x"))
            editor.refresh()
        }
        XCTAssertEqual(scans, 1)
        let rendered = await renderer.export(test: true)
        let output = try XCTUnwrap(rendered, renderer.status)
        defer { try? FileManager.default.removeItem(at: output) }
        XCTAssertEqual(renderer.completedArtifact?.job.policy?.sourceFrames[0]?.classification, .irregular)
        // Modify only the synthetic test copy.
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 100)], ofItemAtPath: source.path)
        editor.refresh()
        XCTAssertFalse(editor.choices.canRender)
        XCTAssertTrue(editor.needsReselection)
        let stale = await renderer.export(test: false)
        XCTAssertNil(stale)
        XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
    }

    func testPhotoTransferOwnsCopyAndUsesOriginalInspection() async throws {
        let (_, _, _, source) = try await makeEditor(variable: true)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: folder)
        }
        let library = MediaLibraryStore(playback: PlaybackController(), storage: folder)
        let original = try ArtifactStorage.digest(source).1
        var transfer: URL?
        var committed: MediaSelection?
        await library.importPhoto(load: {
            XCTAssertTrue(library.isImporting)
            let movie = try PhotosMovie(copying: source)
            transfer = movie.url
            return movie
        }, onCommit: { committed = $0 })
        await library.waitForInspection()
        XCTAssertTrue(library.isLoaded, library.status)
        let selection = try XCTUnwrap(committed)
        XCTAssertEqual(library.sourceDescriptor?.selection, selection)
        let imported = try XCTUnwrap(library.sourceURL)
        XCTAssertNotEqual(imported, source)
        XCTAssertFalse(FileManager.default.fileExists(atPath: try XCTUnwrap(transfer).path))
        XCTAssertEqual(try ArtifactStorage.digest(imported).1, original)
        XCTAssertEqual(try ArtifactStorage.digest(source).1, original)
        XCTAssertEqual(library.items.first?.title, source.lastPathComponent)
        await library.importPhoto(load: { throw CancellationError() })
        XCTAssertFalse(library.isImporting)
        XCTAssertEqual(library.currentSelection, selection)
        await library.importPhoto(load: { nil })
        XCTAssertEqual(library.items.count, 1)
        XCTAssertEqual(library.currentSelection, selection)
        XCTAssertTrue(library.status.contains("unavailable"))
        let empty = folder.appendingPathComponent("empty.mov")
        try Data().write(to: empty)
        XCTAssertThrowsError(try PhotosMovie(copying: empty))
        XCTAssertTrue(FileManager.default.fileExists(atPath: empty.path))
    }

    func testShortAndLongRenderPerformanceBaseline() async throws {
        for seconds in [3, 120] {
            var selected: MediaLibraryStore?
            let (renderer, project, _, source) = try await makeEditor(seconds: seconds, capture: { selected = $0 })
            defer { try? FileManager.default.removeItem(at: source) }
            let library = try XCTUnwrap(selected)
            let asset = try XCTUnwrap(library.asset)
            let editor = EditorCapabilities(library: library, project: project)
            let start = ProcessInfo.processInfo.systemUptime
            editor.refresh()
            await editor.waitForChecks()
            let checked = ProcessInfo.processInfo.systemUptime
            XCTAssertTrue(editor.choices.canRender, editor.choices.conflict ?? "")
            project.codec = "H.264"
            project.ffmpeg.brightness = 0.05
            let settings = LivePreviewSettings(crop: project.crop, cropPosition: project.cropPosition,
                exportEngine: project.exportEngine, options: project.ffmpeg)
            _ = try await LivePreviewCoordinator.makeComposition(asset: asset, settings: settings)
            let preview = ProcessInfo.processInfo.systemUptime - checked
            let result = await renderer.export(test: false)
            let file = try XCTUnwrap(result, renderer.status)
            defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
            XCTAssertEqual(renderer.lastOutcome, .published)
            let sample = try XCTUnwrap(renderer.lastPerformance)
            for stage in RenderTrace.Stage.allCases where stage != .queue {
                XCTAssertNotNil(sample.stages[stage.rawValue], stage.rawValue)
            }
            XCTAssertGreaterThan(sample.peakResidentBytes, 0)
            XCTAssertGreaterThan(sample.peakTemporaryBytes, 0)
            XCTAssertGreaterThan(sample.heartbeatCount, 2)
            XCTAssertNil(sample.cancellationToCleanup)
            let json = try JSONEncoder().encode(sample)
            print("LCUT008A seconds=\(seconds) preflight=\(checked - start) preview=\(preview) \(String(decoding: json, as: UTF8.self))")
        }
    }

    #if DEBUG
    func testWriterControlsAndAudioRemoval() async throws {
        let (renderer, project, _, source) = try await makeEditor()
        defer { try? FileManager.default.removeItem(at: source) }
        project.exportEngine = "Apple"
        project.codec = "H.264"
        project.ffmpeg.audio = "Remove"
        NativeFFmpegRunner.didStart = { XCTFail("Legacy worker \($0)") }
        defer { NativeFFmpegRunner.didStart = nil }
        let baseline = await renderer.export(test: false)
        XCTAssertNil(baseline, "Build 23 production gate must remain closed")
        for control in [WriterTrial.Control.averageBitrate(250_000), .quality(.detail)] {
            try await WriterTrial.$control.withValue(control) {
                let result = await renderer.export(test: false)
                let file = try XCTUnwrap(result, renderer.status)
                defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
                let artifact = try XCTUnwrap(renderer.completedArtifact)
                XCTAssertNotNil(artifact.source.audio)
                XCTAssertNil(artifact.output.audio)
                XCTAssertEqual(artifact.job.recipe.writerTrial, control)
                XCTAssertTrue(artifact.job.executionPlan?.mappings.contains { $0.adapter == .removeAudio } == true)
                XCTAssertEqual(artifact.output.video?.width.value, artifact.source.video?.width.value)
                XCTAssertEqual(artifact.output.video?.height.value, artifact.source.video?.height.value)
                XCTAssertEqual(artifact.output.video?.displayTransform, artifact.source.video?.displayTransform)
                XCTAssertEqual(artifact.output.video?.range.value, "tv")
                XCTAssertEqual(artifact.output.video?.decoded?.count, 24)
                XCTAssertEqual(artifact.sha256, try ArtifactStorage.digest(file).1)
                print("LCUT3B \(control) bytes=\(artifact.bytes)")
            }
        }
        await WriterTrial.$control.withValue(.averageBitrate(-1)) {
            let result = await renderer.export(test: false)
            XCTAssertNil(result)
            XCTAssertTrue(renderer.status.contains("bitrate"), renderer.status)
        }
        XCTAssertNil(WriterTrial.control)
    }
    #endif

    func testNativeValidationStageCosts() async throws {
        for seconds in [3, 120] {
            let (renderer, project, _, source) = try await makeEditor(seconds: seconds)
            defer { try? FileManager.default.removeItem(at: source) }
            project.exportEngine = "Apple"
            project.codec = "H.264"
            #if DEBUG
            NativeFFmpegRunner.didStart = { XCTFail("Unexpected worker \($0)") }
            defer { NativeFFmpegRunner.didStart = nil }
            #endif
            let result = await renderer.export(test: false)
            let url = try XCTUnwrap(result, renderer.status)
            defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
            let artifact = try XCTUnwrap(renderer.completedArtifact)
            let video = try XCTUnwrap(artifact.output.video?.scanProfile)
            let audio = try XCTUnwrap(artifact.output.audio?.scanProfile)
            XCTAssertEqual(video.decodedUnits, Int64(seconds * 12))
            XCTAssertGreaterThan(audio.decodedUnits, 0)
            XCTAssertEqual(artifact.job.encoderDigest, artifact.sha256)
            let sample = try XCTUnwrap(renderer.lastPerformance)
            print("LCUT23 length=\(seconds) packets=\(video.compressed + audio.compressed) video=\(video.video) pcm=\(audio.pcm) attachments=\(video.attachments) rss=\(sample.peakResidentBytes) temporary=\(sample.peakTemporaryBytes) total=\(sample.seconds)")
        }
    }

    /// Same source, process and worker versions. Fixture generation and playback setup
    /// precede the timed region. This comparison intentionally exercises the old path.
    func testInspectionCostAgainstBuild21() async throws {
        for seconds in [3, 120] {
            let (_, _, _, url) = try await makeEditor(seconds: seconds)
            defer { try? FileManager.default.removeItem(at: url) }
            let selection = MediaSelection(mediaID: UUID(), generation: UUID())
            for native in [false, true] {
                let initial = PerformanceSample.residentBytes()
                let monitor = Task.detached { () -> (UInt64, Int64) in
                    var peak = initial
                    var bytes: Int64 = 0
                    repeat {
                        peak = max(peak, PerformanceSample.residentBytes())
                        let files = try? FileManager.default.contentsOfDirectory(at: FileManager.default.temporaryDirectory,
                            includingPropertiesForKeys: nil)
                        for file in files ?? [] where file.lastPathComponent.hasPrefix("lcut-frames-") {
                            bytes = max(bytes, PerformanceSample.temporaryBytes(nil, report: file))
                        }
                        try? await Task.sleep(for: .milliseconds(5))
                    } while !Task.isCancelled
                    return (peak, bytes)
                }
                defer { monitor.cancel() }
                let start = ProcessInfo.processInfo.systemUptime
                let descriptor: SourceDescriptor
                let frames: [Int:CadenceEvidence]
                if native {
                    descriptor = try await NativeInspection.read(url, selection: selection)
                    frames = descriptor.decodedFrames
                } else {
                    descriptor = try await SourceInspection.read(url, selection: selection)
                    frames = try await SourceInspection.analyzeFrames(url, inspecting: descriptor)
                }
                let elapsed = ProcessInfo.processInfo.systemUptime - start
                monitor.cancel()
                let (peak, bytes) = await monitor.value
                let index = try XCTUnwrap(descriptor.video?.index)
                XCTAssertEqual(frames[index]?.count, Int64(12 * seconds))
                if native { XCTAssertEqual(bytes, 0) }
                print("LCUT22 native=\(native) length=\(seconds) elapsed=\(elapsed) initial=\(initial) peak=\(peak) report=\(bytes)")
                guard seconds == 120 else { continue }
                #if DEBUG
                var requested: Double?
                let scan = Task { @MainActor in
                    if native {
                        _ = try await NativeInspection.read(url, selection: selection) { progress in
                            if progress >= 0.25 && progress < 0.5 && requested == nil {
                                requested = ProcessInfo.processInfo.systemUptime
                                withUnsafeCurrentTask { $0?.cancel() }
                            }
                        }
                    } else {
                        _ = try await SourceInspection.analyzeFrames(url, inspecting: descriptor)
                    }
                }
                NativeFFmpegRunner.didStart = { mode in
                    guard !native, mode == .scan else { return XCTFail("Unexpected worker") }
                    Task { @MainActor in
                        requested = ProcessInfo.processInfo.systemUptime
                        scan.cancel()
                    }
                }
                defer { NativeFFmpegRunner.didStart = nil }
                do { try await scan.value; XCTFail("Scan did not cancel") }
                catch is CancellationError {}
                let end = ProcessInfo.processInfo.systemUptime
                let cancelled = try XCTUnwrap(requested)
                print("LCUT22 native=\(native) cancelToReturn=\(end - cancelled)")
                #endif
            }
        }
    }

    private func makeEditor(seconds: Int = 2, variable: Bool = false, pq: Bool = false, markers: Bool = false, validator: any ArtifactValidating = ArtifactValidator(), capture: ((MediaLibraryStore) -> Void)? = nil) async throws -> (RenderCoordinator, EditingProject, PlaybackController, URL) {
        let playback = PlaybackController()
        let library = MediaLibraryStore(playback: playback)
        let project = EditingProject()
        let filename = "export-test-\(UUID().uuidString).mp4"
        let source = try XCTUnwrap(FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first)
            .appendingPathComponent("Media", isDirectory: true).appendingPathComponent(filename)
        do {
            let reference = pq
                ? "format=yuv420p10le,setparams=range=limited:color_primaries=bt2020:color_trc=smpte2084:colorspace=bt2020nc"
                : "setparams=range=limited:color_primaries=bt709:color_trc=bt709:colorspace=bt709"
            let encoding = pq ? [
                "-c:v", "libx265", "-preset", "ultrafast", "-x265-params", "pools=1:frame-threads=1:max-cll=1000,400",
                "-pix_fmt", "yuv420p10le", "-color_primaries", "bt2020", "-color_trc", "smpte2084", "-colorspace", "bt2020nc", "-tag:v", "hvc1"
            ] : ["-c:v", "libx264", "-threads", "1", "-pix_fmt", "yuv420p", "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709"]
            try await FFmpegService().execute([
                "-y", "-f", "lavfi", "-i", markers ? "color=black:size=64x96:rate=12,drawbox=color=white:t=fill:enable='eq(n,6)'" : "testsrc2=size=64x96:rate=12",
                "-f", "lavfi", "-i", markers ? "sine=frequency=1000:sample_rate=48000,adelay=625:all=1" : "sine=frequency=440:sample_rate=48000",
                "-t", String(seconds), "-vf", variable ? reference + ",select='not(eq(mod(n,5),2))'" : reference, "-fps_mode", "passthrough"] + encoding + [
                "-color_range", "tv", "-c:a", "aac", source.path
            ])
            let item = MediaItem(id: UUID(), filename: filename, title: filename, imported: Date())
            await library.select(item)
            await library.waitForInspection()
            XCTAssertTrue(library.isLoaded, library.status)
            if !pq { XCTAssertTrue(library.appleExportAvailable, library.status) }
            project.reset(for: library.duration)
            capture?(library)
            return (RenderCoordinator(library: library, project: project, playback: playback, validator: validator), project, playback, source)
        } catch {
            try? FileManager.default.removeItem(at: source)
            throw error
        }
    }
}

/// Deterministic suspension after genuine validation and before the commit check.
@MainActor
private final class ValidationGate: ArtifactValidating {
    var suspend = true
    private var entered = false
    private var waiter: CheckedContinuation<Void, Never>?
    private var resume: CheckedContinuation<Void, Never>?
    func validate(_ job: RenderJob) async throws -> RenderArtifact {
        let artifact: RenderArtifact
        do { artifact = try await ArtifactValidator().validate(job) }
        catch { entered = true; waiter?.resume(); waiter = nil; throw error }
        if suspend {
            await withCheckedContinuation { continuation in
                resume = continuation
                entered = true
                waiter?.resume()
                waiter = nil
            }
        }
        return artifact
    }
    func exportEnded() {
        entered = true
        waiter?.resume()
        waiter = nil
    }
    func waitUntilEntered() async {
        if entered { return }
        await withCheckedContinuation { waiter = $0 }
    }
    func release() { resume?.resume(); resume = nil }
}

@MainActor
private struct DamagedOutputValidator: ArtifactValidating {
    let damage: Int
    func validate(_ job: RenderJob) async throws -> RenderArtifact {
        switch damage {
        case 0: try FileManager.default.removeItem(at: job.stagedURL)
        case 1: try Data().write(to: job.stagedURL)
        default:
            let data = try Data(contentsOf: job.stagedURL)
            try Data(data.prefix(64)).write(to: job.stagedURL)
        }
        return try await ArtifactValidator().validate(job)
    }
}

@MainActor
private struct AlteredMediaValidator: ArtifactValidating {
    let color: Bool
    func validate(_ job: RenderJob) async throws -> RenderArtifact {
        // Keep the same codec, layout, duration and audio. Change one requested property.
        let other = job.stagingDirectory.appendingPathComponent("altered.mp4")
        let filter = color ? "setparams=color_primaries=bt2020" : "fps=24"
        try await FFmpegService().execute(["-i", job.stagedURL.path, "-vf", filter, "-c:v", "libx264",
            "-threads", "1", "-c:a", "copy", other.path])
        try FileManager.default.removeItem(at: job.stagedURL)
        try FileManager.default.moveItem(at: other, to: job.stagedURL)
        return try await ArtifactValidator().validate(job)
    }
}
