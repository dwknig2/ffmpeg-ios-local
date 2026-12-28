import Foundation

struct MediaColor: Codable, Sendable {
    enum Primaries: String, Codable, Sendable { case bt709, bt2020, smpte432 }
    enum Transfer: String, Codable, Sendable { case bt709, linear, iec61966_2_1 = "iec61966-2-1", smpte2084, arib_std_b67 = "arib-std-b67" }
    enum Matrix: String, Codable, Sendable { case bt709, bt2020nc, bt2020c, gbr }
    enum Range: String, Codable, Sendable { case tv, pc }
    enum Classification: String, Codable, Sendable { case sdr, pq, hlg, unknown, contradictory }
    let primaries: Evidence<Primaries>
    let transfer: Evidence<Transfer>
    let matrix: Evidence<Matrix>
    let range: Evidence<Range>
    let pixelFormat: Evidence<String>
    let bitDepth: Evidence<Int>
    let chroma: Evidence<String>
    let mastering: Evidence<[String: String]>
    let contentLight: Evidence<[String: String]>
    let dynamicMetadataDetected: Bool
    let unrecognizedTags: [String: String]

    init(stream: SourceDescriptor.Stream) {
        primaries = stream.primaries.value.flatMap(Primaries.init(rawValue:)).map(Evidence.observed) ?? .unknown
        transfer = stream.transfer.value.flatMap(Transfer.init(rawValue:)).map(Evidence.observed) ?? .unknown
        matrix = stream.matrix.value.flatMap(Matrix.init(rawValue:)).map(Evidence.observed) ?? .unknown
        range = stream.range.value.flatMap(Range.init(rawValue:)).map(Evidence.observed) ?? .unknown
        var unsupported: [String: String] = [:]
        for (key, raw, recognized) in [("primaries", stream.primaries.value, primaries.value != nil),
                                      ("transfer", stream.transfer.value, transfer.value != nil),
                                      ("matrix", stream.matrix.value, matrix.value != nil),
                                      ("range", stream.range.value, range.value != nil)] {
            if let raw, !recognized, !["unknown", "unspecified", "reserved"].contains(raw) { unsupported[key] = raw }
        }
        unrecognizedTags = unsupported
        pixelFormat = stream.pixelFormat
        bitDepth = stream.bitDepth
        switch stream.pixelFormat.value ?? "" {
        case let format where format.contains("420") || ["nv12", "p010le"].contains(format): chroma = .inferred("4:2:0")
        case let format where format.contains("422"): chroma = .inferred("4:2:2")
        case let format where format.contains("444") || format.hasPrefix("gbr"): chroma = .inferred("4:4:4")
        default: chroma = .unknown
        }
        func metadata(_ name: String) -> Evidence<[String: String]> {
            guard let entry = stream.sideData.value?.first(where: { $0.hasPrefix(name) }) else { return .unknown }
            let pairs = entry.split(separator: " ").compactMap { part -> (String, String)? in
                let parts = part.split(separator: "=", maxSplits: 1)
                return parts.count == 2 ? (String(parts[0]), String(parts[1])) : nil
            }
            return .observed(Dictionary(pairs, uniquingKeysWith: { _, last in last }))
        }
        mastering = metadata("Mastering display metadata")
        contentLight = metadata("Content light level metadata")
        dynamicMetadataDetected = stream.sideData.value?.contains { value in
            let text = value.lowercased()
            return text.contains("dovi") || text.contains("dolby") || text.contains("2094") || text.contains("dynamic hdr")
        } ?? false
    }
    var classification: Classification {
        if transfer.value == .smpte2084 || transfer.value == .arib_std_b67 {
            if let depth = bitDepth.value, depth < 10 { return .contradictory }
            if let p = primaries.value, p != .bt2020 { return .contradictory }
            return transfer.value == .smpte2084 ? .pq : .hlg
        }
        guard primaries.value != nil, transfer.value != nil, matrix.value != nil else { return .unknown }
        return .sdr
    }
}

enum OutputColorPolicy: String, Codable, Sendable, CaseIterable {
    case preserve = "Preserve source color"
    case sdr709 = "Rec.709 SDR"
    case interpret709 = "Interpret unknown as Rec.709 SDR"
    case toneMapPQ1000 = "PQ to SDR · 1000 nit Reinhard"
    case hdrPQ = "BT.2020 PQ · HEVC Main10"
    case hdrHLG = "BT.2020 HLG · HEVC Main10"
}

