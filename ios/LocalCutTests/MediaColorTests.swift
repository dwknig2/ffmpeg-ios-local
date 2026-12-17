import XCTest
@testable import LocalCut

final class MediaColorTests: XCTestCase {
    static func source(transfer: String = "bt709", primaries: String = "bt709", depth: Int = 8, range: String = "tv") -> MediaColor {
        let stream = SourceDescriptor.Stream(index: 0, fields: ["color_primaries": primaries, "color_transfer": transfer,
            "color_space": primaries == "bt2020" ? "bt2020nc" : "bt709", "color_range": range,
            "pix_fmt": depth == 10 ? "yuv420p10le" : "yuv420p", "bits_per_raw_sample": depth], timestamps: [])
        return stream.color
    }
    func testUnknownAndContradictoryColorAreNotSDR() throws {
        let unknown = SourceDescriptor.Stream(index: 0, fields: [:], timestamps: []).color
        XCTAssertEqual(unknown.classification, .unknown)
        XCTAssertThrowsError(try ColorExecution.resolve(source: unknown, policy: .preserve, backend: .ffmpeg, options: FFmpegOptions()))
        XCTAssertEqual(Self.source(transfer: "smpte2084", primaries: "bt2020", depth: 8).classification, .contradictory)
        XCTAssertEqual(Self.source(transfer: "arib-std-b67", primaries: "bt2020", depth: 10).classification, .hlg)
    }
    func testHDRRequiresMatchingSoftwareMain10AndRejectsImplicitDowngrade() throws {
        let pq = Self.source(transfer: "smpte2084", primaries: "bt2020", depth: 10)
        var options = FFmpegOptions()
        let plan = try ColorExecution.resolve(source: pq, policy: .preserve, backend: .ffmpeg, options: options)
        XCTAssertEqual(plan.pixelFormat, "yuv420p10le")
        XCTAssertEqual(plan.profile, "main10")
        XCTAssertThrowsError(try ColorExecution.resolve(source: pq, policy: .sdr709, backend: .ffmpeg, options: options))
        XCTAssertThrowsError(try ColorExecution.resolve(source: pq, policy: .preserve, backend: .apple, options: options))
        options.encoder = "VideoToolbox"
        XCTAssertThrowsError(try ColorExecution.resolve(source: pq, policy: .preserve, backend: .ffmpeg, options: options))
        options.encoder = "Software"; options.codec = "H.264"
        XCTAssertThrowsError(try ColorExecution.resolve(source: pq, policy: .preserve, backend: .ffmpeg, options: options))
        options.codec = "HEVC"; options.brightness = 0.1
        XCTAssertThrowsError(try ColorExecution.resolve(source: pq, policy: .preserve, backend: .ffmpeg, options: options))
    }
    func testRangeConversionIsNotJustTagging() throws {
        let plan = try ColorExecution.resolve(source: Self.source(range: "pc"), policy: .sdr709, backend: .ffmpeg, options: FFmpegOptions())
        XCTAssertEqual(plan.range, "tv")
        XCTAssertTrue(plan.conversion?.contains("in_range=pc:out_range=tv") == true)
        let unchanged = try ColorExecution.resolve(source: Self.source(range: "pc"), policy: .preserve, backend: .ffmpeg, options: FFmpegOptions())
        XCTAssertNil(unchanged.conversion)
        XCTAssertEqual(unchanged.range, "pc")
    }
    func testPQReferenceTransformAndExplicitToneMapping() throws {
        XCTAssertEqual(PQToneMap.map([0, 0, 0])[0], 0, accuracy: 1e-9)
        // ST 2084 code 0.5080784215 is 100 cd/m². Reinhard with white=10
        // maps 100-nit relative luminance 1 to 0.505 before Rec.709 encoding.
        let expected = 1.099 * pow(0.505, 0.45) - 0.099
        for value in PQToneMap.map([0.5080784215, 0.5080784215, 0.5080784215]) { XCTAssertEqual(value, expected, accuracy: 0.0001) }
        let pq = Self.source(transfer: "smpte2084", primaries: "bt2020", depth: 10)
        let plan = try ColorExecution.resolve(source: pq, policy: .toneMapPQ1000, backend: .ffmpeg, options: FFmpegOptions())
        XCTAssertEqual(plan.conversion, "pq-reinhard-lut")
        XCTAssertEqual(plan.transfer, "bt709")
    }
}

