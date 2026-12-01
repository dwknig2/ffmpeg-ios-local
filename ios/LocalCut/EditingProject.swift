import Foundation
import Observation

/// Mutable edit intent for the selected source; rendering consumes a snapshot of this state.
@MainActor
@Observable
final class EditingProject {
    private(set) var duration: Double = 0
    var start: Double = 0
    var end: Double = 0
    var crop: CropMode = .original
    var cropPosition: Double = 0.5
    var codec = "HEVC"
    var exportEngine = "FFmpeg"
    var ffmpeg = FFmpegOptions()

    func reset(for sourceDuration: Double) {
        duration = sourceDuration.isFinite ? max(0, sourceDuration) : 0
        start = 0
        end = duration
        crop = .original
        cropPosition = 0.5
        codec = "HEVC"
        exportEngine = "FFmpeg"
        ffmpeg = FFmpegOptions()
    }

    func markStart(at currentTime: Double) {
        guard currentTime.isFinite else { return }
        start = max(0, min(currentTime, end - min(0.1, duration)))
    }

    func markEnd(at currentTime: Double) {
        guard currentTime.isFinite else { return }
        end = min(duration, max(start + min(0.1, duration), currentTime))
    }

    func setTrim(start newStart: Double, end newEnd: Double) {
        guard FrameGeometry.validRange(start: newStart, end: newEnd, duration: duration) else { return }
        start = newStart
        end = newEnd
    }
}
