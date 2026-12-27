import Foundation

/// Deterministic for the same request, inspected source and capability evidence.
/// The serialized record is evidence only. Never execute a deserialized command.
struct ExecutionPlan: Codable, Sendable {
    enum Target: String, Codable, Sendable {
        case apple, software, videoToolbox, expert, metal, mps, coreML

        var executable: Bool {
            switch self {
            case .apple, .software, .videoToolbox, .expert: return true
            case .metal, .mps, .coreML: return false
            }
        }
    }
    enum Adapter: String, Codable, Sendable {
        case assetWriter
        case timeRange, coreImage, nativeAudioMix, nativePreset, compositionClock
        case videoFilters, audioFilters, softwareEncoder, hardwareEncoder, audioEncoder
        case audioCopy, removeAudio, noAudio, timestampControl, metadata, mux, confinedArguments
    }
    struct Resources: Codable, Sendable, Equatable {
        let maximumConcurrentNativeSessions: Int
        let requestedThreads: Int?
        let temporalWindow: Int?
        let lutEdge: Int?
        let timestampBytesPerFrame: Int
    }
    struct Mapping: Codable, Sendable, Equatable {
        let index: Int
        let adapter: Adapter
    }

    let graph: OperationGraph
    let target: Target
    let mappings: [Mapping]
    let resources: Resources
    let timing: TimingPolicy?
    let appleRate: MediaRatio?
    let color: ColorExecution?
    let arguments: [String]?
    let diagnostics: [String]

    static func select(_ recipe: RenderJob.Recipe) throws -> Target {
        switch recipe.engine {
        case "Apple": return .apple
        case "FFmpeg":
            if recipe.options.useCustom { return .expert }
            switch recipe.options.encoder {
            case "Software": return .software
            case "VideoToolbox": return .videoToolbox
            default: break
            }
        default: break
        }
        throw StudioError.message("The requested processing backend is unavailable.")
    }

    static func map(_ graph: OperationGraph, target: Target, hasAudio: Bool) throws -> [Mapping] {
        guard target.executable else { throw StudioError.message("No execution adapter for " + target.rawValue) }
        let apple = target == .apple
        guard (target == .expert) == graph.nodes.contains(where: { $0.step == .expert }) else {
            throw StudioError.message("Expert and standard execution cannot be combined.")
        }
        return try graph.nodes.enumerated().map { index, node in
            func reject(_ reason: String) -> StudioError {
                .message("Operation \(index) (\(node.step)) on \(target.rawValue): \(reason)")
            }
            if apple, graph.writerTrial != nil {
                switch node.step {
                case .audio(.remove): return Mapping(index: index, adapter: .removeAudio)
                case .denoise(.spatial,_,_), .adjust, .sharpen, .filter, .scale(_, .lanczos):
                    guard graph.writerTrial?.experiment == nil else { throw reject("Use the AVC SDR writer for image effects.") }
                    return Mapping(index:index,adapter:.coreImage)
                case .video, .timing, .color, .container, .trim: return Mapping(index: index, adapter: .assetWriter)
                default: throw reject("This operation has no video-only writer adapter.")
                }
            }
            let adapter: Adapter
            switch node.step {
            case .trim: adapter = .timeRange
            case .filter, .color, .crop, .rotate, .mirror, .adjust, .sharpen:
                adapter = apple ? .coreImage : .videoFilters
            case .denoise(let mode, _, _):
                guard !apple || mode == .spatial else { throw reject("Select native noise reduction or FFmpeg.") }
                adapter = apple ? .coreImage : .videoFilters
            case .deinterlace, .stabilize, .deblock, .deband, .deflicker, .scale:
                guard !apple else { throw reject("Disable this filter or select FFmpeg.") }
                adapter = .videoFilters
            case .timing(let policy):
                switch policy {
                case .preserve: break
                case .constantRate(let rate):
                    guard rate.numerator <= Int32.max, rate.denominator <= Int32.max else { throw reject("Rate exceeds the encoder clock.") }
                default: throw reject("No native timing adapter for this operation.")
                }
                adapter = apple ? .compositionClock : .timestampControl
            case .video: adapter = apple ? .nativePreset : (target == .videoToolbox ? .hardwareEncoder : .softwareEncoder)
            case .gain(let db):
                guard hasAudio else { throw reject("Source has no audio.") }
                guard !apple || db <= 0 else { throw reject("Native gain cannot amplify. Choose FFmpeg.") }
                adapter = apple ? .nativeAudioMix : .audioFilters
            case .reduceNoise, .normalize:
                guard hasAudio && !apple else { throw reject("Requires an audio stream and FFmpeg.") }
                adapter = .audioFilters
            case .audio(.encode(let bitrate, let channels)):
                guard !apple || (bitrate == 128 && channels == 0) else { throw reject("Apple presets control bitrate and channels. Choose FFmpeg.") }
                guard hasAudio || (bitrate == 128 && channels == 0) else { throw reject("Source has no audio.") }
                adapter = hasAudio ? (apple ? .nativePreset : .audioEncoder) : .noAudio
            case .audio(.copy):
                guard hasAudio && !apple else { throw reject("Audio copy requires an audio stream and FFmpeg.") }
                adapter = .audioCopy
            case .audio(.remove):
                guard !apple else { throw reject("Select the Apple video-only writer under Motion, quality & audio or use FFmpeg.") }
                adapter = .removeAudio
            case .stripMetadata:
                guard !apple else { throw reject("Select FFmpeg for metadata removal.") }
                adapter = .metadata
            case .expert: adapter = .confinedArguments
            case .container: adapter = .mux
            }
            return Mapping(index: index, adapter: adapter)
        }
    }

