import SwiftUI
import UniformTypeIdentifiers

struct WorkspaceExport: View {
    let studio: StudioCompositionRoot
    let commands:String
    @Binding var output:String
    @State private var choosing = false

    var body: some View {
        Button("Save workspace · current recipe, commands and registry") { choosing = true }
            .fileImporter(isPresented:$choosing,allowedContentTypes:[.folder]) { result in
                do {
                    let root = try result.get()
                    let recipe = try studio.editProject.document().data()
                    let text = Data(commands.utf8)
                    Task {
                        do {
                            let folder = try await Self.write(root,recipe:recipe,commands:text)
                            output = "Saved " + folder
                        } catch { output = error.localizedDescription }
                    }
                } catch { output = error.localizedDescription }
            }
    }

    nonisolated static func write(_ root:URL,recipe:Data,commands:Data) async throws -> String {
        let access = root.startAccessingSecurityScopedResource()
        defer { if access { root.stopAccessingSecurityScopedResource() } }
        let id = UUID().uuidString
        let stage = root.appendingPathComponent(".localcut-" + id)
        let final = root.appendingPathComponent("LocalCut-" + id)
        let fm = FileManager.default
        try fm.createDirectory(at:stage,withIntermediateDirectories:false)
        defer { try? fm.removeItem(at:stage) }
        for dir in ["Recipes","Presets","Operations","Commands","Requests","Results","Reports","Diagnostics","Images","LUTs","Models","Exports"] {
            try fm.createDirectory(at:stage.appendingPathComponent(dir),withIntermediateDirectories:false)
        }
        try recipe.write(to:stage.appendingPathComponent("Recipes/current.json"),options:.atomic)
        try commands.write(to:stage.appendingPathComponent("Commands/current.txt"),options:.atomic)
        try JSONEncoder().encode(RuntimeFilters.all).write(to:stage.appendingPathComponent("Operations/filters.json"),options:.atomic)
        try Task.checkCancellation()
        try fm.moveItem(at:stage,to:final)
        return final.lastPathComponent
    }
}
