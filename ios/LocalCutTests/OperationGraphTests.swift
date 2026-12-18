import XCTest
@testable import LocalCut

@MainActor
final class OperationGraphTests: XCTestCase {
    func testLegacyMigrationIsReadOnlyAndRetainsInactiveSettings() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let id = UUID(), key = "LocalCut.editRecipe.v1." + id.uuidString
        let bytes = try JSONSerialization.data(withJSONObject: [
            "start": 0.125, "end": 15, "crop": CropMode.original.rawValue, "cropPosition": 0.75,
            "codec": "H.264", "exportEngine": "FFmpeg",
            "ffmpeg": ["fps": 25, "custom": "-c:v copy", "audio": "Copy", "volume": -4, "normalize": true]
        ])
        defaults.set(bytes, forKey: key)
        let project = EditingProject(defaults: defaults)
        project.load(for: id, duration: 20)
        let recipe = RenderJob.Recipe(project: project)
        let graph = try OperationGraph(recipe: recipe, test: true)
        XCTAssertEqual(graph.nodes.map(\.step), [
            .trim(start: try XCTUnwrap(recipe.trimStart), duration: .init(ticks: 10_000_000, timeBase: MediaRatio(1, 1_000_000)!)),
            .color(.preserve), .timing(.constantRate(MediaRatio(25, 1)!)), .video(.avc), .audio(.copy), .container])
        XCTAssertEqual(recipe.options.custom, "-c:v copy")
        XCTAssertEqual(recipe.options.volume, -4)
        XCTAssertTrue(recipe.options.normalize)
        XCTAssertEqual(defaults.data(forKey: key), bytes)
    }

    func testOrderedBranchesAndDecodeValidation() async throws {
        let p = EditingProject()
        p.reset(for: 20)
        p.ffmpeg.deinterlace = "BWDIF"
        p.ffmpeg.stabilize = true
        p.crop = .landscape
        p.ffmpeg.rotation = "90°"
        p.ffmpeg.flip = "Both"
        p.ffmpeg.deblock = true
        p.ffmpeg.denoise = "Combined"
        p.ffmpeg.deband = true
        p.ffmpeg.deflicker = true
        p.ffmpeg.gamma = 1.1
        p.ffmpeg.width = 640
        p.ffmpeg.sharpen = 0.5
        p.ffmpeg.fractionalRate = MediaRatio(24000, 1001)
        p.ffmpeg.audioDenoise = true
        p.ffmpeg.normalize = true
        p.ffmpeg.volume = -6
        p.ffmpeg.stripMetadata = true
        let recipe = RenderJob.Recipe(project: p)
        let graph = try OperationGraph(recipe: recipe, test: false)
        let expected: [OperationGraph.Step] = [.color(.preserve), .deinterlace(doubleRate: false), .stabilize,
            .crop(.landscape, position: 0.5), .rotate(.right), .mirror(.both), .deblock,
            .denoise(.combined, strength: 2, window: 5), .deband, .deflicker,
            .adjust(brightness: 0, contrast: 1, gamma: 1.1, saturation: 1), .scale(width: 640, filter: .lanczos),
            .sharpen(0.5), .timing(.constantRate(MediaRatio(24000, 1001)!)), .video(.hevc),
            .reduceNoise(decibels: 12), .normalize, .audio(.encode(kbps: 128, channels: 0)), .stripMetadata, .container]
        XCTAssertEqual(graph.nodes.dropFirst().map(\.step), expected)
        XCTAssertEqual(graph.nodes[16].inputs, [0])
        XCTAssertEqual(graph.nodes[19].inputs, [15, 18])
        let data = try JSONEncoder().encode(graph)
        let decoder = JSONDecoder()
        try decoder.decode(OperationGraph.self, from: data).validate(against: recipe, test: false)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var nodes = try XCTUnwrap(object["nodes"] as? [[String: Any]])
        nodes[1]["inputs"] = [1]
        object["nodes"] = nodes
        let cyclic = try decoder.decode(OperationGraph.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertThrowsError(try cyclic.validate(against: recipe, test: false))
        p.ffmpeg.width = 480
        XCTAssertThrowsError(try graph.validate(against: .init(project: p), test: false))
    }

    func testInvalidParametersAndExpertIsolation() async throws {
        let p = EditingProject()
        p.reset(for: 10)
        p.ffmpeg.rotation = "45°"
        XCTAssertThrowsError(try OperationGraph(recipe: .init(project: p), test: false))
        p.ffmpeg.rotation = "None"
        p.ffmpeg.gamma = .nan
        XCTAssertThrowsError(try OperationGraph(recipe: .init(project: p), test: false))
        p.ffmpeg.useCustom = true
        p.ffmpeg.custom = "-c:v copy extra.mp4"
        XCTAssertThrowsError(try OperationGraph(recipe: .init(project: p), test: false))
        p.ffmpeg.custom = "-c:v copy"
        let graph = try OperationGraph(recipe: .init(project: p), test: false)
        XCTAssertEqual(graph.nodes.map(\.step).suffix(2), [.expert, .container])
    }
}
