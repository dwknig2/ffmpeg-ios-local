import AVFoundation
import XCTest
@testable import LocalCut

final class MediaColorTests: XCTestCase {
    static func source(transfer: String = "bt709", primaries: String = "bt709", depth: Int = 8, range: String = "tv", sideData: [[String: Any]] = []) -> MediaColor {
        let stream = SourceDescriptor.Stream(index: 0, fields: ["color_primaries": primaries, "color_transfer": transfer,
            "color_space": primaries == "bt2020" ? "bt2020nc" : "bt709", "color_range": range,
            "pix_fmt": depth == 10 ? "yuv420p10le" : "yuv420p", "bits_per_raw_sample": depth, "side_data_list": sideData], timestamps: [])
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
        let nativePreserve = try ColorExecution.resolve(source: pq, policy: .preserve, backend: .apple, options: options)
        XCTAssertEqual(nativePreserve.pixelFormat, "yuv420p10le")
        XCTAssertEqual(nativePreserve.transfer, "smpte2084")
        XCTAssertEqual(nativePreserve.policy, .preserve)
        options.encoder = "VideoToolbox"
        XCTAssertThrowsError(try ColorExecution.resolve(source: pq, policy: .preserve, backend: .ffmpeg, options: options))
        options.encoder = "Software"; options.codec = "H.264"
        XCTAssertThrowsError(try ColorExecution.resolve(source: pq, policy: .preserve, backend: .ffmpeg, options: options))
        options.codec = "HEVC"; options.brightness = 0.1
        XCTAssertThrowsError(try ColorExecution.resolve(source: pq, policy: .preserve, backend: .ffmpeg, options: options))
    }
    func testUnsupportedAndDynamicTagsCannotBeReinterpreted() throws {
        let options = FFmpegOptions()
        XCTAssertThrowsError(try ColorExecution.resolve(source: Self.source(transfer: "smpte170m"), policy: .interpret709, backend: .ffmpeg, options: options))
        XCTAssertThrowsError(try ColorExecution.resolve(source: Self.source(primaries: "bt2020"), policy: .interpret709, backend: .ffmpeg, options: options))
        XCTAssertThrowsError(try ColorExecution.resolve(source: Self.source(sideData: [["side_data_type": "DOVI configuration record"]]), policy: .preserve, backend: .ffmpeg, options: options))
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
    func testVideoToolboxRequiresIndependentCodecAndSampleEvidence() async throws {
        for codec in ["H.264", "HEVC"] {
            var options = FFmpegOptions()
            options.encoder = "VideoToolbox"
            options.codec = codec
            let source = MediaColorTests.source()
            XCTAssertThrowsError(try ColorExecution.resolve(source: source, policy: .preserve, backend: .ffmpeg, options: options))
            let evidence = try await VideoToolboxEvidence.probe(codec: codec)
            print("VideoToolbox \(codec): \(evidence.diagnostic)")
            if evidence.supportsLimited709 {
                let plan = try ColorExecution.resolve(source: source, policy: .preserve, backend: .ffmpeg, options: options, hardware: evidence)
                XCTAssertEqual(plan.range, "tv")
                XCTAssertEqual(plan.pixelFormat, "yuv420p")
            } else {
                XCTAssertFalse(evidence.diagnostic.isEmpty)
                XCTAssertThrowsError(try ColorExecution.resolve(source: source, policy: .preserve, backend: .ffmpeg, options: options, hardware: evidence))
            }
        }
    }

    func testNativeMain10PQAndHLGPreserveDecodedPatchValues() async throws {
        for transfer in ["bt709", "smpte2084", "arib-std-b67"] {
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
            let metadata: [[String: Any]] = transfer == "smpte2084" ? [
                ["side_data_type": "Mastering display metadata", "green_x": "8500/50000", "green_y": "39850/50000", "blue_x": "6550/50000", "blue_y": "2300/50000", "red_x": "35400/50000", "red_y": "14600/50000", "white_point_x": "15635/50000", "white_point_y": "16450/50000", "max_luminance": "1000/1", "min_luminance": "5/1000"],
                ["side_data_type": "Content light level metadata", "max_content": 1000, "max_average": 400]
            ] : []
            let plan = try ColorExecution.resolve(source: MediaColorTests.source(transfer: transfer, primaries: transfer == "bt709" ? "bt709" : "bt2020", depth: 10, sideData: metadata), policy: .preserve, backend: .ffmpeg, options: options)
            let encoderMetadata = try plan.x265Metadata().map { ":" + $0 } ?? ""
            try await FFmpegService().execute(["-y", "-f", "rawvideo", "-pixel_format", "yuv420p10le", "-video_size", "64x64", "-framerate", "24",
                "-color_range", "tv", "-colorspace", transfer == "bt709" ? "bt709" : "bt2020nc",
                "-color_primaries", transfer == "bt709" ? "bt709" : "bt2020", "-color_trc", transfer,
                "-i", source.path, "-frames:v", "1", "-c:v", "libx265", "-bf", "0", "-x265-params", "lossless=1:pools=1:frame-threads=1" + encoderMetadata, "-pix_fmt", "+" + plan.pixelFormat] + plan.metadataArguments + [output.path])
            let descriptor = try await SourceInspection.read(output, selection: MediaSelection(mediaID: UUID(), generation: UUID()))
            let video = try XCTUnwrap(descriptor.streams.first)
            XCTAssertEqual(video.bitDepth.value, 10)
            XCTAssertEqual(video.transfer.value, transfer)
            if transfer == "smpte2084" {
                XCTAssertNotNil(video.color.mastering.value)
                XCTAssertEqual(video.color.contentLight.value?["max_content"], "1000")
            }
            try await FFmpegService().execute(["-y", "-i", output.path, "-frames:v", "1", "-pix_fmt", "yuv420p10le", "-f", "rawvideo", decoded.path])
            XCTAssertEqual(try Data(contentsOf: decoded), bytes, "Lossless neutral patch must retain samples, not only tags")
            if transfer == "smpte2084" {
                let lut = folder.appendingPathComponent("tone.cube"), sdr = folder.appendingPathComponent("sdr.mp4")
                try await Task.detached { try PQToneMap.write(to: lut) }.value
                let mapped = try ColorExecution.resolve(source: video.color, policy: .toneMapPQ1000, backend: .ffmpeg, options: options)
                try await FFmpegService().execute(["-y", "-i", output.path, "-vf", try PQToneMap.filter(lut: lut, inputRange: "tv"),
                    "-frames:v", "1", "-c:v", "libx264", "-threads", "1", "-qp", "0", "-pix_fmt", "yuv420p"] + mapped.metadataArguments + [sdr.path])
                let inspected = try await SourceInspection.read(sdr, selection: MediaSelection(mediaID: UUID(), generation: UUID()))
                let color = try XCTUnwrap(inspected.streams.first?.color)
                XCTAssertEqual(color.classification, .sdr)
                XCTAssertEqual(color.transfer.value, .bt709)
                XCTAssertNil(color.mastering.value)
                XCTAssertNil(color.contentLight.value)
            }
        }
    }
    func testAppleSDRAndFullRangeConversionDecodedSamples() async throws {
        for range in ["tv", "pc"] {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let raw = folder.appendingPathComponent("source.yuv"), source = folder.appendingPathComponent("source.mp4")
            let output = folder.appendingPathComponent("apple.mp4"), decoded = folder.appendingPathComponent("decoded.yuv")
            try Data(repeating: 128, count: 64 * 64 * 3 / 2).write(to: raw)
            try await FFmpegService().execute(["-y", "-stream_loop", "-1", "-f", "rawvideo", "-pixel_format", "yuv420p", "-video_size", "64x64", "-framerate", "24", "-i", raw.path,
                "-t", "0.5", "-c:v", "libx264", "-threads", "1", "-profile:v", "high", "-qp", "1", "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709", "-color_range", range, source.path])
            let asset = AVURLAsset(url: source)
            var options = FFmpegOptions(); options.codec = "H.264"
            let plan = try ColorExecution.resolve(source: MediaColorTests.source(range: range), policy: .sdr709, backend: .apple, options: options)
            let composition = try await LivePreviewCoordinator.makeComposition(asset: asset, settings: LivePreviewSettings(crop: .original, cropPosition: 0.5, exportEngine: "Apple", options: options), color: plan)
            let session = try XCTUnwrap(AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality))
            session.outputURL = output; session.outputFileType = .mp4; session.videoComposition = composition
            await withCheckedContinuation { continuation in session.exportAsynchronously { continuation.resume() } }
            XCTAssertEqual(session.status, .completed, session.error?.localizedDescription ?? "")
            let descriptor = try await SourceInspection.read(output, selection: MediaSelection(mediaID: UUID(), generation: UUID()))
            XCTAssertEqual(descriptor.streams.first?.primaries.value, "bt709")
            try await FFmpegService().execute(["-y", "-i", output.path, "-frames:v", "1", "-pix_fmt", "yuv420p", "-f", "rawvideo", decoded.path])
            let value = try Data(contentsOf: decoded)[0]
            XCTAssertEqual(Double(value), range == "tv" ? 128 : 16 + 219 * 128 / 255, accuracy: 3)
        }
    }

