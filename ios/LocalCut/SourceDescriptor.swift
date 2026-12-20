import CoreMedia
import Foundation

enum Evidence<Value: Sendable & Codable>: Sendable, Codable {
    case unknown
    case observed(Value)
    case inferred(Value)

    var value: Value? {
        switch self {
        case .unknown: return nil
        case .observed(let v), .inferred(let v): return v
        }
    }

    var label: String {
        switch self {
        case .unknown: return "Unknown"
        case .observed(let v): return String(describing: v)
        case .inferred(let v): return "\(v) (inferred)"
        }
    }
}

struct MediaRatio: Sendable, Equatable, Codable, CustomStringConvertible {
    let numerator: Int64
    let denominator: Int64
    var description: String { "\(numerator)/\(denominator)" }

    init?(_ string: String) {
        let parts = string.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, let n = Int64(parts[0]), let d = Int64(parts[1]),
              n > 0, d > 0 else { return nil }
        guard let canonical = MediaRatio(n, d) else { return nil }
        self = canonical
    }
}

struct SourceDescriptor: Sendable, Codable {
    let selection: MediaSelection
    let revision: RenderJob.Revision
    let format: Evidence<String>
    let duration: Evidence<Double>
    let start: Evidence<Double>
    let streams: [Stream]

    var isNative: Bool { video?.timing.scope == .compressedWholeStream }
    var needsAdditionalEvidence: Bool {
        guard isNative, let video else { return false }
        return video.sideData.value != nil || video.bitDepth.value == nil ||
            video.pixelFormat.value == nil || video.color.classification == .unknown ||
            video.range.value == nil || video.primaries.value == nil || video.matrix.value == nil
    }

    var decodedFrames: [Int: CadenceEvidence] {
        Dictionary(uniqueKeysWithValues: streams.compactMap { stream in
            stream.decoded.map { (stream.index, $0) }
        })
    }

    init(selection: MediaSelection, revision: RenderJob.Revision, format: Evidence<String>,
         duration: Evidence<Double>, start: Evidence<Double>, streams: [Stream]) {
        self.selection = selection
        self.revision = revision
        self.format = format
        self.duration = duration
        self.start = start
        self.streams = streams
    }

    struct Stream: Sendable, Codable {
        // Optional for existing persisted descriptors. The decoder's output
        // format is never used as proof of the encoded source depth or tags.
        var scanProfile: NativeInspection.Profile?
        var decoded: CadenceEvidence?
        var decodedPixelFormat: String?
        var decodedColor: [String: String]?
        var trackID: Int32?
        var displayTransform: [Double]?

        let index: Int
        let kind, codec, profile, pixelFormat: Evidence<String>
        let width, height, bitDepth: Evidence<Int>
        private(set) var averageRate: Evidence<MediaRatio>
        let nominalRate, timeBase: Evidence<MediaRatio>
        let startPTS, durationTicks: Evidence<Int64>
        private(set) var cadence: Evidence<String>
        let timing: CadenceEvidence
        let primaries, transfer, matrix, range, hdr: Evidence<String>
        let sideData: Evidence<[String]>
        let rotation: Evidence<Double>
        let channels, sampleRate: Evidence<Int>
        let layout: Evidence<String>

