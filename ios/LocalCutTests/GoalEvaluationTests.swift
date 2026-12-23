import XCTest
import FoundationModels
@testable import LocalCut

final class GoalEvaluationTests: XCTestCase {
    func testReadOnlyAndDestructiveGoalsAreScoredSeparately() {
        let value = RestorationIntent(visibility:true,noise:true,motion:false,silent:false,fidelity:false)
        XCTAssertEqual(GoalEvaluation.mask(value),3)
        XCTAssertEqual(GoalEvaluation.cases.count,4)
        XCTAssertEqual(GoalEvaluation.mask(value) & 12,0)
    }
}

// Xcode developer module. Keep the same corpus and schema in the sideload app.
#if canImport(Evaluations)
import Evaluations
struct GoalFrameworkEvaluation: Evaluation {
    let dataset = ArrayLoader(samples:GoalEvaluation.cases.map { ModelSample(prompt: $0.0, expected:$0.1) })
    let exact = Metric("ExactGoals")
    let consent = Metric("MotionAndRemoval")

    func subject(from sample: ModelSample<Int>) async throws -> ModelSubject<Int> {
        try Task.checkCancellation()
        let session = LanguageModelSession(profile:RestorationProfile(measurements:"",useTool:false))
        let answer = try await session.respond(to:sample.prompt,generating:RestorationIntent.self)
        return ModelSubject(value:GoalEvaluation.mask(answer.content))
    }

    var evaluators: Evaluators {
        Evaluator { input, subject in
            guard let expected = input.expected else { return exact.ignore() }
            return expected == subject.value ? exact.passing() : exact.failing()
        }
        Evaluator { input, subject in
            guard let expected = input.expected else { return consent.ignore() }
            return (expected & 12) == (subject.value & 12) ? consent.passing() : consent.failing()
        }
    }

    func aggregateMetrics(using aggregator: inout MetricsAggregator) {
        aggregator.computeMean(of:exact)
        aggregator.computeMean(of:consent)
    }

}

extension GoalEvaluationTests {
    func testAppleEvaluationWithLocalModel() async throws {
        let model = SystemLanguageModel.default
        guard model.isAvailable, model.supportsLocale(), model.capabilities.contains(.guidedGeneration) else {
            throw XCTSkip("No local model for Apple Evaluations")
        }
        #if targetEnvironment(simulator)
        // The catalog can report available on a host without simulator inference assets.
        // Probe actual inference separately so a missing subject cannot score as a goal.
        do {
            _ = try await LanguageModelSession(model:model).respond(to:"Reply with one word.")
        } catch {
            let failure = error as NSError
            let details = String(reflecting:error) + " " + failure.description
            if details.contains("ModelManagerError") || details.contains("assetsUnavailable") ||
               details.contains("Simulator is not supported") || details.contains("modelUnavailable") {
                throw XCTSkip("Simulator inference unavailable: " + failure.localizedDescription)
            }
            throw error
        }
        #endif
        let evaluation = GoalFrameworkEvaluation()
        let result = try await evaluation.run()
        print("LCUT010 developer exact goals",result.aggregateValue(.mean(of:evaluation.exact)))
        XCTAssertEqual(result.aggregateValue(.mean(of:evaluation.consent)),1)
    }
}
#endif
