import AVFoundation
import CoreVideo

extension NativeInspection {
    /// Core Media can omit the explicit zero full-range flag. Read only a
    /// bounded sample-entry header for the single video track, never mdat.
    struct MovieBoxes {
        var format: Evidence<String> = .unknown
        var color: [UInt8]?
        var config: [UInt8]?
        var sideData = [String]()

        static func inspect(_ url: URL) throws -> Self {
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            var result = Self()
            var budget = 4096
            func read(_ offset: UInt64, _ count: Int) throws -> [UInt8] {
                try file.seek(toOffset: offset)
                return Array(try file.read(upToCount: count) ?? Data())
            }
            func walk(_ start: UInt64, _ end: UInt64, _ depth: Int) throws {
                var pos = start
                while end >= pos, end-pos >= 8 {
                    try Task.checkCancellation()
                    budget -= 1
                    guard budget >= 0 else { throw StudioError.message("Movie box count exceeds inspection limit.") }
                    let head = try read(pos, 8)
                    guard head.count == 8 else { return }
                    let key = String(decoding: head.suffix(4), as: UTF8.self)
                    var size = head.prefix(4).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
                    var header: UInt64 = 8
                    if size == 1 {
                        guard end-pos >= 16 else { return }
                        size = try read(pos+8, 8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
                        header = 16
                    } else if size == 0 { size = end-pos }
                    guard size >= header, size <= end-pos else { return }
                    let payload = pos+header
                    let length = size-header
                    let path = ["moov","trak","mdia","minf","stbl","stsd"]
                    if depth == 0 && key == "ftyp" && length >= 4 {
                        let brand = String(decoding: try read(payload,4), as: UTF8.self)
                        result.format = .observed("ISO BMFF · " + brand)
                    } else if depth < path.count && path[depth] == key {
                        if key != "stsd" || length >= 8 {
                            try walk(payload + (key == "stsd" ? 8 : 0), pos+size, depth+1)
                        }
                    } else if depth == 6 && ["avc1","avc3","hvc1","hev1"].contains(key) && length >= 78 {
                        try walk(payload+78, pos+size, 7)
                    } else if depth == 7 {
                        let body = try read(payload, Int(min(length, 32)))
                        if key == "colr", body.count >= 11, body.starts(with: "nclx".utf8) { result.color = body }
                        if key == "avcC" || key == "hvcC" { result.config = body }
                        if ["dvcC","dvvC","mdcv","clli"].contains(key) { result.sideData.append(key) }
                    }
                    pos += size
                }
            }
            try walk(0, file.seekToEnd(), 0)
            return result
        }
    }

    struct TrackInfo {
        var codec: String
        var profile: Evidence<String> = .unknown
        var width: Evidence<Int> = .unknown
        var height: Evidence<Int> = .unknown
        var depth: Evidence<Int> = .unknown
        var pixel: Evidence<String> = .unknown
        var range: Evidence<String> = .unknown
        var tags: [String:String] = [:]
        var transform: CGAffineTransform?
        var sampleRate: Evidence<Int> = .unknown
        var channels: Evidence<Int> = .unknown
        var layout: Evidence<String> = .unknown
        var nalLength: Int?
        var side: [String] = []

        init(_ format: CMFormatDescription, container: MovieBoxes, transform: CGAffineTransform?) throws {
            let subtype = CMFormatDescriptionGetMediaSubType(format)
            if CMFormatDescriptionGetMediaType(format) == kCMMediaType_Audio {
                codec = subtype == kAudioFormatMPEG4AAC ? "aac" : fourCC(subtype)
                if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee {
                    if asbd.mChannelsPerFrame > 0 { channels = .observed(Int(asbd.mChannelsPerFrame)) }
                    if let hz = Int(exactly: asbd.mSampleRate), hz > 0 { sampleRate = .observed(hz) }
                    if asbd.mBitsPerChannel > 0 { depth = .observed(Int(asbd.mBitsPerChannel)) }
                }
                var length = 0
                if let desc = CMAudioFormatDescriptionGetChannelLayout(format, sizeOut: &length), length > 0 {
                    layout = .observed("Core Audio tag " + String(desc.pointee.mChannelLayoutTag))
                }
                return
            }
            self.transform = transform
            switch fourCC(subtype) {
            case "avc1","avc3": codec = "h264"
            case "hvc1","hev1": codec = "hevc"
            // Preserve the framework's actual subtype. AVAssetReader decides
            // whether it can decode it; this inspector must not make a second
            // codec capability list. Profile/depth stay unknown unless the
            // sample entry below provides evidence this adapter understands.
            default: codec = fourCC(subtype)
            }
            let size = CMVideoFormatDescriptionGetDimensions(format)
            if size.width > 0 { width = .observed(Int(size.width)) }
            if size.height > 0 { height = .observed(Int(size.height)) }
            let ext = CMFormatDescriptionGetExtensions(format) as NSDictionary? ?? [:]
            tags = colorTags { ext[$0] as? String }
            if let full = ext[kCMFormatDescriptionExtension_FullRangeVideo] as? Bool {
                range = .observed(full ? "pc" : "tv")
            }
            if let box = container.color {
                let actual = box[10] & 128 == 0 ? "tv" : "pc"
                if let value = range.value, value != actual { throw StudioError.message("Conflicting video range tags.") }
                range = .observed(actual)
                let fields = ["primaries","transfer","matrix"]
                let map = [[1:"bt709",9:"bt2020",12:"smpte432"], [1:"bt709",16:"smpte2084",18:"arib-std-b67"],
                           [1:"bt709",9:"bt2020nc",10:"bt2020c"]]
                for (i, field) in fields.enumerated() {
                    let id = Int(box[4+2*i])*256 + Int(box[5+2*i])
                    if id == 2 { tags[field] = nil; continue }
                    let tag = map[i][id] ?? "code-\(id)"
                    if let old = tags[field], old != tag, map[i][id] != nil {
                        throw StudioError.message("Conflicting source \(field) tags.")
                    }
                    tags[field] = tag
                }
            }
            let atoms = ext[kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms] as? [String:Data]
            let key: String? = codec == "hevc" ? "hvcC" : (codec == "h264" ? "avcC" : nil)
            let config = container.config ?? key.flatMap { atoms?[$0].map { Array($0.prefix(32)) } } ?? []
            if codec == "hevc", config.count >= 19, config[0] == 1 {
                if config.count >= 23 { nalLength = Int(config[21] & 3) + 1 }
                let id = config[1] & 31
                profile = .observed(id == 2 ? "Main 10" : id == 1 ? "Main" : "HEVC profile \(id)")
                let bits = Int(config[17] & 7)+8
                if bits == Int(config[18] & 7)+8 {
                    depth = .observed(bits)
                    if config[16] & 3 == 1 && [8,10].contains(bits) {
                        pixel = .inferred(bits == 10 ? "yuv420p10le" : "yuv420p")
                    }
                }
            } else if codec == "h264", config.count >= 4, config[0] == 1 {
                if config.count > 4 { nalLength = Int(config[4] & 3) + 1 }
                let id = Int(config[1])
                let names = [66:"Baseline",77:"Main",88:"Extended",100:"High"]
                profile = .observed(names[id] ?? "AVC profile \(id)")
                if names[id] != nil {
                    depth = .inferred(8)
                    pixel = .inferred("yuv420p")
                }
            }
            side = container.sideData
            for name in ["MasteringDisplayColorVolume","ContentLightLevelInfo"] where ext[name] != nil {
                side.append(name)
            }
        }
    }
}