        init(index: Int, fields: [String: Any], timestamps: [Int64], packetTiming: CadenceEvidence? = nil) {
            self.index = index
            func field<T: Sendable>(_ key: String, _ parse: (String) -> T?) -> Evidence<T> {
                guard let raw = SourceDescriptor.text(fields[key]), let v = parse(raw) else { return .unknown }
                return .observed(v)
            }
            func string(_ key: String) -> Evidence<String> { field(key) { $0 } }
            func positive(_ key: String) -> Evidence<Int> {
                field(key) { Int($0).flatMap { $0 > 0 ? $0 : nil } }
            }
            kind = string("codec_type")
            codec = string("codec_name")
            profile = string("profile")
            pixelFormat = string("pix_fmt")
            width = positive("width")
            height = positive("height")
            averageRate = field("avg_frame_rate", MediaRatio.init)
            nominalRate = field("r_frame_rate", MediaRatio.init)
            timeBase = field("time_base", MediaRatio.init)
            startPTS = field("start_pts", Int64.init)
            durationTicks = field("duration_ts") { Int64($0).flatMap { $0 > 0 ? $0 : nil } }
            var analysis = CadenceEvidence(scope: .packetSample)
            for pts in timestamps { analysis.consume(pts: pts, dts: nil) }
            timing = packetTiming ?? analysis
            cadence = kind.value == "video" ? Self.sampleCadence(timestamps) : .unknown
            primaries = string("color_primaries")
            transfer = string("color_transfer")
            matrix = string("color_space")
            range = string("color_range")
            let depth = positive("bits_per_raw_sample")
            if depth.value != nil { bitDepth = depth }
            else {
                switch pixelFormat.value ?? "" {
                case "yuv420p", "yuv422p", "yuv444p", "nv12", "yuvj420p": bitDepth = .inferred(8)
                case "yuv420p10le", "yuv422p10le", "yuv444p10le", "p010le": bitDepth = .inferred(10)
                case "yuv420p12le", "yuv422p12le", "yuv444p12le": bitDepth = .inferred(12)
                default: bitDepth = .unknown
                }
            }
            switch transfer.value ?? "" {
            case "smpte2084": hdr = .inferred("PQ")
            case "arib-std-b67": hdr = .inferred("HLG")
            default: hdr = .unknown
            }
            let entries = fields["side_data_list"] as? [[String: Any]] ?? []
            let rotations = entries.compactMap { SourceDescriptor.text($0["rotation"]).flatMap(Double.init) }
            rotation = rotations.first.map { $0.isFinite ? .observed($0) : .unknown } ?? .observed(0)
            let metadata = entries.compactMap { entry -> String? in
                guard let name = SourceDescriptor.text(entry["side_data_type"]) else { return nil }
                let keys = entry.keys.filter { $0 != "side_data_type" }.sorted()
                let values = keys.compactMap { key in SourceDescriptor.text(entry[key]).map { "\(key)=\($0)" } }
                return ([name] + values).joined(separator: " ")
            }
            sideData = metadata.isEmpty ? .unknown : .observed(metadata)
            channels = positive("channels")
            sampleRate = positive("sample_rate")
            layout = string("channel_layout")
        }

        // B-frames arrive in decode order. Ignore outer intervals that can straddle the sample cut.
        static func sampleCadence(_ pts: [Int64]) -> Evidence<String> {
            let sorted = pts.sorted()
            guard sorted.count >= 8, Set(sorted).count == sorted.count else { return .unknown }
            let middle = sorted.dropFirst().dropLast()
            var gaps: [Int64] = []
            for (a, b) in zip(middle, middle.dropFirst()) {
                let (gap, overflow) = b.subtractingReportingOverflow(a)
                guard !overflow, gap > 0 else { return .unknown }
                gaps.append(gap)
            }
            guard let low = gaps.min(), let high = gaps.max() else { return .unknown }
            if high - low > 1 { return .inferred("Possible VFR or timing gap") }
            return .observed("Uniform within one tick in sample")
        }
    }

    static func text(_ raw: Any?) -> String? {
        guard let raw, raw is String || raw is NSNumber else { return nil }
        let s = String(describing: raw)
        return ["", "N/A", "unknown", "unspecified"].contains(s) ? nil : s
    }

