import SwiftUI

struct CleanupPanel: View {
    @Bindable var project: EditingProject
    var exportEngine: String
    var isDisabled: Bool

    var body: some View {
        Section("Cleanup & detail") {
            Picker("Deinterlace", selection: $project.ffmpeg.deinterlace) {
                Text("Off").tag("Off")
                Text("BWDIF · same frame rate").tag("BWDIF")
                Text("BWDIF · double frame rate").tag("BWDIF 2x")
            }.disabled(exportEngine == "Apple")
            if exportEngine == "FFmpeg" {
                Text("BWDIF is a motion-adaptive deinterlacer. Choose double frame rate to preserve the motion of both fields.").font(.caption)
            }
            Picker("Denoising", selection: denoiseSelection) {
                if exportEngine == "Apple" {
                    Text("Off").tag("Off")
                    Text("Core Image noise reduction").tag("HQDN3D")
                    if !["Off", "HQDN3D"].contains(project.ffmpeg.denoise) {
                        Text("\(project.ffmpeg.denoise) requires FFmpeg").tag(project.ffmpeg.denoise)
                    }
                } else {
                    ForEach(["Off", "HQDN3D", "NLMeans", "Temporal", "Combined"], id: \.self) { Text($0) }
                }
            }
            valueSlider("Strength", value: $project.ffmpeg.strength, range: 0.5...6, step: 0.5)
                .disabled(project.ffmpeg.denoise == "Off")
            Picker("Temporal window", selection: $project.ffmpeg.temporalWindow) {
                Text("5 frames").tag(5)
                Text("9 frames").tag(9)
                Text("17 frames").tag(17)
            }.disabled(exportEngine == "Apple")
            Toggle("Reduce block artifacts", isOn: $project.ffmpeg.deblock).disabled(exportEngine == "Apple")
            Toggle("Reduce color banding", isOn: $project.ffmpeg.deband).disabled(exportEngine == "Apple")
            Toggle("Reduce flicker", isOn: $project.ffmpeg.deflicker).disabled(exportEngine == "Apple")
            Toggle("Stabilize camera shake", isOn: $project.ffmpeg.stabilize).disabled(exportEngine == "Apple")
            valueSlider("Sharpen", value: $project.ffmpeg.sharpen, range: 0...1.5, step: 0.1)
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

    private var denoiseSelection: Binding<String> {
        Binding(
            get: { project.ffmpeg.denoise },
            set: { project.ffmpeg.denoise = $0 }
        )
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
