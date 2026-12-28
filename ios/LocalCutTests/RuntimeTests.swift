import XCTest
import AVFoundation
import CoreImage
@testable import LocalCut

@MainActor
final class RuntimeTests: XCTestCase {
    func testWorkspaceAndGrid() async throws {
        XCTAssertTrue(try XCTUnwrap(MediaRatio("48000/1001")).writerGrid)
        XCTAssertTrue(try XCTUnwrap(MediaRatio("241/1")).writerGrid)
        XCTAssertFalse(try XCTUnwrap(MediaRatio("2147483648/1")).writerGrid)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:root) }
        let recipe = EditingProject().document()
        let folder = try await WorkspaceExport.write(root,recipe:recipe.data(),commands:Data("help".utf8))
        let copy = root.appendingPathComponent(folder)
        XCTAssertEqual(try ProcessingRecipe.read(Data(contentsOf:copy.appendingPathComponent("Recipes/current.json"))),recipe)
        XCTAssertEqual(try Data(contentsOf:copy.appendingPathComponent("Commands/current.txt")),Data("help".utf8))
        let registry = try JSONDecoder().decode([FilterDefinition].self,from:Data(contentsOf:copy.appendingPathComponent("Operations/filters.json")))
        print("LCUT031 registry=\(registry.count) adapters=\(registry.filter { $0.limitation == nil }.count)")
        XCTAssertTrue(registry.contains { $0.id == "CIExposureAdjust" })
    }

    func testRuntimeStackAndMigration() throws {
        let spec = try XCTUnwrap(RuntimeFilters.index["ciexposureadjust"])
        XCTAssertNil(spec.limitation)
        let key = try XCTUnwrap(spec.inputs.first?.id)
        let first = FilterStep(name:spec.id,values:[key:[-2]])
        var duplicate = first
        XCTAssertThrowsError(try RuntimeFilters.validate([first,duplicate]))
        duplicate.id = UUID()
        duplicate.values = [key:[.infinity]]
        XCTAssertThrowsError(try RuntimeFilters.validate([duplicate]))
        duplicate.values = ["unregistered":[2]]
        XCTAssertThrowsError(try RuntimeFilters.validate([duplicate]))
        let ev = try XCTUnwrap(spec.inputs.first(where:{$0.id == "inputEV"}))
        XCTAssertTrue((ev.max ?? 10) > 0)
        XCTAssertNoThrow(try RuntimeFilters.validate([FilterStep(name:spec.id,values:["inputEV":[12]])]))
        let p = EditingProject()
        p.reset(for:1)
        p.exportEngine = "Apple"
        var old = p.document()
        old.version = nil
        old.effects = nil
        XCTAssertEqual(try ProcessingRecipe.read(old.data()).version,2)
        old.version = 99
        XCTAssertThrowsError(try ProcessingRecipe.read(old.data()))
        let second = FilterStep(name:"CIColorInvert")
        p.effects = [first,second]
        let original = RenderJob.Recipe(project:p)
        let graph = try OperationGraph(recipe:original,test:false)
        p.effects.reverse()
        XCTAssertThrowsError(try graph.validate(against:RenderJob.Recipe(project:p),test:false))
        XCTAssertEqual(graph.previewSettings(original).effects,[first,second])
        p.exportEngine = "FFmpeg"
        XCTAssertThrowsError(try OperationGraph(recipe:RenderJob.Recipe(project:p),test:false))
    }

    func testResolutionAndConflicts() async throws {
        let url = try XCTUnwrap(Bundle(for:Self.self).url(forResource:"delayed22",withExtension:"mov"))
        let source = try await NativeInspection.read(url,selection:MediaSelection(mediaID:UUID(),generation:UUID()))
        let p = EditingProject()
        p.reset(for:try XCTUnwrap(source.duration.value))
        let evidence = EditorEvidence(source:source,frames:source.decodedFrames,originalPlayable:true,appleCodecs:["H.264"])
        let choices = EditorChoices(project:p,evidence:evidence,pending:"")
        NativeOutput.configure(choices,reset:false)
        XCTAssertEqual(p.exportEngine,"Apple")
        let proposed = try NativeOutput.resolve(choices,method:.blend)
        XCTAssertNil(p.development)
        XCTAssertTrue(proposed.changes.contains { $0.contains("Remove audio") })
        XCTAssertEqual(proposed.recipe.writer?.rate,MediaRatio(30,1))
        p.install(proposed.recipe)
        XCTAssertTrue(choices.canRender)
        let second = try NativeOutput.resolve(choices,method:.adaptive)
        XCTAssertTrue(second.changes.contains { $0.contains("Frame blending") })
        XCTAssertEqual(p.development?.motion.method,.blend)
    }

    private func mean(_ url:URL) async throws -> Double {
        let asset = AVURLAsset(url:url)
        let tracks = try await asset.loadTracks(withMediaType:.video)
        let reader = try AVAssetReader(asset:asset)
        let output = AVAssetReaderTrackOutput(track:try XCTUnwrap(tracks.first),outputSettings:[
            kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
        reader.add(output)
        XCTAssertTrue(reader.startReading())
        defer { reader.cancelReading() }
        let sample = try XCTUnwrap(output.copyNextSampleBuffer())
        let image = try XCTUnwrap(CMSampleBufferGetImageBuffer(sample))
        try BlockMotion.lock(image)
        defer { CVPixelBufferUnlockBaseAddress(image,.readOnly) }
        let plane = try BlockMotion.Plane(image,0)
        var total = 0
        for y in 0..<plane.height {
            for x in 0..<plane.width { total += plane.value(x,y) }
        }
        return Double(total)/Double(plane.width*plane.height)
    }

    func testDiscoveredFilterPreviewAndPublishedPixels() async throws {
        let url = try XCTUnwrap(Bundle(for:Self.self).url(forResource:"variable22",withExtension:"mp4"))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let playback = PlaybackController()
        let library = MediaLibraryStore(playback:playback,storage:root)
        let p = EditingProject()
        let baseline = HEVCQualification.audit
        await library.importFile(url)
        await library.waitForInspection()
        p.reset(for:library.duration)
        p.exportEngine = "Apple"
        p.development = DevelopmentSettings(mode:.bitrate)
        p.effects = try ProcessingAPI.edit("ci add CIExposureAdjust inputEV=-2",steps:[])
        p.effects = try ProcessingAPI.edit("ci add CIColorControls inputSaturation=0.1",steps:p.effects)
        p.effects = try ProcessingAPI.edit("stack disable 2",steps:p.effects)
        XCTAssertFalse(p.effects[1].enabled)
        p.effects = try ProcessingAPI.edit("stack enable 2",steps:p.effects)
        let restored = try ProcessingRecipe.read(p.document().data())
        p.effects = []
        p.install(restored)
        let preview = LivePreviewCoordinator(library:library,project:p,playback:playback)
        let image = CIImage(color:.white).cropped(to:CGRect(x:0,y:0,width:16,height:16))
        let result = try LivePreviewCoordinator.applyCoreImageAdjustments(image,settings:preview.currentSettings)
        var pixel = [UInt8](repeating:0,count:4)
        CIContext().render(result,toBitmap:&pixel,rowBytes:4,bounds:CGRect(x:0,y:0,width:1,height:1),
                           format:.RGBA8,colorSpace:CGColorSpace(name:CGColorSpace.sRGB))
        XCTAssertTrue((50...200).contains(Int(pixel[0])))
        let render = RenderCoordinator(library:library,project:p,playback:playback)
        let originalDigest = try ArtifactStorage.digest(url).1
        var staged:URL?
        render.stageObserver = { [weak render] stage in
            if stage == .encoding {
                staged = render?.activeJob?.stagingDirectory
                render?.cancel()
            }
        }
        let cancelled = await render.export(test:false)
        XCTAssertNil(cancelled)
        XCTAssertEqual(render.lastOutcome,.cancelled)
        XCTAssertFalse(FileManager.default.fileExists(atPath:try XCTUnwrap(staged).path))
        render.stageObserver = nil
        let published = await render.export(test:false)
        let file = try XCTUnwrap(published,render.status)
        defer { try? FileManager.default.removeItem(at:file.deletingLastPathComponent()) }
        let before = try await mean(url)
        let after = try await mean(file)
        print("LCUT031 first-frame luma source=\(before) filtered=\(after)")
        XCTAssertLessThan(after,before-10)
        XCTAssertEqual(render.completedJob?.recipe.effects,p.effects)
        XCTAssertEqual(try ArtifactStorage.digest(url).1,originalDigest)
        XCTAssertEqual(HEVCQualification.audit,baseline)
    }
}
