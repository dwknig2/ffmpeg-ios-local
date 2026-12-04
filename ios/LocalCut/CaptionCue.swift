import Foundation

struct CaptionCue: Codable, Identifiable, Equatable {
    var id: UUID
    var start: Double
    var end: Double
    var text: String

    init(id: UUID = UUID(), start: Double, end: Double, text: String) {
        self.id = id
        self.start = start
        self.end = end
        self.text = text
    }
}

enum SRTDocument {
    static func text(from cues: [CaptionCue]) -> String {
        cues.sorted { $0.start < $1.start }.enumerated().map { index, cue in
            "\(index + 1)\n\(timestamp(cue.start)) --> \(timestamp(cue.end))\n\(cue.text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n"))"
        }.joined(separator: "\n\n") + (cues.isEmpty ? "" : "\n")
    }

    private static func timestamp(_ seconds: Double) -> String {
        let safeSeconds = seconds.isFinite ? min(Double(Int.max / 1000), max(0, seconds)) : 0
        let milliseconds = Int((safeSeconds * 1000).rounded())
        let hours = milliseconds / 3_600_000
        let minutes = (milliseconds / 60_000) % 60
        let seconds = (milliseconds / 1_000) % 60
        let remainder = milliseconds % 1_000
        return String(format: "%02d:%02d:%02d,%03d", hours, minutes, seconds, remainder)
    }
}
