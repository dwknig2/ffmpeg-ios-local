import SwiftUI
import UIKit

struct FFmpegControls: View {
    enum Scope { case all, cleanup, color, audio, export }
    @Bindable var model: StudioModel
    var scope: Scope = .all

    var body: some View {
        Group {
            if scope == .all || scope == .cleanup { cleanupSection }
            if scope == .all || scope == .color { colorSection }
            if scope == .all || scope == .audio { audioSection }
            if scope == .all || scope == .export { exportSection }
        }
    }

    private var cleanupSection: some View {
        Section("Cleanup & detail") {
            Picker("Deinterlace", selection: $model.ffmpeg.deinterlace) {
                Text("Off").tag("Off")
                Text("BWDIF · same frame rate").tag("BWDIF")
                Text("BWDIF · double frame rate").tag("BWDIF 2x")
            }.disabled(model.exportEngine == "Apple")
            if model.exportEngine == "FFmpeg" {
                Text("BWDIF is a motion-adaptive deinterlacer. Choose double frame rate to preserve the motion of both fields.").font(.caption)
            }
            Picker("Denoising", selection: denoiseSelection) {
                if model.exportEngine == "Apple" {
                    Text("Off").tag("Off")
                    Text("Core Image noise reduction").tag("HQDN3D")
                } else {
                    ForEach(["Off", "HQDN3D", "NLMeans", "Temporal", "Combined"], id: \.self) { Text($0) }
                }
            }
            valueSlider("Strength", value: $model.ffmpeg.strength, range: 0.5...6, step: 0.5)
                .disabled(model.ffmpeg.denoise == "Off")
            Picker("Temporal window", selection: $model.ffmpeg.temporalWindow) { Text("5 frames").tag(5); Text("9 frames").tag(9); Text("17 frames").tag(17) }
                .disabled(model.exportEngine == "Apple")
            Toggle("Reduce block artifacts", isOn: $model.ffmpeg.deblock).disabled(model.exportEngine == "Apple")
            Toggle("Reduce color banding", isOn: $model.ffmpeg.deband).disabled(model.exportEngine == "Apple")
            Toggle("Reduce flicker", isOn: $model.ffmpeg.deflicker).disabled(model.exportEngine == "Apple")
            Toggle("Stabilize camera shake", isOn: $model.ffmpeg.stabilize).disabled(model.exportEngine == "Apple")
            valueSlider("Sharpen", value: $model.ffmpeg.sharpen, range: 0...1.5, step: 0.1)
            Text(model.exportEngine == "Apple"
                 ? "Apple export uses Core Image for denoising and sharpen. Deinterlacing, stabilization, and advanced cleanup remain FFmpeg-only."
                 : "The viewer previews crop, basic denoising, sharpen, and color with Core Image. Deinterlacing, stabilization, and several FFmpeg filters still need a test render; preview and export can differ slightly.")
                .font(.caption)
            Text(model.exportEngine == "Apple"
                 ? "Core Image denoising can use more battery and may soften detail. Start with a 10-second test."
                 : "Deinterlacing, motion analysis, and stronger denoising can take longer and use more battery; they may also soften detail. Start with a 10-second test.")
                .font(.caption)
        }.disabled(model.exporting || model.inspecting || (model.exportEngine == "FFmpeg" && model.ffmpeg.useCustom))
    }

    private var colorSection: some View {
        Section("Color & exposure") {
            valueSlider("Brightness", value: $model.ffmpeg.brightness, range: -0.2...0.2, step: 0.01)
            valueSlider("Contrast", value: $model.ffmpeg.contrast, range: 0.5...1.5, step: 0.01)
            valueSlider("Gamma", value: $model.ffmpeg.gamma, range: 0.7...1.5, step: 0.01)
            valueSlider("Saturation", value: $model.ffmpeg.saturation, range: 0...2, step: 0.05)
        }.disabled(model.exporting || model.inspecting || (model.exportEngine == "FFmpeg" && model.ffmpeg.useCustom))
    }

    private var audioSection: some View {
        Section("Audio") {
            if model.exportEngine == "Apple" {
                valueSlider("Native volume", value: nativeGainBinding, range: -24...0, step: 1)
                Text("AVAudioMix applies native volume reduction during Apple export. Use FFmpeg for amplification, loudness normalization, noise reduction, channel changes, or audio codec settings.")
                    .font(.caption)
            } else {
                Picker("Audio", selection: $model.ffmpeg.audio) { ForEach(["Encode", "Copy", "Remove"], id: \.self) { Text($0) } }
                Picker("AAC bitrate", selection: $model.ffmpeg.audioBitrate) { ForEach([64,96,128,160,192,256,320], id: \.self) { Text("\($0) kb/s").tag($0) } }.disabled(model.ffmpeg.audio != "Encode")
                valueSlider("Gain dB", value: $model.ffmpeg.volume, range: -24...12, step: 1).disabled(model.ffmpeg.audio != "Encode" || model.ffmpeg.normalize)
                Toggle("Normalize loudness (-16 LUFS)", isOn: $model.ffmpeg.normalize).disabled(model.ffmpeg.audio != "Encode")
                Toggle("Reduce background noise", isOn: $model.ffmpeg.audioDenoise).disabled(model.ffmpeg.audio != "Encode")
                valueSlider("Noise reduction (dB)", value: $model.ffmpeg.audioNoiseReduction, range: 6...24, step: 1).disabled(model.ffmpeg.audio != "Encode" || !model.ffmpeg.audioDenoise)
                Picker("Channels", selection: $model.ffmpeg.channels) { Text("Original").tag(0); Text("Mono").tag(1); Text("Stereo").tag(2) }.disabled(model.ffmpeg.audio != "Encode")
                Text("Noise reduction can remove hiss but may affect music or speech texture. Normalization replaces manual gain.").font(.caption)
            }
        }.disabled(model.exporting || model.inspecting || (model.exportEngine == "FFmpeg" && model.ffmpeg.useCustom))
    }

