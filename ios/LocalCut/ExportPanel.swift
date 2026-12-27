import SwiftUI

struct ExportPanel: View {
    @Bindable var renderer: RenderCoordinator
    let capabilities: EditorCapabilities
    let project: EditingProject
    let choices: EditorChoices
    let ffmpegSettingsDisabled: Bool
    @State private var planMessage:String?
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
        }.disabled(isExporting)
        if project.development == nil {
            ExportSettings(capabilities: capabilities, project: project, choices: choices,
                           ffmpegSettingsDisabled: ffmpegSettingsDisabled)
                .disabled(isExporting)
        }
        Section("Render") {
            Text("Files → Local Cut → Exports · \(max(0,project.end-project.start).formatted()) s selected")
                .font(.caption).foregroundStyle(.secondary)
                .onChange(of:project.document()) { planMessage = nil }
            if isExporting || renderer.isInspecting {
                ProgressView(value:Double(renderer.progress))
                Button("Cancel processing",role:.destructive) { renderer.cancel() }.buttonStyle(.bordered)
            }
            if !isExporting {
                if project.development == nil || project.development?.rate != nil || project.duration <= 10 {
                    Button("Render sample · " + min(10,max(0,project.end-project.start)).formatted() + " s · " + renderer.sampleValidation.rawValue,action:onTestRender)
                        .buttonStyle(.bordered).disabled(!canRender)
                }
                Button("Export selected range", action: onExport).buttonStyle(.borderedProminent)
                    .accessibilityHint("Run " + renderer.finalValidation.rawValue + " validation and save in Exports").disabled(!canRender)
            }
            if choices.evidence == nil { CapabilityNotice(capabilities:capabilities) }
            if project.exportEngine == "Apple", choices.evidence?.source.video?.range.value == "pc" {
                Text("Full range · preservation is experimental. A changed output range fails validation. For an explicit conversion use Output color or the video-only range writer above.").font(.caption)
            }
            if let issue = planMessage {
                Text(issue).foregroundStyle(.orange)
            } else if project.development != nil {
                Text("Experimental · NativeArtifactValidator · AVAssetReader").font(.caption)
            } else if let source = choices.evidence?.source {
                let native = NativeArtifactValidator.supports(source: source, engine: project.exportEngine, codec: project.codec)
                let candidate = native && project.codec == "HEVC" && HEVCQualification.matches(source) && project.profile.rate == nil
                Text(candidate ? "Qualified · " + HEVCQualification.provider :
                    native ? "Output validation uses Apple frameworks." :
                    project.exportEngine == "Apple" ? "Native validation coverage is incomplete; an attempted Apple output will remain unpublished." : "Compatibility validation uses FFprobe and FFmpeg.")
                    .font(.caption)
            }
            Button("Check export plan") {
                do {
                    guard let evidence = choices.evidence else { planMessage = choices.pending; return }
                    let plan = try evidence.plan(RenderJob.Recipe(project:project))
                    planMessage = "Resolved · " + plan.target.rawValue + " · " + (plan.appleRate?.description ?? String(describing:plan.timing)) + " · " + plan.diagnostics.joined(separator:" · ")
                } catch { planMessage = error.localizedDescription }
            }.buttonStyle(.bordered)
            Text(status).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
        }
        Section("Verification") {
            Picker("Sample",selection:$renderer.sampleValidation) {
                ForEach(ValidationDepth.allCases,id:\.self) { Text($0.rawValue.capitalized).tag($0) }
            }
            Picker("Final export",selection:$renderer.finalValidation) {
                ForEach(ValidationDepth.allCases,id:\.self) { Text($0.rawValue.capitalized).tag($0) }
            }
            Text("Quick samples three video positions. Standard decodes the output. Exhaustive also fingerprints the source. Color trials, legacy validation, motion manifests and variable preset clocks use at least Standard.").font(.caption).foregroundStyle(.secondary)
            if renderer.completedArtifact != nil {
                Button("Audit last export · exhaustive") { renderer.auditPublished() }
                    .buttonStyle(.bordered).disabled(isExporting || renderer.isInspecting)
            }
        }
        if let source = choices.evidence?.source, let video = source.video {
            Section("Original recording · timing and color") {
                Text("Average \(video.averageRate.label) · nominal \(video.nominalRate.label) fps · \(video.decoded?.classification.rawValue ?? "unknown")")
                Text("Original range \(video.range.label) · decoded \(video.decodedPixelFormat ?? "unknown") · \(video.primaries.label)")
                Text("Selection " + source.selection.generation.uuidString + " · " + String(source.revision.bytes) + " bytes")
                Text("Requested " + (project.development.map { $0.rate?.description ?? "original" } ?? project.profile.rate?.description ?? "original"))
            }.font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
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
            Group {
                Picker("Codec", selection: Binding(get: { project.codec }, set: { value in
                    project.codec = value
                })) {
                    ForEach(["HEVC", "H.264"], id: \.self) { codec in
                        Text(codec).tag(codec)
                    }
                }
                ratePicker
                Picker("Output color", selection: choices.binding(\.colorPolicy)) {
                    ForEach(OutputColorPolicy.allCases, id: \.self) { value in
                        Text(value.rawValue).tag(value)
                    }
                }
            }
            if project.exportEngine == "Apple" {
                if project.codec == "HEVC", let source = choices.evidence?.source, HEVCQualification.matches(source) {
                    Text("HEVC Main reference · silent, upright, unchanged. Other combinations experimental.").font(.caption)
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
                project.ffmpeg = next.options
            }
        )) {
            Text("Keep original").tag("")
            ForEach(rates, id: \.description) { rate in
                Text(rate.denominator == 1 ? "\(rate.numerator) fps" : rate.description)
                    .tag(rate.description)
            }
        }
    }

    private var encoderSettings: some View {
        Section("Encoder") {
            Picker("Encoder", selection: choices.binding(\.encoder)) {
                Text("Software x264 / x265").tag("Software")
                Text("Apple VideoToolbox").tag("VideoToolbox")
            }
            if choices.evidence?.hardware[project.codec] == nil {
                if capabilities.checking {
                    Button("Stop hardware check") { capabilities.stop() }
                } else {
                    Button("Check VideoToolbox with FFmpeg and FFprobe") { capabilities.checkLegacyEncoder() }
                }
            } else if choices.evidence?.hardware[project.codec]?.supportsLimited709 != true {
                Text("VideoToolbox is unavailable for this source, codec or color policy. Use Software.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Picker("Rate control", selection: $project.ffmpeg.rateControl) {
                Text("Constant quality / CRF").tag("Quality")
                Text("Target bitrate").tag("Bitrate")
            }
            valueSlider("Quality / CRF", value: $project.ffmpeg.crf, range: 0...40, step: 1)
            valueSlider("Video kb/s", value: $project.ffmpeg.bitrate, range: 250...20000, step: 250)
            Picker("Software preset", selection: $project.ffmpeg.preset) {
                ForEach(["ultrafast", "veryfast", "fast", "medium", "slow"], id: \.self) { Text($0) }
            }
        }
    }

    private var sizeSettings: some View {
        Section("Size") {
            Toggle("Strip metadata", isOn: choices.binding(\.stripMetadata))
            Picker("Output width", selection: choices.binding(\.width)) {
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
                TextField(title,value:Binding(get:{value.wrappedValue},set:{ number in
                    if number.isFinite { value.wrappedValue = number }
                }),format:.number).textFieldStyle(.roundedBorder).frame(width:112).multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: range, step: step)
            Text("Slider range is a starting point. Numeric entry accepts other finite values for execution testing.").font(.caption2).foregroundStyle(.secondary)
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
