import Foundation

/// A runner can deliver completion or expose independently observed terminal evidence.
@MainActor
protocol FFmpegRunning: AnyObject {
    func start(_ arguments: [String], log: @escaping (String) -> Void,
               progress: @escaping (Double) -> Void,
               completion: @escaping (Int32, String) -> Void) -> Int64
    func cancel(_ session: Int64)
    func poll(_ session: Int64, cancelling: Bool) -> (Int32, String)?
}

extension FFmpegRunning {
    func poll(_ session: Int64, cancelling: Bool) -> (Int32, String)? { nil }
}

@MainActor
final class NativeFFmpegRunner: FFmpegRunning {
    enum Mode { case encode, probe, scan }
    #if DEBUG
    static var didStart: ((Mode) -> Void)?
    #endif
    // Count bridge entries across the process, including probes and scans.
    // Device qualification starts from a cold launch. No media or arguments are logged.
    private(set) static var starts = 0
    let mode: Mode
    init(_ mode: Mode = .encode) { self.mode = mode }
    private var worker: LCFFmpeg?
    private var log: ((String) -> Void)?
    private var progress: ((Double) -> Void)?
    private var tail = ""
    private(set) var data: Data?

    func start(_ arguments: [String], log: @escaping (String) -> Void,
               progress: @escaping (Double) -> Void,
               completion: @escaping (Int32, String) -> Void) -> Int64 {
        self.log = log
        self.progress = progress
        tail = ""
        data = nil
        #if DEBUG
        Self.didStart?(mode)
        #endif
        Self.starts += 1
        RenderTrace.current?.recordLegacyInvocation("worker.\(mode)")
        let worker = LCFFmpeg(arguments: arguments, probe: mode == .probe, scan: mode == .scan)
        self.worker = worker
        return worker.identifier
    }

    func cancel(_ session: Int64) {
        if worker?.identifier == session { worker?.cancel() }
    }

    func poll(_ session: Int64, cancelling: Bool) -> (Int32, String)? {
        guard let worker, worker.identifier == session else { return nil }
        if cancelling { worker.cancel() }
        let code = worker.terminalCode
        let batch = worker.drainLog()
        if !batch.isEmpty {
            tail = String((tail + batch).suffix(2000))
            if !cancelling { log?(batch) }
        }
        if !cancelling && worker.seconds > 0 { progress?(worker.seconds) }
        guard let code else { return nil }
        data = worker.data
        self.worker = nil
        progress = nil
        log = nil
        return (code.int32Value, tail)
    }
}

/// Single-flight native execution across all service instances. Each caller owns
/// its cancellation and callbacks, including while waiting for the shared slot.
@MainActor
final class FFmpegService {
    private struct Waiter {
        let id: UUID
        let continuation: CheckedContinuation<Void, Never>
    }

    private static var activeJob: UUID?
    private static var waiters: [Waiter] = []
    private var jobID: UUID?
    private var sessionID: Int64?
    private var cancelled = false
    private var monitor: Task<Void, Never>?
    private var completion: CheckedContinuation<Void, Error>?

    private func finish(_ id: UUID, _ code: Int32, _ output: String) {
        guard jobID == id, let continuation = completion else { return }
        completion = nil
        sessionID = nil
        monitor?.cancel()
        monitor = nil
        if cancelled { continuation.resume(throwing: CancellationError()) }
        else if code == 0 { continuation.resume() }
        else { continuation.resume(throwing: StudioError.message("FFmpeg exit \(code): \(output.suffix(2000))")) }
    }

    func reconcileWorker() {
        guard let id = jobID, let sessionID, let result = runner.poll(sessionID, cancelling: cancelled) else { return }
        finish(id, result.0, result.1)
    }

    private let runner: FFmpegRunning

    init(runner: FFmpegRunning? = nil) {
        self.runner = runner ?? NativeFFmpegRunner()
    }

    var isQueued: Bool {
        guard let jobID else { return false }
        return Self.waiters.contains { $0.id == jobID }
    }

    #if DEBUG
    static var didReadVersion: (() -> Void)?
    #endif
    private(set) static var versionQueries = 0
    static var version: String {
        versionQueries += 1
        RenderTrace.current?.recordLegacyInvocation("version")
        #if DEBUG
        didReadVersion?()
        #endif
        return LCFFmpeg.version()
    }

