import SwiftUI
import UniformTypeIdentifiers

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
    @State private var command = ""
    @State private var output = ProcessingAPI.help
    @State private var history = [String]()
    @State private var importing = false
    @State private var exporting = false
    @State private var document: RecipeFile?
    @State private var pending: ProcessingRecipe?
    @State private var selection: MediaSelection?
    @State private var name = ""
    var body: some View {
        Form {
            Section("Processing console") {
                TextField("Commands",text:$command,axis:.vertical).lineLimit(2...8)
                    .autocorrectionDisabled().textInputAutocapitalization(.never).font(.body.monospaced())
                    .accessibilityIdentifier("consoleInput")
                HStack {
                    Button("Run") { run(command) }.disabled(command.isEmpty)
                    Spacer()
                    Menu("History") {
                        ForEach(history,id:\.self) { line in Button(line) { command = line } }
                    }
                    Spacer()
                    Button("Validate") { run("pipeline validate") }
                }.buttonStyle(.borderless)
                if studio.renderCoordinator.isExporting { Button("Cancel render") { run("cancel") } }
                Text(String(output.prefix(12000))).font(.caption.monospaced()).textSelection(.enabled)
                ShareLink("Share complete response",item:output)
            }
            Section("JSON recipe") {
                Button("Import from Files") { run("recipe import") }
                Button("Save to Files") { run("recipe export") }
                Button("Save capability inventory") {
                    run("capabilities")
                    document = RecipeFile(Data(output.utf8))
                    exporting = true
                }
            }
            Section("Presets") {
                TextField("Preset name",text:$name)
                Button("Save preset") { run("preset save " + name); name = "" }.disabled(name.isEmpty)
                ForEach(ProcessingAPI.presets.keys.sorted(),id:\.self) { key in
                    Button("Load " + key) { run("preset load " + key) }
                }
            }
        }
        .navigationTitle("Console & recipes")
        .fileExporter(isPresented:$exporting,document:document,contentType:.json,defaultFilename:"LocalCut") { result in
            if case .failure(let error) = result { output = error.localizedDescription }
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.json]) { result in
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let handle = try FileHandle(forReadingFrom:url)
                defer { try? handle.close() }
                try review(ProcessingRecipe.read(handle.read(upToCount:524289) ?? Data()))
            } catch { output = error.localizedDescription }
        }
        .sheet(isPresented:Binding(get:{ pending != nil },set:{ if !$0 { pending = nil } })) {
            if let pending {
                NavigationStack {
                    List {
                        Text("This replaces trim, crop, effects, engine, audio and writer settings. Review the complete proposal.")
                        Text(summary(pending))
                        Button("Replace current recipe") { apply(pending) }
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
        let recipe = incoming.rebased(to:studio.editProject.duration)
        _ = try ProcessingAPI.plan(recipe,studio:studio)
        selection = studio.libraryStore.currentSelection
        pending = recipe
    }

    private func apply(_ recipe:ProcessingRecipe) {
        pending = nil
        do {
            guard selection == studio.libraryStore.currentSelection, !studio.renderCoordinator.isExporting else {
                throw StudioError.message("Source changed or busy.")
            }
            _ = try ProcessingAPI.plan(recipe,studio:studio)
            studio.editProject.install(recipe,origin:.imported)
            output = "Applied. " + summary(recipe)
        } catch { output = error.localizedDescription }
    }

    private func run(_ text:String) {
        let lines = text.split(whereSeparator: \.isNewline).map(String.init)
        guard lines.count <= 64, text.utf8.count <= 16384 else { output = "Limit 64 lines or 16 KiB."; return }
        history.removeAll { $0 == text }
        history = Array(([text]+history).prefix(25))
        var messages = [String]()
        for (i,line) in lines.enumerated() {
            do {
                switch try ProcessingAPI.run(line,studio:studio) {
                case .message(let value): messages.append(value)
                case .open: importing = true; return
                case .save(let data): document = RecipeFile(data); exporting = true; return
                case .review(let recipe): try review(recipe); return
                case .preview(let original):
                    studio.playback.select(.source)
                    studio.livePreview.comparing = original
                    studio.livePreview.refresh()
                    close()
                    return
                case .export:
                    output = "Starting validated export"
                    Task {
                        _ = await studio.renderCoordinator.export(test:false)
                        output = studio.renderCoordinator.status
                    }
                    return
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
