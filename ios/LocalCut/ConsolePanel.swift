import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct RecipeFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(_ data:Data) { self.data = data }
    init(configuration:ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        data = bytes
    }
    func fileWrapper(configuration:WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents:data) }
}

struct ConsolePanel: View {
    let studio: StudioCompositionRoot
    @Environment(\.dismiss) private var close
    @State var command = ""
    @State var output = ProcessingAPI.help
    @State var history = [String]()
    @State var importing = false
    @State var exporting = false
    @State var document: RecipeFile?
    @State private var reviewWarning = ""
    @State var pending: ProcessingRecipe?
    @State var selection: MediaSelection?
    @State var name = ""
    @State var inspecting = false
    @State var work: Task<Void,Never>?
    @State var request: WorkflowRequest?
    @State var sequences = UserDefaults.standard.dictionary(forKey:"LocalCut.commands") as? [String:String] ?? [:]
    @State var responseID: UUID?
    @State private var archiveURL:URL?
    @State private var includeMedia = false
    var body: some View {
        Form {
            Section("Processing console") {
                TextField("Commands",text:$command,axis:.vertical).lineLimit(2...8)
                    .autocorrectionDisabled().textInputAutocapitalization(.never).font(.body.monospaced())
                    .accessibilityIdentifier("consoleInput")
                if !command.isEmpty {
                    ScrollView(.horizontal) {
                        HStack {
                            ForEach(ProcessingAPI.suggestions(command,steps:studio.editProject.effects),id:\.self) { suggestion in
                                Button(suggestion) { command = suggestion }.buttonStyle(.bordered)
                            }
                        }
                    }
                }
                HStack {
                    Button("Run") { run(command) }.disabled(command.isEmpty)
                    Spacer()
                    Menu("History") {
                        ForEach(history,id:\.self) { line in Button(line) { command = line } }
                    }
                    Spacer()
                    Button("Validate") { run("pipeline validate") }
                }.buttonStyle(.borderless)
                Button("Export complete diagnostic session") { run("session export") }.buttonStyle(.borderedProminent)
                Toggle("Include selected original in ZIP",isOn:$includeMedia)
                if let archiveURL { ShareLink("Share diagnostic ZIP",item:archiveURL) }
                if work != nil { Button("Stop background work") { work?.cancel() } }
                if studio.renderCoordinator.isExporting { Button("Cancel render") { run("cancel") } }
                DisclosureGroup("Responses") {
                    ForEach(studio.session.events.reversed().prefix(20),id:\.id) { event in
                        Text(event.command).bold()
                        Text(String(event.response.prefix(500))).textSelection(.enabled)
                        HStack {
                            Button("Copy response") { UIPasteboard.general.string = event.response }
                            if !event.command.hasPrefix("@") { Button("Recall") { command = event.command } }
                        }.buttonStyle(.bordered)
                    }
                }
                Text(String(output.prefix(12000))).font(.caption.monospaced()).textSelection(.enabled)
                ShareLink("Share complete response",item:output)
                Button("Save result JSON") { saveResult() }
            }
            Section("Files · recipe, job or text commands") {
                WorkspaceExport(studio:studio,commands:command,output:$output)
                Button("Clear frame render cache") { FrameStudy.Cache.shared.clear(); output = "Released reusable frame resources." }
                Button("Save session history") { saveJSON(studio.session.events) }
                Button("Export command sequence") { saveJSON(["commands":command]) }
                Button("Save job request") {
                    saveJSON(WorkflowRequest(version:1,id:UUID(),method:.execute,recipe:studio.editProject.document()))
                }
                Button("Import from Files") { run("recipe import") }
                Button("Export recipe to Files") { run("recipe export") }
                Button("Save capability inventory") {
                    run("capabilities")
                    document = RecipeFile(Data(output.utf8))
                    exporting = true
                }
            }
            Section("Presets") {
                TextField("Preset name",text:$name)
                Button("Remember commands") {
                    sequences[name] = command
                    UserDefaults.standard.set(sequences,forKey:"LocalCut.commands")
                }.disabled(name.isEmpty || command.isEmpty || command.utf8.count > 16384 || sequences.count >= 32)
                ForEach(sequences.keys.sorted(),id:\.self) { key in
                    Button("Edit commands · " + key) { command = sequences[key] ?? "" }
                        .swipeActions { Button("Delete",role:.destructive) {
                            sequences[key] = nil
                            UserDefaults.standard.set(sequences,forKey:"LocalCut.commands")
                        } }
                }
                Button("Save preset") { run("preset save " + name); name = "" }.disabled(name.isEmpty)
                ForEach(ProcessingAPI.presets.keys.sorted(),id:\.self) { key in
                    Button("Load " + key) { run("preset load " + key) }
                }
            }
        }
        .navigationTitle("Console & recipes")
        .navigationDestination(isPresented:$inspecting) { FrameInspector(studio:studio) }
        .onAppear {
            var seen = Set<String>()
            history = Array(studio.session.events.reversed().map(\.command).filter { !$0.hasPrefix("@") && seen.insert($0).inserted }.prefix(25))
        }
        .onDisappear { work?.cancel() }
        .fileExporter(isPresented:$exporting,document:document,contentType:.json,defaultFilename:"LocalCut") { result in
            if case .failure(let error) = result { output = error.localizedDescription }
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.json,.plainText]) { result in
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let handle = try FileHandle(forReadingFrom:url)
                defer { try? handle.close() }
                let data = try handle.read(upToCount:524289) ?? Data()
                guard data.count <= 524288 else { throw StudioError.message("Maximum file size is 512 KiB.") }
                if url.pathExtension.lowercased() != "json" {
                    guard data.count <= 16384, let text = String(data:data,encoding:.utf8) else { throw StudioError.message("Use UTF-8 under 16 KiB.") }
                    command = text
                    output = "Review text before running."
                } else if let values = try? JSONDecoder().decode([String:String].self,from:data), let commands = values["commands"] {
                    command = commands
                    output = "Commands loaded for review."
                } else if let object = try JSONSerialization.jsonObject(with:data) as? [String:Any],object["method"] != nil {
                    try receive(WorkflowRequest.decode(data))
                } else { request = nil; try review(ProcessingRecipe.read(data)) }
            } catch { output = error.localizedDescription }
        }
        .sheet(isPresented:Binding(get:{ pending != nil },set:{ if !$0 { pending = nil } })) {
            if let pending {
                NavigationStack {
                    List {
                        Text("This replaces trim, crop, effects, engine, audio and writer settings. Review the complete proposal.")
                        Text(summary(pending))
                        if !reviewWarning.isEmpty { Text(reviewWarning).foregroundStyle(.orange) }
                        if let request { Text(request.method.rawValue + " · " + request.id.uuidString) }
                        Button(request?.method == .execute ? "Apply and export" : "Apply request") { apply(pending) }
                        Button("Cancel",role:.cancel) { self.pending = nil }
                        Text((try? ProcessingAPI.json(pending)) ?? "").font(.caption.monospaced())
                    }.navigationTitle("Review changes")
                }
            }
        }
    }

    private func summary(_ recipe: ProcessingRecipe) -> String {
        let writer = recipe.writer
        let timing = writer?.rate?.description ?? (writer == nil ? String(describing:recipe.ffmpeg.timingPolicy) : "preserve")
        let audio = writer == nil ? recipe.ffmpeg.audio : "Remove"
        let mode = writer?.mode.rawValue ?? recipe.codec
        return "\(recipe.exportEngine) · \(mode) · audio \(audio) · timing \(timing) · \(recipe.effects?.count ?? 0) effects · \(recipe.start)–\(recipe.end) s"
    }

    private func review(_ incoming:ProcessingRecipe) throws {
        var recipe = incoming.rebased(to:studio.editProject.duration)
        reviewWarning = ""
        if let steps = recipe.effects {
            var unsupported = [String]()
            recipe.effects = steps.map { step in
                do { try RuntimeFilters.validate([step]); return step }
                catch {
                    var disabled = step
                    disabled.enabled = false
                    unsupported.append(step.name + " · " + error.localizedDescription)
                    return disabled
                }
            }
            if !unsupported.isEmpty {
                reviewWarning = "Review only. These operations will be retained disabled. No automatic export.\n" + unsupported.joined(separator:"\n")
            }
        }
        guard FrameGeometry.validRange(start:recipe.start,end:recipe.end,duration:studio.editProject.duration),
              (0...1).contains(recipe.cropPosition), ["Apple","FFmpeg"].contains(recipe.exportEngine),
              ["HEVC","H.264"].contains(recipe.codec) else { throw StudioError.message("Check trim, crop, engine and codec for this recording.") }
        selection = studio.libraryStore.currentSelection
        pending = recipe
    }

    private func apply(_ recipe:ProcessingRecipe) {
        pending = nil
        let job = request
        request = nil
        do {
            guard selection == studio.libraryStore.currentSelection, !studio.renderCoordinator.isExporting else {
                throw StudioError.message("Source changed or busy.")
            }
            if job?.method == .execute { _ = try ProcessingAPI.plan(recipe,studio:studio) }
            studio.editProject.install(recipe,origin:.imported)
            output = "Applied. " + summary(recipe)
            if let job {
                if job.method == .execute { execute(test:false,id:job.id) }
                if job.method == .preview || job.method == .compare {
                    run(job.method == .compare ? "compare" : "preview")
                }
            }
        } catch { output = error.localizedDescription }
    }

    private func run(_ text:String) {
        let lines = text.split(whereSeparator: \.isNewline).map(String.init)
        guard lines.count <= 64, text.utf8.count <= 16384 else { output = "Limit 64 lines or 16 KiB."; return }
        output = "Requested"
        defer { if text.lowercased() != "session history" { studio.session.record(text,output) } }
        history.removeAll { $0 == text }
        history = Array(([text]+history).prefix(25))
        if lines.first?.lowercased() == "begin" {
            do {
                guard lines.last?.lowercased() == "commit",lines.count > 2 else { throw StudioError.message("End transaction with commit.") }
                studio.editProject.effects = try ProcessingAPI.transaction(Array(lines.dropFirst().dropLast()),initial:studio.editProject.effects)
                output = "Committed stack."
            } catch { output = "Transaction rejected. " + error.localizedDescription }
            return
        }
        var messages = [String]()
        for (i,line) in lines.enumerated() {
            do {
                switch try ProcessingAPI.run(line,studio:studio) {
                case .sessionExport:
                    guard work == nil else { output = "Busy"; return }
                    archiveURL = nil
                    output = "Collecting session evidence…"
                    work = Task {
                        defer { work = nil }
                        do {
                            archiveURL = try await studio.session.archive(studio,includeMedia:includeMedia)
                            includeMedia = false
                            output = "ZIP ready · choose Share diagnostic ZIP."
                        } catch { output = error.localizedDescription }
                        studio.session.record("@archive",output)
                    }
                    return
                case .message(let value): messages.append(value)
                case .open: importing = true; return
                case .save(let data): document = RecipeFile(data); exporting = true; return
                case .review(let recipe): request = nil; try review(recipe); return
                case .preview(let original):
                    studio.playback.select(.source)
                    studio.livePreview.comparing = original
                    studio.livePreview.refresh()
                    if i == lines.count-1 { close(); return }
                    messages.append(original ? "Original selected" : "Preview requested")
                case .export: execute(test:false,id:nil); return
                case .sample: execute(test:true,id:nil); return
                case .analyze: measure(nil); return
                case .hardware(let experiment): measure(experiment); return
                case .frame,.loop: inspecting = true; return
                case .cancel:
                    studio.renderCoordinator.cancel()
                    if !studio.renderCoordinator.isExporting { studio.libraryStore.cancelInspection() }
                    output = "Cancellation requested"
                    return
                }
            } catch { messages.append("Line \(i+1): " + error.localizedDescription); break }
        }
        output = messages.joined(separator:"\n")
    }
}