    func cancel() {
        guard let jobID else { return }
        cancel(jobID: jobID)
    }

    private func cancel(jobID id: UUID) {
        guard jobID == id, !cancelled else { return }
        cancelled = true
        if let sessionID { runner.cancel(sessionID) }
        else if let index = Self.waiters.firstIndex(where: { $0.id == id }) {
            Self.waiters.remove(at: index).continuation.resume()
        }
    }

    private static func acquire(_ id: UUID) async {
        if activeJob == nil {
            activeJob = id
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(Waiter(id: id, continuation: continuation))
        }
    }

    private static func release(_ id: UUID) {
        guard activeJob == id else { return }
        if waiters.isEmpty {
            activeJob = nil
        } else {
            let next = waiters.removeFirst()
            activeJob = next.id
            next.continuation.resume()
        }
    }

    func execute(_ arguments: [String], log: @escaping (String) -> Void = { _ in }, progress: @escaping (Double) -> Void = { _ in }) async throws {
        guard jobID == nil else { throw StudioError.message("This FFmpeg service already owns a job.") }
        let id = UUID()
        jobID = id
        cancelled = false
        defer {
            sessionID = nil
            jobID = nil
            if Self.activeJob == id { RenderTrace.current?.native("Native work ended") }
            if let trace = RenderTrace.current, Self.activeJob == id, cancelled || Task.isCancelled {
                trace.afterCleanup { Self.release(id) }
            } else {
                Self.release(id)
            }
        }
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            let waiting = Self.activeJob != nil
            if waiting { RenderTrace.current?.queue(true) }
            await Self.acquire(id)
            if Self.activeJob == id { RenderTrace.current?.native("Native slot acquired") }
            if waiting { RenderTrace.current?.queue(false) }
            try Task.checkCancellation()
            guard !cancelled else { throw CancellationError() }
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                self.completion = continuation
                let session = runner.start(arguments, log: { [weak self] message in
                    guard let self, self.jobID == id, self.sessionID != nil, !self.cancelled else { return }
                    log(message)
                }, progress: { [weak self] seconds in
                    guard let self, self.jobID == id, self.sessionID != nil, !self.cancelled else { return }
                    progress(seconds)
                }, completion: { [weak self] code, output in
                    self?.finish(id, code, output)
                })
                guard self.completion != nil else { return } // synchronous completion
                sessionID = session
                if cancelled { runner.cancel(session) }
                monitor = Task { @MainActor [weak self] in
                    while !Task.isCancelled, self?.jobID == id, self?.sessionID == session {
                        self?.reconcileWorker()
                        try? await Task.sleep(for: .milliseconds(100))
                    }
                }
            }
            try Task.checkCancellation()
            guard !cancelled else { throw CancellationError() }
        } onCancel: {
            Task { @MainActor [weak self] in self?.cancel(jobID: id) }
        }
    }
}

struct FFmpegOptions: Codable, Equatable, Sendable {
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
    var deinterlace = "Off"
    var deblock = false
    var deband = false
    var deflicker = false
    var stabilize = false
    var brightness = 0.0
    var contrast = 1.0
    var gamma = 1.0
    var saturation = 1.0
    var sharpen = 0.0
    var width = 0
    var scaleFilter = "Lanczos"
    var fps = 0
    var colorPolicy: OutputColorPolicy = .preserve
    var fractionalRate: MediaRatio? = nil
    var timingPolicy: TimingPolicy { fractionalRate.map { .constantRate($0) } ?? (fps > 0 ? .constantRate(MediaRatio(Int64(fps), 1)!) : .preserve) }
    var rotation = "None"
    var flip = "None"
    var audio = "Encode"
    var audioBitrate = 128
    var audioDenoise = false
    var audioNoiseReduction = 12.0
    var volume = 0.0
    var normalize = false
    var channels = 0
    var stripMetadata = false
    var customInput = ""
    var custom = ""
    var useCustom = false

    init() {}

