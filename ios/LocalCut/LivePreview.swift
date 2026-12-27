import AVFoundation
import CoreGraphics
import CoreImage
import Foundation
import Observation

/// The native subset of an edit recipe shared by source preview and Apple export.
/// Unsupported FFmpeg filters remain available in the FFmpeg render path.
struct LivePreviewSettings: Equatable {
    var effects: [FilterStep] = []
    var outputWidth = 0
    let crop: CropMode
    let cropPosition: Double
    let rotation: String
    let flip: String
    let exportEngine: String
    let useCustomArguments: Bool
    let brightness: Double
    let contrast: Double
    let gamma: Double
    let saturation: Double
    let denoise: String
    let denoiseStrength: Double
    let sharpen: Double
    let colorPolicy: OutputColorPolicy
    let timingPolicy: TimingPolicy
    let hasOtherFFmpegEffects: Bool
    let hasUnappliedAppleEffects: Bool

    init(crop: CropMode, cropPosition: Double, exportEngine: String, options: FFmpegOptions) {
        self.crop = crop
        self.cropPosition = cropPosition
        colorPolicy = options.colorPolicy
        timingPolicy = options.timingPolicy
        rotation = options.rotation
        flip = options.flip
        self.exportEngine = exportEngine
        useCustomArguments = options.useCustom
        brightness = options.brightness
        contrast = options.contrast
        gamma = options.gamma
        saturation = options.saturation
        denoise = options.denoise
        denoiseStrength = options.strength
        sharpen = options.sharpen
        hasOtherFFmpegEffects = options.deinterlace != "Off"
            || options.deblock || options.deband || options.deflicker || options.stabilize
            || options.audioDenoise || options.volume != 0 || options.normalize
            || options.width != 0 || options.fps != 0
        hasUnappliedAppleEffects = options.deinterlace != "Off"
            || options.deblock || options.deband || options.deflicker || options.stabilize
            || options.audioDenoise || options.volume > 0 || options.normalize
            || options.audio != "Encode" || options.audioBitrate != 128 || options.channels != 0
            || options.stripMetadata || options.width != 0 || options.fps != 0
    }

    var usesFFmpegSettings: Bool { exportEngine == "FFmpeg" && !useCustomArguments }
    var appliesNativeImageAdjustments: Bool { exportEngine == "Apple" || usesFFmpegSettings }

    var hasNativeEffects: Bool {
        outputWidth > 0 || effects.contains(where: \.enabled) || rotation != "None" || flip != "None"
            || (crop != .original && appliesNativeImageAdjustments) || (appliesNativeImageAdjustments && (
            brightness != 0 || contrast != 1 || gamma != 1 || saturation != 1
                || denoise != "Off" || sharpen > 0
        ))
    }

    var hasUnpreviewedEffects: Bool {
        timingPolicy != .preserve || colorPolicy != .preserve || (usesFFmpegSettings && (hasOtherFFmpegEffects || denoise != "Off"))
            || (exportEngine == "Apple" && hasUnappliedAppleEffects)
    }
}

/// Builds per-frame Core Image compositions and applies them only to the source item.
@MainActor
@Observable
final class LivePreviewCoordinator {
    private(set) var isActive = false
    private(set) var isUpdating = false
    private(set) var label = "Source preview · no native adjustments"

    @ObservationIgnored private let library: MediaLibraryStore
    @ObservationIgnored private let project: EditingProject
    @ObservationIgnored private let playback: PlaybackController
    @ObservationIgnored private var updateTask: Task<Void, Never>?
    @ObservationIgnored private var updateToken = UUID()

    init(library: MediaLibraryStore, project: EditingProject, playback: PlaybackController) {
        self.library = library
        self.project = project
        self.playback = playback
    }

    var previewBypass = false
    var comparing = false
    var currentSettings: LivePreviewSettings {
        var settings = LivePreviewSettings(
            crop: project.crop,
            cropPosition: project.cropPosition,
            exportEngine: project.exportEngine,
            options: project.ffmpeg
        )
        settings.outputWidth = project.development?.outputWidth ?? 0
        settings.effects = project.bypass || previewBypass ? [] : project.effects
        return settings
    }