    private var exportSection: some View {
        Group {
            Section("Encoder") {
                Picker("Encoder", selection: $model.ffmpeg.encoder) { Text("Software x264 / x265").tag("Software"); Text("Apple VideoToolbox").tag("VideoToolbox") }
                Picker("Rate control", selection: $model.ffmpeg.rateControl) { Text("Constant quality / CRF").tag("Quality"); Text("Target bitrate").tag("Bitrate") }.disabled(model.ffmpeg.encoder == "VideoToolbox")
                valueSlider("Quality / CRF", value: $model.ffmpeg.crf, range: 0...40, step: 1).disabled(model.ffmpeg.encoder == "VideoToolbox" || model.ffmpeg.rateControl == "Bitrate")
                valueSlider("Video kb/s", value: $model.ffmpeg.bitrate, range: 250...20000, step: 250)
                Picker("Software preset", selection: $model.ffmpeg.preset) { ForEach(["ultrafast","veryfast","fast","medium","slow"], id: \.self) { Text($0) } }.disabled(model.ffmpeg.encoder == "VideoToolbox")
            }.disabled(model.exporting || model.inspecting || (model.exportEngine == "FFmpeg" && model.ffmpeg.useCustom))
            Section("Size & frame rate") {
                Picker("Output width", selection: $model.ffmpeg.width) { Text("Keep cropped size").tag(0); ForEach([480,640,720,854,1280,1440,1920,2560,3840], id: \.self) { Text("\($0) px").tag($0) } }
                Picker("Scaling filter", selection: $model.ffmpeg.scaleFilter) {
                    Text("Lanczos · crisp").tag("Lanczos")
                    Text("Spline · smooth").tag("Spline")
                    Text("Bicubic · balanced").tag("Bicubic")
                    Text("Bilinear · soft").tag("Bilinear")
                    Text("Area · downscaling").tag("Area")
                    Text("Nearest · pixels").tag("Nearest")
                }
                Text("Resize preserves aspect ratio. Upscaling adds pixels but cannot recover detail that is not in the source; these are resampling filters, not AI super-resolution.").font(.caption)
                Picker("Frame rate", selection: $model.ffmpeg.fps) { Text("Keep original").tag(0); ForEach([15,24,25,30,50,60], id: \.self) { Text("\($0) fps").tag($0) } }
                Toggle("Strip metadata", isOn: $model.ffmpeg.stripMetadata)
            }.disabled(model.exporting || model.inspecting || (model.exportEngine == "FFmpeg" && model.ffmpeg.useCustom))
        }
    }

    private func valueSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double) -> some View {
        VStack(alignment: .leading) {
            HStack { Text(title); Spacer(); Text(value.wrappedValue.formatted(.number.precision(.fractionLength(0...2)))).monospacedDigit().foregroundStyle(.secondary) }
            Slider(value: value, in: range, step: step)
        }
    }

    private var denoiseSelection: Binding<String> {
        Binding(
            get: { model.exportEngine == "Apple" && model.ffmpeg.denoise != "Off" ? "HQDN3D" : model.ffmpeg.denoise },
            set: { model.ffmpeg.denoise = $0 }
        )
    }

    private var nativeGainBinding: Binding<Double> {
        Binding(
            get: { min(0, max(-24, model.ffmpeg.volume)) },
            set: { model.ffmpeg.volume = min(0, $0) }
        )
    }
}

struct AdvancedFFmpegControls: View {
    @Bindable var model: StudioModel

    var body: some View {
        Section("Advanced FFmpeg") {
            if model.exportEngine != "FFmpeg" {
                Text("Select FFmpeg to apply custom arguments. Diagnostics remain available here.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Toggle("Use custom output arguments", isOn: $model.ffmpeg.useCustom)
                .disabled(model.exportEngine != "FFmpeg" || model.exporting || model.inspecting)
            if model.ffmpeg.useCustom {
                TextEditor(text: $model.ffmpeg.custom)
                    .font(.system(.caption, design: .monospaced))
                    .frame(minHeight: 120)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .disabled(model.exportEngine != "FFmpeg" || model.exporting || model.inspecting)
                Text("Output options only. Input, trim, duration and MP4 output path are supplied automatically.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            DisclosureGroup("FFmpeg command (when selected)") {
                Text(model.commandPreview).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                Button("Copy command") { UIPasteboard.general.string = model.commandPreview }
            }
            Button {
                Task { await model.inspectFFmpeg() }
            } label: {
                if model.inspecting { Label("Inspecting…", systemImage: "hourglass") }
                else { Label("Inspect filters & encoders", systemImage: "list.bullet.rectangle") }
            }
            .disabled(model.exporting || model.inspecting)
            if !model.engineLog.isEmpty {
                DisclosureGroup("Engine log") {
                    Text(model.engineLog).font(.system(.caption2, design: .monospaced)).textSelection(.enabled)
                    Button("Copy log") { UIPasteboard.general.string = model.engineLog }
                }
            }
        }
    }
}
