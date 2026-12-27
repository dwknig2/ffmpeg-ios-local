#if DEBUG
import AVFoundation
import XCTest
@testable import LocalCut

@MainActor
final class ColorTrialTests: XCTestCase {
    func testMain10SDR() async throws { try await exercise(.main10) }
    func testMain10PQ() async throws { try await exercise(.pq) }
    func testMain10HLG() async throws { try await exercise(.hlg) }
    func testFullRangeAVC() async throws { try await exercise(.full, control: .copyFullRange) }
    func testFullRangeToLimited() async throws { try await exercise(.limited) }
    func testFullRangeEncoderRejectsSilentRangeChange() async throws {
        try await exercise(.full, control: .color(.full, 4_000_000))
    }
    func testExplicitReinhard() async throws { try await exercise(.tone) }

    private func exercise(_ mode: ColorTrial, control: WriterTrial.Control? = nil) async throws {
        NativeFFmpegRunner.didStart = { XCTFail("Unexpected worker \($0)") }
        defer { NativeFFmpegRunner.didStart = nil }
        let resource = (mode == .tone ? "pq" : (mode == .limited ? "full" : mode.rawValue)) + "27"
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: resource, withExtension: "mp4"))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let playback = PlaybackController()
        let library = MediaLibraryStore(playback: playback, storage: root)
        let project = EditingProject()
        await library.importFile(url)
        await library.waitForInspection()
        let source = try XCTUnwrap(library.sourceDescriptor, library.inspectionStatus)
        XCTAssertTrue(mode.matches(source), String(describing: source.video))
        // The coarse query describes the standard 8-bit Rec.709 validator.
        // Experimental Main10/HDR/tone-map trials use the immutable writer-trial
        // contract instead and intentionally remain outside that baseline query.
        let standardNativeSupport = NativeArtifactValidator.supports(source: source, engine: "Apple", codec: mode.codec)
        XCTAssertEqual(standardNativeSupport, mode == .full || mode == .limited,
            "The standard validator must not claim generic support for \(mode.rawValue); writer-trial support is checked from the captured job.")
        project.reset(for: library.duration)
        project.exportEngine = "Apple"
        project.codec = mode.codec
        project.ffmpeg.audio = "Remove"
        project.ffmpeg.colorPolicy = mode.policy
        let renderer = RenderCoordinator(library: library, project: project, playback: playback)
        try await WriterTrial.$control.withValue(control ?? .color(mode, 4_000_000)) {
            let result = await renderer.export(test: false)
            if mode == .full, control != .copyFullRange, result == nil {
                // A limited-range encoder cannot satisfy preservation. Assert the
                // precise rejection, with no publication or fallback allowed.
                XCTAssertTrue(renderer.status.contains("Expected pc, observed tv"), renderer.status)
                XCTAssertEqual(renderer.lastOutcome, .failed)
                XCTAssertNil(renderer.completedArtifact)
                XCTAssertNil(renderer.result)
                let reportURL = try XCTUnwrap(renderer.lastReportURL)
                defer { try? FileManager.default.removeItem(at: reportURL) }
                let failure = try JSONDecoder().decode(ProcessingFailure.self, from: Data(contentsOf: reportURL))
                XCTAssertEqual(failure.outcome, "failed")
                XCTAssertEqual(failure.observed?.video?.range.value, "tv")
                XCTAssertEqual(failure.validation?.accepted, false)
                XCTAssertNotNil(failure.job.encoderDigest)
                XCTAssertFalse(FileManager.default.fileExists(atPath: failure.job.stagingDirectory.path))
                XCTAssertFalse(FileManager.default.fileExists(atPath: failure.job.destination.path))
                print("LCUT3D full AVC re-encode blocked: \(renderer.status)")
                return
            }
            let file = try XCTUnwrap(result, renderer.status)
            defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
            let artifact = try XCTUnwrap(renderer.completedArtifact)
            XCTAssertTrue(artifact.report.criteria.contains {
                $0.name == "Apple-native isolation" && $0.outcome == .passed
            }, renderer.status)
            let output = try XCTUnwrap(renderer.completedArtifact?.output.video)
            XCTAssertEqual(output.bitDepth.value, mode.outputTen ? 10 : 8)
            XCTAssertEqual(output.color.classification, mode == .pq ? .pq : (mode == .hlg ? .hlg : .sdr))
            XCTAssertEqual(output.range.value, mode == .full ? "pc" : "tv")
            XCTAssertEqual(output.decoded?.count, 6)
            try await verifySamples(file, mode: mode)
            project.ffmpeg.colorPolicy = mode == .tone ? .preserve : .toneMapPQ1000
            let mismatch = await renderer.export(test: false)
            XCTAssertNil(mismatch)
            XCTAssertTrue(renderer.status.contains("Unqualified"), renderer.status)
            XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        }
    }

    private func verifySamples(_ url: URL, mode: ColorTrial) async throws {
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: try XCTUnwrap(tracks.first),
            outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: mode.outputFormat])
        reader.add(output)
        XCTAssertTrue(reader.startReading())
        var expected = mode == .tone ? [16,17,45,66,171,216,235,235] :
            (mode == .full ? [0,16,64,96,128,180,235,255] : [64,127,255,383,509,637,723,940])
        if mode == .limited { expected = [16,30,71,98,126,171,218,235] }
        var chroma = mode == .tone ? [101,238] : (mode == .full ? [105,159] : [428,606])
        if mode == .limited { chroma = [108,155] }
        var maximum = 0
        for _ in 0..<6 {
            let frame = try XCTUnwrap(output.copyNextSampleBuffer())
            let image = try XCTUnwrap(CMSampleBufferGetImageBuffer(frame))
            XCTAssertEqual(CVPixelBufferGetPixelFormatType(image), mode.outputFormat)
            guard CVPixelBufferLockBaseAddress(image, .readOnly) == kCVReturnSuccess else { return XCTFail("Lock failed") }
            defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
            func read(_ plane: Int, _ x: Int, _ row: Int) throws -> Int {
                let address = try XCTUnwrap(CVPixelBufferGetBaseAddressOfPlane(image, plane))
                    .advanced(by: row * CVPixelBufferGetBytesPerRowOfPlane(image, plane))
                if mode.outputTen { return Int(address.load(fromByteOffset: x*2, as: UInt16.self) >> 6) }
                return Int(address.load(fromByteOffset: x, as: UInt8.self))
            }
            for (bar,value) in expected.enumerated() {
                let actual = try read(0, 20 + bar*40, 96)
                maximum = max(maximum, abs(actual - value))
            }
            for index in 0...1 { maximum = max(maximum, abs(try read(1, 140+index, 48) - chroma[index])) }
        }
        print("LCUT3D \(mode) maximum code error \(maximum)")
        XCTAssertLessThanOrEqual(maximum, mode.outputTen ? 6 : 4)
        XCTAssertNil(output.copyNextSampleBuffer())
        XCTAssertEqual(reader.status, .completed)
    }
}
#endif
