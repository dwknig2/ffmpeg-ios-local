import AVKit
import SwiftUI

/// Uses Apple's player controller for decoding presentation, transport, AirPlay, and fullscreen controls.
/// The app owns the AVPlayer; this view only attaches it to a native controller.
struct NativePlayerController: UIViewControllerRepresentable {
    let player: AVPlayer
    var showsPlaybackControls = false

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.showsPlaybackControls = showsPlaybackControls
        controller.videoGravity = .resizeAspect
        controller.allowsPictureInPicturePlayback = true
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== player { controller.player = player }
        if controller.showsPlaybackControls != showsPlaybackControls {
            controller.showsPlaybackControls = showsPlaybackControls
        }
    }

    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: ()) {
        controller.player = nil
    }
}

struct NativeRoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = true
        picker.tintColor = .systemMint
        return picker
    }

    func updateUIView(_ picker: AVRoutePickerView, context: Context) {}
}

struct PlaybackDesk: View {
    @Bindable var playback: PlaybackController
    let externalCanvas: Bool

    var body: some View {
        Section("Playback") {
            Picker("Playing", selection: Binding(get: { playback.selection }, set: playback.select)) {
                Text("Source").tag(PlaybackController.Selection.source)
                if playback.hasOutput { Text("Output").tag(PlaybackController.Selection.output) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("playbackSelection")

            if externalCanvas {
                Label("\(playback.selection.rawValue) on external canvas", systemImage: "display.2")
            } else if playback.hasSelection {
                NativePlayerController(player: playback.player, showsPlaybackControls: true)
                    .frame(minHeight: 240)
            } else {
                ContentUnavailableView("No video selected", systemImage: "film", description: Text("Import or choose a recording to play it."))
            }

            HStack {
                Label(PlaybackController.timestamp(playback.time), systemImage: playback.isExternalPlayback ? "airplayvideo" : "play.rectangle")
                Spacer()
                Text(PlaybackController.timestamp(playback.duration)).monospacedDigit().foregroundStyle(.secondary)
            }
            .font(.caption.monospacedDigit())

            if playback.isWaiting { ProgressView("Preparing playback") }
            if let error = playback.error { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red) }

            Picker("Speed", selection: $playback.rate) {
                ForEach([Float(0.5), 0.75, 1, 1.25, 1.5, 2], id: \.self) { rate in
                    Text(String(format: "%g×", rate)).tag(rate)
                }
            }
            Slider(value: $playback.volume, in: 0...1).accessibilityLabel("Playback volume")
            Toggle("Mute", isOn: $playback.muted)
        }
    }
}

struct ExternalCanvas: View {
    let playback: PlaybackController

    var body: some View {
        ExternalPlaybackCanvas(playback: playback)
    }
}

private struct ExternalPlaybackCanvas: View {
    @Bindable var playback: PlaybackController

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if playback.hasSelection {
                NativePlayerController(player: playback.player, showsPlaybackControls: false)
                    .ignoresSafeArea()
            } else {
                VStack(spacing: 20) {
                    Image(systemName: "film.stack").font(.system(size: 70))
                    Text("Local Cut Canvas").font(.largeTitle)
                    Text("Choose a recording on your iPhone.").foregroundStyle(.secondary)
                }
                .foregroundStyle(.white)
            }
        }
        .preferredColorScheme(.dark)
    }
}
