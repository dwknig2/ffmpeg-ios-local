import Foundation

enum ProcessingAPI {
    static let help = """
    session export · session history · session diagnostics
    pipeline explain|conflicts|dependencies|requested|resolved|diff
    validation level [sample|final quick|standard|exhaustive] · validation report
    cache status|clear · display status|refresh · performance report
    help <command> · capabilities export · frameworks · hardware
    hardware try h264 AverageBitRate 4000000 · diagnostics
    media info|inspect|analyze|timing|color · ci categories|parameters <name>
    get 1 inputEV · set $last inputEV 1.2 · reset 1
    stack bypass · undo · redo · preset delete <name>
    recipe show|validate · pipeline inspect|resolve|validate
    preview frame|range|roi · render sample · job list|report
    begin and commit on separate lines group stack edits atomically.
    Substitute $last or an operation UUID for a stack number.
    help · capabilities · media inspect · pipeline validate
    ci list · ci search <text> · ci info <name>
    ci add CIExposureAdjust inputEV=0.5
    ci set 1 inputEV=-1
    stack show · stack move 1 2 · stack clear
    stack enable|disable|remove|duplicate|reset 1
    preset save|load <name> · preset list
    recipe import · recipe export
    preview · compare · export · cancel · job status
    One command per line. Stack starts at 1. Separate vector or RGBA components with commas.
    """
    enum Result {
        case sessionExport, message(String), review(ProcessingRecipe), open, save(Data), preview(Bool), export, cancel, analyze, hardware([String]), sample, frame, loop
    }

