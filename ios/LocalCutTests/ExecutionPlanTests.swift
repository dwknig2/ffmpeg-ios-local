import XCTest
@testable import LocalCut

@MainActor
final class ExecutionPlanTests: XCTestCase {
    private func plan(_ project: EditingProject, scope: CadenceEvidence.Scope = .decodedWholeStream,
                      gap: Bool = false, depth: Int = 8) throws -> ExecutionPlan {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data([0]).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let job = try RenderJob(selection: MediaSelection(mediaID: UUID(), generation: UUID()), source: url,
            proxyDuration: nil, recipe: .init(project: project), test: false, folder: url.deletingLastPathComponent())
        let video: [String: Any] = ["index": 0, "codec_type": "video", "time_base": "1/90000",
            "pix_fmt": depth == 8 ? "yuv420p" : "yuv420p10le", "color_primaries": "bt709", "color_transfer": "bt709",
            "color_space": "bt709", "color_range": "tv"]
        let audio: [String: Any] = ["index": 1, "codec_type": "audio"]
        let data = try JSONSerialization.data(withJSONObject: ["streams": [video, audio]])
        let descriptor = try SourceDescriptor(data: data, selection: job.selection, revision: job.revision)
        var frames = CadenceEvidence(scope: scope)
        for t: Int64 in [0, 3003, gap ? 9009 : 6006] { frames.consume(pts: t, dts: t) }
        let graph = try OperationGraph(recipe: job.recipe, test: false)
        func resolve() throws -> ExecutionPlan {
            try ExecutionPlan.resolve(job, graph: graph, source: descriptor, frames: [0: frames], hardware: nil)
        }
        let result = try resolve()
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        XCTAssertEqual(try encoder.encode(result), try encoder.encode(resolve()))
        return result
    }

    func testNativeMappingRejectsOmissionsAndSampledTiming() async throws {
        let p = EditingProject()
        p.reset(for: 2)
        p.exportEngine = "Apple"
        p.ffmpeg.volume = -6
        p.ffmpeg.denoise = "HQDN3D"
        let a = try plan(p)
        XCTAssertEqual(a.target, .apple)
        XCTAssertEqual(a.appleRate, MediaRatio(30000, 1001))
        XCTAssertEqual(a.mappings.map(\.adapter), [.timeRange, .coreImage, .coreImage, .compositionClock, .nativePreset, .nativeAudioMix, .nativePreset, .mux])
        XCTAssertNil(a.arguments)
        XCTAssertThrowsError(try plan(p, scope: .packetSample))
        XCTAssertThrowsError(try plan(p, gap: true))
        let tenBit = try plan(p, depth: 10)
        XCTAssertEqual(tenBit.color?.pixelFormat, "yuv420p10le")
        XCTAssertEqual(tenBit.color?.policy, .preserve)
        p.ffmpeg.deblock = true
        XCTAssertThrowsError(try plan(p)) { XCTAssertTrue($0.localizedDescription.contains("deblock")) }
        p.ffmpeg.deblock = false
        p.ffmpeg.volume = 3
        XCTAssertThrowsError(try plan(p))
    }

    func testSoftwareMappingBudgetAndTiming() async throws {
        let p = EditingProject()
        p.reset(for: 2)
        p.ffmpeg.denoise = "Combined"
        p.ffmpeg.temporalWindow = 9
        p.ffmpeg.threads = 2
        let a = try plan(p, gap: true)
        XCTAssertEqual(a.target, .software)
        XCTAssertEqual(a.resources.temporalWindow, 9)
        XCTAssertEqual(a.resources.requestedThreads, 2)
        XCTAssertEqual(a.graph.nodes.count, a.mappings.count)
        XCTAssertTrue(try XCTUnwrap(a.arguments).contains("passthrough"))
        p.ffmpeg.deinterlace = "BWDIF 2x"
        XCTAssertThrowsError(try plan(p))
        p.ffmpeg.fractionalRate = MediaRatio(60000, 1001)
        XCTAssertTrue(try XCTUnwrap(plan(p).arguments).contains("60000/1001"))
        p.ffmpeg.threads = 17
        XCTAssertThrowsError(try plan(p))
    }

    func testExpertIsolationAndUnqualifiedTargets() async throws {
        let p = EditingProject()
        p.reset(for: 2)
        p.ffmpeg.encoder = "VideoToolbox"
        XCTAssertThrowsError(try plan(p))
        p.ffmpeg.useCustom = true
        p.ffmpeg.custom = "-c:v copy -an"
        let a = try plan(p)
        XCTAssertEqual(a.target, .expert)
        XCTAssertNil(a.color)
        XCTAssertNil(a.timing)
        XCTAssertEqual(a.mappings.map(\.adapter), [.timeRange, .confinedArguments, .mux])
        XCTAssertThrowsError(try plan(p, depth: 10))
        for target in [ExecutionPlan.Target.metal, .mps, .coreML, .software] {
            XCTAssertThrowsError(try ExecutionPlan.map(a.graph, target: target, hasAudio: true))
        }
    }
}
