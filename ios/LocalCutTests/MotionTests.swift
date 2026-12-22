import AVFoundation
import XCTest
@testable import LocalCut

final class MotionTests: XCTestCase {
    func testSyntheticLowLightMotion() async throws {
        for method in MotionMethod.allCases {
            do {
                let value = try await MotionBenchmark.run(method)
                XCTAssertEqual(value.summary.count,19)
                XCTAssertTrue(value.mae.isFinite)
                if method == .duplicate { XCTAssertEqual(value.summary.synthesized,0) }
                else {
                    XCTAssertEqual(value.summary.decisions["gapHold"],5)
                    XCTAssertEqual(value.summary.decisions["cutHold"],2)
                    XCTAssertEqual(value.summary.synthesized,12)
                }
                print("LCUT009 " + String(decoding: try JSONEncoder().encode(value),as:UTF8.self))
            } catch {
                if method != .toolbox && method != .vision { throw error }
                print("LCUT009 \(method.rawValue) unavailable: \(error.localizedDescription)")
            }
        }
    }

    @MainActor
    func testMotionExportAndManifest() async throws {
        let url = try XCTUnwrap(Bundle(for:Self.self).url(forResource:"variable22",withExtension:"mp4"))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let playback = PlaybackController()
        let library = MediaLibraryStore(playback:playback,storage:root)
        let project = EditingProject()
        let baseline = HEVCQualification.audit
        await library.importFile(url)
        await library.waitForInspection()
        project.reset(for:library.duration)
        project.exportEngine = "Apple"
        project.development = DevelopmentSettings(mode:.bitrate,rate:MediaRatio(24,1),motion:.init(method:.blend))
        let renderer = RenderCoordinator(library:library,project:project,playback:playback)
        let result = await renderer.export(test:false)
        let file = try XCTUnwrap(result,renderer.status)
        defer { try? FileManager.default.removeItem(at:file.deletingLastPathComponent()) }
        let job = try XCTUnwrap(renderer.completedJob)
        let summary = try XCTUnwrap(job.motionSummary)
        XCTAssertEqual(summary.count,24)
        XCTAssertEqual(summary.captured,21)
        XCTAssertEqual(summary.synthesized,3)
        let csv = file.deletingLastPathComponent().appendingPathComponent("frames.csv")
        XCTAssertEqual(try ArtifactStorage.digest(csv).1,summary.manifestSHA256)
        XCTAssertEqual(try String(contentsOf:csv,encoding:.utf8).split(separator:"\n").count,25)
        XCTAssertEqual(HEVCQualification.audit,baseline)
    }
}
