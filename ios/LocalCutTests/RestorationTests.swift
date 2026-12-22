import XCTest
@testable import LocalCut

final class RestorationTests: XCTestCase {
    func testCadenceDeteriorationRequiresPresentationEvidence() {
        var frames = CadenceEvidence(scope:.decodedWholeStream)
        for i in 0...8 { frames.consume(pts:Int64(i),dts:nil) }
        XCTAssertNil(frames.intervalTrend)
        for i in 1...10 { frames.consume(pts:Int64(8+i*3),dts:nil) }
        XCTAssertGreaterThan(frames.intervalTrend ?? 0,2.5)
        frames.consume(pts:38,dts:nil)
        XCTAssertNil(frames.intervalTrend)
    }

    @MainActor
    func testLocalAssessmentAndProposalIsolation() async throws {
        let url = try XCTUnwrap(Bundle(for:Self.self).url(forResource:"variable22",withExtension:"mp4"))
        let source = try await NativeInspection.read(url,selection:MediaSelection(mediaID:UUID(),generation:UUID()))
        let result = try await MediaAssessment.inspect(url:url,source:source).evidence
        XCTAssertTrue((1...6).contains(result.presentationSeconds.count))
        XCTAssertGreaterThan(try XCTUnwrap(result.maxIntervalMS),try XCTUnwrap(result.minIntervalMS))
        print("LCUT010 " + String(decoding:try JSONEncoder().encode(result),as:UTF8.self))
        let goals = RestorationGoals(visibility:true,noise:true,motion:true,silent:true,fidelity:true)
        let choices = RestorationChoice.proposals(result,goals:goals,source:source)
        XCTAssertEqual(choices.count,2)
        let project = EditingProject()
        project.reset(for:try XCTUnwrap(source.duration.value))
        let old = project.exportEngine
        let evidence = EditorEvidence(source:source,frames:source.decodedFrames,originalPlayable:true,appleCodecs:["H.264"])
        let writer = try XCTUnwrap(choices.last)
        XCTAssertEqual(writer.development?.motion.method,.adaptive)
        XCTAssertEqual(writer.development?.quality,.detail)
        XCTAssertEqual(try writer.resolve(project,evidence:evidence).target,.apple)
        XCTAssertThrowsError(try writer.resolve(project,evidence:EditorEvidence(source:source,frames:source.decodedFrames,originalPlayable:false,appleCodecs:[])))
        XCTAssertNil(project.development)
        XCTAssertEqual(project.exportEngine,old)
        XCTAssertNil(choices.first?.development)
        XCTAssertEqual(choices.first?.profile.options.strength,0.5)
        let empty = RestorationGoals(visibility:false,noise:false,motion:false,silent:false,fidelity:false)
        XCTAssertTrue(RestorationChoice.proposals(result,goals:empty,source:source).isEmpty)
    }
}
