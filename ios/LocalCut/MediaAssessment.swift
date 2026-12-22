import AVFoundation
import Vision

/// Measurements from small SDR previews are evidence about those samples,
/// never estimates of scene lux, camera ISO or the original codec's quantizer.
struct MediaAssessment: Codable, Sendable {
    let selection: MediaSelection
    let revision: RenderJob.Revision
    let presentationSeconds: [Double]
    let cadence: String
    let minIntervalMS, maxIntervalMS, recentToInitialInterval: Double?
    let meanLuma, shadowFraction, detail, softEdgeFraction: Double
    let flatResidual, blockBoundaryExcess: Double?
    let largeSampleChanges: Int
    let faceSamples: Int?
    let seconds: Double

    var suitability: String {
        guard let low = minIntervalMS, let high = maxIntervalMS, low > 0 else { return "Insufficient source clock evidence." }
        if high > 125 || largeSampleChanges > 0 { return "High risk. Hold across long gaps and inspect scene boundaries." }
        if let trend = recentToInitialInterval, trend > 1.35 { return "Capture intervals increased near the end. Check for motion blur before synthesis." }
        if detail < 4 || (flatResidual ?? 0) > 6 { return "Weak texture or noise may defeat motion matching. Compare with duplication." }
        return high > low*1.2 ? "Irregular intervals. Compare adaptive motion with original timing." : "Steady cadence. Preserve timing unless conversion is requested."
    }

    var description: String {
        func show(_ v: Double?) -> String { v.map { String(format:"%.2f",$0) } ?? "unknown" }
        return """
        \(cadence) · intervals \(show(minIntervalMS))–\(show(maxIntervalMS)) ms. Recent / first eight intervals ×\(show(recentToInitialInterval)).
        \(presentationSeconds.count) previews · mean luma \(show(meanLuma))/255 · shadows \(show(100*shadowFraction))%.
        Flat-region noise proxy \(show(flatResidual)) · edge detail \(show(detail)) · soft edges \(show(100*softEdgeFraction))%.
        8-pixel boundary excess \(show(blockBoundaryExcess)) · large sample changes \(largeSampleChanges) · samples with faces \(faceSamples.map(String.init) ?? "unknown").
        \(suitability)
        """
    }

    struct Sample: Sendable {
        let evidence: MediaAssessment
        let images: [CGImage]
    }

    static func inspect(url: URL, source: SourceDescriptor) async throws -> Sample {
        let start = ProcessInfo.processInfo.systemUptime
        guard source.isNative, let video = source.video, let decoded = video.decoded,
              let duration = source.duration.value, duration > 0, let base = video.timeBase.value,
              try RenderJob.Revision(source:url) == source.revision else {
            throw StudioError.message("Select an original with current Apple inspection and decoded timeline evidence.")
        }
        let generator = AVAssetImageGenerator(asset:AVURLAsset(url:url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width:384,height:384)
        generator.requestedTimeToleranceBefore = CMTime(value:1,timescale:4)
        generator.requestedTimeToleranceAfter = CMTime(value:1,timescale:4)
        var images = [CGImage](), positions = [Double]()
        var total = 0, shadows = 0, pixels = 0, flat = 0, flatCount = 0
        var edges = 0, gradient = 0, soft = 0, boundaries = 0, boundaryCount = 0
        var faces: Int? = 0, changes = 0
        var previous = [UInt8]()
        for i in 0..<6 {
            try Task.checkCancellation()
            let time = CMTime(seconds:duration*(Double(i)+0.5)/6, preferredTimescale:60000)
            let (image, actual) = try await generator.image(at:time)
            guard actual.isNumeric, !positions.contains(actual.seconds) else { continue }
            positions.append(actual.seconds)
            if i.isMultiple(of:2) { images.append(image) }
            let w = image.width, h = image.height
            guard w > 2, h > 2, max(w,h) <= 384 else { throw StudioError.message("Invalid preview dimensions.") }
            var gray = [UInt8](repeating:0,count:w*h)
            try gray.withUnsafeMutableBytes { bytes in
                guard let ctx = CGContext(data:bytes.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w,
                    space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue) else {
                    throw StudioError.message("Cannot measure this preview.")
                }
                ctx.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
            }
            var distance = 0
            for y in 1..<(h-1) {
                for x in 1..<(w-1) {
                    let k = y*w+x, value = Int(gray[k])
                    total += value; pixels += 1
                    if value < 48 { shadows += 1 }
                    let l = Int(gray[k-1]), r = Int(gray[k+1]), u = Int(gray[k-w]), d = Int(gray[k+w])
                    let dx = abs(value-l)
                    if x.isMultiple(of:8) { boundaries += dx; boundaryCount += 1 }
                    gradient += dx
                    if dx > 6 { edges += 1; if dx < 24 { soft += 1 } }
                    if abs(l-r)+abs(u-d) < 12 { flat += abs(value-(l+r+u+d)/4); flatCount += 1 }
                    if previous.count == gray.count { distance += abs(value-Int(previous[k])) }
                }
            }
            if distance > 48*(w-2)*(h-2) { changes += 1 }
            previous = gray
            do {
                let request = VNDetectFaceRectanglesRequest()
                try VNImageRequestHandler(cgImage:image,options:[:]).perform([request])
                if request.results?.isEmpty == false { faces = faces.map { $0+1 } }
            } catch { faces = nil }
        }
        try Task.checkCancellation()
        guard pixels > 0, try RenderJob.Revision(source:url) == source.revision else {
            throw StudioError.message("No usable previews or original revision changed.")
        }
        let detail = Double(gradient)/Double(pixels)
        func ms(_ ticks: Int64?) -> Double? { ticks.map { Double($0)*1000*Double(base.numerator)/Double(base.denominator) } }
        let result = Self(selection:source.selection,revision:source.revision,presentationSeconds:positions,
            cadence:decoded.classification.rawValue,minIntervalMS:ms(decoded.minimumDelta),maxIntervalMS:ms(decoded.maximumDelta),recentToInitialInterval:decoded.intervalTrend,
            meanLuma:Double(total)/Double(pixels),shadowFraction:Double(shadows)/Double(pixels),detail:detail,
            softEdgeFraction:Double(soft)/Double(max(1,edges)),flatResidual:flatCount > 0 ? Double(flat)/Double(flatCount) : nil,
            blockBoundaryExcess:boundaryCount > 0 ? Double(boundaries)/Double(boundaryCount)-detail : nil,
            largeSampleChanges:changes,faceSamples:faces,seconds:ProcessInfo.processInfo.systemUptime-start)
        return Sample(evidence:result,images:images)
    }
}
