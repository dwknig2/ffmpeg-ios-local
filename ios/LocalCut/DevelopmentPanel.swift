import SwiftUI

/// The editor may try an unqualified configuration. Its output must still
/// satisfy the frozen contract. Never change mode based on an encoder result.
struct DevelopmentSettings: Equatable, Codable, Sendable {
    enum Mode: String, Codable, CaseIterable, Sendable {
        case quality = "AVC · quality tier"
        case bitrate = "AVC · average bitrate"
        case main10 = "HEVC Main10 · SDR"
        case pq = "HEVC Main10 · PQ"
        case hlg = "HEVC Main10 · HLG"
        case copy = "AVC · copy full range"
        case limited = "AVC · full to limited"
        case tone = "PQ to SDR · Reinhard"
        case diagnostic = "AVC · known range failure"
    }

    var mode: Mode = .quality
    var quality: WriterTrial.Quality = .balanced
    var kbps = "4000"
    var rate: MediaRatio?
    var motion = MotionSettings()
    var outputWidth: Int?
    var keyInterval: Int?
    var allowReordering:Bool?

    var control: WriterTrial.Control {
        let bits = Int(kbps).flatMap { (64...80_000).contains($0) ? $0 * 1000 : nil } ?? 0
        switch mode {
        case .quality: return .quality(quality)
        case .bitrate: return .averageBitrate(bits)
        case .main10: return .color(.main10, bits)
        case .pq: return .color(.pq, bits)
        case .hlg: return .color(.hlg, bits)
        case .copy: return .copyFullRange
        case .limited: return .color(.limited, bits)
        case .tone: return .color(.tone, bits)
        case .diagnostic: return .color(.full, bits)
        }
    }
}

extension MediaRatio {
    var writerGrid:Bool {
        numerator > 0 && denominator > 0 && numerator <= Int32.max && denominator <= Int32.max &&
            numerator >= denominator && numerator <= 240 * denominator
    }
}

struct DevelopmentPanel: View {
    @State private var planMessage:String?
    @State private var customGrid = ""
    @State private var gridError = ""
    @Bindable var project: EditingProject
    let capabilities: EditorCapabilities
    @Environment(\.dismiss) private var dismiss
    @State private var start = ""
    @State private var end = ""
    @State private var trimIssue = ""

    private var settings: Binding<DevelopmentSettings> {
        Binding(get: { project.development ?? DevelopmentSettings() },
                set: { project.development = $0 })
    }

    private func thresholds(_ current:MotionSettings) -> some View {
        Section {
            Stepper("Cut luma delta · \(current.cutLimit ?? 58)",value:Binding(
                get:{current.cutLimit ?? 58},set:{project.development?.motion.cutLimit = $0}),in:1...255)
            if current.method == .adaptive {
                Stepper("Confidence floor · \(current.confidencePercent ?? 35)%",value:Binding(
                    get:{current.confidencePercent ?? 35},set:{project.development?.motion.confidencePercent = $0}),in:0...100)
                Stepper("Occlusion delta · \(current.occlusionLimit ?? 36)",value:Binding(
                    get:{current.occlusionLimit ?? 36},set:{project.development?.motion.occlusionLimit = $0}),in:0...255)
            }
            Button("Reset motion thresholds") {
                project.development?.motion = MotionSettings(method:current.method,gapMS:current.gapMS)
            }
        }
    }

