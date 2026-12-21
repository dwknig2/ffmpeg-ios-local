#if DEBUG
import CoreMedia
import Foundation

/// Only the qualification suite scopes this task-local. No persisted, launch,
/// UI or Release switch. All other tasks retain the Build 23 capability set.
enum HEVCQualification {
    @TaskLocal static var active = false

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
#endif