    static func json<T:Encodable>(_ value:T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted,.sortedKeys]
        return String(decoding:try encoder.encode(value),as:UTF8.self)
    }

    static func edit(_ command:String, steps:[FilterStep]) throws -> [FilterStep] {
        var words = command.split(whereSeparator:{$0.isWhitespace}).map(String.init)
        if words.first == "set", words.count == 4 { words = ["ci","set",words[1],words[2]+"="+words[3]] }
        if words.first == "reset", words.count == 2 { words.insert("stack",at:0) }
        if words.prefix(2).joined(separator:" ") == "stack add" { words[0] = "ci" }
        guard words.count >= 2 else { throw StudioError.message(help) }
        var stack = steps
        let verb = words.prefix(2).joined(separator:" ").lowercased()
        func index(_ offset:Int) throws -> Int {
            if words.indices.contains(offset) {
                if words[offset] == "$last", !stack.isEmpty { return stack.count-1 }
                if let id = UUID(uuidString:words[offset]),let i = stack.firstIndex(where:{ $0.id == id }) { return i }
            }
            guard words.indices.contains(offset), let n = Int(words[offset]), n > 0, n <= stack.count else {
                throw StudioError.message("Expected an existing 1-based stack number.")
            }
            return n-1
        }
        if verb == "ci add" || verb == "ci set" {
            guard words.count >= 3 else { throw StudioError.message("Specify a filter name or step number.") }
            let i:Int
            if verb == "ci add" {
                guard let spec = RuntimeFilters.index[words[2].lowercased()] else { throw StudioError.message("Unknown filter. Try ci search.") }
                i = stack.count
                stack.append(FilterStep(name:spec.id))
            } else { i = try index(2) }
            for pair in words.dropFirst(3) {
                let parts = pair.split(separator:"=",omittingEmptySubsequences:false)
                guard parts.count == 2 else { throw StudioError.message("Expected key=value.") }
                stack[i].values[String(parts[0])] = try parts[1].split(separator:",",omittingEmptySubsequences:false).map {
                    if $0 == "true" { return 1 }
                    if $0 == "false" { return 0 }
                    guard let number = Double($0), number.isFinite else { throw StudioError.message("Expected finite components.") }
                    return number
                }
            }
        } else if verb == "stack clear" && words.count == 2 { stack = [] }
        else {
            guard words.count == (verb == "stack move" ? 4 : 3) else { throw StudioError.message(help) }
            let i = try index(2)
            switch verb {
            case "stack remove": stack.remove(at:i)
            case "stack enable": stack[i].enabled = true
            case "stack disable": stack[i].enabled = false
            case "stack reset": stack[i].values = [:]
            case "stack move":
                let target = try index(3)
                let element = stack.remove(at:i)
                stack.insert(element,at:target)
            case "stack duplicate":
                var copy = stack[i]
                copy.id = UUID()
                stack.insert(copy,at:i+1)
            default: throw StudioError.message(help)
            }
        }
        try RuntimeFilters.validate(stack)
        return stack
    }

    @MainActor
    static func plan(_ value:ProcessingRecipe, studio:StudioCompositionRoot) throws -> ExecutionPlan {
        let length = studio.editProject.duration
        guard let evidence = studio.capabilities.evidence,
              evidence.source.selection == studio.libraryStore.currentSelection else { throw StudioError.message("Await current source inspection.") }
        guard FrameGeometry.validRange(start:value.start,end:value.end,duration:length),
              (0...1).contains(value.cropPosition), ["Apple","FFmpeg"].contains(value.exportEngine),
              ["HEVC","H.264"].contains(value.codec), value.writer == nil || value.exportEngine == "Apple" else {
            throw StudioError.message("Check trim against this recording, crop position, codec and engine.")
        }
        if let writer = value.writer {
            guard (25...500).contains(writer.motion.gapMS),
                  writer.rate.map({ $0.writerGrid }) ?? true,
                  writer.rate != nil || writer.motion.method == .duplicate else {
                throw StudioError.message("Select a supported output grid for interpolation and a 25–500 ms gap.")
            }
        }
        let scratch = EditingProject()
        scratch.reset(for:length)
        scratch.install(value)
        guard scratch.start == value.start, scratch.end == value.end else { throw StudioError.message("Trim would change on import.") }
        return try evidence.plan(RenderJob.Recipe(project:scratch))
    }

    static let presetKey = "LocalCut.processing.presets.2"
    static var presets: [String:Data] { UserDefaults.standard.dictionary(forKey:presetKey) as? [String:Data] ?? [:] }

    @MainActor
    static func run(_ line:String, studio:StudioCompositionRoot) throws -> Result {
        let command = line.trimmingCharacters(in:.whitespacesAndNewlines)
        let lower = command.lowercased()
        let project = studio.editProject
        let renderer = studio.renderCoordinator
        func rest(_ count:Int) -> String { String(command.dropFirst(count)).trimmingCharacters(in:.whitespaces) }
        if lower.hasPrefix("validation level ") {
            let words = lower.split(separator:" ")
            guard words.count == 4,let depth = ValidationDepth(rawValue:String(words[3])) else {
                throw StudioError.message("validation level sample|final quick|standard|exhaustive")
            }
            if words[2] == "sample" { renderer.sampleValidation = depth }
            else if words[2] == "final" { renderer.finalValidation = depth }
            else { throw StudioError.message("Select sample or final.") }
            return try run("validation level",studio:studio)
        }
        switch lower {
        case "session export": return .sessionExport
        case "session history": return .message(try json(studio.session.events))
        case "session diagnostics": return try run("diagnostics",studio:studio)
        case "pipeline requested": return .message(try json(project.document()))
        case "pipeline resolved","pipeline diff":
            let resolved = RenderJob.Recipe(project:project)
            if lower == "pipeline resolved" { return .message(try json(resolved)) }
            let request = project.document()
            let changes = ["codec":[request.codec,resolved.codec],"audio":[request.ffmpeg.audio,resolved.options.audio],
                "timing":[String(describing:request.ffmpeg.timingPolicy),String(describing:resolved.timingPolicy)],
                "color":[String(describing:request.ffmpeg.colorPolicy),String(describing:resolved.options.colorPolicy)],
                "width":[String(describing:request.ffmpeg.width),String(describing:resolved.options.width)]]
            return .message(try json(changes.filter { $0.value.first != $0.value.last }))
        case "pipeline conflicts":
            do { _ = try plan(project.document(),studio:studio); return .message("[]") }
            catch { return .message(try json([error.localizedDescription])) }
        case "cache clear": FrameStudy.Cache.shared.clear(); return try run("cache status",studio:studio)
        case "cache status": return .message(try json(studio.session.cache))
        case "performance report": return .message(try json(renderer.lastPerformance))
        case "validation level": return .message(try json(["sample":renderer.sampleValidation,"final":renderer.finalValidation]))
        case "validation report": return .message(try json(["latest":renderer.completedArtifact?.report,"audit":renderer.recheck]))
        case "display status","display refresh":
            if lower == "display refresh" { studio.refreshDisplays() }
            return .message(try json(studio.displayReport))
        case "help": return .message(help)
        case "undo": project.undo(); return .message("Undo · " + String(project.effects.count))
        case "redo": project.redo(); return .message("Redo · " + String(project.effects.count))
        case "stack bypass": project.bypass.toggle(); return .message("Bypass: " + String(project.bypass))
        case "capabilities export":
            guard case .message(let data) = try run("capabilities",studio:studio) else { throw StudioError.message("No capabilities") }
            return .save(Data(data.utf8))
        case "hardware": return .hardware([])
        case "frameworks": return .message("AVFoundation · Core Media · Core Video · Core Image · Vision · Metal · MPS · VideoToolbox · Foundation Models")
        case "diagnostics": return .message(try json(["processors":MotionMethod.capabilities,"memoryBytes":String(PerformanceSample.residentBytes()),"thermal":String(ProcessInfo.processInfo.thermalState.rawValue),"legacy":HEVCQualification.audit,"render":renderer.status]))
        case "media analyze": return .analyze
        case "media timing": return .message(try json(studio.libraryStore.sourceDescriptor?.video?.decoded))
        case "media color": return .message(try json(studio.libraryStore.sourceDescriptor?.video?.color))
        case "ci categories": return .message(try json(Set(RuntimeFilters.all.flatMap(\.categories)).sorted()))
        case "recipe show": return .message(try json(project.document()))
        case "job list": return .message(try json(JobRecord.history))
        case "job report": return .message(try json(JobRecord.history.first))
        case "preview frame","preview roi": return .frame
        case "preview range": return .loop
        case "render sample": return .sample
        case "capabilities":
            struct Inventory: Encodable {
                let version = 2
                let filters = RuntimeFilters.all
                let processors = MotionMethod.capabilities
                let methods = MotionMethod.allCases
                let rates = EngineProfile.rates
                let commands = ProcessingAPI.help
                let methodsAPI = WorkflowRequest.Method.allCases
                let source: SourceDescriptor?
            }
            return .message(try json(Inventory(source:studio.libraryStore.sourceDescriptor)))
        case "ci list": return .message(RuntimeFilters.all.map(\.id).joined(separator:"\n"))
        case "stack show","stack list": return .message(try json(project.effects))
        case "recipe export": return .save(try project.document().data())
        case "media inspect","media info": return .message(try json(studio.libraryStore.sourceDescriptor))
        case "job status":
            return .message(try json(["id":renderer.activeJob?.id.uuidString ?? renderer.completedJob?.id.uuidString ?? "",
                "status":renderer.status,"progress":String(renderer.progress),"stage":renderer.stage.rawValue]))
        case "pipeline explain","pipeline dependencies","pipeline validate","pipeline inspect","pipeline resolve","recipe validate":
            do { return .message(try json(plan(project.document(),studio:studio))) }
            catch { return .message(try json(["conflict":error.localizedDescription])) }
        case "cancel": return .cancel
        case "preset list": return .message(presets.keys.sorted().joined(separator:"\n"))
        default: break
        }
        if lower.hasPrefix("cancel ") {
            guard let id = UUID(uuidString:rest(7)), id == renderer.activeJob?.id else {
                throw StudioError.message("The requested job is no longer active.")
            }
            return .cancel
        }
        if lower.hasPrefix("hardware try ") { return .hardware(rest(13).split(separator:" ").map(String.init)) }
        if lower.hasPrefix("help ") { return .message(help.split(separator:"\n").filter { $0.localizedCaseInsensitiveContains(rest(5)) }.joined(separator:"\n")) }
        if lower.hasPrefix("ci parameters ") { return try run("ci info " + rest(14),studio:studio) }
        if lower.hasPrefix("get ") {
            let words = rest(4).split(separator:" ").map(String.init)
            guard words.count == 2, let step = project.effects.enumerated().first(where:{ i,item in
                words[0] == String(i+1) || UUID(uuidString:words[0]) == item.id || (words[0] == "$last" && i == project.effects.count-1)
            })?.element, let values = step.values[words[1]] ?? RuntimeFilters.index[step.name.lowercased()]?.inputs.first(where:{ $0.id == words[1] })?.initial else { throw StudioError.message("Unknown step or key") }
            return .message(try json(values))
        }
        if lower.hasPrefix("preset delete ") {
            var entries = presets
            entries.removeValue(forKey:rest(14))
            UserDefaults.standard.set(entries,forKey:presetKey)
            return .message("Deleted preset")
        }
        if lower.hasPrefix("ci search ") {
            let term = rest(10)
            return .message(RuntimeFilters.all.filter { ($0.id+" "+$0.title).localizedCaseInsensitiveContains(term) }
                .map { $0.id + " · " + $0.status }.joined(separator:"\n"))
        }
        if lower.hasPrefix("ci info "), let spec = RuntimeFilters.index[rest(8).lowercased()] {
            return .message(try json(spec))
        }
        guard !renderer.isExporting, !renderer.isInspecting else { throw StudioError.message("Job active. Use job status or cancel.") }
        switch lower {
        case "recipe import": return .open
        case "compare": return .preview(true)
        case "preview": return .preview(false)
        case "export":
            _ = try plan(project.document(),studio:studio)
            return .export
        default: break
        }
        if lower.hasPrefix("preset save ") || lower.hasPrefix("preset load ") {
            let key = rest(12)
            guard (1...64).contains(key.count) else { throw StudioError.message("Enter a name up to 64 characters.") }
            var entries = presets
            if lower.hasPrefix("preset save ") {
                guard entries.count < 32, entries[key] == nil else { throw StudioError.message("Use a new name. Maximum 32 presets.") }
                entries[key] = try project.document().data()
                UserDefaults.standard.set(entries,forKey:presetKey)
                return .message("Saved " + key)
            }
            guard let data = entries[key] else { throw StudioError.message("Preset not found.") }
            return .review(try ProcessingRecipe.read(data))
        }
        let steps = try edit(command,steps:project.effects)
        project.effects = steps
        return .message("Stack · \(steps.count) steps. Use pipeline validate for export checks.")
    }
}

