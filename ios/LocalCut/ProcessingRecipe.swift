import Foundation

/// No framework instances, file paths or executable closures in the shared stack.
struct FilterStep: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    let name: String
    var enabled = true
    var values: [String:[Double]] = [:]
}

struct FilterDefinition: Codable, Sendable, Identifiable {
    enum Kind: String, Codable { case scalar, integer, toggle, angle, position, vector, color, image, affine, distance, unsupported }
    struct Input: Codable, Identifiable {
        let id: String
        let kind: Kind
        let type: String
        let nativeClass: String
        let units: String
        let initial: [Double]
        let min, max, sliderMin, sliderMax: Double?
    }
    let id: String
    let title: String
    let categories: [String]
    let summary: String
    let adapter: String
    let framework: String
    let extent: String
    let classification: String
    let preview: Bool
    let export: Bool
    let requirements: [String]
    let inputs: [Input]
    let limitation: String?
    var status: String { limitation ?? "Experimental · fixed canvas" }
}

/// Portable document. Preserve v1 per-media keys and restore their inactive profile.
enum SettingOrigin: String, Codable, Sendable {
    case source, appDefault, resolved, explicit, imported, assistant
}

struct ProcessingRecipe: Codable, Sendable, Equatable {
    var version: Int? = 2
    var start, end: Double
    var crop: CropMode
    var cropPosition: Double
    var codec, exportEngine: String
    var ffmpeg: FFmpegOptions
    var inactiveProfile: EngineProfile?
    var effects: [FilterStep]?
    var writer: DevelopmentSettings?
    var bypass: Bool?
    var origins: [String:SettingOrigin]?
    var wholeSource: Bool?

    func rebased(to duration:Double) -> Self {
        var copy = self
        if wholeSource == true && start == 0 { copy.end = duration }
        return copy
    }


    static func read(_ data: Data) throws -> Self {
        guard data.count <= 524288 else { throw StudioError.message("Recipe exceeds 512 KiB.") }
        guard let raw = try JSONSerialization.jsonObject(with:data) as? [String:Any] else {
            throw StudioError.message("Recipe must be an object.")
        }
        let allowed:Set<String> = ["version","start","end","crop","cropPosition","codec","exportEngine","ffmpeg",
            "inactiveProfile","effects","writer","bypass","origins","wholeSource"]
        if let unknown = Set(raw.keys).subtracting(allowed).sorted().first {
            throw StudioError.message("Unknown recipe field " + unknown + ". Original file unchanged.")
        }
        var value = try JSONDecoder().decode(Self.self, from:data)
        guard [1,2].contains(value.version ?? 1) else { throw StudioError.message("Unsupported recipe version.") }
        value.version = 2
        let steps = value.effects ?? []
        guard Set(steps.map(\.id)).count == steps.count,
              value.writer == nil || value.exportEngine == "Apple" else {
            throw StudioError.message("Effect identifiers must be unique and a native writer can only be attached to Apple execution.")
        }
        return value
    }
    func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted,.sortedKeys]
        return try encoder.encode(self)
    }
}