    func refresh() {
        updateTask?.cancel()
        let token = UUID()
        updateToken = token

        if comparing {
            playback.setSourceVideoComposition(nil)
            isActive = false
            isUpdating = false
            label = "Before · original"
            return
        }
        guard library.isLoaded, let asset = library.asset else {
            playback.setSourceVideoComposition(nil)
            isActive = false
            isUpdating = false
            label = "Source preview · no native adjustments"
            return
        }

        let settings = currentSettings
        do {
            try RuntimeFilters.validate(settings.effects)
        } catch {
            playback.setSourceVideoComposition(nil)
            isActive = false
            isUpdating = false
            label = error.localizedDescription
            return
        }

        if settings.exportEngine == "FFmpeg" && settings.useCustomArguments {
            playback.setSourceVideoComposition(nil)
            isActive = false
            isUpdating = false
            label = "Custom FFmpeg arguments · render a test to preview"
            return
        }

        guard settings.hasNativeEffects else {
            playback.setSourceVideoComposition(nil)
            isActive = false
            isUpdating = false
            label = settings.hasUnpreviewedEffects
                ? "Timing and audio require a test render"
                : "Source preview · no native adjustments"
            return
        }

        isUpdating = true
        label = "Updating live preview…"
        updateTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for:.milliseconds(110))
                let composition = try await Self.makeComposition(asset: asset, settings: settings)
                try Task.checkCancellation()
                guard let self, self.updateToken == token else { return }
                self.playback.setSourceVideoComposition(composition)
                self.isActive = true
                self.isUpdating = false
                self.label = self.previewBypass ? "Approximate preview · stack bypassed" : settings.hasUnpreviewedEffects
                    ? "Live Core Image preview · some effects require a test render"
                    : "Live Core Image preview"
            } catch is CancellationError {
                return
            } catch {
                guard let self, self.updateToken == token else { return }
                self.playback.setSourceVideoComposition(nil)
                self.isActive = false
                self.isUpdating = false
                self.label = "Live preview unavailable · render a test to inspect edits"
            }
        }
    }

    static func makeComposition(asset: AVAsset, settings: LivePreviewSettings, color: ColorExecution? = nil) async throws -> AVMutableVideoComposition {
        let measurementStart = ProcessInfo.processInfo.systemUptime
        defer { PerformanceSample.logDuration("preview composition", from: measurementStart) }
        let tracks: [AVAssetTrack]
        do { tracks = try await asset.loadTracks(withMediaType: .video) }
        catch { throw NativeExecutionFailure.failed(component: "AVAsset", operation: "loadTracks(withMediaType:video)", stage: "composition setup", error: error) }
        guard let track = tracks.first else { throw StudioError.message("No video track for live preview.") }
        let naturalSize: CGSize
        do { naturalSize = try await track.load(.naturalSize) }
        catch { throw NativeExecutionFailure.failed(component: "AVAssetTrack", operation: "load(naturalSize)", stage: "composition setup", error: error) }
        let preferredTransform: CGAffineTransform
        do { preferredTransform = try await track.load(.preferredTransform) }
        catch { throw NativeExecutionFailure.failed(component: "AVAssetTrack", operation: "load(preferredTransform)", stage: "composition setup", error: error) }
        let geometry = FrameGeometry(
            natural: naturalSize,
            preferred: preferredTransform,
            crop: settings.crop,
            verticalPosition: settings.cropPosition
        )
        let context: CIContext
        if color != nil || !settings.effects.isEmpty {
            context = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!,
                .outputColorSpace: CGColorSpace(name: CGColorSpace.itur_709)!, .workingFormat: CIFormat.RGBAh.rawValue])
        } else { context = CIContext() }

        let preparation = ApplePreparation<AVMutableVideoComposition>()
        let composition = try await preparation.value { complete in
            AVMutableVideoComposition.videoComposition(
                with: asset,
                applyingCIFiltersWithHandler: { request in
                    var image = Self.cropAndNormalize(request.sourceImage, mode: settings.crop, position: settings.cropPosition)
                    image = Self.orient(image, rotation: settings.rotation, flip: settings.flip)
                    if settings.appliesNativeImageAdjustments {
                        do { image = try Self.applyCoreImageAdjustments(image, settings: settings) }
                        catch { request.finish(with: error); return }
                    }
                    request.finish(with: image, context: context)
                },
                completionHandler: { composition, error in
                    if let error { complete(.failure(error)) }
                    else if let composition { complete(.success(composition)) }
                    else { complete(.failure(StudioError.message("AVFoundation could not prepare a live preview."))) }
                }
            )
        }
        composition.renderSize = Self.outputSize(geometry.size, rotation: settings.rotation)
        if settings.outputWidth > 0 {
            let size = composition.renderSize
            let width = CGFloat(settings.outputWidth)
            composition.renderSize = CGSize(width:width,height:(size.height*width/size.width/2).rounded()*2)
        }
        if let color, color.policy != .preserve {
            composition.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
            composition.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
            composition.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        }
        return composition
    }

    nonisolated static func cropAndNormalize(_ image: CIImage, mode: CropMode, position: Double) -> CIImage {
        let extent = image.extent
        guard let aspect = mode.aspect, extent.width > 0, extent.height > 0 else {
            return image.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
        }

        var cropWidth = extent.width
        var cropHeight = extent.height
        if extent.width / extent.height > aspect {
            cropWidth = extent.height * aspect
        } else {
            cropHeight = extent.width / aspect
        }
        cropWidth = max(2, floor(cropWidth / 2) * 2)
        cropHeight = max(2, floor(cropHeight / 2) * 2)
        let x = extent.minX + (extent.width - cropWidth) / 2
        // Core Image's origin is at the lower left; editor position zero means top.
        let vertical = min(1, max(0, position.isFinite ? position : 0.5))
        let y = extent.minY + (extent.height - cropHeight) * (1 - vertical)
        let cropRect = CGRect(x: x, y: y, width: cropWidth, height: cropHeight)
        return image.cropped(to: cropRect)
            .transformed(by: CGAffineTransform(translationX: -cropRect.minX, y: -cropRect.minY))
    }

    static func outputSize(_ size: CGSize, rotation: String) -> CGSize {
        rotation == "90°" || rotation == "270°"
            ? CGSize(width: size.height, height: size.width)
            : size
    }

    nonisolated static func orient(_ image: CIImage, rotation: String, flip: String) -> CIImage {
        let extent = image.extent
        guard extent.width > 0, extent.height > 0 else { return image }
        var output = image.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
        let width = extent.width
        let height = extent.height
        switch rotation {
        case "90°": output = output.transformed(by: CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: width))
        case "180°": output = output.transformed(by: CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: width, ty: height))
        case "270°": output = output.transformed(by: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: height, ty: 0))
        default: break
        }
        let rotatedExtent = output.extent.standardized
        if flip == "Horizontal" || flip == "Both" {
            output = output.transformed(by: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: rotatedExtent.minX + rotatedExtent.maxX, ty: 0))
        }
        if flip == "Vertical" || flip == "Both" {
            let flippedExtent = output.extent.standardized
            output = output.transformed(by: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: flippedExtent.minY + flippedExtent.maxY))
        }
        let finalExtent = output.extent.standardized
        return output.transformed(by: CGAffineTransform(translationX: -finalExtent.minX, y: -finalExtent.minY))
    }

    nonisolated static func applyCoreImageAdjustments(_ image: CIImage, settings: LivePreviewSettings) throws -> CIImage {
        func required(_ name: String) throws -> CIFilter {
            guard let filter = CIFilter(name: name) else {
                throw NativeExecutionFailure.rejected(component: "Core Image", operation: "CIFilter(name:)",
                    stage: "filter execution", result: "returned nil for discovered filter \(name)", requested: ["filter": name])
            }
            return filter
        }
        func result(_ filter: CIFilter) throws -> CIImage {
            guard let image = filter.outputImage else {
                throw NativeExecutionFailure.rejected(component: "Core Image", operation: "outputImage",
                    stage: "filter execution", result: "returned nil for \(filter.name)", requested: ["filter": filter.name])
            }
            return image
        }
        var output = image

        if settings.denoise != "Off" {
            let filter = try required("CINoiseReduction")
            filter.setValue(output, forKey: kCIInputImageKey)
            let strength = settings.denoiseStrength
            let base = settings.denoise == "NLMeans" || settings.denoise == "Combined" ? 0.025 : 0.012
            filter.setValue(min(0.09, base * strength), forKey: "inputNoiseLevel")
            filter.setValue(0.2, forKey: "inputSharpness")
            output = try result(filter)
        }

        if settings.brightness != 0 || settings.contrast != 1 || settings.saturation != 1 {
            let filter = try required("CIColorControls")
            filter.setValue(output, forKey: kCIInputImageKey)
            filter.setValue(settings.brightness, forKey: kCIInputBrightnessKey)
            filter.setValue(settings.contrast, forKey: kCIInputContrastKey)
            filter.setValue(settings.saturation, forKey: kCIInputSaturationKey)
            output = try result(filter)
        }

        if settings.gamma != 1 {
            let filter = try required("CIGammaAdjust")
            filter.setValue(output, forKey: kCIInputImageKey)
            filter.setValue(settings.gamma, forKey: "inputPower")
            output = try result(filter)
        }

        if settings.sharpen != 0 {
            let filter = try required("CISharpenLuminance")
            filter.setValue(output, forKey: kCIInputImageKey)
            filter.setValue(settings.sharpen, forKey: "inputSharpness")
            output = try result(filter)
        }

        output = try RuntimeFilters.apply(settings.effects,to:output)
        if settings.outputWidth > 0 {
            let width = CGFloat(settings.outputWidth)
            let scale = width/output.extent.width
            let height = (output.extent.height*scale/2).rounded()*2
            let vertical = height/output.extent.height
            guard height.isFinite, height >= 2 else { throw StudioError.message("Application adapter precondition: scaled composition height must be finite and positive.") }
            let lanczos = try required("CILanczosScaleTransform")
            lanczos.setValue(output.clampedToExtent(),forKey:kCIInputImageKey)
            lanczos.setValue(vertical,forKey:kCIInputScaleKey)
            lanczos.setValue(scale/vertical,forKey:kCIInputAspectRatioKey)
            output = try result(lanczos).cropped(to:CGRect(x:0,y:0,width:width,height:height))
        }
        return output
    }
}

