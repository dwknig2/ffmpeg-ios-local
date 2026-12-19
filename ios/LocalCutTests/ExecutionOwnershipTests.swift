import XCTest
@testable import LocalCut

@MainActor
final class ExecutionOwnershipTests: XCTestCase {
    // Wait for a specific transition. The clock is only a deadlock guard.
    private func until(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while !condition() {
            guard ContinuousClock.now < deadline else {
                throw StudioError.message("Timed out waiting for worker transition")
            }
            await Task.yield()
        }
    }

    func testReadOnlyPreparationCancelsWithoutCallbackAndIgnoresLateDuplicates() async throws {
        var callback: ((Result<Bool, Error>) -> Void)?
        let task = Task { try await ApplePreparation<Bool>().value { callback = $0 } }
        try await until { callback != nil }
        task.cancel()
        do { _ = try await task.value; XCTFail("Expected cancellation") } catch is CancellationError {}
        callback?(.success(true))
        callback?(.failure(CancellationError()))
        let retried = try await ApplePreparation<Bool>().value { $0(.success(true)) }
        XCTAssertTrue(retried)
    }

    func testCancelledNativeSlotHeldThroughRenderCleanup() async throws {
        let runner = ControlledRunner()
        let svc = FFmpegService(runner: runner)
        let other = FFmpegService(runner: runner)
        let playback = PlaybackController()
        let renderer = RenderCoordinator(library: MediaLibraryStore(playback: playback), project: EditingProject(), playback: playback)
        let trace = RenderTrace(UUID(), owner: renderer)
        let first = Task {
            try await RenderTrace.$current.withValue(trace) { try await svc.execute(["one"]) }
        }
        try await until { runner.calls.count == 1 }
        let second = Task { try await other.execute(["two"]) }
        try await until { other.isQueued }
        svc.cancel()
        runner.calls[0].finish(255, "")
        do { try await first.value; XCTFail("Expected cancellation") } catch is CancellationError {}
        trace.transition(.cleanup)
        XCTAssertTrue(other.isQueued)
        trace.finish()
        try await until { runner.calls.count == 2 }
        runner.calls[1].finish(0, "")
        try await second.value
    }