    init(data: Data, selection: MediaSelection, revision: RenderJob.Revision) throws {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let records = root["streams"] as? [[String: Any]], !records.isEmpty else {
            throw StudioError.message("Missing source streams.")
        }
        self.selection = selection
        self.revision = revision
        let container = root["format"] as? [String: Any] ?? [:]
        format = Self.text(container["format_name"]).map { .observed($0) } ?? .unknown
        func seconds(_ key: String) -> Evidence<Double> {
            guard let s = Self.text(container[key]), let v = Double(s), v.isFinite,
                  key != "duration" || v > 0 else { return .unknown }
            return .observed(v)
        }
        duration = seconds("duration")
        start = seconds("start_time")
        var pts: [Int: [Int64]] = [:]
        var analyses: [Int: CadenceEvidence] = [:]
        for packet in root["packets"] as? [[String: Any]] ?? [] {
            if let id = packet["stream_index"] as? Int {
                var analysis = analyses[id] ?? CadenceEvidence(scope: .packetSample)
                analysis.consume(pts: Self.text(packet["pts"]).flatMap(Int64.init), dts: Self.text(packet["dts"]).flatMap(Int64.init), duration: Self.text(packet["duration"]).flatMap(Int64.init))
                analyses[id] = analysis
            }
            if let id = packet["stream_index"] as? Int, let stamp = packet["pts"] as? Int64 {
                pts[id, default: []].append(stamp)
            }
        }
        var seen = Set<Int>()
        streams = try records.map { record in
            guard let id = record["index"] as? Int, id >= 0, seen.insert(id).inserted else {
                throw StudioError.message("Invalid stream identity.")
            }
            return Stream(index: id, fields: record, timestamps: pts[id] ?? [], packetTiming: analyses[id])
        }
    }
}

extension SourceDescriptor.Stream {
    var color: MediaColor { MediaColor(stream: self) }
}

extension SourceDescriptor.Stream {
    init(native info: NativeInspection.TrackInfo, index: Int, trackID: Int32, scale: Int32,
         range span: CMTimeRange, samples: CadenceEvidence) {
        self.index = index
        self.trackID = trackID
        kind = .observed(info.transform == nil ? "audio" : "video")
        codec = .observed(info.codec)
        profile = info.profile
        width = info.width
        height = info.height
        bitDepth = info.depth
        pixelFormat = info.pixel
        timing = samples
        timeBase = MediaRatio(1, Int64(scale)).map(Evidence.observed) ?? .unknown
        startPTS = NativeInspection.ticks(span.start, scale: scale).map(Evidence.observed) ?? .unknown
        durationTicks = NativeInspection.ticks(span.duration, scale: scale).map(Evidence.observed) ?? .unknown
        averageRate = .unknown
        nominalRate = .unknown
        cadence = .unknown
        primaries = info.tags["primaries"].map(Evidence.observed) ?? .unknown
        transfer = info.tags["transfer"].map(Evidence.observed) ?? .unknown
        matrix = info.tags["matrix"].map(Evidence.observed) ?? .unknown
        range = info.range
        switch transfer.value {
        case "smpte2084": hdr = .inferred("PQ")
        case "arib-std-b67": hdr = .inferred("HLG")
        default: hdr = .unknown
        }
        sideData = info.side.isEmpty ? .unknown : .observed(info.side)
        if let t = info.transform {
            displayTransform = [t.a,t.b,t.c,t.d,t.tx,t.ty].map { Double($0) }
            let angle = atan2(t.b, t.a) * 180 / CGFloat.pi
            rotation = angle.isFinite && (t.a != 0 || t.b != 0) ? .inferred(Double(angle)) : .unknown
        } else { rotation = .unknown }
        channels = info.channels
        sampleRate = info.sampleRate
        layout = info.layout
    }

    mutating func describeCadence() {
        guard kind.value == "video", let decoded else { return }
        cadence = .observed(decoded.classification.rawValue)
        guard let base = timeBase.value, let first = decoded.firstPTS, let last = decoded.lastPTS,
              decoded.count > 1, decoded.classification != .malformed else { return }
        let span = last.subtractingReportingOverflow(first)
        if !span.overflow, let period = MediaRatio(span.partialValue, decoded.count - 1),
           let interval = try? base.multiplied(by: period) {
            averageRate = .inferred(interval.frameDuration)
        }
    }
}
