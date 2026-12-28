import AVFoundation
import VideoToolbox
import Vision
import MetalPerformanceShaders

enum MotionMethod: String, Codable, CaseIterable, Sendable {
    case duplicate = "Frame duplication"
    case blend = "Frame blending"
    case toolbox = "VideoToolbox interpolation"
    case vision = "Vision flow + Metal"
    case adaptive = "Adaptive block motion"

    static var capabilities: String {
        #if targetEnvironment(simulator)
        let vt = "unavailable: VideoToolbox frame-rate conversion is not declared for the iOS Simulator SDK"
        #else
        let vt = VTFrameRateConversionConfiguration.isSupported
            ? "available" : "unavailable: VideoToolbox reported isSupported=false"
        #endif
        let gpu = MTLCreateSystemDefaultDevice()
        let mps = gpu.map { MPSSupportsMTLDevice($0) } ?? false
        return "VT frame conversion: \(vt) · Vision flow revisions: \(VNGenerateOpticalFlowRequest.supportedRevisions.count) · Metal: \(gpu?.name ?? "unavailable") · MPS: \(mps). Format and session support checked at execution."
    }
}

struct MotionSettings: Codable, Equatable, Sendable {
    var method: MotionMethod = .duplicate
    var gapMS = 125
    var cutLimit:Int?
    var confidencePercent:Int?
    var occlusionLimit:Int?

    func validate() throws {
        guard gapMS > 0, (0...255).contains(cutLimit ?? 58),
              (0...100).contains(confidencePercent ?? 35), (0...255).contains(occlusionLimit ?? 36) else {
            throw StudioError.message("Motion gap must be positive; cut and occlusion thresholds use 0–255 and confidence uses 0–100%.")
        }
    }
}

struct MotionSummary: Codable, Sendable {
    var captured = 0, duplicated = 0, synthesized = 0
    var decisions: [String:Int] = [:]
    var seconds = 0.0, fps = 0.0
    var peakRSS: UInt64 = 0
    var thermalStart = ProcessInfo.processInfo.thermalState.rawValue
    var thermalEnd = 0
    var manifestSHA256 = ""
    var count: Int { captured + duplicated + synthesized }
}

/// Each writer owns one processor, one frame pair and a streaming decision file.
/// Source and output clocks are preserved separately, including fractional trims.
final class MotionRenderer {
    struct Picture {
        let image: CVPixelBuffer
        let decision: String
        var confidence: Double? = nil
        var generated: Bool = false
    }
    private let config: MotionSettings
    private let pool: CVPixelBufferPool
    private var processor: VTFrameProcessor?
    private var metal: VisionSynthesis?
    private let manifest: URL?
    private var log: FileHandle?
    private var summary = MotionSummary()
    private let start = ProcessInfo.processInfo.systemUptime
    private var cut: Bool?
    private var blocks: BlockMotion?
    private var previousPair: CMTime?