struct ColorExecution: Codable, Sendable, Equatable {
    let policy: OutputColorPolicy
    let inputRange: String
    let pixelFormat: String
    let primaries: String
    let transfer: String
    let matrix: String
    let range: String
    let profile: String?
    let conversion: String?
    let mastering: [String: String]?
    let contentLight: [String: String]?
    let limitations: [String]

    static func resolve(source: MediaColor, policy: OutputColorPolicy, backend: RenderJob.Backend,
                        options: FFmpegOptions, hardware: VideoToolboxEvidence? = nil) throws -> Self {
        func reject(_ reason: String) -> StudioError { .message("Color policy: " + reason) }
        if backend == .apple { return try resolveApple(source: source, policy: policy) }
        guard source.classification != .contradictory else { throw reject("Contradictory source metadata requires correction before export.") }
        guard source.unrecognizedTags.isEmpty else { throw reject("Known source color tags are unsupported; they cannot be interpreted as missing metadata.") }
        let hdr = source.classification == .pq || source.classification == .hlg
        if source.dynamicMetadataDetected { throw reject("Dolby Vision/HDR10+ preservation is not qualified.") }
        if backend == .apple && (hdr || (source.bitDepth.value ?? 8) > 8) {
            throw reject("Apple composition produces 8-bit SDR. Use Motion, quality & audio to choose the matching Main10 writer or explicit PQ tone mapping.")
        }
        if backend == .ffmpeg && options.encoder == "VideoToolbox" {
            guard hardware?.codec == options.codec, hardware?.supportsLimited709 == true,
                  !hdr, source.bitDepth.value == 8, !(policy == .preserve && source.range.value == .pc) else {
                throw reject("VideoToolbox requires a successful local limited-range Rec.709 probe for this codec. Select software explicitly if unavailable.")
            }
        }
        if !hdr && (source.mastering.value != nil || source.contentLight.value != nil) {
            throw reject("Cannot discard HDR side data when source transfer is missing or contradictory.")
        }
        if source.bitDepth.value == 10 && policy != .toneMapPQ1000 &&
            (source.chroma.value != "4:2:0" || options.hasColorSensitiveEffects) {
            throw reject("10-bit export requires 4:2:0 input and no unqualified cleanup or resize filters.")
        }
        if policy == .preserve && source.chroma.value != "4:2:0" {
            throw reject("Source chroma format is not qualified for preservation.")
        }
        if policy == .interpret709 {
            guard !hdr, source.bitDepth.value == 8, source.primaries.value == nil || source.primaries.value == .bt709, source.transfer.value == nil || source.transfer.value == .bt709, source.matrix.value == nil || source.matrix.value == .bt709 else { throw reject("SDR interpretation cannot discard known HDR or high bit depth.") }
            return Self(policy: policy, inputRange: source.range.value?.rawValue ?? "tv", pixelFormat: "yuv420p", primaries: "bt709", transfer: "bt709", matrix: "bt709", range: "tv", profile: nil,
                conversion: "scale=in_range=\(source.range.value?.rawValue ?? "tv"):out_range=tv:in_color_matrix=bt709:out_color_matrix=bt709",
                mastering: nil, contentLight: nil, limitations: ["User explicitly interpreted unknown fields as Rec.709; this is not verified source preservation."])
        }
        guard source.primaries.value != nil, source.transfer.value != nil, source.matrix.value != nil,
              source.range.value != nil, let depth = source.bitDepth.value else { throw reject("Source color is unknown. Choose an explicit interpretation or inspect/correct metadata.") }
        if hdr {
            guard backend == .ffmpeg, options.encoder == "Software" else { throw reject("HDR is not qualified through VideoToolbox or Apple composition.") }
            guard depth == 10, source.primaries.value == .bt2020, source.matrix.value == .bt2020nc else { throw reject("HDR requires qualified 10-bit BT.2020 nonconstant-luminance input.") }
            if policy == .toneMapPQ1000 {
                guard source.classification == .pq else { throw reject("This tone mapper accepts PQ only; HLG conversion is not qualified.") }
                return Self(policy: policy, inputRange: source.range.value?.rawValue ?? "tv", pixelFormat: "yuv420p", primaries: "bt709", transfer: "bt709", matrix: "bt709", range: "tv", profile: nil,
                    conversion: "pq-reinhard-lut", mastering: nil, contentLight: nil,
                    limitations: ["Explicit 1000-nit white-point Reinhard mapping; BT.2020 to Rec.709 matrix and output gamut clipping; dynamic HDR unsupported."])
            }
            guard options.codec == "HEVC", policy == .preserve || (policy == .hdrPQ && source.classification == .pq) || (policy == .hdrHLG && source.classification == .hlg) else {
                throw reject("HDR output requires HEVC Main10 and a matching source transfer; SDR requires explicit tone mapping.")
            }
            return Self(policy: policy, inputRange: source.range.value?.rawValue ?? "tv", pixelFormat: "yuv420p10le", primaries: "bt2020", transfer: source.transfer.value!.rawValue,
                matrix: "bt2020nc", range: source.range.value!.rawValue, profile: "main10", conversion: nil,
                mastering: source.mastering.value, contentLight: source.contentLight.value,
                limitations: ["Static color/metadata only; no Dolby Vision/HDR10+ or physical HDR-display qualification."])
        }
        guard policy == .preserve || policy == .sdr709 else { throw reject("Requested HDR policy cannot be inferred from SDR.") }
        guard source.primaries.value == .bt709, source.transfer.value == .bt709, source.matrix.value == .bt709,
              depth == 8 || (depth == 10 && backend == .ffmpeg && options.encoder == "Software" && options.codec == "HEVC") else {
            throw reject("The selected adapter needs Rec.709 components and compatible bit depth. Choose an explicit conversion.")
        }
        let outputRange = policy == .preserve ? source.range.value!.rawValue : "tv"
        return Self(policy: policy, inputRange: source.range.value?.rawValue ?? "tv", pixelFormat: depth == 10 ? "yuv420p10le" : "yuv420p", primaries: "bt709", transfer: "bt709", matrix: "bt709", range: outputRange,
            profile: depth == 10 ? "main10" : nil,
            conversion: source.range.value!.rawValue == outputRange ? nil : "scale=in_range=pc:out_range=tv:in_color_matrix=bt709:out_color_matrix=bt709",
            mastering: nil, contentLight: nil, limitations: ["Decoded-sample fixture qualification; physical-device routing/display qualification remains separate."])
    }

