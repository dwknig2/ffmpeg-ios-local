import SwiftUI

struct ColorPanel: View {
    @Bindable var project: EditingProject
    let choices: EditorChoices
    var isDisabled: Bool

    private enum Look: String, CaseIterable {
        case lift = "Lift Shadows", vivid = "Vivid", mono = "Black & White", reset = "Reset Color"

        func applying(to options: FFmpegOptions, engine: String) -> FFmpegOptions {
            var result = options
            switch self {
            case .lift:
                // Core Image uses a power, while eq uses its reciprocal.
                result.gamma = engine == "Apple" ? 0.85 : 1.18
            case .vivid:
                result.contrast = 1.08
                result.saturation = 1.2
            case .mono:
                result.saturation = 0
            case .reset:
                result.brightness = 0
                result.contrast = 1
                result.gamma = 1
                result.saturation = 1
            }
            return result
        }
    }

    @State private var pendingLook: Look?

    private func replacements(for look: Look) -> [String] {
        let old = project.ffmpeg
        let next = look.applying(to: old, engine: project.exportEngine)
        var names: [String] = []
        if old.brightness != 0 && old.brightness != next.brightness { names.append("brightness") }
        if old.contrast != 1 && old.contrast != next.contrast { names.append("contrast") }
        if old.gamma != 1 && old.gamma != next.gamma { names.append("gamma") }
        if old.saturation != 1 && old.saturation != next.saturation { names.append("saturation") }
        return names
    }

    private func apply(_ look: Look) {
        var candidate = project.profile
        candidate.options = look.applying(to: candidate.options, engine: candidate.engine)
        guard !isDisabled, candidate.options != project.ffmpeg else { return }
        project.ffmpeg = candidate.options
    }

    var body: some View {
        Section("Quick looks") {
            ForEach(Look.allCases, id: \.self) { look in
                Button(look.rawValue) {
                    if replacements(for: look).isEmpty { apply(look) }
                    else { pendingLook = look }
                }
                .disabled(isDisabled)
            }
        }
        .confirmationDialog("Replace color adjustments?", isPresented: Binding(
            get: { pendingLook != nil },
            set: { if !$0 { pendingLook = nil } }
        ), titleVisibility: .visible, presenting: pendingLook) { look in
            Button(look.rawValue) { apply(look) }
            Button("Cancel", role: .cancel) {}
        } message: { look in
            Text("This will replace \(replacements(for: look).joined(separator: ", ")). Other settings will stay unchanged.")
        }

        Section("Color & exposure") {
            valueSlider("Brightness", value: $project.ffmpeg.brightness, range: -0.2...0.2, step: 0.01)
            valueSlider("Contrast", value: $project.ffmpeg.contrast, range: 0.5...1.5, step: 0.01)
            valueSlider("Gamma", value: $project.ffmpeg.gamma, range: 0.7...1.5, step: 0.01)
            valueSlider("Saturation", value: $project.ffmpeg.saturation, range: 0...2, step: 0.05)
            Text("Slider ranges are recommended values. Finite numeric entries outside them remain editable and are checked during processing.").font(.caption2).foregroundStyle(.secondary)
        }.disabled(isDisabled)
    }

    private func valueSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double) -> some View {
        VStack(alignment: .leading) {
            HStack {
                Text(title)
                Spacer()
                TextField(title,value:Binding(get:{value.wrappedValue},set:{ n in
                    if n.isFinite && abs(n) <= 1000000 { value.wrappedValue = n }
                }),format:.number).textFieldStyle(.roundedBorder).frame(width:104)
                    .multilineTextAlignment(.trailing).monospacedDigit()
            }
            Slider(value: value, in: range, step: step)
        }
    }
}