    private enum CodingKeys: String, CodingKey {
        case codec, encoder, crf, preset, bitrate, rateControl, threads
        case denoise, strength, temporalWindow, deinterlace, deblock, deband, deflicker, stabilize
        case brightness, contrast, gamma, saturation, sharpen, width, scaleFilter, fps, rotation, flip
        case audio, audioBitrate, audioDenoise, audioNoiseReduction, volume, normalize, channels
        case stripMetadata, customInput, custom, useCustom, fractionalRate, colorPolicy
    }

    /// Recipes written by older releases do not contain the newer filter settings.
    init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        codec = try values.decodeIfPresent(String.self, forKey: .codec) ?? codec
        encoder = try values.decodeIfPresent(String.self, forKey: .encoder) ?? encoder
        crf = try values.decodeIfPresent(Double.self, forKey: .crf) ?? crf
        preset = try values.decodeIfPresent(String.self, forKey: .preset) ?? preset
        bitrate = try values.decodeIfPresent(Double.self, forKey: .bitrate) ?? bitrate
        rateControl = try values.decodeIfPresent(String.self, forKey: .rateControl) ?? rateControl
        threads = try values.decodeIfPresent(Int.self, forKey: .threads) ?? threads
        denoise = try values.decodeIfPresent(String.self, forKey: .denoise) ?? denoise
        strength = try values.decodeIfPresent(Double.self, forKey: .strength) ?? strength
        temporalWindow = try values.decodeIfPresent(Int.self, forKey: .temporalWindow) ?? temporalWindow
        deinterlace = try values.decodeIfPresent(String.self, forKey: .deinterlace) ?? deinterlace
        deblock = try values.decodeIfPresent(Bool.self, forKey: .deblock) ?? deblock
        deband = try values.decodeIfPresent(Bool.self, forKey: .deband) ?? deband
        deflicker = try values.decodeIfPresent(Bool.self, forKey: .deflicker) ?? deflicker
        stabilize = try values.decodeIfPresent(Bool.self, forKey: .stabilize) ?? stabilize
        brightness = try values.decodeIfPresent(Double.self, forKey: .brightness) ?? brightness
        contrast = try values.decodeIfPresent(Double.self, forKey: .contrast) ?? contrast
        gamma = try values.decodeIfPresent(Double.self, forKey: .gamma) ?? gamma
        saturation = try values.decodeIfPresent(Double.self, forKey: .saturation) ?? saturation
        sharpen = try values.decodeIfPresent(Double.self, forKey: .sharpen) ?? sharpen
        width = try values.decodeIfPresent(Int.self, forKey: .width) ?? width
        scaleFilter = try values.decodeIfPresent(String.self, forKey: .scaleFilter) ?? scaleFilter
        fps = try values.decodeIfPresent(Int.self, forKey: .fps) ?? fps
        fractionalRate = try values.decodeIfPresent(MediaRatio.self, forKey: .fractionalRate)
        colorPolicy = try values.decodeIfPresent(OutputColorPolicy.self, forKey: .colorPolicy) ?? .preserve
        rotation = try values.decodeIfPresent(String.self, forKey: .rotation) ?? rotation
        flip = try values.decodeIfPresent(String.self, forKey: .flip) ?? flip
        audio = try values.decodeIfPresent(String.self, forKey: .audio) ?? audio
        audioBitrate = try values.decodeIfPresent(Int.self, forKey: .audioBitrate) ?? audioBitrate
        audioDenoise = try values.decodeIfPresent(Bool.self, forKey: .audioDenoise) ?? audioDenoise
        audioNoiseReduction = try values.decodeIfPresent(Double.self, forKey: .audioNoiseReduction) ?? audioNoiseReduction
        volume = try values.decodeIfPresent(Double.self, forKey: .volume) ?? volume
        normalize = try values.decodeIfPresent(Bool.self, forKey: .normalize) ?? normalize
        channels = try values.decodeIfPresent(Int.self, forKey: .channels) ?? channels
        stripMetadata = try values.decodeIfPresent(Bool.self, forKey: .stripMetadata) ?? stripMetadata
        customInput = try values.decodeIfPresent(String.self, forKey: .customInput) ?? ""
        custom = try values.decodeIfPresent(String.self, forKey: .custom) ?? custom
        useCustom = try values.decodeIfPresent(Bool.self, forKey: .useCustom) ?? useCustom
    }

    func arguments(input: URL, output: URL, start: Double, duration: Double, crop: CropMode, position: Double, color: ColorExecution? = nil, toneMapLUT: URL? = nil) throws -> [String] {
        guard start.isFinite, duration.isFinite, start >= 0, duration > 0 else { throw StudioError.message("Invalid trim range.") }
        var args = ["-y", "-ss", String(start)]
        let source = ["-i", input.path, "-t", String(duration)]
        if useCustom {
            let extra = try Self.tokenize(custom)
            guard !extra.isEmpty, !extra.contains("-i"), !extra.contains("ffmpeg") else { throw StudioError.message("Enter output options only, without ffmpeg, input, or filenames.") }
            let beforeInput = try validateExpertOptions(extra)
            return args + beforeInput + source + extra + [output.path]
        }
        args += source
        args += ["-map", "0:v:0", "-map", "0:a:0?"]
        var filters: [String] = []
        if let color, let conversion = color.conversion {
            if conversion == "pq-reinhard-lut" {
                guard let toneMapLUT else { throw StudioError.message("Tone mapping requires an owned LUT.") }
                filters.append(try PQToneMap.filter(lut: toneMapLUT, inputRange: color.inputRange))
            } else { filters.append(conversion) }
        }
        if deinterlace == "BWDIF" {
            filters.append("bwdif=mode=send_frame:parity=auto:deint=interlaced")
        } else if deinterlace == "BWDIF 2x" {
            filters.append("bwdif=mode=send_field:parity=auto:deint=interlaced")
        }
        if stabilize { filters.append("deshake=rx=16:ry=16:edge=mirror") }
        if let ratio = crop.aspect {
            let r = String(Double(ratio))
            filters.append("crop=w=trunc(min(iw\\,ih*\(r))/2)*2:h=trunc(min(ih\\,iw/\(r))/2)*2:x=(iw-ow)/2:y=(ih-oh)*\(min(1,max(0,position)))")
        }
        if rotation == "90°" { filters.append("transpose=1") }
        if rotation == "180°" { filters += ["hflip", "vflip"] }
        if rotation == "270°" { filters.append("transpose=2") }
        if flip == "Horizontal" || flip == "Both" { filters.append("hflip") }
        if flip == "Vertical" || flip == "Both" { filters.append("vflip") }
        if deblock { filters.append("deblock=filter=weak:block=8") }
        if denoise == "HQDN3D" { filters.append("hqdn3d=\(strength):\(strength * 0.75):\(strength * 1.5):\(strength * 1.125)") }
        if denoise == "NLMeans" || denoise == "Combined" { filters.append("nlmeans=s=\(max(1, strength)):p=7:r=15") }
        if denoise == "Temporal" || denoise == "Combined" { filters.append("atadenoise=s=\(temporalWindow)") }
        if deband { filters.append("deband") }
        if deflicker { filters.append("deflicker=mode=median:size=5") }
        if brightness != 0 || contrast != 1 || gamma != 1 || saturation != 1 {
            filters.append("eq=brightness=\(brightness):contrast=\(contrast):gamma=\(gamma):saturation=\(saturation)")
        }
        let scaler = ["Lanczos": "lanczos", "Spline": "spline", "Bicubic": "bicubic", "Bilinear": "bilinear", "Area": "area", "Nearest": "neighbor"][scaleFilter] ?? "lanczos"
        let dimensions = width > 0 ? "\(width):-2" : "trunc(iw/2)*2:trunc(ih/2)*2"
        filters.append("scale=\(dimensions):scaler=\(scaler)")
        if sharpen > 0 { filters.append("unsharp=5:5:\(sharpen):5:5:0") }
        if let color {
            filters.append("setparams=range=\(color.range):color_primaries=\(color.primaries):color_trc=\(color.transfer):colorspace=\(color.matrix)")
        }
        args += ["-vf", filters.joined(separator: ",")]
        if let fractionalRate { args += ["-r", fractionalRate.description, "-fps_mode", "cfr"] }
        else if fps > 0 { args += ["-r", String(fps), "-fps_mode", "cfr"] }
        else if color != nil { args += ["-fps_mode", "passthrough", "-enc_time_base:v", "demux"] }
        let hevc = codec == "HEVC", hardware = encoder == "VideoToolbox"
        args += ["-c:v", hardware ? (hevc ? "hevc_videotoolbox" : "h264_videotoolbox") : (hevc ? "libx265" : "libx264"), "-pix_fmt", color.map { $0.pixelFormat == "yuv420p10le" ? "+yuv420p10le" : $0.pixelFormat } ?? "yuv420p"]
        if let color { args += color.metadataArguments }
        if hardware || rateControl == "Bitrate" { args += ["-b:v", "\(Int(bitrate))k"] }
        else { args += ["-crf", String(Int(crf))] }
        if !hardware {
            args += ["-preset", preset]
            if threads > 0 { args += ["-threads", String(threads)] }
            if hevc && threads > 0 { args += ["-x265-params", "pools=\(threads):frame-threads=\(min(threads,4))"] }
        }
        if hevc && !hardware, let metadata = try color?.x265Metadata() {
            if let index = args.firstIndex(of: "-x265-params") { args[index + 1] += ":" + metadata }
            else { args += ["-x265-params", metadata] }
        }
        if hevc { args += ["-tag:v", "hvc1"] }
        if audio == "Remove" { args += ["-an"] }
        else if audio == "Copy" { args += ["-c:a", "copy"] }
        else {
            args += ["-c:a", "aac", "-b:a", "\(audioBitrate)k"]
            var af: [String] = []
            if audioDenoise { af.append("afftdn=nr=\(max(1, min(24, audioNoiseReduction)))") }
            if normalize { af.append("loudnorm=I=-16:TP=-1.5:LRA=11") }
            if volume != 0 && !normalize { af.append("volume=\(volume)dB") }
            if !af.isEmpty { args += ["-af", af.joined(separator: ",")] }
            if channels > 0 { args += ["-ac", String(channels)] }
        }
        if stripMetadata { args += ["-map_metadata", "-1"] }
        return args + ["-movflags", "+faststart", output.path]
    }
    /// Keep input options in the one app-owned input group. No arbitrary
    /// filenames, seek overrides, protocols, formats or secondary inputs.
    func inputArguments() throws -> [String] {
        let tokens = try Self.tokenize(customInput)
        var result: [String] = []
        var seen = Set<String>()
        var i = 0
        while i < tokens.count {
            let flag = tokens[i]
            i += 1
            let key = ["-r:v": "-r", "-threads:v": "-threads"][flag] ?? flag
            guard seen.insert(key).inserted else { throw StudioError.message("Duplicate input option: " + flag) }
            result.append(flag)
            if flag == "-noautorotate" { continue }
            guard i < tokens.count else { throw StudioError.message("Missing or unsupported input option: " + flag) }
            let value = tokens[i]
            i += 1
            switch key {
            case "-r":
                guard let rate = Self.inputRate(value), rate.numerator <= Int32.max, rate.denominator <= Int32.max else {
                    throw StudioError.message("Input -r needs a positive frame rate such as 24 or 24000/1001.")
                }
                result.append(rate.description)
            case "-threads":
                guard let count = Int(value), (0...16).contains(count) else {
                    throw StudioError.message("Input decoder threads must be between 0 and 16.")
                }
                result.append(String(count))
            case "-fflags" where value == "+genpts": result.append(value)
            default: throw StudioError.message("Unsupported input option or value: " + flag)
            }
        }
        return result
    }

    private static func inputRate(_ value: String) -> MediaRatio? {
        if let integer = Int64(value) { return MediaRatio(integer, 1) }
        if let ratio = MediaRatio(value) { return ratio }
        // Convert decimal literals without a floating-point round trip.
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, (1...9).contains(parts[1].count),
              parts.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } }),
              let numerator = Int64(parts.joined()) else { return nil }
        return MediaRatio(numerator, parts[1].reduce(Int64(1)) { scale, _ in scale * 10 })
    }

    @discardableResult
    func validateExpertOptions(_ output: [String]) throws -> [String] {
        let input = try inputArguments()
        try Self.validateCustomOutput(output)
        if input.contains("-r") || input.contains("-r:v") {
            for (option, value) in zip(output, output.dropFirst()) where option == "-codec:v" || option == "-c:v" {
                if value == "copy" { throw StudioError.message("Input -r needs video re-encoding. Choose a video encoder instead of stream copy.") }
            }
        }
        return input
    }

    /// A single owned output is essential to staging. Reject extra operands,
    /// scripts, secondary inputs and options/filters capable of writing other files.
    static func validateCustomOutput(_ arguments: [String]) throws {
        let flags = outputSwitches
        let values: Set<String> = ["-map", "-c:v", "-c:a", "-codec:v", "-codec:a", "-b:v", "-b:a",
            "-crf", "-preset", "-tune", "-profile:v", "-level:v", "-pix_fmt", "-r", "-s", "-ar", "-ac",
            "-threads", "-filter_threads", "-movflags", "-tag:v", "-vf", "-af", "-map_metadata",
            "-metadata", "-metadata:s:v:0", "-color_primaries", "-color_trc", "-colorspace", "-color_range"]
        let filters: Set<String> = ["scale", "crop", "setsar", "setdar", "transpose", "hflip", "vflip",
            "fps", "format", "eq", "hqdn3d", "nlmeans", "atadenoise", "unsharp", "bwdif", "yadif",
            "deblock", "deband", "deflicker", "null", "volume", "loudnorm", "afftdn",
            "aresample", "aformat", "anull", "setpts", "asetpts", "trim", "atrim"]
        var index = 0
        while index < arguments.count {
            let option = arguments[index]
            if flags.contains(option) { index += 1; continue }
            guard values.contains(option), index + 1 < arguments.count else {
                throw StudioError.message("Custom option or extra output is not supported by artifact staging: \(option)")
            }
            let value = arguments[index + 1]
            if option == "-vf" || option == "-af" {
                // Disallow graph labels/branches and file-backed expressions. The
                // supported linear filter subset has no filesystem side effects.
                guard !value.contains(";"), !value.contains("["), !value.contains("]"),
                      filterNames(value).allSatisfy({ filters.contains($0) }) else {
                    throw StudioError.message("Custom filters must use supported linear filters without file references.")
                }
            }
            index += 2
        }
    }

    private static func filterNames(_ graph: String) -> [String] {
        var parts: [String] = [], current = "", escaped = false, quoted = false
        for character in graph {
            if escaped { current.append(character); escaped = false; continue }
            if character == "\\" { escaped = true; continue }
            if character == "'" { quoted.toggle(); continue }
            if character == "," && !quoted { parts.append(current); current = "" }
            else { current.append(character) }
        }
        parts.append(current)
        return parts.map { String($0.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)[0]).trimmingCharacters(in: .whitespaces) }
    }

    static let outputSwitches: Set<String> = ["-an", "-vn", "-sn", "-dn", "-shortest"]

    struct Token {
        let value: String
        let range: Range<String.Index>
    }

    static func tokenize(_ text: String) throws -> [String] {
        try tokensWithRanges(text).map(\.value)
    }

    /// Preserve original quoting and whitespace when a menu edits one option.
    static func tokensWithRanges(_ text: String) throws -> [Token] {
        var args: [Token] = [], word = "", quote: Character?, escaped = false
        var start: String.Index?
        func endWord(_ end: String.Index) {
            if let begin = start { args.append(Token(value: word, range: begin..<end)) }
            word = ""
            start = nil
        }
        for index in text.indices {
            let c = text[index]
            if escaped { word.append(c); escaped = false; continue }
            if quote == nil && c.isWhitespace { endWord(index); continue }
            if start == nil { start = index }
            if c == "\\" && quote != "'" { escaped = true; continue }
            if let q = quote { if c == q { quote = nil } else { word.append(c) }; continue }
            if c == "\"" || c == "'" { quote = c; continue }
            word.append(c)
        }
        guard quote == nil && !escaped else { throw StudioError.message("Close all quotes and remove trailing backslashes.") }
        endWord(text.endIndex)
        return args
    }
    static func display(_ args: [String]) -> String { "ffmpeg " + args.map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }.joined(separator: " ") }
}