    /// AVFoundation is the authority for the standard Apple path. Preservation
    /// requests are passed through with source evidence (including unknowns),
    /// then output inspection decides whether publication criteria passed. This
    /// adapter only rejects policies it cannot actually execute; it does not use
    /// device qualification or historical support as a capability proxy.
    private static func resolveApple(source: MediaColor, policy: OutputColorPolicy) throws -> Self {
        let range = source.range.value?.rawValue ?? "unknown"
        let primaries = source.primaries.value?.rawValue ?? "unknown"
        let transfer = source.transfer.value?.rawValue ?? "unknown"
        let matrix = source.matrix.value?.rawValue ?? "unknown"
        let depth = source.bitDepth.value
        let pixel = depth == 10 && source.chroma.value == "4:2:0" ? "yuv420p10le" :
            (depth == 8 && source.chroma.value == "4:2:0" ? "yuv420p" : source.pixelFormat.value ?? "unknown")
        switch policy {
        case .preserve:
            return Self(policy: policy, inputRange: range, pixelFormat: pixel, primaries: primaries,
                transfer: transfer, matrix: matrix, range: range, profile: nil, conversion: nil,
                mastering: source.mastering.value, contentLight: source.contentLight.value,
                limitations: ["AVFoundation receives a source-color preservation request. Output tags, depth and metadata remain subject to native artifact inspection; unknown source evidence is not promoted to verified."])
        case .sdr709:
            guard source.classification == .sdr else {
                throw StudioError.message("Application precondition: Rec.709 SDR conversion needs identified SDR input. Unknown or HDR input requires an explicit interpretation or tone-map operation.")
            }
            let alreadyMatches = depth == 8 && source.chroma.value == "4:2:0" &&
                source.primaries.value == .bt709 && source.transfer.value == .bt709 &&
                source.matrix.value == .bt709 && source.range.value == .tv
            return Self(policy: policy, inputRange: range, pixelFormat: "yuv420p", primaries: "bt709",
                transfer: "bt709", matrix: "bt709", range: "tv", profile: nil,
                conversion: alreadyMatches ? nil : "Core Image Rec.709 output color space; AVFoundation limited-range SDR encode",
                mastering: nil, contentLight: nil,
                limitations: [alreadyMatches
                    ? "Input already matches limited-range 8-bit Rec.709; no pixel conversion is requested."
                    : "Explicit Rec.709 SDR conversion is applied through the native Core Image and AVFoundation export path; output samples and tags must pass artifact validation."])
        case .interpret709:
            guard source.classification != .pq, source.classification != .hlg,
                  source.classification != .contradictory, depth == 8 else {
                throw StudioError.message("Application precondition: explicit Rec.709 interpretation cannot discard known HDR or 10-bit source evidence.")
            }
            return Self(policy: policy, inputRange: range, pixelFormat: pixel, primaries: "bt709",
                transfer: "bt709", matrix: "bt709", range: range, profile: nil,
                conversion: "metadata interpretation only", mastering: nil, contentLight: nil,
                limitations: ["Explicit user interpretation changes output color tags; decoded pixel values are not tone-mapped or range-converted."])
        case .toneMapPQ1000, .hdrPQ, .hdrHLG:
            throw StudioError.message("Application adapter unavailable: the standard AVAssetExportSession path does not expose the requested tone-map or explicit Main10 output configuration. Select an implemented native writer operation to attempt it; no Apple capability query was available for this preset policy.")
        }
    }

