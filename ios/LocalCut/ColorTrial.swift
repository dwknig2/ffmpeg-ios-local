import AVFoundation
import VideoToolbox

/// Independent lab contracts. Each is bound to one input and one output.
enum ColorTrial: String, Codable, Sendable, CaseIterable {
    case main10, pq, hlg, full, tone, limited
    var inputTen: Bool { self != .full && self != .limited }
    var outputTen: Bool { inputTen && self != .tone }
    var codec: String { outputTen ? "HEVC" : "H.264" }
    var policy: OutputColorPolicy { self == .tone ? .toneMapPQ1000 : (self == .limited ? .sdr709 : .preserve) }
    var inputFormat: OSType {
        inputTen ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
    }
    var outputFormat: OSType { self == .tone || self == .limited ? kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange : inputFormat }
    var wide: Bool { self == .pq || self == .hlg }
    var tags: [String: String] {
        ["primaries": wide ? "bt2020" : "bt709", "matrix": wide ? "bt2020nc" : "bt709",
         "transfer": self == .pq ? "smpte2084" : self == .hlg ? "arib-std-b67" : "bt709"]
    }

    func matches(_ source: SourceDescriptor) -> Bool {
        let required = self == .tone ? Self.pq.tags : tags
        guard source.isNative, let v = source.video, v.sideData.value == nil, v.decoded?.firstPTS == 0,
              v.codec.value == (inputTen ? "hevc" : "h264"), !inputTen || v.profile.value == "Main 10",
              v.bitDepth.value == (inputTen ? 10 : 8), v.range.value == (inputTen ? "tv" : "pc"),
              v.color.chroma.value == "4:2:0", v.decodedPixelFormat == NativeInspection.fourCC(inputFormat),
              v.primaries.value == required["primaries"], v.matrix.value == required["matrix"],
              v.transfer.value == required["transfer"], v.decodedColor == required else { return false }
        return true
    }

    func plan(_ source: SourceDescriptor, recipe: RenderJob.Recipe) throws -> ColorExecution {
        let requiredTransfer = self == .tone ? "smpte2084" : tags["transfer"]!
        guard matches(source), recipe.options.colorPolicy == policy, recipe.codec == codec,
              recipe.timingPolicy == .preserve else {
            throw StudioError.message("Application adapter precondition for \(rawValue): this experimental pixel path is currently parameterized for \(inputTen ? "limited 10-bit 4:2:0" : "full-range 8-bit 4:2:0") input, \(requiredTransfer) transfer where applicable, no supplemental metadata, and preserved timing. Framework capability was not queried for this mismatched input; the recipe is retained.")
        }
        return ColorExecution(policy: policy, inputRange: inputTen ? "tv" : "pc",
            pixelFormat: outputTen ? "yuv420p10le" : "yuv420p", primaries: tags["primaries"]!,
            transfer: tags["transfer"]!, matrix: tags["matrix"]!, range: self == .full ? "pc" : "tv",
            profile: outputTen ? "main10" : nil, conversion: self == .tone ? "Core Video PQ Reinhard 1000 to SDR" : (self == .limited ? "Core Video full to limited Rec.709" : nil),
            mastering: nil, contentLight: nil, limitations: ["Static tags only. No mastering, light-level or dynamic metadata support."])
    }

    func configure(_ settings: inout [String: Any], bitrate: Int) {
        if outputTen {
            settings[AVVideoCodecKey] = AVVideoCodecType.hevc
            settings[AVVideoCompressionPropertiesKey] = [
                AVVideoProfileLevelKey: kVTProfileLevel_HEVC_Main10_AutoLevel as String,
                // These inputs explicitly exclude supplemental HDR metadata.
                // Never synthesize a dynamic stream for a static HLG trial.
                kVTCompressionPropertyKey_HDRMetadataInsertionMode as String: kVTHDRMetadataInsertionMode_None as String,
                AVVideoAverageBitRateKey: bitrate, AVVideoAllowFrameReorderingKey: false]
        }
        if wide {
            settings[AVVideoColorPropertiesKey] = [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
                AVVideoTransferFunctionKey: self == .pq ? AVVideoTransferFunction_SMPTE_ST_2084_PQ : AVVideoTransferFunction_ITU_R_2100_HLG,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020]
        }
    }

