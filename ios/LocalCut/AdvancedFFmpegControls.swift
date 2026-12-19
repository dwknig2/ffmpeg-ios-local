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
            Toggle("Use custom FFmpeg arguments", isOn: $project.ffmpeg.useCustom)
                .disabled(!canEditCustomArguments)
            if project.ffmpeg.useCustom {
                Text("Input options · before -i").font(.subheadline.bold())
                TextField("Optional, e.g. -r 24000/1001", text: $project.ffmpeg.customInput, axis: .vertical)
                    .font(.system(.callout, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .disabled(!canEditCustomArguments)
                    .accessibilityLabel("FFmpeg input options")
                Text("Input -r replaces video timestamps and can change speed or cause audio drift. It does not retime audio. The selected duration still caps output. Also supported here: -threads 0…16, -fflags +genpts and -noautorotate.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Output options · after -i").font(.subheadline.bold())
                TextEditor(text: $project.ffmpeg.custom)
                    .font(.system(.caption, design: .monospaced))
                    .frame(minHeight: 120)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .disabled(!canEditCustomArguments)
                Text("Use output -r to convert frame rate by dropping or duplicating frames. Local Cut supplies the source, trim, duration and MP4 path.")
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
