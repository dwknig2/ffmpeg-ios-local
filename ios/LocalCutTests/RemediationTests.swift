import AVFoundation
import XCTest
@testable import LocalCut

@MainActor
final class RemediationTests:XCTestCase {
    func testUnresolvedDraftCanBeEditedAndRestored() async throws {
        let key = UUID()
        let defaults = try XCTUnwrap(UserDefaults(suiteName:key.uuidString))
        defer { defaults.removePersistentDomain(forName:key.uuidString) }
        let p = EditingProject(defaults:defaults)
        p.load(for:key,duration:12)
        p.beginDraft()
        let pending = EditorChoices(project:p,evidence:nil,pending:"Inspecting")
        pending.binding(\.deband).wrappedValue = true
        pending.binding(\.brightness).wrappedValue = 0.15
        p.effects = try ProcessingAPI.edit("ci add CIExposureAdjust inputEV=0.7",steps:[])
        XCTAssertFalse(pending.canRender)
        let document = try ProcessingRecipe.read(p.document().data())
        p.load(for:key,duration:12)
        XCTAssertEqual(p.effects,document.effects)
        XCTAssertEqual(p.ffmpeg.brightness,0.15)
        XCTAssertTrue(p.ffmpeg.deband)
        pending.binding(\.deband).wrappedValue = false
        XCTAssertNil(p.profile.rate)
        XCTAssertEqual(p.origins["options.brightness"],.explicit)
        XCTAssertEqual(try ColorExecution.resolve(source:MediaColorTests.source(range:"pc"),policy:.preserve,backend:.apple,options:FFmpegOptions()).range,"pc")
    }

    func testTenSecondCrossCodecSamples() async throws {
        let playback = PlaybackController()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:folder) }
        let library = MediaLibraryStore(playback:playback,storage:folder)
        let project = EditingProject()
        let studio = StudioCompositionRoot(playback:playback,library:library,project:project,captions:CaptionStore())
        let renderer = studio.renderCoordinator
        let baseline = HEVCQualification.audit
        var previous:SourceDescriptor?
        for length in [12,120] {
            let url = try XCTUnwrap(Bundle(for:Self.self).url(forResource:"source32-\(length)",withExtension:"mp4"))
            await studio.importFile(url)
            await studio.capabilities.waitForChecks()
            let source = try XCTUnwrap(library.sourceDescriptor,library.inspectionStatus)
            XCTAssertEqual(source.video?.codec.value,"hevc")
            XCTAssertEqual(source.video?.decoded?.classification,.irregular)
            XCTAssertNil(project.profile.rate)
            if let previous { XCTAssertNotEqual(previous.selection,source.selection) }
            previous = source
            project.codec = "H.264"
            project.ffmpeg.fractionalRate = MediaRatio(30000,1001)
            for depth in [ValidationDepth.quick,.standard] {
                renderer.sampleValidation = depth
                let output = await renderer.export(test:true)
                let file = try XCTUnwrap(output,renderer.status)
                defer { try? FileManager.default.removeItem(at:file.deletingLastPathComponent()) }
                let artifact = try XCTUnwrap(renderer.completedArtifact)
                XCTAssertEqual(artifact.report.performed,depth)
                XCTAssertEqual(artifact.report.sourceCacheHit,true)
                XCTAssertEqual(artifact.report.sourceRescans,0)
                XCTAssertEqual(HEVCQualification.audit,baseline)
                if depth == .quick {
                    XCTAssertNil(artifact.output.video?.decoded)
                    XCTAssertNotNil(artifact.report.seconds["representativeDecode"])
                } else { XCTAssertEqual(artifact.output.video?.decoded?.count,300) }
                print("LCUT032 length=\(length) depth=\(depth.rawValue) total=\(renderer.lastPerformance?.seconds ?? -1) checks=\(artifact.report.seconds)")
                if length == 12 && depth == .quick {
                    renderer.auditPublished()
                    await renderer.auditTask?.value
                    XCTAssertEqual(renderer.recheck?.performed,.exhaustive,renderer.status)
                    XCTAssertEqual(try ArtifactStorage.digest(file).1,artifact.sha256)
                }
            }
        }
    }
}

extension RemediationTests {
    func testMirrorTransitionAndReconnect() async throws {
        let playback = PlaybackController()
        let root = StudioCompositionRoot(playback:playback,library:MediaLibraryStore(playback:playback),project:EditingProject(),captions:CaptionStore())
        let original = playback.player
        root.destination(.independent)
        root.canvas("display",active:true,mirrored:true)
        XCTAssertTrue(root.canvasSessions.isEmpty)
        XCTAssertNil(playback.route.canvasID)
        root.canvas("display",active:true)
        XCTAssertEqual(playback.route.canvasID,"display")
        root.canvas("display",active:false)
        XCTAssertNil(playback.route.canvasID)
        root.canvas("reconnected",active:true)
        XCTAssertEqual(playback.route.canvasID,"reconnected")
        root.destination(.device)
        root.canvas("reconnected",active:true)
        XCTAssertNil(playback.route.canvasID)
        XCTAssertFalse(original.allowsExternalPlayback)
        root.destination(.airPlay)
        XCTAssertTrue(original.allowsExternalPlayback)
        XCTAssertTrue(original === playback.player)
    }
}
