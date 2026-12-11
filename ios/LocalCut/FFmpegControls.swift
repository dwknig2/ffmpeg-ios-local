import SwiftUI
import UIKit

struct FFmpegControls: View {
    @Bindable var model: StudioModel

    var body: some View {
        Group {
            Section("Encoder") {
                Picker("Encoder", selection: $model.ffmpeg.encoder) { Text("Software x264 / x265").tag("Software"); Text("Apple VideoToolbox").tag("VideoToolbox") }
                Picker("Rate control", selection: $model.ffmpeg.rateControl) { Text("Constant quality / CRF").tag("Quality"); Text("Target bitrate").tag("Bitrate") }.disabled(model.ffmpeg.encoder == "VideoToolbox")
                valueSlider("Quality / CRF", value: $model.ffmpeg.crf, range: 0...40, step: 1).disabled(model.ffmpeg.encoder == "VideoToolbox" || model.ffmpeg.rateControl == "Bitrate")
                valueSlider("Video kb/s", value: $model.ffmpeg.bitrate, range: 250...20000, step: 250)
                Picker("Software preset", selection: $model.ffmpeg.preset) { ForEach(["ultrafast","veryfast","fast","medium","slow"], id: \.self) { Text($0) } }.disabled(model.ffmpeg.encoder == "VideoToolbox")
            }.disabled(model.exporting || model.inspecting || (model.exportEngine == "FFmpeg" && model.ffmpeg.useCustom))
            Section("Size & frame rate") {
                Picker("Output width", selection: $model.ffmpeg.width) { Text("Keep cropped size").tag(0); ForEach([480,640,720,854,1280,1440,1920,2560,3840], id: \.self) { Text("\($0) px").tag($0) } }
                Picker("Scaling filter", selection: $model.ffmpeg.scaleFilter) {
                    Text("Lanczos · crisp").tag("Lanczos")
                    Text("Spline · smooth").tag("Spline")
                    Text("Bicubic · balanced").tag("Bicubic")
                    Text("Bilinear · soft").tag("Bilinear")
                    Text("Area · downscaling").tag("Area")
                    Text("Nearest · pixels").tag("Nearest")
                }
                Text("Resize preserves aspect ratio. Upscaling adds pixels but cannot recover detail that is not in the source; these are resampling filters, not AI super-resolution.").font(.caption)
                Picker("Frame rate", selection: $model.ffmpeg.fps) { Text("Keep original").tag(0); ForEach([15,24,25,30,50,60], id: \.self) { Text("\($0) fps").tag($0) } }
                Toggle("Strip metadata", isOn: $model.ffmpeg.stripMetadata)
            }.disabled(model.exporting || model.inspecting || (model.exportEngine == "FFmpeg" && model.ffmpeg.useCustom))
        }
    }

    private func valueSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double) -> some View {
        VStack(alignment: .leading) {
            HStack { Text(title); Spacer(); Text(value.wrappedValue.formatted(.number.precision(.fractionLength(0...2)))).monospacedDigit().foregroundStyle(.secondary) }
            Slider(value: value, in: range, step: step)
        }
    }

}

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