    func x265Metadata() throws -> String? {
        try x265Metadata(mastering: mastering, contentLight: contentLight)
    }

    func x265Metadata(mastering: [String: String]?, contentLight: [String: String]?) throws -> String? {
        var values: [String] = []
        func number(_ raw: String?, scale: Double) throws -> Int {
            guard let raw else { throw StudioError.message("Incomplete mastering-display metadata.") }
            let parts = raw.split(separator: "/")
            guard !parts.isEmpty else { throw StudioError.message("Empty mastering-display metadata.") }
            guard let numerator = Double(parts[0]), parts.count <= 2 else { throw StudioError.message("Invalid mastering-display metadata.") }
            let denominator = parts.count == 2 ? (Double(parts[1]) ?? 0) : 1
            let scaled = numerator / denominator * scale
            guard scaled.isFinite, scaled >= 0, scaled <= Double(UInt32.max) else { throw StudioError.message("Unsupported mastering-display metadata.") }
            return Int(scaled.rounded())
        }
        if let mastering {
            let g = try "G(\(number(mastering["green_x"], scale: 50000)),\(number(mastering["green_y"], scale: 50000)))"
            let b = try "B(\(number(mastering["blue_x"], scale: 50000)),\(number(mastering["blue_y"], scale: 50000)))"
            let r = try "R(\(number(mastering["red_x"], scale: 50000)),\(number(mastering["red_y"], scale: 50000)))"
            let white = try "WP(\(number(mastering["white_point_x"], scale: 50000)),\(number(mastering["white_point_y"], scale: 50000)))"
            let light = try "L(\(number(mastering["max_luminance"], scale: 10000)),\(number(mastering["min_luminance"], scale: 10000)))"
            values.append("master-display=" + g + b + r + white + light)
        }
        if let contentLight { values.append(try "max-cll=\(number(contentLight["max_content"], scale: 1)),\(number(contentLight["max_average"], scale: 1))") }
        return values.isEmpty ? nil : values.joined(separator: ":")
    }

    var metadataArguments: [String] {
        var args = ["-color_primaries", primaries, "-color_trc", transfer, "-colorspace", matrix, "-color_range", range]
        if let profile { args += ["-profile:v", profile] }
        return args
    }
}

extension FFmpegOptions {
    var hasColorSensitiveEffects: Bool {
        denoise != "Off" || deblock || deband || deflicker || stabilize || deinterlace != "Off" || sharpen != 0 ||
        brightness != 0 || contrast != 1 || gamma != 1 || saturation != 1 || width != 0
    }
}

