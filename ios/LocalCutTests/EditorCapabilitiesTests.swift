import XCTest
@testable import LocalCut

@MainActor
final class EditorCapabilitiesTests: XCTestCase {
    private func fixture(variable: Bool = false, audio: Bool = true, depth: Int = 8,
                         transfer: String? = "bt709", proxy: Bool = false,
                         presets: Set<String> = ["H.264", "HEVC"]) throws -> (EditorChoices, URL) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data([1]).write(to: url)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let selection = MediaSelection(mediaID: UUID(), generation: UUID())
        var video: [String: Any] = ["index": 0, "codec_type": "video", "codec_name": "h264",
            "time_base": "1/90000", "pix_fmt": depth == 8 ? "yuv420p" : "yuv420p10le",
            "color_range": "tv", "color_primaries": depth == 8 ? "bt709" : "bt2020",
            "color_space": depth == 8 ? "bt709" : "bt2020nc"]
        video["color_transfer"] = transfer
        var streams = [video]
        if audio { streams.append(["index": 1, "codec_type": "audio", "codec_name": "aac"]) }
        var packetTiming = CadenceEvidence(scope: .compressedWholeStream)
        var cadence = CadenceEvidence(scope: .decodedWholeStream)
        for t: Int64 in [0, 3003, variable ? 9009 : 6006] {
            packetTiming.consume(pts: t, dts: t)
            cadence.consume(pts: t, dts: t)
        }
        var videoStream = SourceDescriptor.Stream(index: 0, fields: video, timestamps: [], packetTiming: packetTiming)
        videoStream.decoded = cadence
        let audioStreams = streams.dropFirst().enumerated().map { item in
            SourceDescriptor.Stream(index: item.offset + 1, fields: item.element, timestamps: [])
        }
        let descriptor = SourceDescriptor(selection: selection, revision: try RenderJob.Revision(source: url),
            format: .unknown, duration: .observed(3), start: .observed(0), streams: [videoStream] + audioStreams)
        let evidence = EditorEvidence(source: descriptor, frames: [0: cadence], originalPlayable: !proxy, appleCodecs: presets)
        let project = EditingProject()
        project.reset(for: 3)
        return (EditorChoices(project: project, evidence: evidence, pending: "Checking"), url)
    }

    func testAppleVFRPreservesSourceTimingByDefaultAndAllowsExplicitCFR() async throws {
        let (editor, _) = try fixture(variable: true)
        let p = editor.project
        let apple = editor.destination("Apple")
        XCTAssertTrue(editor.canRender)
        XCTAssertNil(editor.problem(apple))
        p.activate(apple)
        XCTAssertTrue(editor.resolutions.isEmpty)
        XCTAssertNil(p.profile.rate)
        var explicit = apple
        explicit.setRate(MediaRatio(30000, 1001))
        XCTAssertNil(editor.problem(explicit))
        p.activate(explicit)
        XCTAssertEqual(p.profile.rate, MediaRatio(30000, 1001))
        var keepOriginal = editor.project.profile
        keepOriginal.setRate(nil)
        XCTAssertNil(editor.problem(keepOriginal))
        p.activate(keepOriginal)
        p.activate(editor.resetProfile, reset: true)
        XCTAssertNil(p.profile.rate)
        XCTAssertEqual(p.exportEngine, "Apple")
        XCTAssertTrue(editor.canRender)
        p.activate(editor.destination("FFmpeg"))
        XCTAssertNil(p.profile.rate)
    }

    func testPresetProxyAndRuntimeEvidenceAreRequired() async throws {
        let (editor, _) = try fixture(presets: ["H.264"])
        XCTAssertEqual(editor.destination("Apple").codec, "H.264")
        XCTAssertTrue(editor.allows { $0.engine = "Apple" })
        let (proxy, _) = try fixture(proxy: true)
        XCTAssertNotNil(proxy.problem(proxy.destination("Apple")))
        let pending = EditorChoices(project: editor.project, evidence: nil, pending: "Inspecting")
        XCTAssertFalse(pending.canRender)
        XCTAssertEqual(pending.conflict, "Inspecting")
        var evidence = try XCTUnwrap(editor.evidence)
        let p = editor.project
        p.ffmpeg.encoder = "VideoToolbox"
        XCTAssertTrue(editor.canRender)
        evidence.hardware["HEVC"] = VideoToolboxEvidence(codec: "HEVC", decodedLuma: 96, diagnostic: "fixture")
        let ready = EditorChoices(project: p, evidence: evidence, pending: "")
        XCTAssertTrue(ready.canRender)
        XCTAssertTrue(ready.allows { $0.codec = "H.264" })
        XCTAssertTrue(ready.allows(\.encoder, "Software"))
    }

    func testMissingAudioUnknownColorAndTenBitOptionsAreGated() async throws {
        let (silent, _) = try fixture(audio: false)
        XCTAssertTrue(silent.canRender)
        XCTAssertFalse(silent.hasAudio)
        XCTAssertTrue(silent.allows(\.audio, "Copy"))
        XCTAssertTrue(silent.allows(\.volume, -2))
        let (unknown, _) = try fixture(transfer: nil)
        XCTAssertTrue(unknown.canRender)
        XCTAssertNotNil(unknown.problem(unknown.project.profile))
        XCTAssertTrue(unknown.allows(\.colorPolicy, .interpret709))
        XCTAssertTrue(unknown.canEditExpert)
        let (hdr, _) = try fixture(depth: 10, transfer: "smpte2084")
        XCTAssertTrue(hdr.canRender, hdr.conflict ?? "")
        XCTAssertTrue(hdr.allows { $0.engine = "Apple" })
        XCTAssertTrue(hdr.allows { $0.codec = "H.264" })
        XCTAssertTrue(hdr.allows(\.width, 1280))
        XCTAssertTrue(hdr.allows(\.brightness, 0.1))
        XCTAssertTrue(hdr.allows(\.colorPolicy, .sdr709))
        XCTAssertTrue(hdr.allows(\.colorPolicy, .toneMapPQ1000))
        XCTAssertTrue(hdr.canEditExpert)
        XCTAssertEqual(hdr.resetProfile.options.colorPolicy, .preserve)
    }

    func testRoundTripPersistsInactiveOptionsAndCurrentEngineReset() async throws {
        let (editor, _) = try fixture()
        let p = editor.project
        let id = UUID()
        defer { UserDefaults.standard.removeObject(forKey: "LocalCut.editRecipe.v1." + id.uuidString) }
        p.load(for: id, duration: 3)
        p.ffmpeg.deband = true
        p.ffmpeg.customInput = "-r 18"
        p.ffmpeg.custom = "-c:v libx264 -an"
        let parked = p.ffmpeg
        p.activate(editor.destination("Apple"))
        XCTAssertTrue(editor.canRender)
        XCTAssertFalse(p.ffmpeg.deband)
        XCTAssertTrue(editor.allows(\.deband, true))
        XCTAssertTrue(editor.allows(\.denoise, "NLMeans"))
        XCTAssertTrue(editor.allows(\.denoise, "HQDN3D"))
        p.ffmpeg.volume = -4
        p.activate(editor.destination("FFmpeg"))
        XCTAssertEqual(p.ffmpeg, parked)
        p.load(for: id, duration: 3)
        p.activate(editor.destination("Apple"))
        XCTAssertEqual(p.ffmpeg.volume, -4)
        p.activate(editor.resetProfile, reset: true)
        XCTAssertEqual(p.exportEngine, "Apple")
        XCTAssertEqual(p.ffmpeg.volume, 0)
        XCTAssertEqual(editor.destination("FFmpeg").options, parked)
    }

    func testPlannerAgreementAcrossActiveOperationsAndCacheIdentity() async throws {
        let (editor, url) = try fixture()
        let evidence = try XCTUnwrap(editor.evidence)
        let original = evidence.source
        XCTAssertTrue(evidence.matches(original.selection, original.revision))
        XCTAssertFalse(evidence.matches(.init(mediaID: original.selection.mediaID, generation: UUID()), original.revision))
        let p = editor.project
        for engine in ["Apple", "FFmpeg"] {
            for mode in ["Off", "HQDN3D", "Combined"] {
                for fps in [0, 30] {
                    for deinterlace in ["Off", "BWDIF 2x"] {
                        var candidate = p.profile
                        candidate.engine = engine
                        candidate.options.denoise = mode
                        candidate.options.fps = fps
                        candidate.options.deinterlace = deinterlace
                        let recipe = RenderJob.Recipe(project: p, profile: candidate)
                        let job = try RenderJob(selection: original.selection, source: url, proxyDuration: nil,
                            recipe: recipe, test: false, folder: url.deletingLastPathComponent())
                        let graph = try OperationGraph(recipe: recipe, test: false)
                        let plan = try? ExecutionPlan.resolve(job, graph: graph, source: original, frames: evidence.frames, hardware: nil)
                        XCTAssertEqual(editor.problem(candidate) == nil, plan != nil)
                    }
                }
            }
        }
        try Data([1, 2]).write(to: url)
        XCTAssertFalse(evidence.matches(original.selection, try RenderJob.Revision(source: url)))
    }
}
