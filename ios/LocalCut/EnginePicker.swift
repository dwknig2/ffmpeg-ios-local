import SwiftUI

extension EngineProfile {
    static let rates = ["15/1", "24000/1001", "24/1", "25/1", "30000/1001", "30/1", "50/1", "60000/1001", "60/1"]
        .compactMap { MediaRatio($0) }

    var rate: MediaRatio? {
        if case let .constantRate(value) = options.timingPolicy { return value }
        return nil
    }

    var summary: String {
        if engine == "FFmpeg" && options.useCustom { return "FFmpeg · saved expert arguments" }
        let timing = rate.map { $0.description + " fps" } ?? "Original timing"
        return "\(engine) · \(codec) · \(timing) · \(options.colorPolicy.rawValue)"
    }
}

/// Advanced compatibility override in Export. Selecting a new engine cannot
/// silently choose a different clock, color policy or saved effect profile.
struct EnginePicker: View {
    let capabilities: EditorCapabilities
    @State private var proposed: EngineProfile?
    private var choices: EditorChoices { capabilities.choices }

    var body: some View {
        let current = choices.project.profile
        let other = current.engine == "Apple" ? "FFmpeg" : "Apple"
        let next = choices.destination(other)
        VStack(alignment:.leading) {
            HStack {
                Text("Processing engine")
                Spacer()
                Text(current.engine)
            }
            .accessibilityElement(children:.ignore)
            .accessibilityLabel("Processing engine")
            .accessibilityValue(current.engine)
            .accessibilityIdentifier("processingEngine")
            if let dev = choices.project.development {
                Text("Apple · video only · " + dev.mode.rawValue)
                Button("Restore Apple preset") { choices.project.development = nil }
            } else {
                Text(current.summary)
            }
            if let issue = choices.problem(next) {
                Button(other) {}.disabled(true)
                Text(issue)
                let alternatives = EngineProfile.rates.filter { rate in
                    var candidate = next
                    candidate.setRate(rate)
                    return choices.problem(candidate) == nil
                }
                if !alternatives.isEmpty {
                    Menu("Choose \(other) with constant frame rate") {
                        ForEach(alternatives, id: \.description) { rate in
                            Button(rate.description + " fps") {
                                var candidate = next
                                candidate.setRate(rate)
                                proposed = candidate
                            }
                        }
                    }
                }
                let fresh = choices.defaults(for: other)
                if choices.problem(fresh) == nil {
                    Button("Use \(other) defaults") { proposed = fresh }
                }
            } else {
                Button("Switch to " + other) {
                    if current.options == next.options && current.codec == next.codec {
                        activate(next)
                    } else {
                        proposed = next
                    }
                }
            }
        }
        .buttonStyle(.borderless)
        .disabled(choices.evidence == nil)
        .confirmationDialog("Switch processing engine?", isPresented: Binding(
            get: { proposed != nil }, set: { if !$0 { proposed = nil } }
        ), titleVisibility: .visible, presenting: proposed) { profile in
            Button("Use " + profile.engine) { activate(profile) }
            Button("Cancel", role: .cancel) {}
        } message: { profile in
            Text("\(profile.summary). This uses the destination engine’s settings. The current settings are saved for switching back. Trim and crop stay shared.")
        }
    }

    private func activate(_ profile: EngineProfile) {
        guard choices.problem(profile) == nil else { return }
        choices.project.activate(profile)
    }
}

struct CapabilityNotice: View {
    let capabilities: EditorCapabilities
    var body: some View {
        if let issue = capabilities.choices.conflict {
            HStack {
                if capabilities.checking { ProgressView() }
                Text(issue).font(.caption).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("configurationConflict")
                if capabilities.evidence == nil {
                    if capabilities.checking {
                        Button("Stop") { capabilities.stop() }
                    } else if !capabilities.needsReselection {
                        Menu("Retry") {
                            Button("Inspect with Apple") { capabilities.retry() }
                            Button("Use FFprobe compatibility inspection") { capabilities.retry(compatibility: true) }
                        }
                    }
                } else {
                    let fixes = capabilities.choices.resolutions
                    let additional = capabilities.evidence?.source.needsAdditionalEvidence == true
                    if additional || !fixes.isEmpty {
                        Menu("Resolve") {
                            if additional {
                                Button("Inspect missing details with FFprobe") { capabilities.retry(compatibility: true) }
                            }
                            ForEach(fixes.indices, id: \.self) { index in
                                Button(fixes[index].0) {
                                    let next = fixes[index].1
                                    if capabilities.choices.problem(next) == nil {
                                        capabilities.choices.project.activate(next)
                                    }
                                }
                            }
                        }
                    } else if !capabilities.choices.expert {
                        Text("Check Export or reset this engine.").font(.caption2)
                    }
                }
            }.padding(8).background(.thinMaterial)
        }
    }
}

extension EditorChoices {
    /// Recheck at assignment too, in case a picker outlives its displayed choices.
    func binding<T>(_ key: WritableKeyPath<FFmpegOptions, T>) -> Binding<T> {
        Binding(get: { project.ffmpeg[keyPath: key] }, set: { value in
            if allows(key, value) { project.ffmpeg[keyPath: key] = value }
        })
    }
}
