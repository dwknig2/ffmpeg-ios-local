import AVFoundation
import SwiftUI

/// Fixed luma ground truth at 30 Hz. The observed clip omits pictures between
/// irregular anchors. Keep the clean middle positions independent of estimation.
enum MotionBenchmark {
    static let width = 320, height = 192
    static let anchors = [0,2,5,7,10,12,15,18,24,26,29]
    static func frame(_ n: Int) throws -> CVPixelBuffer {
        let attrs = [kCVPixelBufferMetalCompatibilityKey as String: true,
                     kCVPixelBufferIOSurfacePropertiesKey as String: [String:Any]()] as [String:Any]
        var image: CVPixelBuffer?
        guard CVPixelBufferCreate(nil,width,height,kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,attrs as CFDictionary,&image) == kCVReturnSuccess,
              let image else { throw StudioError.message("Cannot allocate test pattern.") }
        try BlockMotion.lock(image,[])
        defer { CVPixelBufferUnlockBaseAddress(image,[]) }
        let y = try BlockMotion.Plane(image,0), uv = try BlockMotion.Plane(image,1)
        memset(uv.base,128,uv.strideBytes*uv.height)
        for row in 0..<height {
            let line = y.base.advanced(by: row*y.strideBytes).assumingMemoryBound(to: UInt8.self)
            for x in 0..<width {
                let u = x-4*n
                let noise = ((x*31+row*13+n*7) % 11)-5
                var value = 38 + ((u+512)/12+row/16)%2*16
                if (20..<100).contains(u) && (35..<144).contains(row) { value = 94 + ((u+row)/5)%2*30 }
                if (119..<139).contains(x) { value = 23 }
                if n >= 16 { value = 210 - value/3 }
                line[x] = UInt8(value+noise)
            }
        }
        return image
    }

    struct Result: Codable {
        let method: MotionMethod
        let mae, temporalError, severePercent, detailPercent: Double
        let summary: MotionSummary
    }

    static func run(_ method: MotionMethod) async throws -> Result {
        let engine = try MotionRenderer(width: width,height: height,settings: MotionSettings(method: method))
        var error = 0, severe = 0, temporal = 0, detail = 0, reference = 0, samples = 0
        var residuals = [Int16](repeating:0,count:width*height)
        func time(_ i: Int) -> CMTime { CMTime(value:Int64(i),timescale:30) }
        for (l,r) in zip(anchors,anchors.dropFirst()) {
            let a = try frame(l), b = try frame(r)
            for i in (l+1)..<r {
                try Task.checkCancellation()
                let p = try await engine.render(a,b,left:time(l),right:time(r),target:time(i))
                try engine.record(p,at:time(i),left:time(l),right:time(r))
                let raw = try frame(i)
                try BlockMotion.lock(raw); defer { CVPixelBufferUnlockBaseAddress(raw,.readOnly) }
                try BlockMotion.lock(p.image); defer { CVPixelBufferUnlockBaseAddress(p.image,.readOnly) }
                let truth = try BlockMotion.Plane(raw,0), actual = try BlockMotion.Plane(p.image,0)
                for y in 0..<height {
                    for x in 0..<width {
                        let u = actual.value(x,y), v = truth.value(x,y), k = y*width+x
                        let delta = u-v
                        error += abs(delta)
                        if abs(delta) > 32 { severe += 1 }
                        if samples >= width*height { temporal += abs(delta-Int(residuals[k])) }
                        residuals[k] = Int16(delta)
                        detail += abs(u-actual.value(x-1,y))
                        reference += abs(v-truth.value(x-1,y))
                        samples += 1
                    }
                }
            }
        }
        return Result(method:method, mae:Double(error)/Double(samples), temporalError:Double(temporal)/Double(samples-width*height),
            severePercent:100*Double(severe)/Double(samples), detailPercent:100*Double(detail)/Double(max(1,reference)),
            summary:try engine.finish())
    }
}

struct MotionBenchPanel: View {
    @State private var work: Task<Void,Never>?
    @State private var report = ""
    var body: some View {
        Button(work == nil ? "Benchmark six-frame gaps and motion" : "Stop benchmark") {
            if let work { work.cancel(); return }
            report = MotionMethod.capabilities
            work = Task {
                defer { work = nil }
                for mode in MotionMethod.allCases {
                    if Task.isCancelled { break }
                    do {
                        let value = try await MotionBenchmark.run(mode)
                        report += "\n" + String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
                    } catch { report += "\n" + mode.rawValue + ": " + error.localizedDescription }
                }
            }
        }.onDisappear { work?.cancel() }
        if !report.isEmpty {
            Text(report).font(.caption2.monospaced()).textSelection(.enabled)
            ShareLink("Share benchmark", item:report)
        }
    }
}