@MainActor
final class ColorFixtureTests: XCTestCase {
    func testNativeMain10PQAndHLGPreserveDecodedPatchValues() async throws {
        for transfer in ["smpte2084", "arib-std-b67"] {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let source = folder.appendingPathComponent("source.yuv"), output = folder.appendingPathComponent("output.mp4"), decoded = folder.appendingPathComponent("decoded.yuv")
            var bytes = Data()
            for value in Array(repeating: UInt16(512), count: 64 * 64) + Array(repeating: UInt16(512), count: 64 * 64 / 2) {
                bytes.append(UInt8(value & 255)); bytes.append(UInt8(value >> 8))
            }
            try bytes.write(to: source)
            var options = FFmpegOptions(); options.crf = 0; options.threads = 1; options.preset = "ultrafast"
            let plan = try ColorExecution.resolve(source: MediaColorTests.source(transfer: transfer, primaries: "bt2020", depth: 10), policy: .preserve, backend: .ffmpeg, options: options)
            try await FFmpegService().execute(["-y", "-f", "rawvideo", "-pixel_format", "yuv420p10le", "-video_size", "64x64", "-framerate", "24", "-i", source.path,
                "-frames:v", "1", "-c:v", "libx265", "-x265-params", "lossless=1:pools=1:frame-threads=1", "-pix_fmt", plan.pixelFormat] + plan.metadataArguments + [output.path])
            let descriptor = try await SourceInspection.read(output, selection: MediaSelection(mediaID: UUID(), generation: UUID()))
            let video = try XCTUnwrap(descriptor.streams.first)
            XCTAssertEqual(video.bitDepth.value, 10)
            XCTAssertEqual(video.transfer.value, transfer)
            try await FFmpegService().execute(["-y", "-i", output.path, "-frames:v", "1", "-pix_fmt", "yuv420p10le", "-f", "rawvideo", decoded.path])
            XCTAssertEqual(try Data(contentsOf: decoded), bytes, "Lossless neutral patch must retain samples, not only tags")
        }
    }
    func testNativePQToSDRChangesDecodedSamples() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("pq.yuv"), lut = folder.appendingPathComponent("tone.cube"), decoded = folder.appendingPathComponent("sdr.yuv")
        // Neutral PQ 100 nit patch, limited range 10-bit: 64 + 876 * PQ(100).
        let code = UInt16((64 + 876 * 0.5080784215).rounded())
        var bytes = Data()
        for value in Array(repeating: code, count: 64 * 64) + Array(repeating: UInt16(512), count: 64 * 64 / 2) {
            bytes.append(UInt8(value & 255)); bytes.append(UInt8(value >> 8))
        }
        try bytes.write(to: source)
        try await Task.detached { try PQToneMap.write(to: lut) }.value
        let filter = try PQToneMap.filter(lut: lut, inputRange: "tv")
        try await FFmpegService().execute(["-y", "-f", "rawvideo", "-pixel_format", "yuv420p10le", "-video_size", "64x64", "-framerate", "24", "-i", source.path,
            "-vf", filter, "-frames:v", "1", "-pix_fmt", "yuv420p", "-f", "rawvideo", decoded.path])
        let result = try Data(contentsOf: decoded)
        let expected = 16 + 219 * (1.099 * pow(0.505, 0.45) - 0.099)
        XCTAssertEqual(Double(result[0]), expected, accuracy: 4, "Includes 33³ LUT interpolation and integer range rounding")
        XCTAssertGreaterThan(abs(Double(result[0]) - (16 + 219 * 0.5080784215)), 20, "Retagging cannot pass the tone-map sample test")
    }
}
