import AVFoundation
import XCTest
@testable import LocalCut

/// Encode only synthetic frames. Raw Y is the oracle, AVC copies exercise import.
final class MotionFixtureTests: XCTestCase {
    func testNativeMotionFixtures() async throws {
        for sparse in [true, false] {
            let name = sparse ? "lowlight-vfr" : "lowlight-30"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".mp4")
            defer { try? FileManager.default.removeItem(at:url) }
            let writer = try AVAssetWriter(outputURL:url,fileType:.mp4)
            let frames = sparse ? MotionBenchmark.anchors : Array(0..<30)
            let input = AVAssetWriterInput(mediaType:.video,outputSettings:[
                AVVideoCodecKey:AVVideoCodecType.h264,
                AVVideoWidthKey:MotionBenchmark.width,AVVideoHeightKey:MotionBenchmark.height,
                AVVideoColorPropertiesKey:[
                    AVVideoColorPrimariesKey:AVVideoColorPrimaries_ITU_R_709_2,
                    AVVideoTransferFunctionKey:AVVideoTransferFunction_ITU_R_709_2,
                    AVVideoYCbCrMatrixKey:AVVideoYCbCrMatrix_ITU_R_709_2],
                AVVideoCompressionPropertiesKey:[AVVideoAverageBitRateKey:3_000_000,
                    AVVideoAllowFrameReorderingKey:false,AVVideoExpectedSourceFrameRateKey:30]
            ])
            input.mediaTimeScale = 600
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:input,sourcePixelBufferAttributes:nil)
            writer.add(input)
            guard writer.startWriting() else { return XCTFail("Fixture writer unavailable") }
            writer.startSession(atSourceTime:.zero)
            for i in frames {
                while !input.isReadyForMoreMediaData {
                    guard writer.status == .writing else { return XCTFail("Fixture encoder stopped") }
                    try await Task.sleep(for:.milliseconds(2))
                }
                let frame = try MotionBenchmark.frame(i)
                XCTAssertTrue(adaptor.append(frame,withPresentationTime:CMTime(value:Int64(i),timescale:30)))
            }
            writer.endSession(atSourceTime:CMTime(value:1,timescale:1))
            input.markAsFinished()
            await writer.finishWriting()
            XCTAssertEqual(writer.status,.completed)
            let data = try Data(contentsOf:url)
            let attachment = XCTAttachment(data:data,uniformTypeIdentifier:"public.mpeg-4")
            attachment.name = name+".mp4"
            attachment.lifetime = .keepAlways
            add(attachment)
            let descriptor = try await NativeInspection.read(url,selection:MediaSelection(mediaID:UUID(),generation:UUID()))
            let cadence = try XCTUnwrap(descriptor.video?.decoded)
            XCTAssertEqual(cadence.count,Int64(frames.count))
            XCTAssertEqual(cadence.classification,sparse ? .irregular : .uniformWithinOneTick)
            XCTAssertEqual(descriptor.video?.range.value,"tv")
            XCTAssertEqual(descriptor.video?.transfer.value,"bt709")
            XCTAssertEqual(try XCTUnwrap(descriptor.duration.value),1,accuracy:0.001)
            print("LCUT009 fixture \(name) \(try ArtifactStorage.digest(url).1)")
        }
    }
}