    /// 4:2:0 limited BT.2020 nonconstant-luminance PQ to limited Rec.709.
    /// Share the scalar ST2084 / primary conversion / Reinhard math. No LUT file.
    func process(_ source: CVPixelBuffer) throws -> CVPixelBuffer {
        guard CVPixelBufferGetPixelFormatType(source) == inputFormat else {
            throw StudioError.message("Unexpected decoder precision or range.")
        }
        guard self == .tone || self == .limited else { return source }
        let w = CVPixelBufferGetWidth(source), h = CVPixelBufferGetHeight(source)
        var target: CVPixelBuffer?
        guard w.isMultiple(of: 2), h.isMultiple(of: 2),
              CVPixelBufferCreate(nil, w, h, outputFormat, nil, &target) == kCVReturnSuccess, let out = target,
              CVPixelBufferLockBaseAddress(source, .readOnly) == kCVReturnSuccess else {
            throw StudioError.message("Cannot allocate or read color planes.")
        }
        defer { CVPixelBufferUnlockBaseAddress(source, .readOnly) }
        guard CVPixelBufferLockBaseAddress(out, []) == kCVReturnSuccess else { throw StudioError.message("Cannot write planes.") }
        defer { CVPixelBufferUnlockBaseAddress(out, []) }
        guard let y = CVPixelBufferGetBaseAddressOfPlane(source, 0), let uv = CVPixelBufferGetBaseAddressOfPlane(source, 1),
              let destY = CVPixelBufferGetBaseAddressOfPlane(out, 0), let destUV = CVPixelBufferGetBaseAddressOfPlane(out, 1) else {
            throw StudioError.message("Missing plane.")
        }
        if self == .limited {
            for plane in 0...1 {
                let full = plane == 0 ? y : uv
                let limited = plane == 0 ? destY : destUV
                for row in 0..<(plane == 0 ? h : h/2) {
                    try Task.checkCancellation()
                    let src = full.advanced(by: row * CVPixelBufferGetBytesPerRowOfPlane(source, plane))
                    let dst = limited.advanced(by: row * CVPixelBufferGetBytesPerRowOfPlane(out, plane))
                    for x in 0..<w {
                        let value = Int(src.load(fromByteOffset: x, as: UInt8.self))
                        let code = plane == 0 ? 16 + (219*value + 127)/255 :
                            128 + Int((224.0 * Double(value - 128) / 255).rounded())
                        dst.storeBytes(of: UInt8(code), toByteOffset: x, as: UInt8.self)
                    }
                }
            }
            return out
        }
        func code(_ ptr: UnsafeMutableRawPointer, _ x: Int) -> Double {
            Double(ptr.load(fromByteOffset: 2*x, as: UInt16.self) >> 6)
        }
        for row in stride(from: 0, to: h, by: 2) {
            try Task.checkCancellation()
            let c = uv.advanced(by: row/2 * CVPixelBufferGetBytesPerRowOfPlane(source, 1))
            let chroma = destUV.advanced(by: row/2 * CVPixelBufferGetBytesPerRowOfPlane(out, 1))
            for x in stride(from: 0, to: w, by: 2) {
                let cb = (code(c,x)-512)/896, cr = (code(c,x+1)-512)/896
                var u = 0.0, v = 0.0
                for r in row...row+1 {
                    let line = y.advanced(by: r * CVPixelBufferGetBytesPerRowOfPlane(source, 0))
                    let dest = destY.advanced(by: r * CVPixelBufferGetBytesPerRowOfPlane(out, 0))
                    for i in x...x+1 {
                        let luma = (code(line,i)-64)/876
                        let rgb = PQToneMap.map([luma + 1.4746*cr, luma - 0.164553*cb - 0.571353*cr, luma + 1.8814*cb])
                        let l = 0.2126*rgb[0] + 0.7152*rgb[1] + 0.0722*rgb[2]
                        dest.storeBytes(of: UInt8((16 + 219*l).rounded()), toByteOffset: i, as: UInt8.self)
                        u += (rgb[2]-l)/1.8556
                        v += (rgb[0]-l)/1.5748
                    }
                }
                chroma.storeBytes(of: UInt8((128 + 56*u).rounded()), toByteOffset: x, as: UInt8.self)
                chroma.storeBytes(of: UInt8((128 + 56*v).rounded()), toByteOffset: x+1, as: UInt8.self)
            }
        }
        CVBufferSetAttachment(out, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(out, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(out, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
        return out
    }
}
