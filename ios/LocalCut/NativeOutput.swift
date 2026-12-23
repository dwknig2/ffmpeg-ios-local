import SwiftUI

/// Resolve the smallest native change set on a copy. No FFmpeg fallback.
@MainActor
enum NativeOutput {
    struct Proposal: Identifiable {
        let id = UUID()
        let selection: MediaSelection
        let recipe: ProcessingRecipe
        let changes: [String]
    }

    static func sourceMode(_ source: SourceDescriptor) -> DevelopmentSettings.Mode {
        if ColorTrial.pq.matches(source) { return .pq }
        if ColorTrial.hlg.matches(source) { return .hlg }
        if ColorTrial.main10.matches(source) { return .main10 }
        if ColorTrial.full.matches(source) { return .copy }
        return .quality
    }

    static func resolve(_ choices:EditorChoices, method:MotionMethod? = nil,
                        rate:MediaRatio? = nil, mode:DevelopmentSettings.Mode? = nil,
                        preset:Bool = false, preserve:Bool = false, width:Int? = nil) throws -> Proposal {
        guard let evidence = choices.evidence else { throw StudioError.message("Source evidence pending.") }
        let project = choices.project
        let source = evidence.source
        var value = project.document()
        var changes = [String]()
        if project.exportEngine != "Apple" {
            changes.append("Park the legacy profile and use Apple settings.")
            value.inactiveProfile = project.profile
            let next = project.inactiveProfile?.engine == "Apple" ? project.inactiveProfile! : choices.defaults(for:"Apple")
            value.exportEngine = "Apple"
            value.codec = next.codec
            value.ffmpeg = next.options
        }
        let oldRate = value.writer == nil ? project.profile.rate : value.writer?.rate
        if preset {
            if value.writer != nil { changes.append("Replace video-only settings with the Apple preset and restore source audio if present.") }
            value.writer = nil
            var profile = EngineProfile(engine:"Apple",codec:value.codec,options:value.ffmpeg)
            profile.setRate(rate)
            value.ffmpeg = profile.options
        } else {
            var writer = value.writer ?? DevelopmentSettings(mode:sourceMode(source),rate:oldRate)
            if source.audio != nil && value.writer == nil { changes.append("Remove audio from the output.") }
            if let mode { writer.mode = mode }
            if let width {
                if writer.control.experiment != nil { writer.mode = .quality }
                writer.outputWidth = width == 0 ? nil : width
            }
            if let method {
                if writer.control.experiment != nil { writer.mode = .quality }
                writer.motion.method = method
                writer.rate = rate ?? oldRate ?? MediaRatio(30,1)
            } else if let rate { writer.rate = rate }
            if preserve || writer.control.experiment != nil {
                writer.rate = nil
                writer.motion = MotionSettings()
            }
            if let old = value.writer, old.mode != writer.mode { changes.append("Replace \(old.mode.rawValue) with \(writer.mode.rawValue).") }
            if let old = value.writer, old.motion.method != .duplicate && old.motion.method != writer.motion.method {
                changes.append("Replace \(old.motion.method.rawValue) with \(writer.motion.method.rawValue).")
            }
            let codec = writer.control.experiment?.codec ?? "H.264"
            if codec != value.codec { changes.append("Use \(codec) with \(writer.mode.rawValue).") }
            if writer.outputWidth != value.writer?.outputWidth, let prior = value.writer?.outputWidth {
                changes.append("Replace the explicit \(prior) px resize.")
            }
            if writer.mode == .tone { changes.append("Tone-map PQ to limited 8-bit SDR.") }
            if writer.mode == .limited { changes.append("Convert full to limited range.") }
            if value.ffmpeg.volume != 0 || value.ffmpeg.normalize || value.ffmpeg.audioDenoise {
                changes.append("Audio processing will be inactive during video-only output.")
            }
            value.writer = writer
        }
        let grid = preset ? rate : value.writer?.rate
        if oldRate != grid {
            changes.append(grid.map { "Resample to \($0.description) fps. Duration stays fixed." } ?? "Restore original timestamps.")
        }
        let draft = EditingProject()
        draft.reset(for:project.duration)
        draft.install(value)
        _ = try evidence.plan(RenderJob.Recipe(project:draft))
        return Proposal(selection:source.selection,recipe:value,changes:changes)
    }

    static func configure(_ choices:EditorChoices, reset:Bool) {
        let p = choices.project
        let fresh = !reset && !p.hasSavedRecipe
        defer { if fresh { p.finishDefaults() } }
        if reset { p.activate(choices.defaults(for:"Apple"),reset:true) }
        else if !p.hasSavedRecipe { let defaults = choices.defaults(for:"Apple"); p.exportEngine = "Apple"; p.activate(defaults) }
        guard p.exportEngine == "Apple", !choices.canRender, !choices.hasAudio,
              let candidate = try? resolve(choices), candidate.changes.isEmpty else { return }
        p.install(candidate.recipe,origin:.resolved)
    }
}

struct OutputActions: View {
    let capabilities: EditorCapabilities
    @State private var pending: NativeOutput.Proposal?
    @State private var issue = ""
    private var choices: EditorChoices { capabilities.choices }

    var body: some View {
        Menu {
            Button("Preserve timestamps · video only") { choose { try NativeOutput.resolve(choices,mode:NativeOutput.sourceMode(try source()),preserve:true) } }
            Menu("Motion · video only") {
                ForEach(MotionMethod.allCases,id:\.rawValue) { method in
                    Button(method.rawValue) { choose { try NativeOutput.resolve(choices,method:method) } }
                }
            }
            Menu("Resize · video only") {
                ForEach([0,320,480,640,720,960,1280,1920,2560,3840],id:\.self) { w in
                    Button(w == 0 ? "Original" : "Lanczos · \(w) px") {
                        choose { try NativeOutput.resolve(choices,width:w) }
                    }
                }
            }
            Menu("Quality, color & audio removal") {
                ForEach(DevelopmentSettings.Mode.allCases,id:\.rawValue) { mode in
                    Button(mode.rawValue) { choose { try NativeOutput.resolve(choices,mode:mode) } }
                }
            }
            Menu("Apple preset · retain audio") {
                Button("Keep source timing") { choose { try NativeOutput.resolve(choices,preset:true) } }
                ForEach(EngineProfile.rates,id:\.description) { rate in
                    Button("CFR " + rate.description) { choose { try NativeOutput.resolve(choices,rate:rate,preset:true) } }
                }
            }
        } label: { Label("Motion, quality & audio",systemImage:"slider.horizontal.3") }
        .confirmationDialog("Apply these changes?",isPresented:Binding(get:{pending != nil},set:{ if !$0 { pending = nil } }),
                            titleVisibility:.visible,presenting:pending) { item in
            Button("Apply changes") {
                if item.selection == capabilities.evidence?.source.selection { choices.project.install(item.recipe,origin:.resolved) }
            }
            Button("Cancel",role:.cancel) {}
        } message: { item in Text(item.changes.joined(separator:"\n")) }
        .alert("Cannot apply this combination",isPresented:Binding(get:{ !issue.isEmpty },set:{ if !$0 { issue = "" } })) {
            Button("OK") {}
        } message: { Text(issue) }
    }

    private func source() throws -> SourceDescriptor {
        guard let source = choices.evidence?.source else { throw StudioError.message("Await inspection.") }
        return source
    }

    private func choose(_ make:() throws -> NativeOutput.Proposal) {
        do {
            let item = try make()
            if item.changes.isEmpty { choices.project.install(item.recipe,origin:.resolved) }
            else { pending = item }
        } catch { issue = error.localizedDescription }
    }
}
