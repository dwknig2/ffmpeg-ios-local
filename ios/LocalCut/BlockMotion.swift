import CoreVideo
import Foundation

/// CPU path. Sparse luma patches, two independent displacement searches per
/// tile, then a reverse-consistency and residual check before warping both planes.
struct BlockMotion {
    struct Plane {
        let base: UnsafeMutableRawPointer
        let strideBytes, width, height: Int
        init(_ image: CVPixelBuffer, _ index: Int) throws {
            guard let ptr = CVPixelBufferGetBaseAddressOfPlane(image, index) else { throw StudioError.message("Missing video plane.") }
            base = ptr
            strideBytes = CVPixelBufferGetBytesPerRowOfPlane(image, index)
            width = CVPixelBufferGetWidth(image)
            height = CVPixelBufferGetHeightOfPlane(image, index)
        }
        @inline(__always) func value(_ x: Int, _ y: Int) -> Int {
            Int(base.load(fromByteOffset: min(height-1,max(0,y))*strideBytes + min(width-1,max(0,x)), as: UInt8.self))
        }
    }
    struct Tile {
        let dx, dy: Int
        let weight: Double
    }
    let cols: Int
    let field: [Tile]
    let confidence: Double

    static func lock(_ image: CVPixelBuffer, _ flags: CVPixelBufferLockFlags = .readOnly) throws {
        guard CVPixelBufferGetPixelFormatType(image) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
              CVPixelBufferLockBaseAddress(image, flags) == kCVReturnSuccess else {
            throw StudioError.message("Interpolation requires accessible 420v planes.")
        }
    }

    static func isCut(_ first: CVPixelBuffer, _ next: CVPixelBuffer, limit:Int = 58) throws -> Bool {
        try lock(first); defer { CVPixelBufferUnlockBaseAddress(first, .readOnly) }
        try lock(next); defer { CVPixelBufferUnlockBaseAddress(next, .readOnly) }
        let a = try Plane(first,0), b = try Plane(next,0)
        guard a.width == b.width, a.height == b.height else { throw StudioError.message("Source size changed.") }
        var hist = [Int](repeating: 0, count: 16)
        var distance = 0, n = 0
        for y in stride(from: 0, to: a.height, by: max(1,a.height/48)) {
            for x in stride(from: 0, to: a.width, by: max(1,a.width/64)) {
                let u = a.value(x,y), v = b.value(x,y)
                hist[u/16] += 1; hist[v/16] -= 1
                distance += abs(u-v); n += 1
            }
        }
        return distance > n*limit || (distance > n*(limit/3) && hist.reduce(0) { $0+abs($1) } > n)
    }

    init(_ first: CVPixelBuffer, _ next: CVPixelBuffer, estimate: Bool) throws {
        cols = (CVPixelBufferGetWidth(first)+15)/16
        if !estimate { field = []; confidence = 1; return }
        try Self.lock(first); defer { CVPixelBufferUnlockBaseAddress(first, .readOnly) }
        try Self.lock(next); defer { CVPixelBufferUnlockBaseAddress(next, .readOnly) }
        let a = try Plane(first,0), b = try Plane(next,0)
        func search(_ from: Plane, _ to: Plane, _ x: Int, _ y: Int) -> (Int,Int,Int) {
            var best = (0,0,Int.max)
            for step in [8,4,2,1] {
                let anchor = best
                for dy in [anchor.1-step,anchor.1,anchor.1+step] {
                    for dx in [anchor.0-step,anchor.0,anchor.0+step] {
                        var cost = abs(dx)+abs(dy)
                        for j in [-5,-2,2,5] {
                            for i in [-5,-2,2,5] {
                                cost += min(48, abs(from.value(x+i,y+j)-to.value(x+dx+i,y+dy+j)))
                            }
                        }
                        if cost < best.2 { best = (dx,dy,cost) }
                    }
                }
            }
            return best
        }
        var tiles = [Tile]()
        var sum = 0.0
        for y in stride(from: 0, to: a.height, by: 16) {
            try Task.checkCancellation()
            for x in stride(from: 0, to: a.width, by: 16) {
                let f = search(a,b,x+8,y+8)
                let r = search(b,a,x+8+f.0,y+8+f.1)
                let error = abs(f.0+r.0)+abs(f.1+r.1)
                let c = max(0, 1 - Double(error)/4 - Double(f.2+r.2)/640)
                tiles.append(Tile(dx:f.0,dy:f.1,weight:c)); sum += c
            }
        }
        field = tiles
        confidence = sum / Double(max(tiles.count,1))
    }

    func synthesize(_ first: CVPixelBuffer, _ next: CVPixelBuffer, _ out: CVPixelBuffer, phase: Double, confidenceFloor:Double = 0.35, occlusion:Int = 36) throws {
        try Self.lock(first); defer { CVPixelBufferUnlockBaseAddress(first,.readOnly) }
        try Self.lock(next); defer { CVPixelBufferUnlockBaseAddress(next,.readOnly) }
        try Self.lock(out, []); defer { CVPixelBufferUnlockBaseAddress(out,[]) }
        for plane in 0...1 {
            let a = try Plane(first,plane), b = try Plane(next,plane), dest = try Plane(out,plane)
            guard a.width == b.width, a.height == b.height, a.width == dest.width, a.height == dest.height else {
                throw StudioError.message("Inconsistent interpolation plane dimensions.")
            }
            let step = plane+1
            for y in 0..<a.height {
                try Task.checkCancellation()
                for x in 0..<a.width {
                    let tile = field.isEmpty ? Tile(dx:0,dy:0,weight:1) : field[(y*step/16)*cols+x/16]
                    let ax = x - Int((Double(tile.dx)*phase/Double(step)).rounded())*step
                    let bx = x + Int((Double(tile.dx)*(1-phase)/Double(step)).rounded())*step
                    let ay = y - Int((Double(tile.dy)*phase/Double(step)).rounded())
                    let by = y + Int((Double(tile.dy)*(1-phase)/Double(step)).rounded())
                    let u = a.value(ax,ay), v = b.value(bx,by)
                    let invalid = ax < 0 || bx < 0 || ay < 0 || by < 0 || ax >= a.width || bx >= a.width || ay >= a.height || by >= a.height
                    let blocked = !field.isEmpty && (invalid || tile.weight < confidenceFloor || abs(u-v) > occlusion)
                    let code = blocked ? (phase < 0.5 ? a.value(x,y) : b.value(x,y)) : Int((Double(u)+Double(v-u)*phase).rounded())
                    dest.base.storeBytes(of: UInt8(code), toByteOffset: y*dest.strideBytes+x, as: UInt8.self)
                }
            }
        }
    }
}
