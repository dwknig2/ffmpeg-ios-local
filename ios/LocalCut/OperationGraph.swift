import Foundation

/// Persisted editor settings remain the lossless source, including inactive controls.
/// Only the effective operations enter this portable, ordered representation.
struct OperationGraph: Codable, Sendable, Equatable {
    enum Rotation: String, Codable, Sendable { case none = "None", right = "90°", half = "180°", left = "270°" }
    enum Mirror: String, Codable, Sendable { case none = "None", horizontal = "Horizontal", vertical = "Vertical", both = "Both" }
    enum Denoiser: String, Codable, Sendable { case spatial = "HQDN3D", nonlocal = "NLMeans", temporal = "Temporal", combined = "Combined" }
    enum Scaler: String, Codable, Sendable {
        case lanczos = "Lanczos", spline = "Spline", bicubic = "Bicubic", bilinear = "Bilinear", area = "Area", nearest = "Nearest"
    }
    enum Codec: String, Codable, Sendable { case avc = "H.264", hevc = "HEVC" }
    enum Audio: Codable, Sendable, Equatable { case remove, copy, encode(kbps: Int, channels: Int) }
    enum Step: Codable, Sendable, Equatable {
        case trim(start: MediaRatio.Timestamp, duration: MediaRatio.Timestamp)
        case color(OutputColorPolicy)
        case deinterlace(doubleRate: Bool)
        case stabilize
        case crop(CropMode, position: Double)
        case rotate(Rotation)
        case mirror(Mirror)
        case deblock, denoise(Denoiser, strength: Double, window: Int), deband, deflicker
        case adjust(brightness: Double, contrast: Double, gamma: Double, saturation: Double)
        case scale(width: Int, filter: Scaler)
        case sharpen(Double)
        case filter(FilterStep)
        case timing(TimingPolicy)
        case video(Codec)
        case reduceNoise(decibels: Double), normalize, gain(decibels: Double)
        case audio(Audio)
        case stripMetadata
        case expert
        case container
    }

    struct Node: Codable, Sendable, Equatable {
        let step: Step
        let inputs: [Int]
    }
    let writerTrial: WriterTrial.Control?
    let keyInterval: Int?
    let allowReordering:Bool?
    let motion: MotionSettings?
    let version: Int
    let nodes: [Node]

    /// Rebuild from the frozen recipe at trust boundaries. This also rejects cycles,
    /// duplicates, missing inputs, stale parameters and reordered decoded graphs.
    func validate(against recipe: RenderJob.Recipe, test: Bool) throws {
        guard (1...2).contains(version), self == (try Self(recipe: recipe, test: test)) else {
            throw StudioError.message("Unsupported operation version, order, parameter or dependency.")
        }
    }