extension ConsolePanel {
    private func saveJSON<T:Encodable>(_ value:T) {
        do {
            document = RecipeFile(Data(try ProcessingAPI.json(value).utf8))
            exporting = true
        } catch { output = error.localizedDescription }
    }

    private func saveResult() {
        let data = Data(output.utf8)
        let result = try? JSONSerialization.jsonObject(with:data,options:.fragmentsAllowed)
        var object:[String:Any] = ["version":1,"result":result ?? output]
        if let responseID { object["id"] = responseID.uuidString }
        do {
            document = RecipeFile(try JSONSerialization.data(withJSONObject:object,options:[.prettyPrinted,.sortedKeys]))
            exporting = true
        } catch { output = error.localizedDescription }
    }

    private func execute(test:Bool,id:UUID?) {
        output = "Starting validated export"
        Task {
            let result = await studio.renderCoordinator.export(test:test,requestID:id)
            let renderer = studio.renderCoordinator
            if let record = JobRecord.history.first, record.requestID == id, record.selection == studio.libraryStore.currentSelection,
               result != nil || record.message == renderer.status {
                output = (try? ProcessingAPI.json(record)) ?? renderer.status
            } else { output = renderer.status }
        }
    }

    private func receive(_ job:WorkflowRequest) throws {
        responseID = job.id
        request = nil
        let value = (job.recipe ?? studio.editProject.document()).rebased(to:studio.editProject.duration)
        switch job.method {
        case .load,.preview,.compare,.execute:
            try review(value)
            if reviewWarning.isEmpty { request = job }
        case .validate,.resolve: output = try ProcessingAPI.json(ProcessingAPI.plan(value,studio:studio))
        case .describe:
            guard let name = job.operation,let spec = RuntimeFilters.index[name.lowercased()] else { throw StudioError.message("Unknown operation.") }
            output = try ProcessingAPI.json(spec)
        case .capabilities: run("capabilities")
        case .inspect: run("media inspect")
        case .analyze: measure(nil)
        case .create,.save: run("recipe show")
        case .result,.status:
            guard let record = JobRecord.history.first(where:{ job.target == nil || $0.id == job.target || $0.requestID == job.target }) else {
                throw StudioError.message("Unknown job.")
            }
            output = try ProcessingAPI.json(record)
        case .cancel:
            guard let target = job.target, studio.renderCoordinator.activeJob?.id == target else {
                throw StudioError.message("Target is not the running job.")
            }
            command = "cancel " + target.uuidString
            output = "Review cancellation of " + target.uuidString + " and press Run."
        }
    }

    private func measure(_ experiment:[String]?) {
        guard work == nil, let source = studio.capabilities.evidence?.source, let url = studio.libraryStore.sourceURL else {
            output = "Await source inspection or current measurement."; return
        }
        output = "Measuring…"
        work = Task {
            defer { work = nil; studio.session.record("@measurement",output) }
            do {
                let value:String
                if let experiment {
                    let info = try await HardwareInventory.inspect(width:source.video?.width.value ?? 1280,
                        height:source.video?.height.value ?? 720,experiment:experiment)
                    value = try ProcessingAPI.json(info)
                } else {
                    let sample = try await MediaAssessment.inspect(url:url,source:source)
                    value = try ProcessingAPI.json(sample.evidence)
                }
                try Task.checkCancellation()
                if source.selection == studio.libraryStore.currentSelection {
                    output = value
                    if experiment == nil {
                        studio.session.measuredSelection = source.selection
                        studio.session.measurements = value
                    }
                }
            } catch { output = error.localizedDescription }
        }
    }
}
