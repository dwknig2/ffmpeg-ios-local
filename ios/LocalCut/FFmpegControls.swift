import SwiftUI

struct FFmpegControls: View {
    @ObservedObject var model: StudioModel
    var body: some View {
        Group {
            Section("Native FFmpeg editing") {
                Picker("Encoder", selection: $model.ffmpeg.encoder) {
                    Text("Software x264 / x265").tag("Software")
                    Text("Apple VideoToolbox").tag("VideoToolbox")
                }
                DisclosureGroup("Noise & detail") {
                    Picker("Denoising", selection: $model.ffmpeg.denoise) {
                        ForEach(["Off", "HQDN3D", "NLMeans", "Temporal", "Combined"], id: \.self) { Text($0) }
                    }
                    valueSlider("Strength", value: $model.ffmpeg.strength, range: 0.5...6, step: 0.5)
                    Picker("Temporal window", selection: $model.ffmpeg.temporalWindow) {
                        Text("5 frames").tag(5); Text("9 frames").tag(9); Text("17 frames").tag(17)
                    }
                    valueSlider("Sharpen", value: $model.ffmpeg.sharpen, range: 0...1.5, step: 0.1)
                    Text("Combined uses NLMeans then temporal averaging. Check moving faces for trails. Higher strength can erase texture. NLMeans uses a minimum strength of 1.").font(.caption)
                }
                DisclosureGroup("Color & exposure") {
                    valueSlider("Brightness", value: $model.ffmpeg.brightness, range: -0.2...0.2, step: 0.01)
                    valueSlider("Contrast", value: $model.ffmpeg.contrast, range: 0.5...1.5, step: 0.01)
                    valueSlider("Gamma", value: $model.ffmpeg.gamma, range: 0.7...1.5, step: 0.01)
                    valueSlider("Saturation", value: $model.ffmpeg.saturation, range: 0...2, step: 0.05)
                }
                DisclosureGroup("Geometry & frame rate") {
                    Picker("Width", selection: $model.ffmpeg.width) {
                        Text("Keep cropped size").tag(0)
                        ForEach([480,640,854,1280,1920,3840], id: \.self) { Text("\($0) px").tag($0) }
                    }
                    Picker("Frame rate", selection: $model.ffmpeg.fps) {
                        Text("Keep original").tag(0)
                        ForEach([15,24,25,30,50,60], id: \.self) { Text("\($0) fps").tag($0) }
                    }
                    Picker("Rotate", selection: $model.ffmpeg.rotation) {
                        ForEach(["None", "90°", "180°", "270°"], id: \.self) { Text($0) }
                    }
                    Picker("Flip", selection: $model.ffmpeg.flip) {
                        ForEach(["None", "Horizontal", "Vertical", "Both"], id: \.self) { Text($0) }
                    }
                }
                DisclosureGroup("Encoding quality & speed") {
                    Picker("Rate control", selection: $model.ffmpeg.rateControl) {
                        Text("Constant quality / CRF").tag("Quality"); Text("Target bitrate").tag("Bitrate")
                    }.disabled(model.ffmpeg.encoder == "VideoToolbox")
                    valueSlider("Quality / CRF", value: $model.ffmpeg.crf, range: 0...40, step: 1)
                        .disabled(model.ffmpeg.encoder == "VideoToolbox" || model.ffmpeg.rateControl == "Bitrate")
                    valueSlider("Video kb/s", value: $model.ffmpeg.bitrate, range: 250...20000, step: 250)
                    Picker("Software preset", selection: $model.ffmpeg.preset) {
                        ForEach(["ultrafast","veryfast","fast","medium","slow"], id: \.self) { Text($0) }
                    }.disabled(model.ffmpeg.encoder == "VideoToolbox")
                    Picker("Software threads", selection: $model.ffmpeg.threads) {
                        Text("Automatic").tag(0)
                        ForEach([1,2,4,6,8], id: \.self) { Text("\($0)").tag($0) }
                    }.disabled(model.ffmpeg.encoder == "VideoToolbox")
                    Text("Lower CRF means higher quality/larger output. VideoToolbox uses bitrate. Software x265 may be slow; start with a test.").font(.caption)
                }
                DisclosureGroup("Audio") {
                    Picker("Audio", selection: $model.ffmpeg.audio) { ForEach(["Encode","Copy","Remove"], id: \.self) { Text($0) } }
                    Group {
                        Picker("Bitrate", selection: $model.ffmpeg.audioBitrate) {
                            ForEach([64,96,128,160,192,256,320], id: \.self) { Text("\($0) kb/s").tag($0) }
                        }
                        valueSlider("Gain dB", value: $model.ffmpeg.volume, range: -24...12, step: 1).disabled(model.ffmpeg.normalize)
                        Toggle("Normalize loudness (-16 LUFS)", isOn: $model.ffmpeg.normalize)
                        Text("Normalization replaces manual gain; disable it to set gain yourself.").font(.caption)
                        Picker("Channels", selection: $model.ffmpeg.channels) {
                            Text("Keep original").tag(0); Text("Mono").tag(1); Text("Stereo").tag(2)
                        }
                    }.disabled(model.ffmpeg.audio != "Encode")
                }
                Toggle("Strip metadata", isOn: $model.ffmpeg.stripMetadata)
                Button("Reset FFmpeg adjustments") { model.ffmpeg = FFmpegOptions() }
            }.disabled(model.exporting || model.inspecting || model.ffmpeg.useCustom)
            Section("Advanced FFmpeg arguments") {
                Toggle("Use custom output arguments", isOn: $model.ffmpeg.useCustom)
                if model.ffmpeg.useCustom {
                    TextEditor(text: $model.ffmpeg.custom).font(.system(.caption, design: .monospaced)).frame(minHeight: 120)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Text("Output options only. Input, trim, duration and MP4 output path are supplied automatically. Custom options override crop and all other FFmpeg controls. No shell execution.").font(.caption)
                }
                DisclosureGroup("Exact command") {
                    Text(model.commandPreview).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    Button("Copy command") { UIPasteboard.general.string = model.commandPreview }
                }
            }.disabled(model.exporting || model.inspecting)
        }
    }
    private func valueSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double) -> some View {
        VStack(alignment: .leading) {
            HStack { Text(title); Spacer(); Text(value.wrappedValue.formatted(.number.precision(.fractionLength(0...2)))).monospacedDigit().foregroundStyle(.secondary) }
            Slider(value: value, in: range, step: step)
        }
    }
}