    init(recipe: RenderJob.Recipe, test: Bool) throws {
        writerTrial = recipe.writerTrial
        keyInterval = recipe.keyInterval
        allowReordering = recipe.allowReordering
        if recipe.allowReordering == true && (recipe.writerTrial == nil || recipe.writerTrial?.experiment != nil) {
            throw StudioError.message("Frame reordering needs the AVC SDR writer. Clear the encoder override or select AVC.")
        }
        motion = recipe.motion
        try motion?.validate()
        if writerTrial != nil, let request = recipe.requested?.writer,
           request.rate == nil && request.motion.method != .duplicate {
            throw StudioError.message("Choose a CFR grid for interpolation or clear the interpolation method.")
        }
        let effects = recipe.effects ?? []
        version = effects.isEmpty && keyInterval == nil && writerTrial == nil ? 1 : 2
        if !effects.isEmpty {
            try RuntimeFilters.validate(effects)
            if effects.contains(where: \.enabled), recipe.engine != "Apple" || recipe.writerTrial?.experiment != nil {
                throw StudioError.message("Use Apple SDR preset or AVC writer for active Core Image effects.")
            }
        }
        guard recipe.hasValidRange, let start = recipe.trimStart, let end = recipe.trimEnd,
              start.timeBase == MediaRatio(1, 1_000_000), end.timeBase == start.timeBase,
              start.ticks == Int64(exactly: (recipe.start * 1_000_000).rounded()),
              end.ticks == Int64(exactly: (recipe.end * 1_000_000).rounded()),
              recipe.renderTicks(test: test) > 0, ["Apple", "FFmpeg"].contains(recipe.engine) else {
            throw StudioError.message("Invalid trim clock, interval or engine.")
        }
        let o = recipe.options
        let length = MediaRatio.Timestamp(ticks: recipe.renderTicks(test: test), timeBase: start.timeBase)
        var graph = [Node(step: .trim(start: start, duration: length), inputs: [])]
        if recipe.engine == "FFmpeg" && o.useCustom {
            let tokens = try FFmpegOptions.tokenize(o.custom)
            guard !tokens.isEmpty else { throw StudioError.message("Missing expert output arguments.") }
            try o.validateExpertOptions(tokens)
            nodes = graph + [Node(step: .expert, inputs: [0]), Node(step: .container, inputs: [1])]
            return
        }
        guard let codec = Codec(rawValue: recipe.codec), recipe.codec == o.codec,
              let rotation = Rotation(rawValue: o.rotation), let mirror = Mirror(rawValue: o.flip),
              let scaler = Scaler(rawValue: o.scaleFilter), ["Off", "BWDIF", "BWDIF 2x"].contains(o.deinterlace),
              ["Software", "VideoToolbox"].contains(o.encoder), ["Quality", "Bitrate"].contains(o.rateControl),
              ["ultrafast", "veryfast", "fast", "medium", "slow"].contains(o.preset),
              (recipe.engine == "Apple" || ((0...40).contains(o.crf) && (250...20000).contains(o.bitrate))),
              (0...1).contains(recipe.cropPosition),
              o.sharpen.isFinite, o.brightness.isFinite, o.contrast.isFinite, o.gamma.isFinite, o.saturation.isFinite,
              o.width >= 0, (recipe.engine == "Apple" || o.width.isMultiple(of: 2)), o.threads >= 0, o.fps >= 0 else {
            throw StudioError.message("Invalid video operation or encoder parameter.")
        }
        var video = 0, audio = 0
        func append(_ step: Step, to branch: inout Int) {
            graph.append(Node(step: step, inputs: [branch]))
            branch = graph.count - 1
        }
        append(.color(o.colorPolicy), to: &video)
        if o.deinterlace != "Off" { append(.deinterlace(doubleRate: o.deinterlace == "BWDIF 2x"), to: &video) }
        if o.stabilize { append(.stabilize, to: &video) }
        if recipe.crop != .original { append(.crop(recipe.crop, position: recipe.cropPosition), to: &video) }
        if rotation != .none { append(.rotate(rotation), to: &video) }
        if mirror != .none { append(.mirror(mirror), to: &video) }
        if o.deblock { append(.deblock, to: &video) }
        if writerTrial != nil { append(.timing(recipe.timingPolicy),to:&video) }
        if o.denoise != "Off" {
            guard let mode = Denoiser(rawValue: o.denoise) else { throw StudioError.message("Invalid denoise operation.") }
            if recipe.engine == "Apple" {
                guard o.strength.isFinite else { throw StudioError.message("Apple denoise parameter must be finite.") }
            } else {
                guard (0.5...6).contains(o.strength), [5, 9, 17].contains(o.temporalWindow) else {
                    throw StudioError.message("Invalid FFmpeg denoise settings.")
                }
            }
            append(.denoise(mode, strength: o.strength, window: o.temporalWindow), to: &video)
        }
        if o.deband { append(.deband, to: &video) }
        if o.deflicker { append(.deflicker, to: &video) }
        if o.brightness != 0 || o.contrast != 1 || o.gamma != 1 || o.saturation != 1 {
            append(.adjust(brightness: o.brightness, contrast: o.contrast, gamma: o.gamma, saturation: o.saturation), to: &video)
        }
        if o.width > 0 && writerTrial == nil { append(.scale(width: o.width, filter: scaler), to: &video) }
        if o.sharpen != 0 { append(.sharpen(o.sharpen), to: &video) }
        for step in effects where step.enabled { append(.filter(step), to:&video) }
        if writerTrial != nil && o.width > 0 { append(.scale(width:o.width,filter:scaler),to:&video) }
        if writerTrial == nil { append(.timing(recipe.timingPolicy), to: &video) }
        append(.video(codec), to: &video)
        switch o.audio {
        case "Remove": append(.audio(.remove), to: &audio)
        case "Copy": append(.audio(.copy), to: &audio)
        case "Encode":
            guard o.volume.isFinite else { throw StudioError.message("Audio gain must be finite.") }
            if recipe.engine != "Apple" {
                guard (0...2).contains(o.channels), (64...320).contains(o.audioBitrate),
                      (-24...12).contains(o.volume), (6...24).contains(o.audioNoiseReduction) else {
                    throw StudioError.message("Invalid FFmpeg audio settings.")
                }
            }
            if o.audioDenoise { append(.reduceNoise(decibels: o.audioNoiseReduction), to: &audio) }
            if o.normalize { append(.normalize, to: &audio) }
            else if o.volume != 0 { append(.gain(decibels: o.volume), to: &audio) }
            append(.audio(.encode(kbps: o.audioBitrate, channels: o.channels)), to: &audio)
        default: throw StudioError.message("Unsupported audio operation.")
        }
        var inputs = [video, audio]
        if o.stripMetadata {
            graph.append(Node(step: .stripMetadata, inputs: inputs))
            inputs = [graph.count - 1]
        }
        graph.append(Node(step: .container, inputs: inputs))
        nodes = graph
    }
}