/// Deterministic 33³ LUT, streamed to an owned file. PQ EOTF uses ST 2084 constants;
/// linear BT.2020 is transformed to BT.709 before luminance-preserving Reinhard.
enum PQToneMap {
    static func map(_ rgb: [Double]) -> [Double] {
        let linear = rgb.map { value -> Double in
            let p = pow(max(0, min(1, value)), 1 / (2523.0 / 32))
            return pow(max(p - 3424.0 / 4096, 0) / max(2413.0 / 128 - (2392.0 / 128) * p, 1e-12), 1 / (2610.0 / 16384)) * 100
        }
        let r = 1.660491 * linear[0] - 0.587641 * linear[1] - 0.072850 * linear[2]
        let g = -0.124550 * linear[0] + 1.132900 * linear[1] - 0.008349 * linear[2]
        let b = -0.018151 * linear[0] - 0.100579 * linear[1] + 1.118730 * linear[2]
        let y = max(0, 0.2126 * r + 0.7152 * g + 0.0722 * b)
        let mapped = y * (1 + y / 100) / (1 + y)
        let scale = y > 0 ? mapped / y : 0
        return [r, g, b].map { component in
            let value = min(1, max(0, component * scale))
            return value < 0.018 ? 4.5 * value : 1.099 * pow(value, 0.45) - 0.099
        }
    }
    static func write(to url: URL) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else { throw StudioError.message("Cannot stage tone-map LUT.") }
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.write(contentsOf: Data("LUT_3D_SIZE 33\nDOMAIN_MIN 0 0 0\nDOMAIN_MAX 1 1 1\n".utf8))
        for b in 0...32 {
            try Task.checkCancellation()
            var plane = ""
            for g in 0...32 { for r in 0...32 {
                let mapped = map([Double(r) / 32, Double(g) / 32, Double(b) / 32])
                plane += mapped.map { String(format: "%.9f", locale: Locale(identifier: "en_US_POSIX"), $0) }.joined(separator: " ") + "\n"
            } }
            try handle.write(contentsOf: Data(plane.utf8))
        }
    }
    static func filter(lut: URL, inputRange: String) throws -> String {
        guard !lut.path.contains("'"), !lut.path.contains(":"), !lut.path.contains("\\") else { throw StudioError.message("Unsupported LUT path.") }
        return "scale=in_color_matrix=bt2020:in_range=\(inputRange):out_range=pc,format=gbrp16le,lut3d=file='\(lut.path)':interp=tetrahedral,scale=out_color_matrix=bt709:out_range=tv,format=yuv420p,sidedata=mode=delete:type=MASTERING_DISPLAY_METADATA,sidedata=mode=delete:type=CONTENT_LIGHT_LEVEL,setparams=range=limited:color_primaries=bt709:color_trc=bt709:colorspace=bt709"
    }
}

/// Evidence applies only to this encoder and this runtime. No software fallback.
struct VideoToolboxEvidence: Codable, Sendable {
    let codec: String
    let decodedLuma: Int?
    let diagnostic: String
    var supportsLimited709: Bool { decodedLuma.map { abs($0 - 96) <= 3 } ?? false }

    @MainActor
    static func probe(codec: String) async throws -> Self {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = folder.appendingPathComponent("reference.yuv")
        let movie = folder.appendingPathComponent("probe.mp4")
        let raw = folder.appendingPathComponent("sample.yuv")
        let encoder = codec == "HEVC" ? "hevc" : "h264"
        let plane = 128 * 128
        try (Data(repeating: 96, count: plane) + Data(repeating: 128, count: plane / 2)).write(to: input)
        let service = FFmpegService()
        do {
            try await service.execute(["-v", "error", "-stream_loop", "5", "-f", "rawvideo", "-pixel_format", "yuv420p",
                "-video_size", "128x128", "-framerate", "24", "-i", input.path, "-frames:v", "6",
                "-c:v", encoder + "_videotoolbox", "-allow_sw", "0", "-pix_fmt", "yuv420p",
                "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709", "-color_range", "tv", movie.path])
        } catch is CancellationError { throw CancellationError() }
        catch { return Self(codec: codec, decodedLuma: nil, diagnostic: error.localizedDescription) }
        let descriptor = try await SourceInspection.read(movie, selection: MediaSelection(mediaID: UUID(), generation: UUID()))
        guard let video = descriptor.streams.first, video.codec.value == encoder, video.bitDepth.value == 8,
              video.color.primaries.value == .bt709, video.color.transfer.value == .bt709,
              video.color.matrix.value == .bt709, video.color.range.value == .tv else {
            return Self(codec: codec, decodedLuma: nil, diagnostic: "Encoder did not establish 8-bit limited Rec.709.")
        }
        try await service.execute(["-v", "error", "-i", movie.path, "-frames:v", "1", "-pix_fmt", "yuv420p", "-f", "rawvideo", raw.path])
        let data = try Data(contentsOf: raw)
        guard data.count == plane * 3 / 2 else { throw StudioError.message("Incomplete VideoToolbox reference patch.") }
        let sample = Int(data[plane / 2 + 64])
        return Self(codec: codec, decodedLuma: sample, diagnostic: "Decoded Y = \(sample), reference 96 ± 3")
    }
}
