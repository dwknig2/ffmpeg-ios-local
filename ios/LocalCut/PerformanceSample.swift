import Darwin
import Foundation
import OSLog

/// One bounded summary. No media names, command lines or individual frames.
struct PerformanceSample: Codable {
    var seconds = 0.0
    var stages: [String: Double] = [:]
    var peakResidentBytes: UInt64 = 0
    var peakTemporaryBytes: Int64 = 0
    var longestMainActorGap = 0.0
    var heartbeatCount = 0
    var cancellationToCleanup: Double?

    static func residentBytes() -> UInt64 {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.stride / MemoryLayout<natural_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? UInt64(info.resident_size) : 0
    }

    static func temporaryBytes(_ directory: URL?, report: URL?) -> Int64 {
        let files = directory.flatMap { try? FileManager.default.contentsOfDirectory(at: $0,
            includingPropertiesForKeys: nil) } ?? []
        return (files + [report].compactMap { $0 }).reduce(Int64(0)) { sum, url in
            let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
            return sum + ((attributes?[.size] as? NSNumber)?.int64Value ?? 0)
        }
    }

    static func logDuration(_ name: String, from start: Double) {
        let elapsed = ProcessInfo.processInfo.systemUptime - start
        Logger(subsystem: "com.dwknig2.LocalCut", category: "Performance")
            .info("\(name, privacy: .public) seconds=\(elapsed)")
    }
}
