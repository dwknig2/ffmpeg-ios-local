import SwiftUI

struct SourceDetails: View {
    let store: MediaLibraryStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let source = store.sourceDescriptor {
                    Section("Original recording") {
                        LabeledContent("Container", value: source.format.label)
                        LabeledContent("Duration (s)", value: source.duration.label)
                        LabeledContent("Start (s)", value: source.start.label)
                        Text(source.isNative ? "Apple inspection · compressed samples and decoded presentation timing. Missing tags stay unknown." : "Rates are reported by FFprobe. Cadence uses up to 512 packets across all streams. Missing tags remain unknown.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    ForEach(source.streams, id: \.index) { stream in
                        Section("Stream \(stream.index) · \(stream.kind.label)") {
                            LabeledContent("Codec", value: stream.codec.label)
                            LabeledContent("Profile", value: stream.profile.label)
                            LabeledContent("Time base", value: stream.timeBase.label)
                            LabeledContent("Start (ticks)", value: stream.startPTS.label)
                            LabeledContent("Duration (ticks)", value: stream.durationTicks.label)
                            if let decoded = stream.decoded {
                                if let id = stream.trackID { LabeledContent("Track ID", value: String(id)) }
                                LabeledContent("First compressed DTS", value: stream.timing.firstDTS.map { String($0) } ?? "Unknown")
                                LabeledContent("Compressed samples", value: String(stream.timing.count))
                                LabeledContent("Decoded buffers", value: String(decoded.count))
                                LabeledContent("First decoded PTS", value: decoded.firstPTS.map { String($0) } ?? "Unknown")
                                if let pixel = stream.decodedPixelFormat {
                                    LabeledContent("Decoder output", value: pixel)
                                    if let tags = stream.decodedColor {
                                        LabeledContent("Decoded tags", value: tags.keys.sorted().compactMap { tags[$0] }.joined(separator: " · "))
                                    }
                                    LabeledContent("Rotation (°)", value: stream.rotation.label)
                                }
                            }
                            if stream.kind.value == "video" {
                                video(stream)
                            } else if stream.kind.value == "audio" {
                                LabeledContent("Sample rate (Hz)", value: stream.sampleRate.label)
                                LabeledContent("Channels", value: stream.channels.label)
                                LabeledContent("Layout", value: stream.layout.label)
                            }
                        }
                    }
                } else {
                    Text(store.inspectionStatus)
                }
                if let proxy = store.proxyDescriptor {
                    Section("Compatibility preview") {
                        LabeledContent("Dimensions", value: "\(proxy.metadata.width) × \(proxy.metadata.height)")
                        Text("Proxy trim positions are approximate. Frame accuracy is unavailable without an original-time mapping.")
                        LabeledContent("Proxy duration (s)", value: String(proxy.metadata.duration))
                        Text("Trim timing is approximate. Export reads the original recording.")
                    }
                }
            }
            .navigationTitle("Stream details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }

    @ViewBuilder
    private func video(_ stream: SourceDescriptor.Stream) -> some View {
        LabeledContent("Encoded size", value: "\(stream.width.label) × \(stream.height.label)")
        LabeledContent("Pixel format", value: stream.pixelFormat.label)
        LabeledContent("Bit depth", value: stream.bitDepth.label)
        LabeledContent("Average fps", value: stream.averageRate.label)
        LabeledContent("Base rate", value: stream.nominalRate.label)
        LabeledContent("Cadence", value: stream.cadence.label)
        Group {
            LabeledContent("Primaries", value: stream.primaries.label)
            LabeledContent("Transfer", value: stream.transfer.label)
            LabeledContent("Matrix", value: stream.matrix.label)
            LabeledContent("Range", value: stream.range.label)
            LabeledContent("HDR signal", value: stream.hdr.label)
            LabeledContent("Side data", value: stream.sideData.value?.joined(separator: "\n") ?? "Unknown")
        }
    }
}
