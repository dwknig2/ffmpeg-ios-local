import SwiftUI

/// Presents the shared playback session without observing editor, library, or render state.
struct PlaybackViewer: View {
    @Bindable var playback: PlaybackController
    @Bindable var preview: LivePreviewCoordinator
    let isExternalCanvasConnected: Bool
    @Binding var isFullscreenPresented: Bool

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Group {
                if !isExternalCanvasConnected && playback.hasSelection && !isFullscreenPresented {
                    NativePlayerController(player: playback.player, showsPlaybackControls: true)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if isExternalCanvasConnected {
                    VStack(spacing: 10) {
                        Image(systemName: "display.2").font(.largeTitle)
                        Text("Playing on external canvas")
                    }
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if isFullscreenPresented {
                    Color.black.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ContentUnavailableView("Choose a video", systemImage: "film", description: Text("Import a recording or open it from your library."))
                }
            }
            .overlay(alignment: .bottomLeading) {
                if playback.selection == .source && playback.hasSelection {
                    Text(preview.label)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 9).padding(.vertical, 6)
                        .background(.black.opacity(0.68), in: Capsule())
                        .foregroundStyle(.white)
                        .padding(12)
                        .accessibilityLabel(preview.label)
                }
            }
            VStack {
                HStack {
                    Picker("Playback source", selection: Binding(get: { playback.selection }, set: { playback.select($0) })) {
                        Text("Original").tag(PlaybackController.Selection.source)
                        if playback.hasOutput { Text("Result").tag(PlaybackController.Selection.output) }
                    }
                    .pickerStyle(.segmented).frame(maxWidth: 220)
                    Spacer()
                    if !isExternalCanvasConnected {
                        NativeRoutePicker().frame(width: 40, height: 40)
                            .accessibilityLabel("AirPlay route")
                        Button { isFullscreenPresented = true } label: {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .padding(10).background(.black.opacity(0.65), in: Circle())
                        }
                        .accessibilityLabel("Expand video fullscreen")
                        .accessibilityIdentifier("fullscreenButton")
                    }
                }
            }
            .padding(14)
        }
        .overlay(alignment: .bottom) {
            if let error = playback.error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).padding(8).background(.black.opacity(0.8), in: Capsule())
                    .foregroundStyle(.red).padding(.bottom, 10)
            }
        }
        .foregroundStyle(.white)
        .accessibilityElement(children: .contain)
    }
}
