import AVKit
import SwiftUI

struct PlaybackDesk: View {
    @ObservedObject var playback: PlaybackController
    let externalCanvas: Bool
    @State private var scrub: Double = 0
    var body: some View {
        Section("Playback & canvas") {
            Picker("Watching", selection: Binding(get: { playback.selection }, set: { playback.select($0) })) {
                Text("Source").tag(PlaybackController.Selection.source)
                if playback.hasOutput { Text("Output").tag(PlaybackController.Selection.output) }
            }.pickerStyle(.segmented).accessibilityIdentifier("playbackSelection")
            if externalCanvas {
                Label("\(playback.selection.rawValue) on external canvas", systemImage: "display.2")
            } else if playback.hasSelection {
                PlayerSurface(player: playback.activePlayer).frame(minHeight: 220)
            }
            HStack {
                Text(PlaybackController.timestamp(playback.isScrubbing ? scrub : playback.time))
                Spacer()
                Text(PlaybackController.timestamp(playback.duration))
            }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            Slider(value: Binding(get: { playback.isScrubbing ? scrub : min(playback.time, max(0.01, playback.duration)) }, set: { scrub = $0 }), in: 0...max(0.01, playback.duration), onEditingChanged: { editing in
                if editing { scrub = playback.time; playback.beginScrub() }
                else { playback.endScrub(at: scrub) }
            }).disabled(!playback.hasSelection || playback.duration <= 0)
                .accessibilityLabel("Playback position")
            HStack {
                Button { playback.skip(-10) } label: { Image(systemName: "gobackward.10") }.accessibilityLabel("Back 10 seconds")
                Spacer()
                Button { playback.toggle() } label: { Label(playback.isPlaying ? "Pause" : "Play", systemImage: playback.isPlaying ? "pause.fill" : "play.fill") }.accessibilityIdentifier("playbackToggle")
                Spacer()
                Button { playback.skip(10) } label: { Image(systemName: "goforward.10") }.accessibilityLabel("Forward 10 seconds")
            }.buttonStyle(.borderless).disabled(!playback.hasSelection)
            HStack {
                Picker("Speed", selection: $playback.rate) {
                    ForEach([Float(0.5),0.75,1,1.25,1.5,2], id: \.self) { Text(String(format: "%g×", $0)).tag($0) }
                }
                Button { playback.muted.toggle() } label: { Image(systemName: playback.muted ? "speaker.slash.fill" : "speaker.wave.2.fill") }.buttonStyle(.borderless).accessibilityLabel(playback.muted ? "Unmute" : "Mute")
                if !externalCanvas { AirPlayRoutePicker().frame(width: 40, height: 40).accessibilityLabel("AirPlay route") }
            }
            Slider(value: $playback.volume, in: 0...1).accessibilityLabel("Playback volume")
            Text(playback.selection == .source ? "Original source. Trim markers apply here; render a test to view edits." : "Rendered output. Playback position is relative to the exported clip.").font(.caption).foregroundStyle(.secondary)
            if playback.isExternalPlayback { Label("Streaming \(playback.selection.rawValue) via AirPlay", systemImage: "airplayvideo").font(.caption) }
            if let error = playback.error { Text(error).foregroundStyle(.red).font(.caption) }
        }
    }
}

/// A display surface only. No second player, hidden transport or automatic route switching.
struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer
    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var videoLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
    func makeUIView(context: Context) -> Surface {
        let view = Surface(); view.backgroundColor = .black; view.videoLayer.videoGravity = .resizeAspect
        view.videoLayer.player = player; return view
    }
    func updateUIView(_ view: Surface, context: Context) {
        if view.videoLayer.player !== player { view.videoLayer.player = player }
    }
    static func dismantleUIView(_ view: Surface, coordinator: ()) { view.videoLayer.player = nil }
}

struct AirPlayRoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView(); picker.prioritizesVideoDevices = true; picker.tintColor = .systemMint
        return picker
    }
    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}

struct ExternalCanvas: View {
    @ObservedObject var model: StudioModel
    var body: some View { ExternalPlaybackCanvas(playback: model.playback) }
}
private struct ExternalPlaybackCanvas: View {
    @ObservedObject var playback: PlaybackController
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if playback.hasSelection {
                PlayerSurface(player: playback.activePlayer).ignoresSafeArea()
            } else {
                VStack(spacing: 20) {
                    Image(systemName: "film.stack").font(.system(size: 70))
                    Text("Local Cut Canvas").font(.largeTitle)
                    Text("Choose a recording on your iPhone.").foregroundStyle(.secondary)
                }.foregroundStyle(.white)
            }
        }
    }
}