extension ProcessingAPI {
    /// An edit transaction has no side effects until every line has validated.
    static func transaction(_ lines:[String],initial:[FilterStep]) throws -> [FilterStep] {
        guard lines.count <= 64 else { throw StudioError.message("Maximum 64 lines.") }
        return try lines.reduce(initial) { stack,line in try edit(line,steps:stack) }
    }

    static func suggestions(_ text:String,steps:[FilterStep]) -> [String] {
        let words = text.split(separator:" ").map(String.init)
        if text.hasPrefix("ci add ") || text.hasPrefix("ci info ") {
            if text.hasPrefix("ci add "), words.count >= 3,
               let spec = RuntimeFilters.index[words[2].lowercased()] {
                return spec.inputs.map { "ci add " + spec.id + " " + $0.id + "=" + $0.initial.map { String($0) }.joined(separator:",") }
            }
            let term = words.count > 2 ? words[2].lowercased() : ""
            return RuntimeFilters.all.filter { $0.id.lowercased().contains(term) || term.isEmpty }
                .prefix(12).map { words.prefix(2).joined(separator:" ")+" "+$0.id }
        }
        if text.hasPrefix("set "), let step = steps.last, let spec = RuntimeFilters.index[step.name.lowercased()] {
            return spec.inputs.map { "set $last " + $0.id + " " + $0.initial.map { String($0) }.joined(separator:",") }
        }
        return ["ci search noise","ci add ","ci info ","stack list","stack bypass","stack duplicate $last","set ",
            "session export","session history","session diagnostics","display status","display refresh","validation level sample quick","validation report","performance report","cache status","cache clear","pipeline diff","pipeline requested","pipeline resolved","pipeline conflicts","pipeline dependencies","pipeline explain","pipeline resolve","media analyze","preview frame","job list","hardware","recipe show","help"].filter { $0.hasPrefix(text.lowercased()) }
    }
}