    func testMidDigestCancellationStopsBeforeSecondChunk() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try Data(repeating: 0, count: 3 * 1_048_576).write(to: file)
        let digest = Task.detached {
            var updates = 0
            do {
                _ = try ArtifactStorage.digest(file) { _ in
                    updates += 1
                    withUnsafeCurrentTask { $0?.cancel() }
                }
                return -1
            } catch is CancellationError { return updates }
        }
        let updates = try await digest.value
        XCTAssertEqual(updates, 1)
        _ = try ArtifactStorage.digest(file)
    }

    func testActiveProbeInterruptsBeforeEndOfFiniteInputAndReleasesWorker() async throws {
        let report = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: report) }
        // Exercise the production compact report shape. A PTS-only CSV can
        // buffer thousands of frames before the first observable write.
        let service = FFmpegService(runner: NativeFFmpegRunner(.scan))
        let task = Task {
            try await service.execute(["-v", "error", "-f", "lavfi", "-i", "testsrc2=size=320x180:rate=60:duration=1800",
                                       "-show_frames", "-show_entries", "frame=stream_index,pts,pkt_dts,duration,color_transfer,color_primaries,color_space,color_range,pix_fmt",
                                       "-of", "compact=p=0:nk=0", "-o", report.path])
        }
        do {
            try await until {
                let attributes = try? FileManager.default.attributesOfItem(atPath: report.path)
                return ((attributes?[.size] as? NSNumber)?.intValue ?? 0) > 0
            }
        } catch {
            task.cancel()
            do { try await task.value }
            catch is CancellationError {}
            catch { throw error }
            throw error
        }
        task.cancel()
        do { try await task.value; XCTFail("Expected cancellation") } catch is CancellationError {}
        let lines = try String(contentsOf: report, encoding: .utf8).split(separator: "\n")
        XCTAssertGreaterThan(lines.count, 0)
        XCTAssertLessThan(lines.count, 108000, "Cancelled probe still decoded every frame")
        try await FFmpegService().execute(["-hide_banner", "-version"])
    }

    func testMissingCallbackRequiresIndependentTerminationBeforeRetry() async throws {
        let runner = ControlledRunner()
        let svc = FFmpegService(runner: runner)
        let other = FFmpegService(runner: runner)
        let first = Task { try await svc.execute(["one"]) }
        try await until { runner.calls.count == 1 }
        svc.cancel()
        let second = Task { try await other.execute(["two"]) }
        try await until { other.isQueued }
        svc.reconcileWorker()
        XCTAssertEqual(runner.calls.count, 1)
        runner.terminal[1] = 255
        svc.reconcileWorker()
        do { try await first.value; XCTFail("Expected cancellation") } catch is CancellationError {}
        try await until { runner.calls.count == 2 }
        runner.calls[0].finish(0, "late")
        runner.terminal[2] = 0
        other.reconcileWorker()
        try await second.value
        XCTAssertEqual(runner.cancelled, [1])
    }

    func testRealEncoderAllowsMainActorCancellationDuringProgressAndRetry() async throws {
        let service = FFmpegService()
        var heartbeat = false
        do {
            try await service.execute(["-v", "info", "-re", "-f", "lavfi", "-i", "testsrc2=size=96x64:rate=24",
                                       "-t", "20", "-f", "null", "-"], progress: { seconds in
                guard seconds > 0, !heartbeat else { return }
                heartbeat = true
                service.cancel()
            })
            XCTFail("Encoder completed before cancellation")
        } catch is CancellationError {}
        XCTAssertTrue(heartbeat)
        try await service.execute(["-hide_banner", "-version"])
    }

    func testQueuedCancellationNeverStartsOrCancelsAnotherSession() async throws {
        let runner = ControlledRunner()
        let first = FFmpegService(runner: runner)
        let queued = FFmpegService(runner: runner)
        let last = FFmpegService(runner: runner)
        let current = Task { try await first.execute(["first"]) }
        try await until { runner.calls.count == 1 }
        let waiting = Task { try await queued.execute(["queued"]) }
        try await until { queued.isQueued }
        let next = Task { try await last.execute(["last"]) }
        try await until { last.isQueued }
        waiting.cancel()
        try await until { !queued.isQueued }
        do {
            try await waiting.value
            XCTFail("Cancelled waiter succeeded")
        } catch is CancellationError {}
        XCTAssertEqual(runner.calls.map { $0.arguments }, [["first"]])
        XCTAssertTrue(runner.cancelled.isEmpty)
        runner.calls[0].finish(0, "")
        try await current.value
        try await until { runner.calls.count == 2 }
        XCTAssertEqual(runner.calls[1].arguments, ["last"])
        runner.calls[1].finish(0, "")
        try await next.value
    }

    func testRunningCancellationRetainsSlotAndRejectsCallbacksAfterRetry() async throws {
        let runner = ControlledRunner()
        let service = FFmpegService(runner: runner)
        let other = FFmpegService(runner: runner)
        var logs: [String] = []
        var times: [Double] = []
        let current = Task {
            try await service.execute(["first"], log: { logs.append($0) }, progress: { times.append($0) })
        }
        try await until { runner.calls.count == 1 }
        let old = runner.calls[0]
        old.log("active")
        old.progress(1)
        service.cancel()
        service.cancel()
        XCTAssertEqual(runner.cancelled, [1])
        let next = Task { try await other.execute(["second"]) }
        try await until { other.isQueued }
        old.log("cancelled")
        old.progress(2)
        old.finish(0, "")
        do {
            try await current.value
            XCTFail("Cancelled session succeeded")
        } catch is CancellationError {}
        try await until { runner.calls.count == 2 }
        runner.calls[1].finish(0, "")
        try await next.value

        let retry = Task {
            try await service.execute(["retry"], log: { logs.append($0) }, progress: { times.append($0) })
        }
        try await until { runner.calls.count == 3 }
        old.log("late")
        old.progress(3)
        old.finish(1, "duplicate")
        runner.calls[2].log("retry")
        runner.calls[2].progress(4)
        runner.calls[2].finish(0, "")
        try await retry.value
        XCTAssertEqual(logs, ["active", "retry"])
        XCTAssertEqual(times, [1, 4])
    }

    func testCaptionSelectionChangeRejectsStaleStatusAndPersistence() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let worker = ControlledTranscriber()
        let captions = CaptionStore(storage: folder, makeTranscriber: { worker })
        let first = UUID()
        let other = UUID()
        captions.load(for: first)
        let task = Task { await captions.generate(from: folder.appendingPathComponent("a.mov")) }
        try await until { worker.pending != nil }
        captions.load(for: other)
        captions.load(for: first)
        let status = captions.status
        try await until { worker.cancellations == 1 }
        worker.message?("stale status")
        worker.complete("stale cue")
        await task.value
        XCTAssertEqual(captions.status, status)
        XCTAssertFalse(captions.isGenerating)
        XCTAssertTrue(captions.cues.isEmpty)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    func testCaptionCancelThenRetryIgnoresPreviousAttempt() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let worker = ControlledTranscriber()
        let captions = CaptionStore(storage: folder, makeTranscriber: { worker })
        let id = UUID()
        let source = folder.appendingPathComponent("a.mov")
        captions.load(for: id)
        let task = Task { await captions.generate(from: source) }
        try await until { worker.pending != nil }
        let oldMessage = try XCTUnwrap(worker.message)
        captions.cancelGeneration()
        captions.cancelGeneration()
        try await until { worker.cancellations == 1 }
        worker.complete("cancelled cue")
        await task.value
        XCTAssertEqual(captions.status, "Caption generation cancelled.")
        XCTAssertTrue(captions.cues.isEmpty)
        let retry = Task { await captions.generate(from: source) }
        try await until { worker.pending != nil }
        worker.message?("retry")
        oldMessage("late")
        XCTAssertEqual(captions.status, "retry")
        worker.complete("new cue")
        await retry.value
        let saved = captions.status
        worker.message?("after completion")
        XCTAssertEqual(captions.status, saved)
        let reloaded = CaptionStore(storage: folder)
        reloaded.load(for: id)
        XCTAssertEqual(reloaded.cues.map { $0.text }, ["new cue"])
    }
}

