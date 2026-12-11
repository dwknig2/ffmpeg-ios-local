import SwiftUI

/// Playback time and edit markers are observed only by this timeline subtree.
/// Cross-store marking is coordinated by the composition root through callbacks.
struct EditorTimeline: View {
    @Bindable var playback: PlaybackController
    @Bindable var project: EditingProject
    let isDisabled: Bool
    let markStart: () -> Void
    let markEnd: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(PlaybackController.timestamp(playback.time)).monospacedDigit()
                Spacer()
                Text("IN  \(PlaybackController.timestamp(project.start))   ·   OUT  \(PlaybackController.timestamp(project.end))").foregroundStyle(.mint)
                Spacer()
                Text(PlaybackController.timestamp(playback.duration)).monospacedDigit()
            }.font(.caption2.weight(.medium))
            if playback.selection == .source {
                TrimRangeTimeline(start: $project.start, end: $project.end, duration: project.duration,
                                  playhead: playback.time, seek: { playback.seek(to: $0) })
                    .frame(height: 34)
            } else {
                Slider(value: Binding(get: { playback.time }, set: { playback.seek(to: $0) }),
                       in: 0...max(0.01, playback.duration))
                    .accessibilityLabel("Rendered result playhead")
            }
            HStack(spacing: 16) {
                Button(action: markStart) { Label("Set In", systemImage: "lefttriangle") }
                    .disabled(playback.selection != .source)
                Spacer()
                Text("Play and seek with the video controls").font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Button(action: markEnd) { Label("Set Out", systemImage: "righttriangle") }
                    .disabled(playback.selection != .source)
            }.buttonStyle(.plain).font(.caption.weight(.semibold))
            HStack(spacing: 10) {
                Menu {
                    ForEach([Float(0.5), 0.75, 1, 1.25, 1.5, 2], id: \\.self) { speed in
                        Button {
                            playback.rate = speed
                            if playback.isPlaying { playback.play() }
                        } label: {
                            if playback.rate == speed { Label(String(format: "%g×", speed), systemImage: "checkmark") }
                            else { Text(String(format: "%g×", speed)) }
                        }
                    }
                } label: {
                    Label(String(format: "%g×", playback.rate), systemImage: "speedometer").frame(minHeight: 32)
                }.accessibilityLabel("Playback speed")
                Button { playback.muted.toggle() } label: {
                    Image(systemName: playback.muted || playback.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .frame(width: 28, height: 32)
                }.accessibilityLabel(playback.muted ? "Unmute" : "Mute")
                Slider(value: Binding(get: { playback.volume }, set: { playback.volume = $0 }), in: 0...1)
                    .frame(maxWidth: 110).accessibilityLabel("Playback volume")
                Spacer(minLength: 0)
            }
            .font(.caption.weight(.medium)).foregroundStyle(.secondary)
        }
        .disabled(isDisabled)
    }
}

private struct TrimRangeTimeline: View {
    @Binding var start: Double
    @Binding var end: Double
    let duration: Double
    let playhead: Double
    let seek: (Double) -> Void
    @State private var startDragOrigin: Double?
    @State private var endDragOrigin: Double?

    var body: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            let length = duration.isFinite ? max(0.001, duration) : 0.001
            let inX = CGFloat(start / length) * width
            let outX = CGFloat(end / length) * width
            let headX = CGFloat(playhead / length) * width
            ZStack(alignment: .leading) {
                Capsule().fill(Color.gray.opacity(0.35)).frame(height: 6)
                Rectangle().fill(Color.mint.opacity(0.45)).frame(width: max(0, outX - inX), height: 8).offset(x: inX)
                Rectangle().fill(Color.white).frame(width: 2, height: 24).offset(x: headX)
                Circle().fill(.mint).frame(width: 14, height: 14).offset(x: max(0, min(width - 14, inX - 7)))
                    .contentShape(Rectangle().size(width: 28, height: 34).offset(x: -7, y: -10))
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let origin = startDragOrigin ?? start
                                if startDragOrigin == nil { startDragOrigin = origin }
                                start = TrimTimelineMath.startValue(origin: origin, translation: value.translation.width, width: width, duration: length, end: end)
                            }
                            .onEnded { _ in startDragOrigin = nil }
                    )
                    .accessibilityElement()
                    .accessibilityLabel("Trim start")
                    .accessibilityIdentifier("trimStartHandle")
                    .accessibilityValue(PlaybackController.timestamp(start))
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: start = TrimTimelineMath.moveStart(start, by: 0.5, end: end, duration: length)
                        case .decrement: start = TrimTimelineMath.moveStart(start, by: -0.5, end: end, duration: length)
                        @unknown default: break
                        }
                    }
                Circle().fill(.mint).frame(width: 14, height: 14).offset(x: max(0, min(width - 14, outX - 7)))
                    .contentShape(Rectangle().size(width: 28, height: 34).offset(x: -7, y: -10))
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let origin = endDragOrigin ?? end
                                if endDragOrigin == nil { endDragOrigin = origin }
                                end = TrimTimelineMath.endValue(origin: origin, translation: value.translation.width, width: width, duration: length, start: start)
                            }
                            .onEnded { _ in endDragOrigin = nil }
                    )
                    .accessibilityElement()
                    .accessibilityLabel("Trim end")
                    .accessibilityIdentifier("trimEndHandle")
                    .accessibilityValue(PlaybackController.timestamp(end))
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: end = TrimTimelineMath.moveEnd(end, by: 0.5, start: start, duration: length)
                        case .decrement: end = TrimTimelineMath.moveEnd(end, by: -0.5, start: start, duration: length)
                        @unknown default: break
                        }
                    }
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { location in seek(max(0, min(length, Double(location.x / width) * length))) }
        }
        .accessibilityElement(children: .contain)
    }
}