    func testSoftwareFullRangeConversionDecodedSamples() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let raw = folder.appendingPathComponent("source.yuv"), output = folder.appendingPathComponent("converted.yuv")
        try Data(repeating: 128, count: 64 * 64 * 3 / 2).write(to: raw)
        let plan = try ColorExecution.resolve(source: MediaColorTests.source(range: "pc"), policy: .sdr709, backend: .ffmpeg, options: FFmpegOptions())
        try await FFmpegService().execute(["-y", "-f", "rawvideo", "-pixel_format", "yuv420p", "-video_size", "64x64", "-i", raw.path,
            "-vf", try XCTUnwrap(plan.conversion), "-frames:v", "1", "-pix_fmt", "yuv420p", "-f", "rawvideo", output.path])
        XCTAssertEqual(Double(try Data(contentsOf: output)[0]), 16 + 219 * 128 / 255, accuracy: 1)
    }

    func testPQColoredPatchUsesPrimaryConversionAndToneMapping() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("pq.yuv"), lut = folder.appendingPathComponent("tone.cube"), output = folder.appendingPathComponent("rgb.raw")
        // PQ RGB [0.58, 0.45, 0.32], BT.2020 nonconstant-luminance matrix,
        // rounded to limited-range 10-bit Y/Cb/Cr = [481, 437, 575].
        var bytes = Data()
        for (code, count) in [(UInt16(481), 4096), (UInt16(437), 1024), (UInt16(575), 1024)] {
            for _ in 0..<count { bytes.append(UInt8(code & 255)); bytes.append(UInt8(code >> 8)) }
        }
        try bytes.write(to: source)
        try await Task.detached { try PQToneMap.write(to: lut) }.value
        let filter = try PQToneMap.filter(lut: lut, inputRange: "tv") + ",scale=in_color_matrix=bt709:in_range=tv:out_range=pc,format=rgb24"
        try await FFmpegService().execute(["-y", "-f", "rawvideo", "-pixel_format", "yuv420p10le", "-video_size", "64x64", "-i", source.path,
            "-vf", filter, "-frames:v", "1", "-f", "rawvideo", output.path])
        let result = try Data(contentsOf: output)
        // Independent ST2084/BT.2020->709/Reinhard calculation, with output gamut clipping.
        for (index, expected) in [255.0, 110.0, 30.0].enumerated() {
            XCTAssertEqual(Double(result[index]), expected, accuracy: 5, "Includes 33³ interpolation and two integer YCbCr conversions")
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
