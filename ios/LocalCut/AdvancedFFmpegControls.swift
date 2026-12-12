import SwiftUI
import UIKit

struct AdvancedFFmpegControls: View {
    @Bindable var project: EditingProject
    let isFFmpegSelected: Bool
    let canEditCustomArguments: Bool
    let canInspect: Bool
    let isInspecting: Bool
    let commandPreview: () -> String
    let engineLog: () -> String
    let onInspect: () -> Void

    var body: some View {
        let log = engineLog()
        Section("Advanced FFmpeg") {
            if !isFFmpegSelected {
                Text("Select FFmpeg to apply custom arguments. Diagnostics remain available here.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Toggle("Use custom output arguments", isOn: $project.ffmpeg.useCustom)
                .disabled(!canEditCustomArguments)
            if project.ffmpeg.useCustom {
                TextEditor(text: $project.ffmpeg.custom)
                    .font(.system(.caption, design: .monospaced))
                    .frame(minHeight: 120)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .disabled(!canEditCustomArguments)
                Text("Output options only. Input, trim, duration and MP4 output path are supplied automatically.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            DisclosureGroup("FFmpeg command (when selected)") {
                Text(commandPreview()).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                Button("Copy command") { UIPasteboard.general.string = commandPreview() }
            }
            Button(action: onInspect) {
                if isInspecting { Label("Inspecting…", systemImage: "hourglass") }
                else { Label("Inspect filters & encoders", systemImage: "list.bullet.rectangle") }
            }
            .disabled(!canInspect)
            if !log.isEmpty {
                DisclosureGroup("Engine log") {
                    Text(log).font(.system(.caption2, design: .monospaced)).textSelection(.enabled)
                    Button("Copy log") { UIPasteboard.general.string = engineLog() }
                }
            }
        }
    }
}