    var body: some View {
        Form {
            if let current = project.development {
                Section("Experimental · video only") {
                    Picker("Writer", selection: settings.mode) {
                        ForEach(DevelopmentSettings.Mode.allCases, id: \.rawValue) { Text($0.rawValue).tag($0) }
                    }.accessibilityIdentifier("nativeWriter")
                    if current.mode == .quality {
                        Picker("Quality", selection: settings.quality) {
                            Text("Compact").tag(WriterTrial.Quality.compact)
                            Text("Balanced").tag(WriterTrial.Quality.balanced)
                            Text("Detail").tag(WriterTrial.Quality.detail)
                        }
                        Text("AVC target budgets of 0.08, 0.20 or 0.50 bits per pixel per frame, with a 64 kbit/s minimum. Visual quality varies.").font(.caption)
                    } else if current.mode != .copy {
                        LabeledContent("Target kbit/s") {
                            TextField("64–80000", text: settings.kbps).keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    if current.mode == .diagnostic {
                        Text("Known failure. VideoToolbox may return limited range. Validation rejects this change and saves a report.").foregroundStyle(.orange)
                    } else if current.mode == .tone {
                        Text("Explicit conversion from PQ Main10 to 8-bit limited Rec.709 AVC. Scalar 1000-nit Reinhard, potentially slow.")
                    } else if current.mode == .limited {
                        Text("Explicitly rescale full-range AVC to limited Rec.709. This changes pixel values.")
                    } else if current.mode == .copy {
                        Text("Remux full-range AVC without re-encoding. No bitrate or quality change.")
                    }
                    Text("Video only. Limited AVC supports native adjustments and the effect stack. Use upright video with zero start. Main10 and range modes require the entire constant-rate clip without supplemental HDR metadata.").font(.caption)
                }
                Section("Timing") {
                    Picker("Presentation", selection: Binding(
                        get: { current.rate?.description ?? "" },
                        set: { project.development?.rate = MediaRatio($0) }
                    )) {
                        Text("Preserve timestamps").tag("")
                        ForEach(EngineProfile.rates, id: \.description) { Text("CFR " + $0.description).tag($0.description) }
                        if let grid = current.rate, !EngineProfile.rates.contains(grid) {
                            Text("CFR " + grid.description).tag(grid.description)
                        }
                    }.accessibilityIdentifier("presentationGrid")
                    if current.control.experiment == nil {
                        HStack {
                            TextField("Custom CFR · 48/1",text:$customGrid)
                            Button("Set CFR") {
                                guard let grid = MediaRatio(customGrid), grid.writerGrid else {
                                    gridError = "Enter numerator/denominator, 1–240 fps."
                                    return
                                }
                                project.development?.rate = grid
                                gridError = ""
                            }
                        }
                        if !gridError.isEmpty { Text(gridError) }
                    }
                    if current.rate == nil && current.motion.method != .duplicate {
                        Button("Clear interpolation and preserve timestamps") {
                            project.development?.motion = MotionSettings()
                        }
                    }
                    if current.rate != nil {
                        Picker("Between captures", selection: settings.motion.method) {
                            ForEach(MotionMethod.allCases, id: \.rawValue) { Text($0.rawValue).tag($0) }
                        }.accessibilityIdentifier("motionMethod")
                        if current.motion.method != .duplicate {
                            Stepper("Maximum gap · \(current.motion.gapMS) ms", value: settings.motion.gapMS, in: 25...500, step: 5)
                            thresholds(current.motion)
                            Text("Experimental. Cuts, long gaps and the final tail hold the preceding capture. Adaptive checks forward and reverse block matches. Vision uses Metal and MPS. No automatic processor substitution.").font(.caption)
                        }
                    }
                    Text("Preservation keeps original positions across the whole source. An explicit rate samples a new grid without changing speed. Interpolation creates intermediate pictures only between captures.").font(.caption)
                    Text(MotionMethod.capabilities).font(.caption)
                    MotionBenchPanel()
                    if current.control.experiment == nil {
                        Picker("Lanczos width",selection:settings.outputWidth) {
                            Text("Original").tag(Int?.none)
                            ForEach([320,480,640,720,960,1280,1920,2560,3840],id:\.self) { w in
                                Text("\(w) px").tag(Optional(w))
                            }
                        }
                        Toggle("Allow encoder frame reordering",isOn:Binding(
                            get:{current.allowReordering ?? false},set:{project.development?.allowReordering = $0}))
                        Picker("Maximum keyframe interval",selection:settings.keyInterval) {
                            Text("Encoder default").tag(Int?.none)
                            ForEach([1,12,24,30,60,120,240],id:\.self) { n in
                                Text("\(n) frames").tag(Optional(n))
                            }
                        }
                        Text("The encoder can insert earlier keyframes. Output height follows the source aspect, rounded to even pixels.").font(.caption)
                    } else if current.outputWidth != nil || current.keyInterval != nil || current.allowReordering == true {
                        Button("Clear AVC size and frame overrides") {
                            project.development?.outputWidth = nil
                            project.development?.keyInterval = nil
                            project.development?.allowReordering = nil
                        }
                    }
                    TextField("Start seconds", text: $start).keyboardType(.decimalPad)
                    TextField("End seconds", text: $end).keyboardType(.decimalPad)
                    Button("Apply trim in seconds") {
                        guard let a = Double(start.replacingOccurrences(of: ",", with: ".")),
                              let b = Double(end.replacingOccurrences(of: ",", with: ".")),
                              FrameGeometry.validRange(start: a, end: b, duration: project.duration) else {
                            trimIssue = "Enter a valid range within this recording."
                            return
                        }
                        project.setTrim(start: a, end: b)
                        trimIssue = ""
                    }
                    Button("Restore full duration") {
                        project.setTrim(start: 0, end: project.duration)
                        syncTrim()
                    }
                    if !trimIssue.isEmpty { Text(trimIssue).foregroundStyle(.orange) }
                    Text("Applied range · \(String(project.start)) to \(String(project.end)) seconds").font(.caption)
                }
                Section("Execution plan") {
                    if let issue = planMessage {
                        Text(issue).foregroundStyle(.orange)
                    } else {
                        Button("Ready for native validation · check plan") { planMessage = capabilities.choices.conflict ?? "Plan resolved" }
                    }
                    Button("Return to Export") { dismiss() }
                    Button("Disable writer overrides") { project.development = nil }
                }
            } else {
                Section("Developer mode") {
                    Text("Qualified · Apple H.264 and HEVC Main presets within their accepted scopes.")
                    Text("Experimental · override the Apple preset with a video-only writer. This selects Apple, removes audio and initially requests limited Rec.709 AVC at balanced quality. Select a different writer for HDR or full range.")
                    Text("Writer settings last until reset, source or engine change. The original stays untouched. Applied trim edits remain in the recipe.")
                    Button("Use Apple video only") {
                        let next = capabilities.choices.destination("Apple")
                        if project.exportEngine != "Apple" { project.activate(next) }
                        project.development = DevelopmentSettings(rate: next.rate)
                        syncTrim()
                    }.accessibilityIdentifier("enableNativeWriter")
                }
            }
            Section("Unimplemented in the native writer") {
                Text("Input-rate reinterpretation replaces timestamps and is separate from interpolation. Retaining audio, rotated input, dynamic HDR and ML restoration are unavailable here.")
            }
        }
        .onChange(of:project.development) { planMessage = nil }
        .navigationTitle("Output settings")
        .onAppear { syncTrim() }
    }

    private func syncTrim() {
        start = String(project.start)
        end = String(project.end)
        trimIssue = ""
    }
}
