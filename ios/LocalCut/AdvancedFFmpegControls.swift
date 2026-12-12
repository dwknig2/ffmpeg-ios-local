import SwiftUI
import UIKit

struct AdvancedFFmpegControls: View {
    @Bindable var model: StudioModel

    var body: some View {
        Section("Advanced FFmpeg") {
            if model.exportEngine != "FFmpeg" {
                Text("Select FFmpeg to apply custom arguments. Diagnostics remain available here.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Toggle("Use custom output arguments", isOn: $model.ffmpeg.useCustom)
                .disabled(model.exportEngine != "FFmpeg" || model.exporting || model.inspecting)
            if model.ffmpeg.useCustom {
                TextEditor(text: $model.ffmpeg.custom)
                    .font(.system(.caption, design: .monospaced))
                    .frame(minHeight: 120)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .disabled(model.exportEngine != "FFmpeg" || model.exporting || model.inspecting)
                Text("Output options only. Input, trim, duration and MP4 output path are supplied automatically.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            DisclosureGroup("FFmpeg command (when selected)") {
                Text(model.commandPreview).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                Button("Copy command") { UIPasteboard.general.string = model.commandPreview }
            }
            Button {
                Task { await model.inspectFFmpeg() }
            } label: {
                if model.inspecting { Label("Inspecting…", systemImage: "hourglass") }
                else { Label("Inspect filters & encoders", systemImage: "list.bullet.rectangle") }
            }
            .disabled(model.exporting || model.inspecting)
            if !model.engineLog.isEmpty {
                DisclosureGroup("Engine log") {
                    Text(model.engineLog).font(.system(.caption2, design: .monospaced)).textSelection(.enabled)
                    Button("Copy log") { UIPasteboard.general.string = model.engineLog }
                }
            }
        }
    }
}
