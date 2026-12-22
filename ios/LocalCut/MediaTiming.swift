import Foundation

extension MediaRatio: Comparable {
    private enum CodingKeys: String, CodingKey { case numerator, denominator }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        guard let value = MediaRatio(try values.decode(Int64.self, forKey: .numerator), try values.decode(Int64.self, forKey: .denominator)) else {
            throw DecodingError.dataCorruptedError(forKey: .denominator, in: values, debugDescription: "Invalid positive rational")
        }
        self = value
    }
    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(numerator, forKey: .numerator)
        try values.encode(denominator, forKey: .denominator)
    }
    enum ArithmeticError: Error { case overflow, invalid }
    init?(_ numerator: Int64, _ denominator: Int64) {
        guard numerator > 0, denominator > 0 else { return nil }
        func gcd(_ a: Int64, _ b: Int64) -> Int64 { var a = a, b = b; while b != 0 { (a, b) = (b, a % b) }; return a }
        let divisor = gcd(numerator, denominator)
        self.numerator = numerator / divisor
        self.denominator = denominator / divisor
    }
    static func < (lhs: Self, rhs: Self) -> Bool {
        let a = lhs.numerator.multipliedFullWidth(by: rhs.denominator)
        let b = rhs.numerator.multipliedFullWidth(by: lhs.denominator)
        return a.high == b.high ? a.low < b.low : a.high < b.high
    }
    func multiplied(by other: Self) throws -> Self {
        let a = MediaRatio(numerator, other.denominator)!
        let b = MediaRatio(other.numerator, denominator)!
        let n = a.numerator.multipliedReportingOverflow(by: b.numerator)
        let d = a.denominator.multipliedReportingOverflow(by: b.denominator)
        guard !n.overflow, !d.overflow, let result = Self(n.partialValue, d.partialValue) else { throw ArithmeticError.overflow }
        return result
    }
    var frameDuration: MediaRatio { MediaRatio(denominator, numerator)! }
}

/// Signed ticks retain PTS/DTS and their explicit clock; rates remain positive ratios.
extension MediaRatio {
    struct Timestamp: Codable, Sendable, Equatable, Comparable {
        let ticks: Int64
        let timeBase: MediaRatio
        static func < (a: Self, b: Self) -> Bool {
            func magnitude(_ x: UInt64, _ y: UInt64, _ z: UInt64) -> (UInt64, UInt64, UInt64) {
                let first = x.multipliedFullWidth(by: y)
                let low = first.low.multipliedFullWidth(by: z)
                let high = first.high.multipliedFullWidth(by: z)
                let middle = low.high.addingReportingOverflow(high.low)
                return (high.high + (middle.overflow ? 1 : 0), middle.partialValue, low.low)
            }
            if (a.ticks < 0) != (b.ticks < 0) { return a.ticks < 0 }
            let left = magnitude(a.ticks.magnitude, UInt64(a.timeBase.numerator), UInt64(b.timeBase.denominator))
            let right = magnitude(b.ticks.magnitude, UInt64(b.timeBase.numerator), UInt64(a.timeBase.denominator))
            return a.ticks < 0 ? right < left : left < right
        }
        static func == (a: Self, b: Self) -> Bool { !(a < b) && !(b < a) }

        func converted(to base: MediaRatio) throws -> Self {
            let factor = try timeBase.multiplied(by: base.frameDuration)
            let product = ticks.multipliedReportingOverflow(by: factor.numerator)
            guard !product.overflow, product.partialValue % factor.denominator == 0 else { throw ArithmeticError.overflow }
            return Self(ticks: product.partialValue / factor.denominator, timeBase: base)
        }
        func delta(from earlier: Self) throws -> Self {
            let converted = try earlier.converted(to: timeBase)
            let difference = ticks.subtractingReportingOverflow(converted.ticks)
            guard !difference.overflow else { throw ArithmeticError.overflow }
            return Self(ticks: difference.partialValue, timeBase: timeBase)
        }
    }
}

enum TimingPolicy: Codable, Sendable, Equatable {
    case preserve
    case repair
    case constantRate(MediaRatio)
    case speed(MediaRatio)
    case interpolate(MediaRatio)
}

struct CadenceEvidence: Codable, Sendable {
    enum Scope: String, Codable, Sendable { case packetSample, compressedWholeStream, decodedWholeStream }
    enum Classification: String, Codable, Sendable { case insufficient, uniformWithinOneTick, irregular, malformed }
    let scope: Scope
    init(scope: Scope) { self.scope = scope }
    private(set) var count: Int64 = 0
    private(set) var missingPTS: Int64 = 0
    private(set) var missingDTS: Int64 = 0
    private(set) var duplicates: Int64 = 0
    private(set) var discontinuities: Int64 = 0
    private(set) var reordered: Int64 = 0
    private(set) var minimumDelta: Int64?
    private(set) var maximumDelta: Int64?
    private(set) var minimumFrameDuration: Int64?
    private(set) var maximumFrameDuration: Int64?
    private(set) var firstPTS: Int64?
    private(set) var lastPTS: Int64?
    private(set) var firstDTS: Int64?
    private(set) var lastDTS: Int64?
    private(set) var initialMeanTicks: Double?
    private(set) var recentMeanTicks: Double?
    var intervalTrend: Double? {
        guard scope == .decodedWholeStream, count >= 18, classification != .malformed,
              let first = initialMeanTicks, let last = recentMeanTicks else { return nil }
        return last/first
    }
    private var previousDTS: Int64?
    mutating func consume(pts: Int64?, dts: Int64?, duration: Int64? = nil) {
        if let duration, duration > 0 {
            minimumFrameDuration = min(minimumFrameDuration ?? duration, duration)
            maximumFrameDuration = max(maximumFrameDuration ?? duration, duration)
        }
        count += 1
        if dts == nil { missingDTS += 1 }
        if let dts, let previousDTS, dts < previousDTS { discontinuities += 1 }
        if count == 1 { firstDTS = dts }
        lastDTS = dts
        previousDTS = dts
        guard let pts else { missingPTS += 1; return }
        if let lastPTS {
            let (delta, overflow) = pts.subtractingReportingOverflow(lastPTS)
            if overflow { discontinuities += 1 }
            else if delta == 0 { duplicates += 1 }
            else if delta < 0 { if scope != .decodedWholeStream { reordered += 1 } else { discontinuities += 1 } }
            else {
                if scope == .decodedWholeStream {
                    if count <= 9 {
                        let mean = initialMeanTicks ?? 0
                        initialMeanTicks = mean + (Double(delta)-mean)/Double(count-1)
                    }
                    let previous = recentMeanTicks ?? Double(delta)
                    recentMeanTicks = previous + (Double(delta)-previous)*0.25
                }
                minimumDelta = min(minimumDelta ?? delta, delta)
                maximumDelta = max(maximumDelta ?? delta, delta)
            }
        }
        if firstPTS == nil { firstPTS = pts }
        lastPTS = pts
    }
    var classification: Classification {
        if duplicates > 0 || missingPTS > 0 || discontinuities > 0 { return .malformed }
        guard count >= 3, let low = minimumDelta, let high = maximumDelta else { return .insufficient }
        if scope != .decodedWholeStream && reordered > 0 { return .insufficient }
        return high - low <= 1 ? .uniformWithinOneTick : .irregular
    }
}

enum ProxyTimingEvidence: String, Codable, Sendable {
    case originalTimeline, approximateUnmapped
    var frameAccurate: Bool { self == .originalTimeline }
}
