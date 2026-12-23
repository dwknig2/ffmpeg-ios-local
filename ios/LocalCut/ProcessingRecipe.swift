import Foundation

/// No framework instances, file paths or executable closures in the shared stack.
struct FilterStep: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    let name: String
    var enabled = true
    var values: [String:[Double]] = [:]
}

struct FilterDefinition: Codable, Sendable, Identifiable {
    enum Kind: String, Codable { case scalar, integer, toggle, angle, position, vector, color, image, unsupported }
    struct Input: Codable, Identifiable {
        let id: String
        let kind: Kind
        let type: String
        let initial: [Double]
        let min, max, sliderMin, sliderMax: Double?
    }
    let id: String
    let title: String
    let inputs: [Input]
    let limitation: String?
    var status: String { limitation ?? "Experimental · fixed canvas" }
}

/// Portable document. Preserve v1 per-media keys and restore their inactive profile.
struct ProcessingRecipe: Codable, Sendable {
    var version: Int? = 2
    var start, end: Double
    var crop: CropMode
    var cropPosition: Double
    var codec, exportEngine: String
    var ffmpeg: FFmpegOptions
    var inactiveProfile: EngineProfile?
    var effects: [FilterStep]?
    var writer: DevelopmentSettings?

    static func read(_ data: Data) throws -> Self {
        guard data.count <= 524288 else { throw StudioError.message("Recipe exceeds 512 KiB.") }
        var value = try JSONDecoder().decode(Self.self, from:data)
        guard [1,2].contains(value.version ?? 1) else { throw StudioError.message("Unsupported recipe version.") }
        value.version = 2
        let steps = value.effects ?? []
        guard steps.count <= 24, Set(steps.map(\.id)).count == steps.count,
              value.writer == nil || value.exportEngine == "Apple" else {
            throw StudioError.message("Expect at most 24 unique steps and a native writer only on Apple.")
        }
        return value
    }
    func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted,.sortedKeys]
        return try encoder.encode(self)
    }
}
