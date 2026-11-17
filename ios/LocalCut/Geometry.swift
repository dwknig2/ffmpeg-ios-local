import CoreGraphics
import Foundation

enum CropMode: String, CaseIterable, Identifiable {
    case original = "Original", landscape = "16:9", portrait = "9:16", square = "Square"
    var id: String { rawValue }
    var aspect: CGFloat? {
        switch self { case .original: return nil; case .landscape: return 16 / 9
        case .portrait: return 9 / 16; case .square: return 1 }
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
