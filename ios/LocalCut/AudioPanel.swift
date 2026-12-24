import SwiftUI

struct AudioPanel: View {
    @Bindable var project: EditingProject
    let choices: EditorChoices
    let exportEngine: String
    let isDisabled: Bool

    var body: some View {
        Section("Audio") {
            if exportEngine == "Apple" {
                valueSlider("Native volume", value: nativeGainBinding, range: -24...0, step: 1)
                Text("AVAudioMix applies native volume reduction during Apple export. Use FFmpeg for amplification, loudness normalization, noise reduction, channel changes, or audio codec settings.")
                    .font(.caption)
            } else {
                Picker("Audio", selection: choices.binding(\.audio)) {
                    ForEach(["Encode", "Copy", "Remove"], id: \.self) { Text($0) }
                }
                Picker("AAC bitrate", selection: $project.ffmpeg.audioBitrate) {
                    ForEach([64, 96, 128, 160, 192, 256, 320], id: \.self) { Text("\($0) kb/s").tag($0) }
                }
                .disabled(project.ffmpeg.audio != "Encode")
                valueSlider("Gain dB", value: $project.ffmpeg.volume, range: -24...12, step: 1)
                    .disabled(project.ffmpeg.audio != "Encode" || project.ffmpeg.normalize)
                Toggle("Normalize loudness (-16 LUFS)", isOn: $project.ffmpeg.normalize)
                    .disabled(project.ffmpeg.audio != "Encode")
                Toggle("Reduce background noise", isOn: $project.ffmpeg.audioDenoise)
                    .disabled(project.ffmpeg.audio != "Encode")
                valueSlider("Noise reduction (dB)", value: $project.ffmpeg.audioNoiseReduction, range: 6...24, step: 1)
                    .disabled(project.ffmpeg.audio != "Encode" || !project.ffmpeg.audioDenoise)
                Picker("Channels", selection: $project.ffmpeg.channels) {
                    Text("Original").tag(0)
                    Text("Mono").tag(1)
                    Text("Stereo").tag(2)
                }
                .disabled(project.ffmpeg.audio != "Encode")
                Text("Noise reduction can remove hiss but may affect music or speech texture. Normalization replaces manual gain.")
                    .font(.caption)
            }
        }
        .disabled(isDisabled)
    }

    private func valueSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double) -> some View {
        VStack(alignment: .leading) {
            HStack {
                Text(title)
                Spacer()
                TextField(title,value:Binding(get:{value.wrappedValue},set:{ n in
                    if n.isFinite && range.contains(n) { value.wrappedValue = n }
                }),format:.number).textFieldStyle(.roundedBorder).frame(width:104)
                    .multilineTextAlignment(.trailing).monospacedDigit()
            }
            Slider(value: value, in: range, step: step)
        }
    }

    private var nativeGainBinding: Binding<Double> {
        Binding(
            get: { min(0, max(-24, project.ffmpeg.volume)) },
            set: { project.ffmpeg.volume = min(0, $0) }
        )
    }
}
