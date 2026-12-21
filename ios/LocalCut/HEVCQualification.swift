import CoreMedia
import Foundation

/// Candidate only. A later build cannot inherit this route by accident.
enum HEVCQualification {
    static let candidate = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String == "28"
    static let provider = "NativeArtifactValidator / AVAssetReader / Core Media / Core Video · Phase 3A HEVC Main candidate"

    @MainActor static var audit: String {
        "Legacy calls since launch · workers \(NativeFFmpegRunner.starts) · version queries \(FFmpegService.versionQueries)"
    }

    static func matches(_ source: SourceDescriptor) -> Bool {
        guard candidate, source.isNative, source.audio == nil, let v = source.video,
              v.codec.value == "hevc", v.profile.value == "Main", v.pixelFormat.value == "yuv420p",
              v.bitDepth.value == 8, v.range.value == "tv", v.sideData.value == nil,
              v.primaries.value == "bt709", v.transfer.value == "bt709", v.matrix.value == "bt709",
              v.decodedPixelFormat == "420v",
              v.decodedColor == ["primaries":"bt709", "transfer":"bt709", "matrix":"bt709"],
              v.displayTransform == [1,0,0,1,0,0], v.startPTS.value == 0,
              let frames = v.decoded, frames.scope == .decodedWholeStream, frames.firstPTS == 0,
              frames.classification == .uniformWithinOneTick, frames.minimumDelta != nil,
              frames.minimumDelta == frames.maximumDelta else { return false }
        return true
    }

    static func requireTrial(_ source: SourceDescriptor, graph: OperationGraph) throws {
        guard matches(source) else {
            throw StudioError.message("Build 28 requires silent HEVC Main, 8-bit limited Rec.709, upright constant-rate video starting at zero. Choose the Phase 3A fixture.")
        }
        for node in graph.nodes {
            switch node.step {
            case .trim, .video(.hevc), .audio(.encode), .container, .timing(.preserve), .color(.preserve): break
            default: throw StudioError.message("Reset edits and preserve timing and color for the HEVC device trial.")
            }
        }
    }

    static func check(_ data: CMBlockBuffer, length: Int) throws {
        guard [1, 2, 4].contains(length) else { throw StudioError.message("Invalid HEVC length width.") }
        let size = CMBlockBufferGetDataLength(data)
        var offset = 0
        var picture = false
        var header = [UInt8](repeating: 0, count: length + 3)
        while offset < size {
            try Task.checkCancellation()
            guard size - offset >= length + 3, header.withUnsafeMutableBytes({ bytes in
                CMBlockBufferCopyDataBytes(data, atOffset: offset, dataLength: length + 3, destination: bytes.baseAddress!)
            }) == noErr else { throw StudioError.message("Truncated HEVC header.") }
            let count = header.prefix(length).reduce(0) { ($0 << 8) | Int($1) }
            let first = header[length], second = header[length + 1]
            let type = (first >> 1) & 63
            // Single-layer streams only. This also checks forbidden_zero_bit.
            guard count >= 3, count <= size - offset - length, first & 0x81 == 0,
                  second >> 3 == 0, second & 7 != 0 else {
                throw StudioError.message("Invalid HEVC header or length.")
            }
            switch type {
            case 0...9, 16...21:
                let startsPicture = header[length + 2] & 128 != 0
                guard startsPicture != picture else { throw StudioError.message("Invalid HEVC slice order.") }
                picture = true
            case 32...40: break
            default: throw StudioError.message("Unsupported HEVC NAL type \(type).")
            }
            offset += length + count
        }
        guard picture else { throw StudioError.message("Missing HEVC picture.") }
    }
}