extension OperationGraph {
    /// Project only graph-approved image controls. Native preview approximates FFmpeg
    /// denoising and never executes the expert command or encoder-only operations.
    func previewSettings(_ recipe: RenderJob.Recipe) -> LivePreviewSettings {
        var options = recipe.options
        options.rotation = "None"
        options.flip = "None"
        options.denoise = "Off"
        options.sharpen = 0
        options.brightness = 0
        options.contrast = 1
        options.gamma = 1
        options.saturation = 1
        var crop = CropMode.original
        var position = 0.5
        for node in nodes {
            switch node.step {
            case .crop(let mode, let value): crop = mode; position = value
            case .rotate(let value): options.rotation = value.rawValue
            case .mirror(let value): options.flip = value.rawValue
            case .denoise(let mode, let strength, _): options.denoise = mode.rawValue; options.strength = strength
            case .adjust(let b, let c, let g, let s):
                options.brightness = b; options.contrast = c; options.gamma = g; options.saturation = s
            case .sharpen(let value): options.sharpen = value
            default: break
            }
        }
        var settings = LivePreviewSettings(crop: crop, cropPosition: position, exportEngine: recipe.engine, options: options)
        settings.outputWidth = recipe.writerTrial != nil ? options.width : 0
        settings.effects = recipe.effects ?? []
        return settings
    }
}

/// Only for read-only preparation. No file writer or native execution lease is
/// abandoned if the system delays a callback beyond cancellation.
@MainActor
final class ApplePreparation<Value> {
    private var pending: CheckedContinuation<Value, Error>?

    func value(_ start: (@escaping (Result<Value, Error>) -> Void) -> Void) async throws -> Value {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                pending = continuation
                start { [weak self] result in
                    Task { @MainActor in self?.resolve(result) }
                }
            }
        } onCancel: {
            Task { @MainActor in self.resolve(.failure(CancellationError())) }
        }
    }

    private func resolve(_ result: Result<Value, Error>) {
        let continuation = pending
        pending = nil
        continuation?.resume(with: result)
    }
}
