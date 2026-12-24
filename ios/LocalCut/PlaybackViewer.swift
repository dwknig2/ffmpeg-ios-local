import SwiftUI

/// Presents the shared playback session without observing editor, library, or render state.
struct PlaybackViewer: View {
    @Bindable var playback: PlaybackController
    @Bindable var preview: LivePreviewCoordinator
    let isExternalCanvasConnected: Bool
    @Binding var isFullscreenPresented: Bool
    let studio: StudioCompositionRoot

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
                        .accessibilityLabel(preview.label).allowsHitTesting(false)
                }
            }
            VStack {
                HStack(spacing: 4) {
                    Picker("Playback source", selection: Binding(get: { playback.selection }, set: { playback.select($0) })) {
                        Text("Original").tag(PlaybackController.Selection.source)
                        if playback.hasOutput { Text("Result").tag(PlaybackController.Selection.output) }
                    }
                    .pickerStyle(.segmented).frame(maxWidth: 220)
                    Spacer()
                    PlaybackDestinations(studio:studio)
                    NativeRoutePicker(playback: playback).frame(width: 44, height: 44)
                        .accessibilityLabel("AirPlay route")
                    if !isExternalCanvasConnected {
                        Button { isFullscreenPresented = true } label: {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .padding(10).background(.black.opacity(0.65), in: Circle())
                        }
                        .accessibilityLabel("Expand video fullscreen")
                        .accessibilityIdentifier("fullscreenButton")
                    }
                }
                if playback.route != PlaybackRoute() {
                    Text(playback.route.label).font(.caption).padding(5).background(.black.opacity(0.7), in: Capsule())
                        .allowsHitTesting(false)
                }
            }
            .padding(10)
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

private struct PlaybackDestinations:View {
    let studio:StudioCompositionRoot
    var body:some View {
        Menu {
            Text("Current · " + studio.playback.route.label)
            Button("iPhone · local video",systemImage:"iphone") { studio.destination(.device) }
            Button("Independent External Canvas",systemImage:"display.2") { studio.destination(.independent) }
            if studio.canvasSessions.isEmpty {
                Text("Waiting for an independent display scene. Connect a display or stop system mirroring in Control Center.")
            }
            Button("Enable native AirPlay · use adjacent picker",systemImage:"airplayvideo") { studio.destination(.airPlay) }
            Text(studio.playback.route.mirrored ? "System mirroring active · controlled by iOS" : "System mirroring not detected")
            Button("Automatic routing") { studio.destination(.automatic) }
            Button("Refresh displays",systemImage:"arrow.clockwise") { studio.refreshDisplays() }
            Text("Preference · " + studio.preferred.rawValue)
        } label: {
            Image(systemName:"display.2").frame(width:40,height:44)
        }.accessibilityLabel("Playback destination").accessibilityIdentifier("playbackDestination")
    }
}
