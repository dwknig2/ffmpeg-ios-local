import Foundation

/// Menus project the saved argument text, so manual edits and menu selections
/// cannot drift apart or apply the same option twice.
enum ExpertOption {
    case inputRate, decoderThreads, generatePTS, rotation, outputRate

    private var flags: [String] {
        switch self {
        case .inputRate: return ["-r", "-r:v"]
        case .outputRate: return ["-r"]
        case .decoderThreads: return ["-threads", "-threads:v"]
        case .generatePTS: return ["-fflags"]
        case .rotation: return ["-noautorotate"]
        }
    }

    private var key: WritableKeyPath<FFmpegOptions, String> {
        self == .outputRate ? \.custom : \.customInput
    }

    private func locate(in options: FFmpegOptions) throws -> (Range<String.Index>, String)? {
        let tokens = try FFmpegOptions.tokensWithRanges(options[keyPath: key])
        let output = self == .outputRate
        if output { try FFmpegOptions.validateCustomOutput(tokens.map(\.value)) }
        else { _ = try options.inputArguments() }
        var found: (Range<String.Index>, String)?
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            let isSwitch = output ? FFmpegOptions.outputSwitches.contains(token.value) : token.value == "-noautorotate"
            let last = isSwitch ? index : index + 1
            guard last < tokens.count else { throw StudioError.message("Complete the manual option first.") }
            if flags.contains(token.value) {
                guard found == nil else { throw StudioError.message("Resolve duplicate options in the text first.") }
                found = (token.range.lowerBound..<tokens[last].range.upperBound, tokens[last].value)
            }
            index = last + 1
        }
        return found
    }

    func value(in options: FFmpegOptions) throws -> String? {
        try locate(in: options)?.1
    }

    func setting(_ value: String?, in options: FFmpegOptions) throws -> FFmpegOptions {
        var updated = options
        let newText = value.map { self == .rotation ? flags[0] : flags[0] + " " + $0 } ?? ""
        if let (range, _) = try locate(in: options) {
            updated[keyPath: key].replaceSubrange(range, with: newText)
        } else if !newText.isEmpty {
            if !updated[keyPath: key].isEmpty { updated[keyPath: key] += " " }
            updated[keyPath: key] += newText
        }
        _ = try locate(in: updated)
        return updated
    }
}

enum ExpertPreset: String, CaseIterable {
    case highQuality = "H.264 high quality · video only"
    case h264 = "H.264 with AAC"
    case h264Silent = "H.264 video only"
    case hevc = "HEVC with AAC"
    case hevcSilent = "HEVC video only"

    var arguments: String {
        switch self {
        case .highQuality: return "-c:v libx264 -preset slow -crf 16 -an"
        case .h264: return "-c:v libx264 -c:a aac"
        case .h264Silent: return "-c:v libx264 -an"
        case .hevc: return "-c:v libx265 -tag:v hvc1 -c:a aac"
        case .hevcSilent: return "-c:v libx265 -tag:v hvc1 -an"
        }
    }
}
