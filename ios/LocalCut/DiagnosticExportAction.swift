import SwiftUI

struct DiagnosticExportAction:View {
    let studio:StudioCompositionRoot
    @State private var url:URL?
    @State private var includeMedia = false
    @State private var busy = false
    @State private var issue = ""
    @State private var work:Task<Void,Never>?
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            Toggle("Include selected original in ZIP",isOn:$includeMedia)
            Button("Export complete diagnostic session") {
                url = nil
                issue = ""
                busy = true
                work = Task {
                    defer { busy = false }
                    do {
                        url = try await studio.session.archive(studio,includeMedia:includeMedia)
                        includeMedia = false
                    } catch { issue = error.localizedDescription }
                    work = nil
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(busy)
            if busy {
                ProgressView("Collecting processing evidence…")
                Button("Cancel diagnostic export",role:.cancel) { work?.cancel() }
            }
            if let url { ShareLink("Share diagnostic ZIP",item:url) }
            if !issue.isEmpty { Text(issue).foregroundStyle(.orange).textSelection(.enabled) }
        }
        .accessibilityElement(children:.contain)
    }
}
