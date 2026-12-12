import CoreGraphics
import Foundation

enum CropMode: String, CaseIterable, Identifiable, Codable {
    case original = "Original", landscape = "16:9", portrait = "9:16", square = "Square"
    var id: String { rawValue }
    var aspect: CGFloat? {
        switch self { case .original: return nil; case .landscape: return 16 / 9
        case .portrait: return 9 / 16; case .square: return 1 }
    }
}

enum TrimTimelineMath {
    private static let minimumSelection = 0.1

    static func startValue(origin: Double, translation: CGFloat, width: CGFloat, duration: Double, end: Double) -> Double {
        let length = usableDuration(duration)
        guard length > 0 else { return 0 }
        let usableWidth = width.isFinite ? max(1, width) : 1
        let delta = translation.isFinite ? Double(translation / usableWidth) * length : 0
        return clampStart(origin + delta, end: end, duration: length)
    }

    static func endValue(origin: Double, translation: CGFloat, width: CGFloat, duration: Double, start: Double) -> Double {
        let length = usableDuration(duration)
        guard length > 0 else { return 0 }
        let usableWidth = width.isFinite ? max(1, width) : 1
        let delta = translation.isFinite ? Double(translation / usableWidth) * length : 0
        return clampEnd(origin + delta, start: start, duration: length)
    }

    static func moveStart(_ value: Double, by seconds: Double, end: Double, duration: Double) -> Double {
        clampStart(value + seconds, end: end, duration: usableDuration(duration))
    }

    static func moveEnd(_ value: Double, by seconds: Double, start: Double, duration: Double) -> Double {
        clampEnd(value + seconds, start: start, duration: usableDuration(duration))
    }

    private static func clampStart(_ value: Double, end: Double, duration: Double) -> Double {
        guard duration > 0 else { return 0 }
        let minimum = min(minimumSelection, duration)
        let upperBound = max(0, min(duration, end) - minimum)
        return min(upperBound, max(0, value.isFinite ? value : 0))
    }

    private static func clampEnd(_ value: Double, start: Double, duration: Double) -> Double {
        guard duration > 0 else { return 0 }
        let minimum = min(minimumSelection, duration)
        let lowerBound = min(duration, max(0, start) + minimum)
        return min(duration, max(lowerBound, value.isFinite ? value : duration))
    }

    private static func usableDuration(_ duration: Double) -> Double {
        duration.isFinite ? max(0, duration) : 0
    }
}

struct FrameGeometry {
    let size: CGSize
    let transform: CGAffineTransform
    init(natural: CGSize, preferred: CGAffineTransform, crop: CropMode, verticalPosition: Double) {
        let oriented = CGRect(origin: .zero, size: natural).applying(preferred).standardized
        let normalized = preferred.concatenating(CGAffineTransform(translationX: -oriented.minX, y: -oriented.minY))
        var width = oriented.width, height = oriented.height
        if let ratio = crop.aspect {
            width = min(width, height * ratio)
            height = min(height, width / ratio)
        }
        width = max(2, floor(width / 2) * 2)
        height = max(2, floor(height / 2) * 2)
        let x = (oriented.width - width) / 2
        let y = (oriented.height - height) * min(1, max(0, verticalPosition))
        size = CGSize(width: width, height: height)
        transform = normalized.concatenating(CGAffineTransform(translationX: -x, y: -y))
    }
    static func validRange(start: Double, end: Double, duration: Double) -> Bool {
        start.isFinite && end.isFinite && duration.isFinite && start >= 0 && end > start && end <= duration + 0.001
    }
}
