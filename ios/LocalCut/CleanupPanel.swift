import SwiftUI

struct CleanupPanel: View {
    @Bindable var project: EditingProject
    let choices: EditorChoices
    var exportEngine: String
    var isDisabled: Bool

    var body: some View {
        Section("Cleanup & detail") {
            Picker("Deinterlace", selection: choices.binding(\.deinterlace)) {
                Text("Off").tag("Off").disabled(!choices.allows(\.deinterlace, "Off"))
                Text("BWDIF · same frame rate").tag("BWDIF").disabled(!choices.allows(\.deinterlace, "BWDIF"))
                Text("BWDIF · double frame rate").tag("BWDIF 2x").disabled(!choices.allows(\.deinterlace, "BWDIF 2x"))
            }.disabled(!choices.allows(\.deinterlace, "BWDIF") && project.ffmpeg.deinterlace == "Off")
            if exportEngine == "FFmpeg" {
                Text("BWDIF is a motion-adaptive deinterlacer. Choose a constant output rate in Export before enabling double rate.").font(.caption)
            }
            Picker("Denoising", selection: choices.binding(\.denoise)) {
                ForEach(["Off", "HQDN3D", "NLMeans", "Temporal", "Combined"], id: \.self) { mode in
                    Text(exportEngine == "Apple" && mode == "HQDN3D" ? "Core Image noise reduction" : mode)
                        .tag(mode).disabled(!choices.allows(\.denoise, mode))
                }
            }.disabled(!choices.allows(\.denoise, "HQDN3D") && project.ffmpeg.denoise == "Off")
            valueSlider("Strength", value: $project.ffmpeg.strength, range: 0.5...6, step: 0.5)
                .disabled(project.ffmpeg.denoise == "Off")
            Picker("Temporal window", selection: $project.ffmpeg.temporalWindow) {
                Text("5 frames").tag(5)
                Text("9 frames").tag(9)
                Text("17 frames").tag(17)
            }.disabled(!["Combined", "Temporal"].contains(project.ffmpeg.denoise) || !choices.canRender)
            Toggle("Reduce block artifacts", isOn: choices.binding(\.deblock)).disabled(!choices.allows(\.deblock, !project.ffmpeg.deblock))
            Toggle("Reduce color banding", isOn: choices.binding(\.deband)).disabled(!choices.allows(\.deband, !project.ffmpeg.deband))
            Toggle("Reduce flicker", isOn: choices.binding(\.deflicker)).disabled(!choices.allows(\.deflicker, !project.ffmpeg.deflicker))
            Toggle("Stabilize camera shake", isOn: choices.binding(\.stabilize)).disabled(!choices.allows(\.stabilize, !project.ffmpeg.stabilize))
            valueSlider("Sharpen", value: $project.ffmpeg.sharpen, range: 0...1.5, step: 0.1)
                .disabled(!choices.allows(\.sharpen, 0.5))
            Text(exportEngine == "Apple"
                 ? "Apple export uses Core Image for denoising and sharpen. Deinterlacing, stabilization, and advanced cleanup remain FFmpeg-only."
                 : "The viewer previews crop, basic denoising, sharpen, and color with Core Image. Deinterlacing, stabilization, and several FFmpeg filters still need a test render; preview and export can differ slightly.")
                .font(.caption)
            Text(exportEngine == "Apple"
                 ? "Core Image denoising can use more battery and may soften detail. Start with a 10-second test."
                 : "Deinterlacing, motion analysis, and stronger denoising can take longer and use more battery; they may also soften detail. Start with a 10-second test.")
                .font(.caption)
        }.disabled(isDisabled)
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
