import SwiftUI

struct ExportPanel: View {
    let capabilities: EditorCapabilities
    let project: EditingProject
    let choices: EditorChoices
    let ffmpegSettingsDisabled: Bool
    let canRender: Bool
    let isExporting: Bool
    let status: String
    let onTestRender: () -> Void
    let onExport: () -> Void

    var body: some View {
        Section {
            OutputActions(capabilities:capabilities)
            NavigationLink("Detailed output settings") {
                DevelopmentPanel(project: project, capabilities: capabilities)
            }.accessibilityIdentifier("developmentControls")
            NavigationLink("Advanced compatibility") {
                Form {
                    EnginePicker(capabilities:capabilities)
                }
                .navigationTitle("Compatibility")
            }.accessibilityIdentifier("advancedCompatibility")
            if let dev = project.development {
                Text("Apple · video only · " + dev.mode.rawValue)
                Text(dev.rate.map { "CFR " + $0.description } ?? "Preserve source timestamps")
                if dev.rate != nil { Text(dev.motion.method.rawValue) }
                if let width = dev.outputWidth { Text("Lanczos · \(width) px") }
                if let interval = dev.keyInterval { Text("Keyframes at most \(interval) frames apart requested") }
            }
        }.disabled(isExporting || choices.evidence == nil)
        if project.development == nil {
            ExportSettings(capabilities: capabilities, project: project, choices: choices,
                           ffmpegSettingsDisabled: ffmpegSettingsDisabled)
                .disabled(isExporting || choices.evidence == nil)
        }
        Section("Render") {
            if !isExporting {
                if project.development == nil || project.development?.rate != nil || project.duration <= 10 {
                    Button("Render and play 10-second test", action: onTestRender).disabled(!canRender)
                }
                Button("Export selected range", action: onExport).disabled(!canRender)
            }
            if let issue = choices.conflict {
                Text(issue).foregroundStyle(.orange)
            } else if project.development != nil {
                Text("Experimental · NativeArtifactValidator · AVAssetReader").font(.caption)
            } else if let source = choices.evidence?.source {
                let native = NativeArtifactValidator.supports(source: source, engine: project.exportEngine, codec: project.codec)
                let candidate = native && project.codec == "HEVC"
                Text(candidate ? "Qualified · " + HEVCQualification.provider :
                    native ? "Output validation uses Apple frameworks." : "Compatibility validation uses FFprobe and FFmpeg.")
                    .font(.caption)
            }
            Text(status).font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct ExportSettings: View {
    let capabilities: EditorCapabilities
    @Bindable var project: EditingProject
    let choices: EditorChoices
    let ffmpegSettingsDisabled: Bool

    var body: some View {
        Section("Output") {
            if !choices.expert {
                Picker("Codec", selection: Binding(get: { project.codec }, set: { value in
                    if choices.allows({ $0.codec = value }) { project.codec = value }
                })) {
                    ForEach(["HEVC", "H.264"], id: \.self) { codec in
                        Text(codec).tag(codec).disabled(!choices.allows { $0.codec = codec })
                    }
                }
                ratePicker
                Picker("Output color", selection: choices.binding(\.colorPolicy)) {
                    ForEach(OutputColorPolicy.allCases, id: \.self) { value in
                        Text(value.rawValue).tag(value).disabled(!choices.allows(\.colorPolicy, value))
                    }
                }
            } else {
                Text("Expert arguments control the codec, timing and filters.").font(.caption)
            }
            if project.exportEngine == "Apple" {
                if project.codec == "HEVC", let source = choices.evidence?.source, HEVCQualification.matches(source) {
                    Text("Keep original timing, source color and geometry. Use a silent, upright clip without effects.").font(.caption)
                } else {
                    Text("Apple manages encoder quality. Crop, rotate, mirror, trim, color, denoising, sharpen, and volume reduction apply. Disable incompatible operations or select FFmpeg.").font(.caption)
                }
            }
        }
        if project.exportEngine == "FFmpeg" {
            encoderSettings.disabled(ffmpegSettingsDisabled)
            sizeSettings.disabled(ffmpegSettingsDisabled)
        }
    }

    private var ratePicker: some View {
        var rates = EngineProfile.rates
        if let current = project.profile.rate, !rates.contains(current) { rates.append(current) }
        return Picker("Frame rate", selection: Binding(
            get: { project.profile.rate?.description ?? "" },
            set: { value in
                var next = project.profile
                next.setRate(MediaRatio(value))
                if choices.problem(next) == nil { project.ffmpeg = next.options }
            }
        )) {
            Text("Keep original").tag("").disabled(!choices.allows { $0.setRate(nil) })
            ForEach(rates, id: \.description) { rate in
                Text(rate.denominator == 1 ? "\(rate.numerator) fps" : rate.description)
                    .tag(rate.description).disabled(!choices.allows { $0.setRate(rate) })
            }
        }
    }

    private var encoderSettings: some View {
        Section("Encoder") {
            Picker("Encoder", selection: choices.binding(\.encoder)) {
                Text("Software x264 / x265").tag("Software").disabled(!choices.allows(\.encoder, "Software"))
                Text("Apple VideoToolbox").tag("VideoToolbox").disabled(!choices.allows(\.encoder, "VideoToolbox"))
            }
            if choices.evidence?.hardware[project.codec] == nil {
                if capabilities.checking {
                    Button("Stop hardware check") { capabilities.stop() }
                } else {
                    Button("Check VideoToolbox with FFmpeg and FFprobe") { capabilities.checkLegacyEncoder() }
                }
            } else if !choices.allows(\.encoder, "VideoToolbox") {
                Text("VideoToolbox is unavailable for this source, codec or color policy. Use Software.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Picker("Rate control", selection: $project.ffmpeg.rateControl) {
                Text("Constant quality / CRF").tag("Quality")
                Text("Target bitrate").tag("Bitrate")
            }
            .disabled(!choices.canRender || project.ffmpeg.encoder == "VideoToolbox")
            valueSlider("Quality / CRF", value: $project.ffmpeg.crf, range: 0...40, step: 1)
                .disabled(!choices.canRender || project.ffmpeg.encoder == "VideoToolbox" || project.ffmpeg.rateControl == "Bitrate")
            valueSlider("Video kb/s", value: $project.ffmpeg.bitrate, range: 250...20000, step: 250)
                .disabled(!choices.canRender || project.ffmpeg.encoder == "Software" && project.ffmpeg.rateControl != "Bitrate")
            Picker("Software preset", selection: $project.ffmpeg.preset) {
                ForEach(["ultrafast", "veryfast", "fast", "medium", "slow"], id: \.self) { Text($0) }
            }
            .disabled(!choices.canRender || project.ffmpeg.encoder == "VideoToolbox")
        }
    }

    private var sizeSettings: some View {
        Section("Size") {
            Toggle("Strip metadata", isOn: choices.binding(\.stripMetadata)).disabled(!choices.allows(\.stripMetadata, !project.ffmpeg.stripMetadata))
            Picker("Output width", selection: choices.binding(\.width)) {
                Text("Keep cropped size").tag(0).disabled(!choices.allows(\.width, 0))
                ForEach([480, 640, 720, 854, 1280, 1440, 1920, 2560, 3840], id: \.self) {
                    Text("\($0) px").tag($0).disabled(!choices.allows(\.width, $0))
                }
            }
            .disabled(!choices.allows(\.width, 480) && project.ffmpeg.width == 0)
            Picker("Scaling filter", selection: $project.ffmpeg.scaleFilter) {
                Text("Lanczos · crisp").tag("Lanczos")
                Text("Spline · smooth").tag("Spline")
                Text("Bicubic · balanced").tag("Bicubic")
                Text("Bilinear · soft").tag("Bilinear")
                Text("Area · downscaling").tag("Area")
                Text("Nearest · pixels").tag("Nearest")
            }
            .disabled(project.ffmpeg.width == 0 || !choices.canRender)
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

/// Keep cancellation outside scrollable and disabled settings, including after dismissal.
struct RenderActivity: View {
    let renderer: RenderCoordinator
    @State private var dismissed = false

    var body: some View {
        if renderer.isExporting {
            HStack(spacing: 12) {
                if renderer.progress > 0 && renderer.stage != .cleanup {
                    ProgressView(value: Double(renderer.progress)).frame(width: 48)
                } else {
                    ProgressView()
                }
                VStack(alignment: .leading) {
                    Text(renderer.cancellationRequested ? "Cancelling…" : renderer.stage.rawValue)
                        .font(.subheadline.bold())
                    HStack {
                        if renderer.cancellationRequested { Text(renderer.stage.rawValue) }
                        Text(renderer.stageStarted, style: .timer).monospacedDigit()
                        if renderer.scanBytes > 0 && !renderer.cancellationRequested {
                            Text("Report " + ByteCountFormatter.string(fromByteCount: Int64(renderer.scanBytes), countStyle: .file))
                        }
                    }.font(.caption)
                }
                Spacer()
                Button("Cancel export", role: .destructive) { renderer.cancel() }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("cancelRender")
                    .disabled(renderer.cancellationRequested || renderer.stage == .cleanup)
            }.padding(10).background(.regularMaterial)
                .onAppear { dismissed = false }
        } else if !dismissed && renderer.lastOutcome == .cancelled && renderer.status == "Export cancelled." {
            HStack {
                Text(renderer.status).accessibilityIdentifier("renderCancelled")
                Spacer()
                Button("Dismiss") { dismissed = true }
            }.padding(10).background(.regularMaterial)
        }
    }
}
