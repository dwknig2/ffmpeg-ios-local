import XCTest
@testable import LocalCut

@MainActor
final class DevelopmentSettingsTests: XCTestCase {
    func testAllDevelopmentSelectionsFreezeAgainstNativeEvidence() async throws {
        let project = EditingProject()
        let matrix: [(DevelopmentSettings.Mode, String, WriterTrial.Control)] = [
            (.quality, "variable22", .quality(.balanced)),
            (.bitrate, "variable22", .averageBitrate(4_000_000)),
            (.main10, "main1027", .color(.main10, 4_000_000)),
            (.pq, "pq27", .color(.pq, 4_000_000)),
            (.hlg, "hlg27", .color(.hlg, 4_000_000)),
            (.copy, "full27", .copyFullRange),
            (.limited, "full27", .color(.limited, 4_000_000)),
            (.tone, "pq27", .color(.tone, 4_000_000)),
            (.diagnostic, "full27", .color(.full, 4_000_000))
        ]
        XCTAssertEqual(Set(matrix.map { $0.0 }), Set(DevelopmentSettings.Mode.allCases))
        for (mode, movie, expected) in matrix {
            let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: movie, withExtension: "mp4"))
            let source = try await NativeInspection.read(url, selection: MediaSelection(mediaID: UUID(), generation: UUID()))
            project.reset(for: try XCTUnwrap(source.duration.value))
            XCTAssertNil(project.development)
            project.exportEngine = "Apple"
            project.development = DevelopmentSettings(mode: mode)
            let frozen = RenderJob.Recipe(project: project)
            project.development = nil
            let editor = EditorEvidence(source: source, frames: source.decodedFrames, originalPlayable: true, appleCodecs: [])
            let plan = try editor.plan(frozen)
            XCTAssertEqual(frozen.options.audio, "Remove")
            XCTAssertEqual(plan.graph.writerTrial, expected)
            XCTAssertEqual(plan.target, .apple)
            XCTAssertNil(plan.arguments)
            XCTAssertNil(RenderJob.Recipe(project: project).writerTrial)
        }
    }

    func testRemoveDelayedPCMWithEditorOverride() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "delayed22", withExtension: "mov"))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let playback = PlaybackController()
        let library = MediaLibraryStore(playback: playback, storage: root)
        let project = EditingProject()
        let editor = EditorCapabilities(library: library, project: project)
        let baseline = HEVCQualification.audit
        await library.importFile(url, onCommit: { _ in
            project.reset(for: library.duration)
            editor.refresh()
        })
        await editor.waitForChecks()
        project.activate(editor.choices.destination("Apple"))
        project.development = DevelopmentSettings(mode: .bitrate, kbps: "250")
        XCTAssertTrue(editor.choices.canRender, editor.choices.conflict ?? "")
        let renderer = RenderCoordinator(library: library, project: project, playback: playback, capabilities: editor)
        let result = await renderer.export(test: false)
        let file = try XCTUnwrap(result, renderer.status)
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let artifact = try XCTUnwrap(renderer.completedArtifact)
        XCTAssertNotNil(artifact.source.audio)
        XCTAssertNil(artifact.output.audio)
        XCTAssertTrue(artifact.output.isNative)
        XCTAssertEqual(artifact.job.recipe.writerTrial, .averageBitrate(250_000))
        XCTAssertEqual(artifact.output.video?.width.value, artifact.source.video?.width.value)
        XCTAssertEqual(artifact.output.video?.height.value, artifact.source.video?.height.value)
        XCTAssertEqual(HEVCQualification.audit, baseline)
        XCTAssertEqual(renderer.lastReportURL?.lastPathComponent, "provenance.json")
    }

    func testOverrideCannotLeakToSavedRecipeOrOtherEngine() async throws {
        let id = UUID()
        let store = try XCTUnwrap(UserDefaults(suiteName: id.uuidString))
        defer { store.removePersistentDomain(forName: id.uuidString) }
        let project = EditingProject(defaults: store)
        project.load(for: id, duration: 1)
        project.exportEngine = "Apple"
        project.development = DevelopmentSettings(mode: .tone)
        project.start = 0.125
        XCTAssertEqual(RenderJob.Recipe(project: project).options.colorPolicy, .toneMapPQ1000)
        project.activate(EngineProfile(engine: "FFmpeg", codec: "H.264", options: FFmpegOptions()))
        XCTAssertNil(project.development)
        XCTAssertNil(RenderJob.Recipe(project: project).writerTrial)
        project.load(for: id, duration: 1)
        XCTAssertEqual(project.start, 0.125)
        XCTAssertNil(project.development)
        XCTAssertEqual(project.ffmpeg.colorPolicy, .preserve)
    }
}