    static func resolve(_ request: RenderJob, graph: OperationGraph, source: SourceDescriptor,
                        frames: [Int: CadenceEvidence], hardware: VideoToolboxEvidence?) throws -> Self {
        guard source.selection == request.selection, source.revision == request.revision else {
            throw StudioError.message("Original recording changed. Select it again.")
        }
        return try build(recipe: request.recipe, test: request.test, graph: graph, source: source,
                         frames: frames, hardware: hardware, input: request.source, output: request.stagedURL)
    }

    /// Pure planner shared by speculative editor changes and the final staged job.
    /// No source probing, file access or mutable editor state belongs here.
    static func build(recipe: RenderJob.Recipe, test: Bool, graph: OperationGraph,
                      source: SourceDescriptor, frames: [Int: CadenceEvidence],
                      hardware: VideoToolboxEvidence?, input: URL, output: URL) throws -> Self {
        try graph.validate(against: recipe, test: test)
        let target = try select(recipe)
        guard let video = source.video, let evidence = frames[video.index],
              evidence.scope == .decodedWholeStream, evidence.count > 0, video.timeBase.value != nil else {
            throw StudioError.message("Missing current whole-stream evidence or video clock. Reinspect the source.")
        }
        if source.isNative, video.sideData.value != nil {
            throw StudioError.message("Additional HDR metadata requires explicit compatibility inspection.")
        }
        if recipe.effects?.contains(where: \.enabled) == true {
            guard source.isNative, video.bitDepth.value == 8, video.color.classification == .sdr,
                  video.transfer.value == "bt709", video.primaries.value == "bt709", ["tv","pc"].contains(video.range.value ?? "") else {
                throw StudioError.message("Runtime effects require native inspection of 8-bit Rec.709 SDR.")
            }
        }
        let mappings = try map(graph, target: target, hasAudio: source.audio != nil)
        let options = recipe.options
        let custom = target == .expert
        if !custom {
            guard options.width <= 3840, options.threads <= 16 else {
                throw StudioError.message("Explicit width above 3840 or thread count above 16 is outside the supported budget.")
            }
        }
        let color: ColorExecution?
        if custom {
            guard video.color.classification == .sdr, video.bitDepth.value == 8,
                  !video.color.dynamicMetadataDetected, video.color.mastering.value == nil,
                  video.color.contentLight.value == nil else {
                throw StudioError.message("Custom processing requires identified 8-bit SDR input.")
            }
            color = nil
        } else {
            func standard() throws -> ColorExecution {
                try ColorExecution.resolve(source: video.color, policy: options.colorPolicy,
                    backend: target == .apple ? .apple : .ffmpeg, options: options, hardware: hardware)
            }
            if let mode = graph.writerTrial?.experiment {
                color = try mode.plan(source, recipe: recipe)
            } else { color = try standard() }
        }
        let timing: TimingPolicy? = custom ? nil : recipe.timingPolicy
        if timing == .preserve && options.deinterlace == "BWDIF 2x" {
            throw StudioError.message("Select an explicit output rate for double-rate deinterlacing.")
        }
        guard custom || evidence.classification != .malformed else {
            throw StudioError.message("Malformed source timestamps require separate repair.")
        }
        var rate: MediaRatio?
        var arguments: [String]?
        var diagnostics = color?.limitations ?? ["Expert arguments govern output. No standard timing or color assumptions."]
        if custom {
            let input = try options.inputArguments()
            if input.contains("-r") || input.contains("-r:v") {
                diagnostics.append("Input -r regenerates video timestamps. Source and output timing may differ. Audio is not retimed automatically.")
            }
        }
        if target == .apple {
            if graph.writerTrial == nil, source.isNative, video.codec.value == "hevc", recipe.codec == "HEVC" {
                diagnostics.append(HEVCQualification.matches(source) ? HEVCQualification.provider : "Experimental HEVC Main preset · verify encoded depth and range")
            }
            switch timing {
            case .interpolate(let requested):
                guard let motion = graph.motion, (25...500).contains(motion.gapMS),
                      let writer = graph.writerTrial, writer.experiment == nil,
                      requested.writerGrid else {
                    throw StudioError.message("Select limited AVC video only and an explicit output rate for interpolation.")
                }
                diagnostics.append("Intermediate frames: " + motion.method.rawValue + ", gap limit " + String(motion.gapMS) + " ms")
                rate = requested
            case .constantRate(let requested):
                if graph.writerTrial != nil && !requested.writerGrid { throw StudioError.message("Writer grid requires 1–240 fps and a 32-bit clock.") }
                rate = requested
            case .preserve:
                if let writer = graph.writerTrial, evidence.classification == .irregular {
                    guard writer.experiment == nil else { throw StudioError.message("Color experiments require uniform source timing. Use limited AVC for VFR preservation.") }
                    diagnostics.append("Preserve original presentation intervals. No CFR clock.")
                    break
                }
                if source.isNative, evidence.classification == .irregular, graph.writerTrial == nil,
                   ["h264","hevc"].contains(video.codec.value ?? ""), video.bitDepth.value == 8,
                   video.range.value == "tv", video.primaries.value == "bt709", video.transfer.value == "bt709",
                   video.matrix.value == "bt709", video.sideData.value == nil, video.decoded?.firstPTS == 0,
                   source.audio == nil || source.audio?.codec.value == "aac" {
                    diagnostics.append("Use AVVideoComposition source track timing. Verify selected presentation intervals.")
                    break
                }
                guard evidence.classification == .uniformWithinOneTick, let delta = evidence.minimumDelta,
                      delta == evidence.maximumDelta, let base = video.timeBase.value, let interval = MediaRatio(delta, 1) else {
                    throw StudioError.message("Use FFmpeg to preserve variable or uncertain source timing, or explicitly choose a constant frame rate for Apple.")
                }
                rate = try base.multiplied(by: interval).frameDuration
            default: throw StudioError.message("Unsupported Apple timing policy.")
            }
            if let rate, Int32(exactly: rate.numerator) == nil { throw StudioError.message("Unsupported Apple clock.") }
            if let control = graph.writerTrial {
                if let interval = graph.keyInterval {
                    guard control.experiment == nil, (1...600).contains(interval) else {
                        throw StudioError.message("Maximum keyframe interval requires AVC and 1–600 frames.")
                    }
                    diagnostics.append("Requested maximum keyframe interval: \(interval)")
                }
                let bps = try WriterTrial.resolve(control, source: source, recipe: recipe, rate: rate, test: test)
                if let bps { diagnostics.append("AVAssetWriter video only. Target average \(bps) bits/s.") }
                else { diagnostics.append("Full-range video-only compressed sample copy. No re-encoding.") }
            } else {
                diagnostics.append("Native preset controls encoder quality and audio encoding. FFmpeg encoder preferences are inactive.")
            }
        } else {
            arguments = try options.arguments(input: input, output: output,
                start: Double(recipe.trimStart!.ticks) / 1_000_000, duration: recipe.renderDuration(test: test),
                crop: recipe.crop, position: recipe.cropPosition, color: color,
                toneMapLUT: output.deletingLastPathComponent().appendingPathComponent("tone.cube"))
        }
        let temporal = !custom && ["Temporal", "Combined"].contains(options.denoise)
        let budget = Resources(maximumConcurrentNativeSessions: 1,
            requestedThreads: target == .software && options.threads > 0 ? options.threads : nil,
            temporalWindow: temporal ? options.temporalWindow : nil, lutEdge: target != .apple && color?.policy == .toneMapPQ1000 ? 33 : nil,
            timestampBytesPerFrame: 8)
        return Self(graph: graph, target: target, mappings: mappings, resources: budget, timing: timing,
                    appleRate: rate, color: color, arguments: arguments, diagnostics: diagnostics)
    }
}