@MainActor
private final class ControlledRunner: FFmpegRunning {
    struct Call {
        let arguments: [String]
        let log: (String) -> Void
        let progress: (Double) -> Void
        let finish: (Int32, String) -> Void
    }
    var calls: [Call] = []
    var terminal: [Int64: Int32] = [:]
    func poll(_ session: Int64, cancelling: Bool) -> (Int32, String)? {
        terminal.removeValue(forKey: session).map { ($0, "") }
    }

    var cancelled: [Int64] = []

    func start(_ arguments: [String], log: @escaping (String) -> Void,
               progress: @escaping (Double) -> Void,
               completion: @escaping (Int32, String) -> Void) -> Int64 {
        calls.append(Call(arguments: arguments, log: log, progress: progress, finish: completion))
        return Int64(calls.count)
    }
    func cancel(_ session: Int64) { cancelled.append(session) }
}

@MainActor
private final class ControlledTranscriber: CaptionTranscribing {
    var pending: CheckedContinuation<[CaptionCue], Never>?
    var message: ((String) -> Void)?
    var cancellations = 0
    func cancel() async { cancellations += 1 }
    func transcribe(sourceURL: URL, status: @escaping (String) -> Void) async throws -> [CaptionCue] {
        message = status
        return await withCheckedContinuation { pending = $0 }
    }
    func complete(_ text: String) {
        let result = pending
        pending = nil
        result?.resume(returning: [CaptionCue(start: 0, end: 1, text: text)])
    }
}
