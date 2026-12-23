import AVFoundation
import CoreImage
import XCTest
@testable import LocalCut

@MainActor
final class PlatformTests: XCTestCase {
    func testTransactionRollbackTypedParametersAndHistory() throws {
        let project = EditingProject()
        let id = UUID()
        defer { UserDefaults.standard.removeObject(forKey:"LocalCut.editRecipe.v1." + id.uuidString) }
        project.load(for:id,duration:1)
        project.exportEngine = "Apple"
        let stack = try ProcessingAPI.transaction([
            "ci add CIExposureAdjust inputEV=0.8","stack duplicate $last","set 2 inputEV -0.4",
            "stack move 2 1","ci add CITemperatureAndTint inputNeutral=6100,12"
        ],initial:[])
        XCTAssertEqual(stack.first?.values["inputEV"],[-0.4])
        XCTAssertNotEqual(stack[0].id,stack[1].id)
        project.effects = stack
        XCTAssertThrowsError(try ProcessingAPI.transaction(["stack clear","ci add CIBogus"],initial:project.effects))
        XCTAssertEqual(project.effects,stack)
        project.bypass = true
        XCTAssertTrue(RenderJob.Recipe(project:project).effects?.isEmpty == true)
        project.undo()
        XCTAssertFalse(project.bypass)
        project.redo()
        XCTAssertTrue(project.bypass)
        project.undo()
        let bad = FilterStep(name:"CINotInstalled")
        var imported = project.document()
        imported.effects = stack + [bad]
        let decoded = try ProcessingRecipe.read(imported.data())
        XCTAssertThrowsError(try RuntimeFilters.validate(decoded.effects ?? []))
        let repaired = try ProcessingAPI.edit("stack disable " + bad.id.uuidString,steps:decoded.effects ?? [])
        XCTAssertEqual(repaired.last?.enabled,false)
        XCTAssertEqual(Array(repaired.dropLast()),stack)
        XCTAssertThrowsError(try ProcessingAPI.edit("set 3 inputNeutral 2000",steps:stack))
        XCTAssertThrowsError(try ProcessingAPI.edit("ci add CIExposureAdjust badKey=1",steps:stack))
        let affine = try ProcessingAPI.edit("ci add CIAffineTransform inputTransform=1,0,0,1,2,3",steps:[])
        XCTAssertEqual(affine.count,1)
        XCTAssertThrowsError(try ProcessingAPI.edit("set 1 inputTransform 0,0,0,0,0,0",steps:affine))
        print("LCUT031 catalog=\(RuntimeFilters.all.count) adapters=\(RuntimeFilters.all.filter { $0.limitation == nil }.count)")
    }

    func testPortableJobAndFrameProbe() async throws {
        let playback = PlaybackController()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:folder) }
        let library = MediaLibraryStore(playback:playback,storage:folder)
        let project = EditingProject()
        let studio = StudioCompositionRoot(playback:playback,library:library,project:project,captions:CaptionStore())
        let url = try XCTUnwrap(Bundle(for:Self.self).url(forResource:"variable22",withExtension:"mp4"))
        await studio.importFile(url)
        await studio.capabilities.waitForChecks()
        XCTAssertEqual(project.exportEngine,"Apple")
        func example(_ name:String,_ type:String) throws -> Data {
            try Data(contentsOf:XCTUnwrap(Bundle(for:Self.self).url(forResource:name,withExtension:type)))
        }
        let demo = try ProcessingRecipe.read(example("lowlight","json")).rebased(to:project.duration)
        _ = try ProcessingAPI.plan(demo,studio:studio)
        let steps = try ProcessingAPI.transaction(String(decoding:example("lowlight","txt"),as:UTF8.self)
            .split(whereSeparator: \.isNewline).dropFirst().dropLast().map(String.init),initial:[])
        XCTAssertEqual(steps.map(\.name),demo.effects?.map(\.name))
        XCTAssertEqual(steps.map(\.values),demo.effects?.map(\.values))
        let execution = try WorkflowRequest.decode(example("pipeline.execute","json"))
        XCTAssertEqual(execution.recipe?.effects,demo.effects)
        var thresholds = MotionSettings(method:.adaptive,cutLimit:32,confidencePercent:60,occlusionLimit:26)
        XCTAssertNoThrow(try thresholds.validate())
        thresholds.confidencePercent = -1
        XCTAssertThrowsError(try thresholds.validate())
        _ = try ProcessingAPI.run("ci add CIExposureAdjust inputEV=-1",studio:studio)
        XCTAssertEqual(project.effects.first?.values["inputEV"],[-1])
        project.effects[0].values["inputEV"] = [-2]
        guard case .message(let value) = try ProcessingAPI.run("get 1 inputEV",studio:studio) else {
            return XCTFail("Expected shared value")
        }
        XCTAssertEqual(try JSONDecoder().decode([Double].self,from:Data(value.utf8)),[-2])
        let request = WorkflowRequest(version:1,id:UUID(),method:.resolve,recipe:project.document())
        let copy = try WorkflowRequest.decode(JSONEncoder().encode(request))
        XCTAssertEqual(request.id,copy.id)
        let document = try XCTUnwrap(copy.recipe)
        let plan = try ProcessingAPI.plan(document,studio:studio)
        XCTAssertEqual(plan.target,.apple)
        XCTAssertTrue(plan.mappings.contains { $0.adapter == .coreImage })
        let pair = try await FrameStudy.read(url:url,time:.zero,settings:studio.livePreview.currentSettings,limit:480)
        XCTAssertEqual(pair.pts,.zero)
        XCTAssertNotNil(pair.next)
        XCTAssertNotEqual(pair.beforeStats,pair.afterStats)
        XCTAssertEqual(pair.histogram.reduce(0,+),pair.after.width*pair.after.height)
        let other = try XCTUnwrap(Bundle(for:Self.self).url(forResource:"fractional22",withExtension:"mp4"))
        await studio.importFile(other)
        await studio.capabilities.waitForChecks()
        let transferred = document.rebased(to:project.duration)
        XCTAssertEqual(transferred.end,project.duration)
        _ = try ProcessingAPI.plan(transferred,studio:studio)
        project.install(transferred,origin:.imported)
        XCTAssertEqual(project.effects,document.effects)
        XCTAssertEqual(project.origins["effects"],.imported)
        let different = WorkflowRequest(version:9,id:UUID(),method:.execute)
        XCTAssertThrowsError(try WorkflowRequest.decode(JSONEncoder().encode(different)))
        let hardware = try await HardwareInventory.inspect(width:320,height:192)
        XCTAssertEqual(hardware.sessions.count,2)
        print("LCUT031 hardware " + hardware.sessions.map { "\($0.codec):\($0.status)/\($0.properties.count)" }.joined(separator:" "))
    }
}
