import Foundation
import Observation

/// Trim and crop stay shared. A parked profile is never part of a RenderJob.
struct EngineProfile: Codable, Sendable, Equatable {
    var engine: String
    var codec: String
    var options: FFmpegOptions

    mutating func setRate(_ rate: MediaRatio?) {
        if let rate, rate.denominator == 1 {
            options.fps = Int(rate.numerator)
            options.fractionalRate = nil
        } else {
            options.fps = 0
            options.fractionalRate = rate
        }
    }
}

/// Mutable edit intent for the selected source. Each source owns a small local recipe
/// so changing clips or relaunching the app does not discard editor settings.
@MainActor
@Observable
final class EditingProject {
    // Experimental overrides belong only to this editor session. Never serialize
    // them into an existing per-media preset or another engine's parked profile.
    private(set) var origins = [String:SettingOrigin]()
    var bypass = false { didSet { saveRecipe() } }
    private(set) var undoStack = [ProcessingRecipe]()
    private(set) var redoStack = [ProcessingRecipe]()
    @ObservationIgnored private var previous: ProcessingRecipe?
    @ObservationIgnored private var restoring = false
    var effects: [FilterStep] = [] { didSet { saveRecipe() } }
    var development: DevelopmentSettings? { didSet { saveRecipe() } }
    private(set) var duration: Double = 0
    var start = 0.0 { didSet { saveRecipe() } }
    var end = 0.0 { didSet { saveRecipe() } }
    var crop: CropMode = .original { didSet { saveRecipe() } }
    var cropPosition = 0.5 { didSet { saveRecipe() } }
    var codec = "HEVC" { didSet { saveRecipe() } }
    var exportEngine = "FFmpeg" { didSet { saveRecipe() } }
    var ffmpeg = FFmpegOptions() { didSet { saveRecipe() } }

    private(set) var inactiveProfile: EngineProfile?
    private(set) var hasSavedRecipe = false
    var profile: EngineProfile { EngineProfile(engine: exportEngine, codec: codec, options: ffmpeg) }

