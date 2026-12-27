import Foundation
import OSLog

/// Each render carries its own trace through all native services, including
/// probes owned by the artifact validator. No global UI or log callback queue.
@MainActor
final class RenderTrace {
    enum Stage: String, CaseIterable {
        case staging = "Preparing staging"
        case queue = "Waiting for native engine"
        case sourceInspection = "Inspecting source"
        case capability = "Checking capabilities"
        case sourceFrames = "Scanning source frames"
        case planning = "Resolving plan"
        case encoding = "Encoding"
        case validation = "Validating streams"
        case outputFrames = "Checking output frames"
        case integrity = "Decoding full output"
        case hashing = "Computing SHA-256"
        case sealing = "Writing provenance"
        case publication = "Publishing"
        case cleanup = "Cleaning up"
    }

    @TaskLocal static var current: RenderTrace?
    private let log = Logger(subsystem: "com.dwknig2.LocalCut", category: "Render")
    private let id: String
    private weak var owner: RenderCoordinator?
    private var sample = PerformanceSample()
    private var heartbeat: Task<Void, Never>?
    private var storage: Task<Void, Never>?
    private var directory: URL?
    private var origin = 0.0
    private var lastTick = 0.0
    private var cancelledAt: Double?
    private(set) var legacyInvocations: [String] = []

    func recordLegacyInvocation(_ kind: String) { legacyInvocations.append(kind) }

    func measure(_ job: RenderJob) {
        let folder = job.stagingDirectory
        directory = folder
        origin = ProcessInfo.processInfo.systemUptime
        lastTick = origin
        tick()
        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
                guard let self else { return }
                self.tick()
            }
        }
        storage = Task.detached(priority: .utility) { [weak self] in
            while !Task.isCancelled {
                let size = PerformanceSample.temporaryBytes(folder, report: nil)
                guard let self else { return }
                await self.observeStorage(size)
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        sample.longestMainActorGap = max(sample.longestMainActorGap, now - lastTick)
        lastTick = now
        sample.heartbeatCount += 1
        sample.peakResidentBytes = max(sample.peakResidentBytes, PerformanceSample.residentBytes())
    }

    func cancelRequested() { cancelledAt = ProcessInfo.processInfo.systemUptime }

    func observeStorage(_ bytes: Int64) {
        sample.peakTemporaryBytes = max(sample.peakTemporaryBytes, bytes)
    }

    func complete() -> PerformanceSample {
        heartbeat?.cancel()
        storage?.cancel()
        tick()
        sample.seconds = lastTick - origin
        sample.cancellationToCleanup = cancelledAt.map { lastTick - $0 }
        if let bytes = try? JSONEncoder().encode(sample) {
            let summary = String(decoding: bytes, as: UTF8.self)
            log.info("\(self.id, privacy: .public) performance \(summary, privacy: .public)")
        }
        return sample
    }

    private var stage = Stage.staging
    private var interrupted: Stage?
    private var started: TimeInterval?
    private var release: (() -> Void)?

    /// A cancelled native stage must not hand its slot to another service
    /// while its owning render removes the report, LUT and staged media.
    func afterCleanup(_ release: @escaping () -> Void) {
        precondition(self.release == nil)
        self.release = release
    }

    init(_ id: UUID, owner: RenderCoordinator) {
        self.id = id.uuidString
        self.owner = owner
    }

    func begin(_ next: Stage) throws {
        try Task.checkCancellation()
        transition(next)
        try Task.checkCancellation()
    }

    func queue(_ waiting: Bool) {
        if waiting {
            interrupted = stage
            transition(.queue)
        } else if let previous = interrupted {
            interrupted = nil
            transition(previous)
        }
    }

    func transition(_ next: Stage) {
        finish()
        stage = next
        started = ProcessInfo.processInfo.systemUptime
        log.info("\(self.id, privacy: .public) begin \(next.rawValue, privacy: .public)")
        owner?.entered(next)
    }

    func finish() {
        if stage == .cleanup {
            release?()
            release = nil
        }
        guard let started else { return }
        let elapsed = ProcessInfo.processInfo.systemUptime - started
        sample.stages[stage.rawValue, default: 0] += elapsed
        self.started = nil
        log.info("\(self.id, privacy: .public) end \(self.stage.rawValue, privacy: .public) seconds=\(elapsed)")
    }

    func native(_ event: String) {
        log.info("\(self.id, privacy: .public) \(self.stage.rawValue, privacy: .public) \(event, privacy: .public)")
    }

    func monitorScan(_ report: URL) -> Task<Void, Never> {
        let expected = stage
        let folder = directory
        return Task.detached(priority: .utility) {
            while !Task.isCancelled {
                await self.observeStorage(PerformanceSample.temporaryBytes(folder, report: report))
                if let bytes = try? report.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                    await self.updateScan(bytes, expected: expected)
                }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    private func updateScan(_ bytes: Int, expected: Stage) {
        if stage == expected { owner?.reportScan(bytes) }
    }

    func report(_ fraction: Double, during expected: Stage) {
        guard stage == expected else { return }
        owner?.report(fraction)
    }
}
