import Foundation

enum ProcessingAPI {
    static let help = """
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
        case message(String), review(ProcessingRecipe), open, save(Data), preview(Bool), export, cancel
    }

    static func json<T:Encodable>(_ value:T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted,.sortedKeys]
        return String(decoding:try encoder.encode(value),as:UTF8.self)
    }

    static func edit(_ command:String, steps:[FilterStep]) throws -> [FilterStep] {
        let words = command.split(whereSeparator:{$0.isWhitespace}).map(String.init)
        guard words.count >= 2 else { throw StudioError.message(help) }
        var stack = steps
        let verb = words.prefix(2).joined(separator:" ").lowercased()
        func index(_ offset:Int) throws -> Int {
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
                  writer.rate.map({ EngineProfile.rates.contains($0) }) ?? true,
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
        switch lower {
        case "help": return .message(help)
        case "capabilities":
            struct Inventory: Encodable {
                let version = 2
                let filters = RuntimeFilters.all
                let processors = MotionMethod.capabilities
                let methods = MotionMethod.allCases
                let rates = EngineProfile.rates
                let commands = ProcessingAPI.help
            }
            return .message(try json(Inventory()))
        case "ci list": return .message(RuntimeFilters.all.map(\.id).joined(separator:"\n"))
        case "stack show": return .message(try json(project.effects))
        case "recipe export": return .save(try project.document().data())
        case "media inspect": return .message(try json(studio.libraryStore.sourceDescriptor))
        case "job status":
            return .message(try json(["id":renderer.activeJob?.id.uuidString ?? renderer.completedJob?.id.uuidString ?? "",
                "status":renderer.status,"progress":String(renderer.progress),"stage":renderer.stage.rawValue]))
        case "pipeline validate":
            do { return .message(try json(plan(project.document(),studio:studio))) }
            catch { return .message(try json(["conflict":error.localizedDescription])) }
        case "cancel": return .cancel
        case "preset list": return .message(presets.keys.sorted().joined(separator:"\n"))
        default: break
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
        return .message("Stack · \(steps.count) steps. " + (studio.capabilities.choices.conflict ?? "Ready"))
    }
}