    /// Install a planner-approved profile in one persistence transaction.
    func activate(_ next: EngineProfile, reset: Bool = false) {
        let mediaID = activeMediaID
        activeMediaID = nil
        if next.engine != exportEngine || reset { development = nil }
        if next.engine != exportEngine { inactiveProfile = profile }
        if reset {
            effects = []
            bypass = false
            start = 0
            end = duration
            crop = .original
            cropPosition = 0.5
        }
        exportEngine = next.engine
        codec = next.codec
        ffmpeg = next.options
        activeMediaID = mediaID
        saveRecipe()
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var activeMediaID: UUID?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Only an editor-bound selection may acquire automatic initial defaults.
    /// A detached project already embodies its caller's processing request.
    var ownsMediaRecipe:Bool { activeMediaID != nil }

    func load(for mediaID: UUID, duration sourceDuration: Double) {
        activeMediaID = nil
        duration = sourceDuration.isFinite ? max(0, sourceDuration) : 0
        resetSettings()

        if let data = defaults.data(forKey: recipeKey(for: mediaID)),
           let recipe = try? ProcessingRecipe.read(data) {
            restore(recipe)
            hasSavedRecipe = true
            inactiveProfile = recipe.inactiveProfile
        }
        activeMediaID = mediaID
        previous = document()
    }

    /// Resets editor settings without associating them with a media item. Used by tests
    /// and when the selected asset failed to load.
    func reset(for sourceDuration: Double) {
        activeMediaID = nil
        duration = sourceDuration.isFinite ? max(0, sourceDuration) : 0
        resetSettings()
    }

    /// Restores this video's defaults and replaces its saved recipe with those defaults.
    func resetCurrentRecipe() {
        let mediaID = activeMediaID
        activeMediaID = nil
        resetSettings()
        activeMediaID = mediaID
        saveRecipe()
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

    /// Applies only the settings supported by Edit Recipe Assistant.
    /// Existing unrelated recipe values, including saved custom arguments, are retained.
    func applyAssistantProposal(_ proposal: EditRecipeProposal) {
        exportEngine = "FFmpeg"
        ffmpeg = Self.applying(proposal, to: ffmpeg)
    }

    static func applying(_ proposal: EditRecipeProposal, to original: FFmpegOptions) -> FFmpegOptions {
        var options = original
        options.useCustom = false
        options.deinterlace = proposal.deinterlace.rawValue
        options.denoise = proposal.denoise.rawValue
        options.deblock = proposal.deblock
        options.deband = proposal.deband
        options.deflicker = proposal.deflicker
        options.stabilize = proposal.stabilize
        options.audioDenoise = proposal.audioDenoise
        options.width = proposal.width.rawValue
        options.scaleFilter = proposal.scaleFilter.rawValue
        options.sharpen = proposal.sharpen.isFinite ? min(1, max(0, proposal.sharpen)) : 0
        return options
    }

    private func resetSettings() {
        previous = nil
        undoStack = []
        redoStack = []
        origins = ["engine":.appDefault,"timing":.source,"color":.source,"codec":.source]
        bypass = false
        development = nil
        effects = []
        inactiveProfile = nil
        hasSavedRecipe = false
        start = 0
        end = duration
        crop = .original
        cropPosition = 0.5
        codec = "HEVC"
        exportEngine = "FFmpeg"
        ffmpeg = FFmpegOptions()
    }

    private func restore(_ recipe: ProcessingRecipe) {
        origins = recipe.origins ?? [:]
        bypass = recipe.bypass ?? false
        effects = recipe.effects ?? []
        let minimumRange = min(0.1, duration)
        let restoredStart = min(max(0, recipe.start), max(0, duration - minimumRange))
        let restoredEnd = min(duration, max(restoredStart + minimumRange, recipe.end))
        start = restoredStart
        end = restoredEnd
        crop = recipe.crop
        cropPosition = min(1, max(0, recipe.cropPosition.isFinite ? recipe.cropPosition : 0.5))
        codec = ["HEVC", "H.264"].contains(recipe.codec) ? recipe.codec : "HEVC"
        exportEngine = ["FFmpeg", "Apple"].contains(recipe.exportEngine) ? recipe.exportEngine : "FFmpeg"
        ffmpeg = recipe.ffmpeg
    }

    func document() -> ProcessingRecipe {
        ProcessingRecipe(start:start,end:end,crop:crop,cropPosition:cropPosition,codec:codec,
            exportEngine:exportEngine,ffmpeg:ffmpeg,inactiveProfile:inactiveProfile,effects:effects,writer:development,
            bypass:bypass,origins:origins,wholeSource:start == 0 && end == duration)
    }

    func finishDefaults() {
        origins = ["engine":.appDefault,"timing":.source,"color":.source,"codec":.source,"writer":.resolved]
        undoStack = []
        redoStack = []
        previous = document()
        saveRecipe()
    }

    func undo() {
        guard let value = undoStack.popLast() else { return }
        redoStack.append(document())
        restoring = true
        install(value)
        restoring = false
    }

    func redo() {
        guard let value = redoStack.popLast() else { return }
        undoStack.append(document())
        restoring = true
        install(value)
        restoring = false
    }

    func install(_ recipe: ProcessingRecipe, origin:SettingOrigin? = nil) {
        let media = activeMediaID
        activeMediaID = nil
        restore(recipe)
        inactiveProfile = recipe.inactiveProfile
        development = recipe.writer
        activeMediaID = media
        saveRecipe(origin:origin)
    }

    private func saveRecipe(origin:SettingOrigin? = nil) {
        guard let activeMediaID else { return }
        if !restoring, let old = previous, old != document() {
            undoStack.append(old)
            if undoStack.count > 40 { undoStack.removeFirst() }
            redoStack.removeAll()
            let value = origin ?? .explicit
            if old.exportEngine != exportEngine { origins["engine"] = value }
            if old.codec != codec { origins["codec"] = value }
            if old.start != start || old.end != end { origins["trim"] = value }
            if old.crop != crop || old.cropPosition != cropPosition { origins["geometry"] = value }
            if old.effects != effects || old.bypass != bypass { origins["effects"] = value }
            if old.writer != development { origins["writer"] = value }
            if old.ffmpeg != ffmpeg { origins["options"] = value }
            if old.ffmpeg.colorPolicy != ffmpeg.colorPolicy { origins["color"] = value }
            if old.writer?.rate != development?.rate || old.ffmpeg.timingPolicy != ffmpeg.timingPolicy { origins["timing"] = value }
        }
        previous = document()
        var recipe = document()
        recipe.writer = nil // session overrides travel in explicit JSON only
        guard let data = try? JSONEncoder().encode(recipe) else { return }
        defaults.set(data, forKey: recipeKey(for: activeMediaID))
        hasSavedRecipe = true
    }

    private func recipeKey(for mediaID: UUID) -> String {
        "LocalCut.editRecipe.v1.\(mediaID.uuidString)"
    }
}
