import Foundation

/// Supported edit values returned by the optional on-device assistant.
/// This type is independent of Foundation Models so application behavior is testable on iOS 17.
struct EditRecipeProposal: Equatable {
    enum Deinterlace: String {
        case off = "Off"
        case bwdif = "BWDIF"
        case bwdifTwoX = "BWDIF 2x"
    }

    enum Denoise: String {
        case off = "Off"
        case hqdn3d = "HQDN3D"
        case nlmeans = "NLMeans"
        case temporal = "Temporal"
        case combined = "Combined"
    }

    enum Width: Int {
        case keep = 0
        case w480 = 480
        case w640 = 640
        case w720 = 720
        case w854 = 854
        case w1280 = 1280
        case w1440 = 1440
        case w1920 = 1920
        case w2560 = 2560
        case w3840 = 3840
    }

    enum ScaleFilter: String {
        case lanczos = "Lanczos"
        case spline = "Spline"
        case bicubic = "Bicubic"
        case bilinear = "Bilinear"
        case area = "Area"
        case nearest = "Nearest"
    }

    let deinterlace: Deinterlace
    let denoise: Denoise
    let deblock: Bool
    let deband: Bool
    let deflicker: Bool
    let stabilize: Bool
    let audioDenoise: Bool
    let width: Width
    let scaleFilter: ScaleFilter
    let sharpen: Double
}
