import SwiftUI

struct CaptionsPanel: View {
    @Bindable var captions: CaptionStore
    let canGenerate: Bool
    let onGenerate: () -> Void

    var body: some View {
        Form {
            Section("Native transcription") {
                if #available(iOS 26.0, *) {
                    Text("Apple Speech transcribes locally using the device language. The first use may download its speech model.")
                        .font(.caption).foregroundStyle(.secondary)
                    if captions.isGenerating {
                        ProgressView().accessibilityLabel("Generating captions")
                        Button("Cancel transcription", role: .destructive) { captions.cancelGeneration() }
                    } else {
                        Button(action: onGenerate) {
                            Label(captions.cues.isEmpty ? "Generate captions" : "Regenerate captions", systemImage: "waveform.badge.mic")
                        }
                        .disabled(!canGenerate)
                    }
                } else {
                    Text("On-device transcription requires iOS 26 or later.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text(captions.status).font(.caption).foregroundStyle(.secondary)
            }

            if !captions.cues.isEmpty {
                Section("Review · \(captions.cues.count) cues") {
                    ForEach(captions.cues) { cue in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("\(PlaybackController.timestamp(cue.start)) – \(PlaybackController.timestamp(cue.end))")
                                    .font(.caption.monospacedDigit()).foregroundStyle(.mint)
                                Spacer()
                                Button(role: .destructive) { captions.remove(cue.id) } label: {
                                    Image(systemName: "trash").font(.caption)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Delete caption cue")
                            }
                            TextField("Caption text", text: Binding(
                                get: { captions.cues.first(where: { $0.id == cue.id })?.text ?? "" },
                                set: { captions.updateText($0, for: cue.id) }
                            ), axis: .vertical)
                            .lineLimit(2...5)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }

            Section("Subtitle file") {
                Button { captions.exportSRT() } label: {
                    Label("Export SRT", systemImage: "doc.text")
                }
                .disabled(captions.cues.isEmpty)
                if let shareURL = captions.shareURL {
                    ShareLink(item: shareURL) { Label("Share or save SRT", systemImage: "square.and.arrow.up") }
                }
                Text("SRT files are saved in Files → Local Cut → Exports.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
