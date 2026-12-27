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
            Group {
                Button("Switch to " + other) {
                    if choices.project.development == nil && current.options == next.options && current.codec == next.codec {
                        activate(next)
                    } else {
                        proposed = next
                    }
                }
            }
        }
        .buttonStyle(.borderless)
        .confirmationDialog("Switch processing engine?", isPresented: Binding(
            get: { proposed != nil }, set: { if !$0 { proposed = nil } }
        ), titleVisibility: .visible, presenting: proposed) { profile in
            Button("Use " + profile.engine) { activate(profile) }
            Button("Cancel", role: .cancel) {}
        } message: { profile in
            Text("\(profile.summary). This uses the destination engine’s settings. Standard settings are parked. A video-only writer override ends. Undo restores the previous recipe. Trim and crop stay shared.")
        }
    }

    private func activate(_ profile: EngineProfile) {
        choices.project.activate(profile)
    }
}

struct CapabilityNotice: View {
    let capabilities: EditorCapabilities
    var body: some View {
        if capabilities.checking {
            HStack {
                ProgressView()
                Text("Inspecting original · editing available").font(.caption)
                Button("Stop") { capabilities.stop() }
            }
        } else if capabilities.evidence == nil {
            HStack {
                Text(capabilities.status).font(.caption)
                Button("Retry inspection") { capabilities.retry() }
                Button("Compatibility scan") { capabilities.retry(compatibility:true) }
            }
        }
    }
}

extension EditorChoices {
    /// Draft mutations never require an executable export plan.
    func binding<T>(_ key: WritableKeyPath<FFmpegOptions, T>) -> Binding<T> {
        Binding(get: { project.ffmpeg[keyPath: key] }, set: { value in
            project.ffmpeg[keyPath: key] = value
        })
    }
}
