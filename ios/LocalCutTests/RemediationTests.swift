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
        XCTAssertTrue(pending.allows { $0.options.useCustom = true })
        XCTAssertTrue(pending.canCrop(.landscape))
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

    func testLoadedIncompatibleRecipeStaysEditable() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data([1]).write(to:url)
        defer { try? FileManager.default.removeItem(at:url) }
        let selection = MediaSelection(mediaID:UUID(),generation:UUID())
        let raw:[String:Any] = ["streams":[["index":0,"codec_type":"video","codec_name":"h264","profile":"High","width":320,"height":192,"pix_fmt":"yuv420p","bits_per_raw_sample":"8","time_base":"1/90000","duration":1,"avg_frame_rate":"24/1","color_range":"tv","color_primaries":"bt709","color_transfer":"bt709","color_space":"bt709"]]]
        let source = try SourceDescriptor(data:JSONSerialization.data(withJSONObject:raw),selection:selection,revision:RenderJob.Revision(source:url))
        let choices = EditorChoices(project:EditingProject(),evidence:EditorEvidence(source:source,frames:source.decodedFrames,originalPlayable:true,appleCodecs:["H.264"]),pending:"")
        let project = choices.project
        project.reset(for:1)
        project.ffmpeg.useCustom = true
        project.ffmpeg.customInput = "-r invalid"
        project.ffmpeg.custom = "unfinished filter"
        XCTAssertTrue(choices.canRender)
        XCTAssertNotNil(choices.problem(project.profile))
        XCTAssertTrue(choices.allows { $0.options.custom = "" })
        choices.binding(\.brightness).wrappedValue = 0.06
        choices.binding(\.colorPolicy).wrappedValue = .sdr709
        XCTAssertEqual(project.ffmpeg.brightness,0.06)
        XCTAssertEqual(project.ffmpeg.colorPolicy,.sdr709)
        XCTAssertTrue(project.ffmpeg.useCustom)
        XCTAssertNotNil(choices.problem(project.profile))
    }

    func testTenSecondCrossCodecSamples() async throws {
        let playback = PlaybackController()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:folder) }
        let library = MediaLibraryStore(playback:playback,storage:folder)
        let project = EditingProject()
        let studio = StudioCompositionRoot(playback:playback,library:library,project:project,captions:CaptionStore())
        let renderer = studio.renderCoordinator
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
            // The reference camera fixture omits transfer and primaries tags.
            // Explicit interpretation keeps the benchmark runnable without
            // manufacturing source evidence or claiming color preservation.
            project.ffmpeg.colorPolicy = .interpret709
            for depth in [ValidationDepth.quick,.standard] {
                renderer.sampleValidation = depth
                let output = await renderer.export(test:true)
                let file = try XCTUnwrap(output,renderer.status)
                defer { try? FileManager.default.removeItem(at:file.deletingLastPathComponent()) }
                let artifact = try XCTUnwrap(renderer.completedArtifact)
                XCTAssertEqual(artifact.report.performed,depth)
                XCTAssertEqual(artifact.report.sourceCacheHit,true)
                XCTAssertEqual(artifact.report.sourceRescans,0)
                XCTAssertTrue(artifact.report.criteria.contains {
                    $0.name == "Apple-native isolation" && $0.outcome == .passed
                }, artifact.processingEngineVersion)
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

extension RemediationTests {
    func testSessionEvidenceAndDraftConsole() async throws {
        let player = PlaybackController()
        let root = StudioCompositionRoot(playback:player,library:MediaLibraryStore(playback:player),project:EditingProject(),captions:CaptionStore())
        let session = root.session
        _ = try ProcessingAPI.run("validation level sample standard",studio:root)
        XCTAssertEqual(root.renderCoordinator.sampleValidation,.standard)
        XCTAssertThrowsError(try ProcessingAPI.run("validation level sample none",studio:root))
        _ = try ProcessingAPI.run("ci add CIExposureAdjust inputEV=0.6",studio:root)
        _ = try ProcessingAPI.run("pipeline conflicts",studio:root)
        _ = try ProcessingAPI.run("display status",studio:root)
        XCTAssertEqual(root.editProject.effects.count,1)
        XCTAssertNil(root.renderCoordinator.activeJob)
        session.record("ci info CIExposureAdjust","response-1")
        session.record("password=secret-value","Bearer PRIVATE")
        let url = try await session.archive(root,includeMedia:false)
        defer { try? FileManager.default.removeItem(at:url) }
        let bytes = try Data(contentsOf:url)
        XCTAssertEqual(Array(bytes.prefix(4)),[80,75,3,4])
        for key in ["events.json","response-1","manifest.json","registry.json","display.json",session.id.uuidString] {
            XCTAssertNotNil(bytes.range(of:Data(key.utf8)),key)
        }
        for key in ["secret-value","Bearer PRIVATE","media/original","workspace.zip"] {
            XCTAssertNil(bytes.range(of:Data(key.utf8)),key)
        }
        let small = url.appendingPathExtension("test")
        defer { try? FileManager.default.removeItem(at:small) }
        let zip = try SessionArchive(small)
        try zip.add("test.txt",data:Data("123456789".utf8))
        XCTAssertThrowsError(try zip.add("../file",data:Data()))
        XCTAssertThrowsError(try zip.add("test.txt",data:Data()))
        try zip.finish(session:session.id,unavailable:[])
        let data = try Data(contentsOf:small)
        XCTAssertNotNil(data.range(of:Data([0x26,0x39,0xf4,0xcb])))
        XCTAssertEqual(Array(data.suffix(22).prefix(4)),[80,75,5,6])
        print("LCUT032 archive="+data.base64EncodedString())
    }
}
