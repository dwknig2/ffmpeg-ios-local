import Foundation

@MainActor
final class FFmpegService {
    private var sessionID: Int64?
    private var cancelled = false
    static var version: String { LCFFmpeg.version() }
    func cancel() { cancelled = true; if let sessionID { LCFFmpeg.cancelSession(sessionID) } }
    func execute(_ arguments: [String], log: @escaping (String) -> Void = { _ in }, progress: @escaping (Double) -> Void = { _ in }) async throws {
        cancelled = false
        defer { sessionID = nil }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            sessionID = LCFFmpeg.runArguments(arguments, log: { message in
                Task { @MainActor in log(message) }
            }, progress: { seconds in
                Task { @MainActor in progress(seconds) }
            }, completion: { code, output in
                Task { @MainActor in
                    if self.cancelled { continuation.resume(throwing: CancellationError()) }
                    else if code == 0 { continuation.resume() }
                    else { continuation.resume(throwing: StudioError.message("FFmpeg exit \(code): \(output.suffix(2000))")) }
                }
            })
        }
    }
}

struct FFmpegOptions {
    var codec = "HEVC"
    var encoder = "Software"
    var crf = 23.0
    var preset = "veryfast"
    var bitrate = 4000.0
    var rateControl = "Quality"
    var threads = 0
    var denoise = "Off"
    var strength = 2.0
    var temporalWindow = 5
    var brightness = 0.0
    var contrast = 1.0
    var gamma = 1.0
    var saturation = 1.0
    var sharpen = 0.0
    var width = 0
    var fps = 0
    var rotation = "None"
    var flip = "None"
    var audio = "Encode"
    var audioBitrate = 128
    var volume = 0.0
    var normalize = false
    var channels = 0
    var stripMetadata = false
    var custom = ""
    var useCustom = false

    func arguments(input: URL, output: URL, start: Double, duration: Double, crop: CropMode, position: Double) throws -> [String] {
        guard start.isFinite, duration.isFinite, start >= 0, duration > 0 else { throw StudioError.message("Invalid trim range.") }
        var args = ["-y", "-ss", String(start), "-i", input.path, "-t", String(duration)]
        if useCustom {
            let extra = try Self.tokenize(custom)
            guard !extra.isEmpty, !extra.contains("-i"), !extra.contains("ffmpeg") else { throw StudioError.message("Enter output options only, without ffmpeg, input, or filenames.") }
            return args + extra + [output.path]
        }
        args += ["-map", "0:v:0", "-map", "0:a:0?"]
        var filters: [String] = []
        if let ratio = crop.aspect {
            let r = String(Double(ratio))
            filters.append("crop=w=trunc(min(iw\\,ih*\(r))/2)*2:h=trunc(min(ih\\,iw/\(r))/2)*2:x=(iw-ow)/2:y=(ih-oh)*\(min(1,max(0,position)))")
        }
        if rotation == "90°" { filters.append("transpose=1") }
        if rotation == "180°" { filters += ["hflip", "vflip"] }
        if rotation == "270°" { filters.append("transpose=2") }
        if flip == "Horizontal" || flip == "Both" { filters.append("hflip") }
        if flip == "Vertical" || flip == "Both" { filters.append("vflip") }
        if denoise == "HQDN3D" { filters.append("hqdn3d=\(strength):\(strength * 0.75):\(strength * 1.5):\(strength * 1.125)") }
        if denoise == "NLMeans" || denoise == "Combined" { filters.append("nlmeans=s=\(max(1, strength)):p=7:r=15") }
        if denoise == "Temporal" || denoise == "Combined" { filters.append("atadenoise=s=\(temporalWindow)") }
        if brightness != 0 || contrast != 1 || gamma != 1 || saturation != 1 {
            filters.append("eq=brightness=\(brightness):contrast=\(contrast):gamma=\(gamma):saturation=\(saturation)")
        }
        filters.append(width > 0 ? "scale=\(width):-2:flags=lanczos" : "scale=trunc(iw/2)*2:trunc(ih/2)*2")
        if sharpen > 0 { filters.append("unsharp=5:5:\(sharpen):5:5:0") }
        args += ["-vf", filters.joined(separator: ",")]
        if fps > 0 { args += ["-r", String(fps)] }
        let hevc = codec == "HEVC", hardware = encoder == "VideoToolbox"
        args += ["-c:v", hardware ? (hevc ? "hevc_videotoolbox" : "h264_videotoolbox") : (hevc ? "libx265" : "libx264"), "-pix_fmt", "yuv420p"]
        if hardware || rateControl == "Bitrate" { args += ["-b:v", "\(Int(bitrate))k"] }
        else { args += ["-crf", String(Int(crf))] }
        if !hardware {
            args += ["-preset", preset]
            if threads > 0 { args += ["-threads", String(threads)] }
            if hevc && threads > 0 { args += ["-x265-params", "pools=\(threads):frame-threads=\(min(threads,4))"] }
        }
        if hevc { args += ["-tag:v", "hvc1"] }
        if audio == "Remove" { args += ["-an"] }
        else if audio == "Copy" { args += ["-c:a", "copy"] }
        else {
            args += ["-c:a", "aac", "-b:a", "\(audioBitrate)k"]
            var af: [String] = []
            if normalize { af.append("loudnorm=I=-16:TP=-1.5:LRA=11") }
            if volume != 0 { af.append(normalize ? "volume=\(volume)dB:precision=double" : "volume=\(volume)dB") }
            if !af.isEmpty { args += ["-af", af.joined(separator: ",")] }
            if channels > 0 { args += ["-ac", String(channels)] }
        }
        if stripMetadata { args += ["-map_metadata", "-1"] }
        return args + ["-movflags", "+faststart", output.path]
    }
    static func tokenize(_ text: String) throws -> [String] {
        var args: [String] = [], word = "", quote: Character?, escaped = false, started = false
        for c in text {
            if escaped { word.append(c); escaped = false; started = true; continue }
            if c == "\\" && quote != "'" { escaped = true; started = true; continue }
            if let q = quote { if c == q { quote = nil } else { word.append(c) }; continue }
            if c == "\"" || c == "'" { quote = c; started = true; continue }
            if c.isWhitespace { if started { args.append(word); word = ""; started = false } }
            else { word.append(c); started = true }
        }
        guard quote == nil && !escaped else { throw StudioError.message("Close all quotes and remove trailing backslashes.") }
        if started { args.append(word) }; return args
    }
    static func display(_ args: [String]) -> String { "ffmpeg " + args.map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }.joined(separator: " ") }
}
