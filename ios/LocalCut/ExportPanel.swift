import SwiftUI

struct ExportPanel: View {
    let project: EditingProject
    let appleExportAvailable: Bool
    let ffmpegSettingsDisabled: Bool
    let canRender: Bool
    let isExporting: Bool
    let progress: Float
    let status: String
    let onTestRender: () -> Void
    let onExport: () -> Void
    let onCancel: () -> Void

    var body: some View {
        ExportSettings(
            project: project,
            appleExportAvailable: appleExportAvailable,
            ffmpegSettingsDisabled: ffmpegSettingsDisabled
        )
        Section("Render") {
            if isExporting {
                ProgressView(value: Double(progress))
                Button("Cancel export", role: .destructive, action: onCancel)
            } else {
                Button("Render and play 10-second test", action: onTestRender).disabled(!canRender)
                Button("Export selected range", action: onExport).disabled(!canRender)
            }
            Text(status).font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct ExportSettings: View {
    @Bindable var project: EditingProject
    let appleExportAvailable: Bool
    let ffmpegSettingsDisabled: Bool

    var body: some View {
        Section("Output") {
            Picker("Engine", selection: $project.exportEngine) {
                Text("FFmpeg · advanced filters").tag("FFmpeg")
                Text("Apple · native crop & effects").tag("Apple").disabled(!appleExportAvailable)
            }
            Picker("Codec", selection: $project.codec) {
                Text("HEVC").tag("HEVC")
                Text("H.264").tag("H.264")
            }
            if project.exportEngine == "Apple" || !project.ffmpeg.useCustom {
                Picker("Frame rate", selection: $project.ffmpeg.fps) {
                    Text("Keep original").tag(0)
                    ForEach([15, 24, 25, 30, 50, 60], id: \.self) { Text("\($0) fps").tag($0) }
                }
                Picker("Fractional frame rate", selection: Binding(
                    get: { project.ffmpeg.fractionalRate?.description ?? "" },
                    set: { project.ffmpeg.fractionalRate = MediaRatio($0) }
                )) {
                    Text("Use selection above").tag("")
                    ForEach(["24000/1001", "30000/1001", "60000/1001"], id: \.self) { Text($0).tag($0) }
                }
                Picker("Output color", selection: $project.ffmpeg.colorPolicy) {
                    ForEach(OutputColorPolicy.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            }
            if project.exportEngine == "Apple" {
                Text("Apple manages encoder quality. Crop, rotate, mirror, trim, color, denoising, sharpen, and volume reduction apply. Disable incompatible operations or select FFmpeg.")
                    .font(.caption)
            }
        }
        if project.exportEngine == "FFmpeg" {
            encoderSettings.disabled(ffmpegSettingsDisabled)
            sizeSettings.disabled(ffmpegSettingsDisabled)
        }
    }

    private var encoderSettings: some View {
        Section("Encoder") {
            Picker("Encoder", selection: $project.ffmpeg.encoder) {
                Text("Software x264 / x265").tag("Software")
                Text("Apple VideoToolbox").tag("VideoToolbox")
            }
            Picker("Rate control", selection: $project.ffmpeg.rateControl) {
                Text("Constant quality / CRF").tag("Quality")
                Text("Target bitrate").tag("Bitrate")
            }
            .disabled(project.ffmpeg.encoder == "VideoToolbox")
            valueSlider("Quality / CRF", value: $project.ffmpeg.crf, range: 0...40, step: 1)
                .disabled(project.ffmpeg.encoder == "VideoToolbox" || project.ffmpeg.rateControl == "Bitrate")
            valueSlider("Video kb/s", value: $project.ffmpeg.bitrate, range: 250...20000, step: 250)
            Picker("Software preset", selection: $project.ffmpeg.preset) {
                ForEach(["ultrafast", "veryfast", "fast", "medium", "slow"], id: \.self) { Text($0) }
            }
            .disabled(project.ffmpeg.encoder == "VideoToolbox")
        }
    }

    private var sizeSettings: some View {
        Section("Size") {
            Toggle("Strip metadata", isOn: $project.ffmpeg.stripMetadata)
            Picker("Output width", selection: $project.ffmpeg.width) {
                Text("Keep cropped size").tag(0)
                ForEach([480, 640, 720, 854, 1280, 1440, 1920, 2560, 3840], id: \.self) {
                    Text("\($0) px").tag($0)
                }
            }
            Picker("Scaling filter", selection: $project.ffmpeg.scaleFilter) {
                Text("Lanczos · crisp").tag("Lanczos")
                Text("Spline · smooth").tag("Spline")
                Text("Bicubic · balanced").tag("Bicubic")
                Text("Bilinear · soft").tag("Bilinear")
                Text("Area · downscaling").tag("Area")
                Text("Nearest · pixels").tag("Nearest")
            }
            Text("Resize preserves aspect ratio. Upscaling adds pixels but cannot recover detail that is not in the source; these are resampling filters, not AI super-resolution.")
                .font(.caption)

        }
    }

    private func valueSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double) -> some View {
        VStack(alignment: .leading) {
            HStack {
                Text(title)
                Spacer()
                Text(value.wrappedValue.formatted(.number.precision(.fractionLength(0...2))))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: range, step: step)
        }
    }
}
