import XCTest
@testable import LocalCut

final class MediaTimingTests: XCTestCase {
    func testCanonicalRatesAndOverflowSafeComparison() throws {
        for rate in ["24000/1001", "24/1", "25/1", "30000/1001", "30/1", "50/1", "60000/1001", "60/1", "137/7"] {
            let value = try XCTUnwrap(MediaRatio(rate))
            XCTAssertEqual(try JSONDecoder().decode(MediaRatio.self, from: JSONEncoder().encode(value)), value)
        }
        XCTAssertEqual(MediaRatio("60000/2002"), MediaRatio("30000/1001"))
        XCTAssertLessThan(MediaRatio(Int64.max - 1, Int64.max)!, MediaRatio(Int64.max, Int64.max - 1)!)
        XCTAssertEqual(try MediaRatio(Int64.max, 2)!.multiplied(by: MediaRatio(2, Int64.max)!), MediaRatio(1, 1))
        XCTAssertThrowsError(try MediaRatio(Int64.max, 1)!.multiplied(by: MediaRatio(2, 1)!))
        XCTAssertThrowsError(try JSONDecoder().decode(MediaRatio.self, from: Data("{\"numerator\":1,\"denominator\":0}".utf8)))
    }
    func testSignedTimesConversionAndExtremeComparison() throws {
        let negative = MediaRatio.Timestamp(ticks: -90000, timeBase: MediaRatio(1, 90000)!)
        XCTAssertEqual(try negative.converted(to: MediaRatio(1, 1000)!).ticks, -1000)
        XCTAssertLessThan(negative, MediaRatio.Timestamp(ticks: 0, timeBase: MediaRatio(1, 1)!))
        let huge = MediaRatio.Timestamp(ticks: Int64.max, timeBase: MediaRatio(Int64.max, 1)!)
        XCTAssertGreaterThan(huge, MediaRatio.Timestamp(ticks: Int64.max, timeBase: MediaRatio(1, Int64.max)!))
        XCTAssertThrowsError(try huge.converted(to: MediaRatio(1, 1)!))
    }
    func testCadenceUncertaintyAndMalformedTimestamps() {
        var cfr = CadenceEvidence(scope: .decodedWholeStream)
        for tick in [9000, 12003, 15006, 18009] { cfr.consume(pts: Int64(tick), dts: nil) }
        XCTAssertEqual(cfr.classification, .uniformWithinOneTick)
        var vfr = CadenceEvidence(scope: .decodedWholeStream)
        for tick in [0, 3003, 9009, 12012] { vfr.consume(pts: Int64(tick), dts: nil) }
        XCTAssertEqual(vfr.classification, .irregular)
        vfr.consume(pts: 12012, dts: nil)
        vfr.consume(pts: nil, dts: nil)
        XCTAssertEqual(vfr.duplicates, 1)
        XCTAssertEqual(vfr.missingPTS, 1)
        XCTAssertEqual(vfr.classification, .malformed)
        var packets = CadenceEvidence(scope: .packetSample)
        for (pts, dts) in [(0, -2), (3, -1), (1, 0), (2, 1)] { packets.consume(pts: Int64(pts), dts: Int64(dts)) }
        XCTAssertGreaterThan(packets.reordered, 0)
        XCTAssertEqual(packets.discontinuities, 0)
        XCTAssertEqual(packets.classification, .insufficient)
    }
    func testLegacyIntegerRecipeMigrationAndFractionalCommand() throws {
        let legacy = try JSONDecoder().decode(FFmpegOptions.self, from: Data("{\"fps\":25}".utf8))
        XCTAssertEqual(legacy.timingPolicy, .constantRate(MediaRatio(25, 1)!))
        var fractional = legacy
        fractional.fractionalRate = MediaRatio("30000/1001")
        let args = try fractional.arguments(input: URL(fileURLWithPath: "/source.mp4"), output: URL(fileURLWithPath: "/output.mp4"), start: 0, duration: 1, crop: .original, position: 0.5)
        XCTAssertTrue(args.contains("30000/1001"))
        XCTAssertFalse(ProxyTimingEvidence.approximateUnmapped.frameAccurate)
    }
}

@MainActor
final class TimingFixtureTests: XCTestCase {
    func testDecodedWholeStreamFractionalAndUnusualRates() async throws {
        for rate in ["24000/1001", "30000/1001", "60000/1001", "137/7"] {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("timing-\(UUID().uuidString).mp4")
            defer { try? FileManager.default.removeItem(at: url) }
            try await FFmpegService().execute(["-y", "-f", "lavfi", "-i", "testsrc2=size=64x64:rate=\(rate)",
                "-t", "1", "-c:v", "libx264", "-threads", "1", "-bf", "2", "-video_track_timescale", "120000", url.path])
            let summaries = try await SourceInspection.analyzeFrames(url)
            let video = try XCTUnwrap(summaries[0])
            XCTAssertEqual(video.scope, .decodedWholeStream)
            XCTAssertEqual(video.classification, .uniformWithinOneTick, rate)
            XCTAssertGreaterThan(video.count, 10)
        }
    }
    func testRationalTrimCaptureRejectsUnrepresentableUISeconds() throws {
        let project = EditingProject()
        project.reset(for: 10)
        project.setTrim(start: 0.123456, end: 1.234567)
        let recipe = RenderJob.Recipe(project: project)
        XCTAssertEqual(recipe.trimStart?.ticks, 123456)
        XCTAssertEqual(recipe.renderTicks(test: false), 1111111)
        project.start = .nan
        XCTAssertFalse(RenderJob.Recipe(project: project).hasValidRange)
    }
    func testNativeVFRNonzeroStartAndAudioOffset() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("vfr-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: url) }
        try await FFmpegService().execute(["-y", "-f", "lavfi", "-i", "testsrc2=size=64x64:rate=30",
            "-itsoffset", "0.125", "-f", "lavfi", "-i", "sine=frequency=1000:sample_rate=48000",
            "-t", "1", "-vf", "select='not(eq(mod(n,3),1))'", "-fps_mode", "vfr", "-c:v", "libx264", "-threads", "1",
            "-c:a", "aac", "-output_ts_offset", "2", "-video_track_timescale", "120000", url.path])
        let started = Date()
        let summaries = try await SourceInspection.analyzeFrames(url)
        print("LCUT-007A full frame scan seconds: \(Date().timeIntervalSince(started)); streams: \(summaries.count)")
        XCTAssertEqual(summaries[0]?.classification, .irregular)
        XCTAssertGreaterThan(summaries[0]?.firstPTS ?? 0, 0)
        XCTAssertGreaterThan(summaries[1]?.firstPTS ?? 0, 0)
        XCTAssertNotNil(summaries[0]?.minimumFrameDuration)
    }

    func testStreamingAnalysisGapsDuplicatesMissingAndOffsets() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("stream_index=0|pts=-100|pkt_dts=-102\nstream_index=0|pts=0|pkt_dts=-2\nstream_index=0|pts=300|pkt_dts=298\nstream_index=0|pts=300|pkt_dts=299\nstream_index=0|pts=N/A|pkt_dts=300\nstream_index=1|pts=480|pkt_dts=480\n".utf8).write(to: url)
        let summaries = try SourceInspection.parseFrames(url)
        XCTAssertEqual(summaries[0]?.duplicates, 1)
        XCTAssertEqual(summaries[0]?.missingPTS, 1)
        XCTAssertEqual(summaries[0]?.firstPTS, -100)
        XCTAssertEqual(summaries[1]?.firstPTS, 480)
    }
}