    init(width: Int, height: Int, settings: MotionSettings, directory: URL? = nil) throws {
        try settings.validate()
        self.config = settings
        let format = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        let attrs: [String:Any] = [kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height, kCVPixelBufferPixelFormatTypeKey as String: format,
            kCVPixelBufferMetalCompatibilityKey as String: true, kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String:Any]]
        var buffers: CVPixelBufferPool?
        let poolStatus = CVPixelBufferPoolCreate(nil, nil, attrs as CFDictionary, &buffers)
        guard poolStatus == kCVReturnSuccess, let buffers else {
            throw NativeExecutionFailure.rejected(component: "Core Video", operation: "CVPixelBufferPoolCreate",
                stage: "interpolation setup", result: "returned CVReturn \(poolStatus)",
                requested: ["pixelFormat": NativeInspection.fourCC(format), "width": String(width), "height": String(height)])
        }
        pool = buffers
        manifest = directory?.appendingPathComponent("frames.csv")
        if let manifest {
            try Data("outputTicks,outputScale,leftTicks,leftScale,rightTicks,rightScale,decision,confidence\n".utf8).write(to: manifest, options: .withoutOverwriting)
            log = try FileHandle(forWritingTo: manifest)
            try log?.seekToEnd()
        }
        if settings.method == .toolbox {
            #if targetEnvironment(simulator)
            throw NativeExecutionFailure.unavailable(component: "VideoToolbox", operation: "VTFrameRateConversionConfiguration",
                stage: "interpolation capability", reason: "the VideoToolbox frame-rate-conversion declarations are unavailable in the iOS Simulator SDK",
                requested: ["width": String(width), "height": String(height), "pixelFormat": NativeInspection.fourCC(format)])
            #else
            guard VTFrameRateConversionConfiguration.isSupported else {
                throw NativeExecutionFailure.rejected(component: "VideoToolbox", operation: "VTFrameRateConversionConfiguration.isSupported",
                    stage: "interpolation capability", result: "returned false; the query provides no NSError",
                    requested: ["width": String(width), "height": String(height), "pixelFormat": NativeInspection.fourCC(format)])
            }
            guard let setup = VTFrameRateConversionConfiguration(frameWidth: width, frameHeight: height,
                usePrecomputedFlow: false, qualityPrioritization: .quality, revision: VTFrameRateConversionConfiguration.defaultRevision) else {
                throw NativeExecutionFailure.rejected(component: "VideoToolbox", operation: "VTFrameRateConversionConfiguration.init(frameWidth:frameHeight:usePrecomputedFlow:qualityPrioritization:revision:)",
                    stage: "interpolation configuration", result: "returned nil; initializer provides no NSError",
                    requested: ["width": String(width), "height": String(height), "pixelFormat": NativeInspection.fourCC(format)])
            }
            guard setup.supportedPixelFormats.contains(format) else {
                throw NativeExecutionFailure.rejected(component: "VideoToolbox", operation: "supportedPixelFormats.contains",
                    stage: "interpolation configuration", result: "returned false for requested pixel format \(NativeInspection.fourCC(format)); supportedPixelFormats = [\(setup.supportedPixelFormats.map(NativeInspection.fourCC).joined(separator: ","))]",
                    requested: ["width": String(width), "height": String(height), "pixelFormat": NativeInspection.fourCC(format)])
            }
            let session = VTFrameProcessor()
            do { try session.startSession(configuration: setup) }
            catch { throw NativeExecutionFailure.failed(component: "VTFrameProcessor", operation: "startSession(configuration:)",
                stage: "interpolation session", error: error,
                requested: ["width": String(width), "height": String(height), "pixelFormat": NativeInspection.fourCC(format)]) }
            processor = session
            #endif
        }
        if settings.method == .vision { metal = try VisionSynthesis(width: width, height: height) }
    }

    deinit { processor?.endSession(); try? log?.close() }

    func finish() throws -> MotionSummary {
        try log?.close()
        log = nil
        summary.seconds = ProcessInfo.processInfo.systemUptime - start
        summary.fps = Double(summary.count) / max(0.000001, summary.seconds)
        summary.thermalEnd = ProcessInfo.processInfo.thermalState.rawValue
        if let manifest { summary.manifestSHA256 = try ArtifactStorage.digest(manifest).1 }
        return summary
    }

    func record(_ p: Picture, at output: CMTime, left: CMTime, right: CMTime?) throws {
        if p.generated { summary.synthesized += 1 }
        else if p.decision == "capture" { summary.captured += 1 }
        else { summary.duplicated += 1 }
        summary.decisions[p.decision, default: 0] += 1
        if summary.count % 8 == 1 { summary.peakRSS = max(summary.peakRSS, PerformanceSample.residentBytes()) }
        let end = right ?? left
        let score = p.confidence.map { String($0) } ?? ""
        let line = "\(output.value),\(output.timescale),\(left.value),\(left.timescale),\(end.value),\(end.timescale),\(p.decision),\(score)\n"
        try log?.write(contentsOf: Data(line.utf8))
    }

    func render(_ a: CVPixelBuffer, _ b: CVPixelBuffer?, left: CMTime, right: CMTime, target: CMTime) async throws -> Picture {
        try Task.checkCancellation()
        guard target >= left, target < right else { throw StudioError.message("Output point is outside the decoded pair.") }
        if target == left { return Picture(image: a, decision: "capture") }
        guard let b, config.method != .duplicate else { return Picture(image: a, decision: "hold") }
        let span = CMTimeSubtract(right, left)
        guard span <= CMTime(value: Int64(config.gapMS), timescale: 1000) else { return Picture(image: a, decision: "gapHold", confidence: 0) }
        if previousPair != left {
            previousPair = left
            blocks = nil
            cut = try BlockMotion.isCut(a, b, limit:config.cutLimit ?? 58)
            metal?.resetPair()
        }
        if cut == true { return Picture(image: a, decision: "cutHold", confidence: 0) }
        let t = CMTimeSubtract(target, left).seconds / span.seconds
        guard t.isFinite, t > 0, t < 1 else { throw StudioError.message("Invalid interpolation fraction.") }
        var image: CVPixelBuffer?
        let limit = [kCVPixelBufferPoolAllocationThresholdKey as String: 12] as CFDictionary
        var poolStatus: CVReturn = kCVReturnWouldExceedAllocationThreshold
        for _ in 0..<200 {
            try Task.checkCancellation()
            poolStatus = CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, limit, &image)
            if poolStatus == kCVReturnSuccess { break }
            guard poolStatus == kCVReturnWouldExceedAllocationThreshold else { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        guard let out = image else {
            throw NativeExecutionFailure.rejected(component: "Core Video", operation: "CVPixelBufferPoolCreatePixelBufferWithAuxAttributes",
                stage: "frame interpolation buffer allocation", result: "returned CVReturn \(poolStatus) after bounded pool backpressure",
                requested: ["width": String(CVPixelBufferGetWidth(a)), "height": String(CVPixelBufferGetHeight(a)),
                            "pixelFormat": NativeInspection.fourCC(CVPixelBufferGetPixelFormatType(a))])
        }
        CVBufferPropagateAttachments(a, out)
        switch config.method {
        case .toolbox:
            #if targetEnvironment(simulator)
            throw NativeExecutionFailure.unavailable(component: "VideoToolbox", operation: "VTFrameRateConversionParameters.init",
                stage: "frame interpolation", reason: "the VideoToolbox frame-rate-conversion declarations are unavailable in the iOS Simulator SDK",
                requested: ["leftPTS": left.seconds.description, "rightPTS": right.seconds.description,
                            "targetPTS": target.seconds.description, "phase": String(t)])
            #else
            guard let processor, let first = VTFrameProcessorFrame(buffer: a, presentationTimeStamp: left),
                  let next = VTFrameProcessorFrame(buffer: b, presentationTimeStamp: right),
                  let dest = VTFrameProcessorFrame(buffer: out, presentationTimeStamp: target),
                  let params = VTFrameRateConversionParameters(sourceFrame: first, nextFrame: next, opticalFlow: nil,
                    interpolationPhase: [Float(t)], submissionMode: .random, destinationFrames: [dest]) else {
                throw NativeExecutionFailure.rejected(component: "VideoToolbox", operation: "VTFrameRateConversionParameters.init",
                    stage: "frame interpolation", result: "returned nil; frame/parameter initializer provides no NSError",
                    requested: ["leftPTS": left.seconds.description, "rightPTS": right.seconds.description,
                                "targetPTS": target.seconds.description, "phase": String(t)],
                    source: ["pixelFormat": NativeInspection.fourCC(CVPixelBufferGetPixelFormatType(a)),
                             "dimensions": "\(CVPixelBufferGetWidth(a))x\(CVPixelBufferGetHeight(a))"])
            }
            do { let _: any VTFrameProcessorParameters = try await processor.process(parameters: params) }
            catch { throw NativeExecutionFailure.failed(component: "VTFrameProcessor", operation: "process(parameters:)",
                stage: "frame interpolation", error: error,
                requested: ["leftPTS": left.seconds.description, "rightPTS": right.seconds.description,
                            "targetPTS": target.seconds.description, "phase": String(t)],
                source: ["pixelFormat": NativeInspection.fourCC(CVPixelBufferGetPixelFormatType(a)),
                         "dimensions": "\(CVPixelBufferGetWidth(a))x\(CVPixelBufferGetHeight(a))"])
            }
            #endif
        case .vision:
            guard let metal else { throw StudioError.message("Vision synthesis unavailable.") }
            try await metal.apply(a, b, out, phase: Float(t))
        case .blend, .adaptive:
            if blocks == nil { blocks = try BlockMotion(a, b, estimate: config.method == .adaptive) }
            guard let blocks else { throw StudioError.message("Missing motion field.") }
            try blocks.synthesize(a, b, out, phase: t, confidenceFloor:Double(config.confidencePercent ?? 35)/100, occlusion:config.occlusionLimit ?? 36)
            return Picture(image: out, decision: config.method.rawValue, confidence: config.method == .adaptive ? blocks.confidence : nil, generated: true)
        case .duplicate: throw StudioError.message("Unexpected duplication phase.")
        }
        try Task.checkCancellation()
        return Picture(image: out, decision: config.method.rawValue, generated: true)
    }
}
