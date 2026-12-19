import SwiftUI

struct ColorPanel: View {
    @Bindable var project: EditingProject
    let choices: EditorChoices
    var isDisabled: Bool

    var body: some View {
        Section("Color & exposure") {
            valueSlider("Brightness", value: $project.ffmpeg.brightness, range: -0.2...0.2, step: 0.01)
            valueSlider("Contrast", value: $project.ffmpeg.contrast, range: 0.5...1.5, step: 0.01)
            valueSlider("Gamma", value: $project.ffmpeg.gamma, range: 0.7...1.5, step: 0.01)
            valueSlider("Saturation", value: $project.ffmpeg.saturation, range: 0...2, step: 0.05)
        }.disabled(isDisabled || !choices.allows(\.brightness, 0.1))
    }

    private func valueSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double) -> some View {
        VStack(alignment: .leading) {
            HStack {
                Text(title)
                Spacer()
                Text(value.wrappedValue.formatted(.number.precision(.fractionLength(0...2))))
                    .monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: value, in: range, step: step)
        }
    }
}
