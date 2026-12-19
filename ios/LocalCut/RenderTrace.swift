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
        log.info("\(self.id, privacy: .public) end \(self.stage.rawValue, privacy: .public) seconds=\(elapsed)")
    }

    func native(_ event: String) {
        log.info("\(self.id, privacy: .public) \(self.stage.rawValue, privacy: .public) \(event, privacy: .public)")
    }

    func monitorScan(_ report: URL) -> Task<Void, Never> {
        let expected = stage
        return Task.detached(priority: .utility) {
            while !Task.isCancelled {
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
