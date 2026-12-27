import Foundation

/// Separate from Exports. Retain evidence, never failed video bytes.
struct ProcessingFailure: Codable, Sendable {
    enum Origin: String, Codable, Sendable {
        case appleFramework
        case applicationAdapter
        case artifactValidation
        case legacyBackend
        case processing
    }

    let outcome: String
    let origin: Origin
    let build: String
    let system: String
    let stage: String
    let message: String
    let job: RenderJob
    let audit: String
    let validation: ArtifactValidationReport?
    let observed: SourceDescriptor?
    let nativeExecutionFailure: NativeExecutionFailure?

    func save() throws -> URL {
        let folder = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask,
                                                  appropriateFor: nil, create: true)
            .appendingPathComponent("Processing Reports", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("failed-\(job.id.uuidString).json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: url, options: .atomic)
        return url
    }
}
