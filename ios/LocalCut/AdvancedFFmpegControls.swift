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
                ExpertInputMenus(options: $project.ffmpeg)
                    .disabled(!canEditCustomArguments)
                TextField("Optional, e.g. -r 24000/1001", text: $project.ffmpeg.customInput, axis: .vertical)
                    .font(.system(.callout, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .disabled(!canEditCustomArguments)
                    .accessibilityLabel("FFmpeg input options")
                    .accessibilityIdentifier("expertInputText")
                Text("Input -r replaces video timestamps and can change speed or cause audio drift. It does not retime audio. The selected duration still caps output.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Output options · after -i").font(.subheadline.bold())
                if project.ffmpeg.custom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Menu("Choose output preset") {
                        Button("H.264 with AAC") { project.ffmpeg.custom = "-c:v libx264 -c:a aac" }
                        Button("H.264 video only") { project.ffmpeg.custom = "-c:v libx264 -an" }
                        Button("HEVC with AAC") { project.ffmpeg.custom = "-c:v libx265 -tag:v hvc1 -c:a aac" }
                        Button("HEVC video only") { project.ffmpeg.custom = "-c:v libx265 -tag:v hvc1 -an" }
                    }.disabled(!canEditCustomArguments)
                }
                ExpertOptionMenu(option: .outputRate, options: $project.ffmpeg)
                    .disabled(!canEditCustomArguments || project.ffmpeg.custom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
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

private struct ExpertInputMenus: View {
    @Binding var options: FFmpegOptions

    var body: some View {
        ExpertOptionMenu(option: .inputRate, options: $options)
        ExpertOptionMenu(option: .decoderThreads, options: $options)
        ExpertOptionMenu(option: .generatePTS, options: $options)
        ExpertOptionMenu(option: .rotation, options: $options)
    }
}

private struct ExpertOptionMenu: View {
    let option: ExpertOption
    @Binding var options: FFmpegOptions
    @State private var error: String?

    private var title: String {
        switch option {
        case .inputRate: return "Input frame rate"
        case .outputRate: return "Output frame rate"
        case .decoderThreads: return "Decoder threads"
        case .generatePTS: return "Missing timestamps"
        case .rotation: return "Input rotation"
        }
    }

    private var defaultLabel: String {
        switch option {
        case .inputRate: return "Use source timestamps"
        case .outputRate: return "No rate override"
        case .decoderThreads: return "Decoder default"
        case .generatePTS: return "Demuxer default"
        case .rotation: return "Automatic"
        }
    }

    private func label(_ value: String) -> String {
        switch option {
        case .inputRate, .outputRate:
            let short = ["24000/1001": "23.976", "30000/1001": "29.97", "60000/1001": "59.94"]
            if let decimal = short[value] { return "\(decimal) fps (\(value))" }
            return value + " fps"
        case .decoderThreads: return value == "0" ? "Automatic" : value
        case .generatePTS: return "Generate missing PTS"
        case .rotation: return "Ignore rotation tag"
        }
    }

    private var choices: [String] {
        switch option {
        case .inputRate, .outputRate:
            return ["12", "15", "16", "18", "20", "24000/1001", "24", "25", "30000/1001", "30", "48", "50", "60000/1001", "60", "120"]
        case .decoderThreads: return (0...16).map { String($0) }
        case .generatePTS: return ["+genpts"]
        case .rotation: return ["-noautorotate"]
        }
    }

    private var selection: String {
        do { return try option.value(in: options).map(label) ?? defaultLabel }
        catch { return "Check manual options" }
    }

    private func apply(_ value: String?) {
        do {
            options = try option.setting(value, in: options)
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    var body: some View {
        Menu {
            Button(defaultLabel) { apply(nil) }
            ForEach(choices, id: \.self) { value in
                Button(label(value)) { apply(value) }
            }
        } label: {
            LabeledContent(title) {
                Text(selection).foregroundStyle(.tint)
                Image(systemName: "chevron.up.chevron.down").font(.caption)
            }
        }
        .accessibilityLabel(title)
        .accessibilityValue(selection)
        .accessibilityIdentifier(title)
        .onChange(of: options.customInput) { _, _ in error = nil }
        .onChange(of: options.custom) { _, _ in error = nil }
        if let error { Text(error).font(.caption).foregroundStyle(.red) }
    }
}
