import AVKit
import SwiftUI
import UniformTypeIdentifiers

private enum EditorPanel: String, Identifiable, CaseIterable {
    case crop = "Crop", cleanup = "Cleanup", color = "Color", audio = "Audio", captions = "Captions", export = "Export", assistant = "Edit Assistant"
    var id: String { rawValue }
    var symbol: String {
        switch self { case .crop: "crop.rotate"; case .cleanup: "sparkles"; case .color: "slider.horizontal.3"; case .audio: "waveform"; case .captions: "captions.bubble"; case .export: "square.and.arrow.up"; case .assistant: "sparkles" }
    }
}

struct StudioView: View {
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Bindable var model: StudioModel
    @State private var showImporter = false
    @State private var showLibrary = false
    @State private var showFullscreen = false
    @State private var panel: EditorPanel?
    @State private var libraryQuery = ""
    @State private var showingResetConfirmation = false

    var body: some View {
        NavigationStack {
            Group {
                if model.loaded { editor }
                else { libraryLanding }
            }
            .background(Color.black)
            .onChange(of: model.livePreviewSettings) { _, _ in model.refreshLivePreview() }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showLibrary = true } label: { Image(systemName: "square.stack.3d.up") }
                        .accessibilityLabel("Media library")
                }
                ToolbarItem(placement: .principal) { Text("LOCAL CUT").font(.caption.weight(.bold).monospaced()).tracking(2) }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 18) {
                        Button { panel = .assistant } label: { Image(systemName: "sparkles") }
                            .accessibilityLabel("Edit assistant")
                            .disabled(!model.loaded || model.exporting || model.inspecting)
                        Button { showImporter = true } label: { Image(systemName: "plus") }
                            .accessibilityLabel("Import video")
                    }
                }
            }
            .toolbarBackground(.black, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .sheet(isPresented: $showLibrary) { librarySheet.presentationDetents([.medium, .large]).presentationDragIndicator(.visible) }
            .sheet(item: $panel) { selected in panelSheet(selected) }
            .fullScreenCover(isPresented: $showFullscreen) { fullscreenPlayer }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.item], allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls): if let url = urls.first { Task { await model.importFile(url) } }
                case .failure(let error): model.status = "Import: \(error.localizedDescription)"
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(.mint)
    }

    private var editor: some View {
        GeometryReader { geometry in
            if verticalSizeClass == .compact {
                HStack(spacing: 0) {
                    viewer
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .frame(maxWidth: geometry.size.width * 0.58)
                        .background(.black)
                    VStack(spacing: 0) {
                        timeline
                            .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 14)
                            .background(Color(uiColor: .secondarySystemBackground))
                        EditorMediaHeader(title: selectedTitle, sourceInfo: model.sourceInfo)
                            .padding(.horizontal, 14).padding(.vertical, 10)
                        Spacer(minLength: 0)
                        toolBar
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                VStack(spacing: 0) {
                    viewer
                        .frame(maxWidth: .infinity)
                        .frame(height: min(360, max(220, geometry.size.height * 0.40)))
                        .background(.black)
                    timeline
                        .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 18)
                        .background(Color(uiColor: .secondarySystemBackground))
                    EditorMediaHeader(title: selectedTitle, sourceInfo: model.sourceInfo)
                        .padding(.horizontal, 18).padding(.vertical, 12)
                    Spacer(minLength: 0)
                    toolBar
                }
            }
        }
        .background(Color(uiColor: .systemBackground))
    }

    private var selectedTitle: String {
        model.library.first(where: { $0.id == model.selectedID })?.title ?? "Video"
    }

    private var viewer: some View {
        ZStack(alignment: .topTrailing) {
            Group {
                if model.externalDisplays == 0 && model.playback.hasSelection && !showFullscreen {
                    NativePlayerController(player: model.playback.player, showsPlaybackControls: true)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if model.externalDisplays > 0 {
                    VStack(spacing: 10) { Image(systemName: "display.2").font(.largeTitle); Text("Playing on external canvas") }
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if showFullscreen {
                    Color.black.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ContentUnavailableView("Choose a video", systemImage: "film", description: Text("Import a recording or open it from your library."))
                }
            }
            .overlay(alignment: .bottomLeading) {
                if model.playback.selection == .source && model.playback.hasSelection {
                    Text(model.livePreview.label)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 9).padding(.vertical, 6)
                        .background(.black.opacity(0.68), in: Capsule())
                        .foregroundStyle(.white)
                        .padding(12)
                        .accessibilityLabel(model.livePreview.label)
                }
            }
            VStack {
                HStack {
                    Picker("Playback source", selection: Binding(get: { model.playback.selection }, set: { model.playback.select($0) })) {
                        Text("Original").tag(PlaybackController.Selection.source)
                        if model.playback.hasOutput { Text("Result").tag(PlaybackController.Selection.output) }
                    }.pickerStyle(.segmented).frame(maxWidth: 220)
                    Spacer()
                    if model.externalDisplays == 0 {
                        NativeRoutePicker().frame(width: 40, height: 40)
                            .accessibilityLabel("AirPlay route")
                    }
                    if model.externalDisplays == 0 {
                        Button { showFullscreen = true } label: { Image(systemName: "arrow.up.left.and.arrow.down.right").padding(10).background(.black.opacity(0.65), in: Circle()) }
                            .accessibilityLabel("Expand video fullscreen")
                            .accessibilityIdentifier("fullscreenButton")
                    }
                }
            }.padding(14)
        }
        .overlay(alignment: .bottom) {
            if let error = model.playback.error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).padding(8).background(.black.opacity(0.8), in: Capsule())
                    .foregroundStyle(.red).padding(.bottom, 10)
            }
        }
        .foregroundStyle(.white)
        .accessibilityElement(children: .contain)
    }

    private var timeline: some View {
        VStack(spacing: 10) {
            HStack {
                Text(PlaybackController.timestamp(model.playback.time)).monospacedDigit()
                Spacer()
                Text("IN  \(PlaybackController.timestamp(model.start))   ·   OUT  \(PlaybackController.timestamp(model.end))").foregroundStyle(.mint)
                Spacer()
                Text(PlaybackController.timestamp(model.playback.duration)).monospacedDigit()
            }.font(.caption2.weight(.medium))
            if model.playback.selection == .source {
                TrimRangeTimeline(start: $model.start, end: $model.end, duration: model.duration,
                                  playhead: model.playback.time, seek: { model.playback.seek(to: $0) })
                    .frame(height: 34)
            } else {
                Slider(value: Binding(
                    get: { model.playback.time },
                    set: { model.playback.seek(to: $0) }
                ), in: 0...max(0.01, model.playback.duration))
                    .accessibilityLabel("Rendered result playhead")
            }
            HStack(spacing: 16) {
                Button { model.markStart() } label: { Label("Set In", systemImage: "lefttriangle") }
                    .disabled(model.playback.selection != .source)
                Spacer()
                Text("Play and seek with the video controls")
                    .font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Button { model.markEnd() } label: { Label("Set Out", systemImage: "righttriangle") }
                    .disabled(model.playback.selection != .source)
            }.buttonStyle(.plain).font(.caption.weight(.semibold))
            HStack(spacing: 10) {
                Menu {
                    ForEach([Float(0.5), 0.75, 1, 1.25, 1.5, 2], id: \.self) { speed in
                        Button {
                            model.playback.rate = speed
                            if model.playback.isPlaying { model.playback.play() }
                        } label: {
                            if model.playback.rate == speed { Label(String(format: "%g×", speed), systemImage: "checkmark") }
                            else { Text(String(format: "%g×", speed)) }
                        }
                    }
                } label: {
                    Label(String(format: "%g×", model.playback.rate), systemImage: "speedometer")
                        .frame(minHeight: 32)
                }
                .accessibilityLabel("Playback speed")
                Button { model.playback.muted.toggle() } label: {
                    Image(systemName: model.playback.muted || model.playback.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .frame(width: 28, height: 32)
                }
                .accessibilityLabel(model.playback.muted ? "Unmute" : "Mute")
                Slider(value: Binding(
                    get: { model.playback.volume },
                    set: { model.playback.volume = $0 }
                ), in: 0...1)
                    .frame(maxWidth: 110)
                    .accessibilityLabel("Playback volume")
                Spacer(minLength: 0)
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
        }
        .disabled(model.exporting || model.inspecting)
    }

    private var toolBar: some View {
        HStack(spacing: 0) {
            ForEach(EditorPanel.allCases.filter { $0 != .assistant }) { item in
                Button { panel = item } label: {
                    VStack(spacing: 6) {
                        Image(systemName: item.symbol).font(.system(size: 19, weight: .medium))
                        Text(item.rawValue).font(.caption2.weight(.medium))
                    }.frame(maxWidth: .infinity).contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(item == .export ? .mint : .primary)
                    .accessibilityHint("Opens \(item.rawValue.lowercased()) controls")
            }
        }.padding(.top, 12).padding(.bottom, 8).background(Color(uiColor: .secondarySystemBackground))
    }

    private var libraryLanding: some View {
        VStack(spacing: 18) {
            Image(systemName: "film.stack").font(.system(size: 48)).foregroundStyle(.mint)
            Text("Your video workspace").font(.title2.weight(.semibold))
            Text("FFmpeg \(FFmpegService.version) · native editing ready")
                .font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("ffmpegVersion")
            Text(model.status).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button { showImporter = true } label: { Label("Import from Files", systemImage: "plus.rectangle.on.folder").fontWeight(.semibold).padding(.horizontal, 20).padding(.vertical, 12).background(.mint, in: Capsule()).foregroundStyle(.black) }
            if !model.library.isEmpty { Button("Browse library") { showLibrary = true }.foregroundStyle(.mint) }
        }.padding(32).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var librarySheet: some View {
        NavigationStack {
            List {
                if model.library.isEmpty {
                    ContentUnavailableView("Library is empty", systemImage: "film.stack", description: Text("Import videos to build your local catalog."))
                } else if filteredLibrary.isEmpty {
                    ContentUnavailableView("No matching videos", systemImage: "magnifyingglass", description: Text("Try a different title or resolution."))
                } else {
                    ForEach(filteredLibrary) { item in
                        Button {
                            Task { await model.select(item); showLibrary = false }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "video.fill").foregroundStyle(.mint).frame(width: 28)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.title).lineLimit(1)
                                    HStack(spacing: 8) {
                                        if !item.details.isEmpty { Text(item.details) }
                                        Text(item.imported, style: .date)
                                    }
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                if item.id == model.selectedID { Image(systemName: "checkmark.circle.fill").foregroundStyle(.mint) }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(model.exporting || model.importing || model.inspecting)
                    }
                }
            }
            .searchable(text: $libraryQuery, prompt: "Search videos")
            .navigationTitle("Library")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { showLibrary = false } } }
        }.preferredColorScheme(.dark)
    }

    private var filteredLibrary: [MediaItem] {
        let query = libraryQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return model.library }
        return model.library.filter {
            $0.title.localizedCaseInsensitiveContains(query)
                || $0.details.localizedCaseInsensitiveContains(query)
        }
    }

    private func panelSheet(_ selected: EditorPanel) -> some View {
        NavigationStack {
            Group {
                switch selected {
                case .crop:
                    Form {
                        Picker("Frame", selection: $model.crop) { ForEach(CropMode.allCases) { Text($0.rawValue).tag($0) } }
                        if model.crop != .original { Slider(value: $model.cropPosition, in: 0...1); Text("Vertical position · \(Int(model.cropPosition * 100))%") }
                        if model.exportEngine == "FFmpeg" {
                            Picker("Rotation", selection: $model.ffmpeg.rotation) { ForEach(["None", "90°", "180°", "270°"], id: \.self) { Text($0) } }
                            Picker("Flip", selection: $model.ffmpeg.flip) { ForEach(["None", "Horizontal", "Vertical", "Both"], id: \.self) { Text($0) } }
                        } else {
                            Text("Rotation and flip are available with the FFmpeg export engine.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                case .cleanup:
                    Form {
                        engineNotice
                        FFmpegControls(model: model, scope: .cleanup).disabled(model.exportEngine != "FFmpeg")
                    }
                case .color:
                    Form {
                        engineNotice
                        FFmpegControls(model: model, scope: .color).disabled(model.exportEngine != "FFmpeg")
                    }
                case .audio:
                    Form {
                        engineNotice
                        FFmpegControls(model: model, scope: .audio).disabled(model.exportEngine != "FFmpeg")
                    }
                case .captions:
                    CaptionsPanel(model: model)
                case .export:
                    exportPanel
                case .assistant:
                    EditRecipeAssistant(model: model)
                }
            }
            .navigationTitle(selected.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if selected != .captions && selected != .assistant {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Reset") { showingResetConfirmation = true }
                            .disabled(!model.loaded || model.exporting || model.inspecting)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { panel = nil } }
            }
            .confirmationDialog(
                "Reset this video's edit settings?",
                isPresented: $showingResetConfirmation,
                titleVisibility: .visible
            ) {
                Button("Reset to Defaults", role: .destructive) { model.resetEdits() }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("Restores the full trim range, original crop, default filters, HEVC, and FFmpeg export for this video.")
            }
        }
        .presentationDetents(selected == .export || selected == .assistant || selected == .captions ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var engineNotice: some View {
        if model.exportEngine == "Apple" {
            Section {
                Text("These filters currently use the FFmpeg render engine. Switch to FFmpeg to apply them; Apple export keeps its native trim, crop, and codec path.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var exportPanel: some View {
        Form {
            Section("Output") {
                Picker("Engine", selection: $model.exportEngine) { Text("FFmpeg · editing & codecs").tag("FFmpeg"); Text("Apple · basic export").tag("Apple").disabled(!model.appleExportAvailable) }
                Picker("Codec", selection: $model.codec) { Text("HEVC").tag("HEVC"); Text("H.264").tag("H.264") }
                if model.exportEngine == "Apple" {
                    Text("Apple manages encoder quality. Crop and trim apply; FFmpeg adjustments are unavailable.").font(.caption)
                }
            }
            if model.exportEngine == "FFmpeg" { FFmpegControls(model: model, scope: .export) }
            Section("Render") {
                if model.exporting {
                    ProgressView(value: Double(model.progress))
                    Button("Cancel export", role: .destructive) { model.cancelExport() }
                } else {
                    Button("Render and play 10-second test") { renderTestPreview() }.disabled(!model.loaded)
                    Button("Export selected range") { Task { await model.export(test: false) } }.disabled(!model.loaded)
                }
                Text(model.status).font(.caption).foregroundStyle(.secondary)
            }
            if let result = model.result {
                Section("Rendered result") {
                    Button { model.playback.select(.output); model.playback.play(); panel = nil } label: { Label("Watch result", systemImage: "play.rectangle") }
                    ShareLink(item: result) { Label("Share or save to Files", systemImage: "square.and.arrow.up") }
                }
            }
            AdvancedFFmpegControls(model: model)
        }
    }

    private func renderTestPreview() {
        Task {
            let previousResult = model.result
            await model.export(test: true)
            guard let result = model.result, result != previousResult else { return }
            model.playback.select(.output)
            model.playback.play()
            panel = nil
        }
    }

    private var fullscreenPlayer: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if model.externalDisplays == 0 && model.playback.hasSelection {
                NativePlayerController(player: model.playback.player, showsPlaybackControls: true)
                    .ignoresSafeArea()
            }
            VStack {
                HStack {
                    Button { showFullscreen = false } label: { Label("Back to editor", systemImage: "chevron.down").padding(10).background(.black.opacity(0.65), in: Capsule()) }
                    Spacer()
                    Picker("Playback source", selection: Binding(get: { model.playback.selection }, set: { model.playback.select($0) })) {
                        Text("Original").tag(PlaybackController.Selection.source)
                        if model.playback.hasOutput { Text("Result").tag(PlaybackController.Selection.output) }
                    }.pickerStyle(.segmented).frame(maxWidth: 220)
                }
                Spacer()
            }.padding(.top, 12).foregroundStyle(.white)
        }.statusBarHidden().accessibilityIdentifier("fullscreenPlayer")
    }
}

private struct CaptionsPanel: View {
    @Bindable var model: StudioModel

    var body: some View {
        Form {
            Section("Native transcription") {
                if #available(iOS 26.0, *) {
                    Text("Apple Speech transcribes locally using the device language. The first use may download its speech model.")
                        .font(.caption).foregroundStyle(.secondary)
                    if model.captions.isGenerating {
                        ProgressView().accessibilityLabel("Generating captions")
                        Button("Cancel transcription", role: .destructive) { model.captions.cancelGeneration() }
                    } else {
                        Button { Task { await model.generateCaptions() } } label: {
                            Label(model.captions.cues.isEmpty ? "Generate captions" : "Regenerate captions", systemImage: "waveform.badge.mic")
                        }
                        .disabled(!model.loaded || model.exporting || model.inspecting)
                    }
                } else {
                    Text("On-device transcription requires iOS 26 or later.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text(model.captions.status).font(.caption).foregroundStyle(.secondary)
            }

            if !model.captions.cues.isEmpty {
                Section("Review · \(model.captions.cues.count) cues") {
                    ForEach(model.captions.cues) { cue in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("\(PlaybackController.timestamp(cue.start)) – \(PlaybackController.timestamp(cue.end))")
                                    .font(.caption.monospacedDigit()).foregroundStyle(.mint)
                                Spacer()
                                Button(role: .destructive) { model.captions.remove(cue.id) } label: {
                                    Image(systemName: "trash").font(.caption)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Delete caption cue")
                            }
                            TextField("Caption text", text: Binding(
                                get: { model.captions.cues.first(where: { $0.id == cue.id })?.text ?? "" },
                                set: { model.captions.updateText($0, for: cue.id) }
                            ), axis: .vertical)
                            .lineLimit(2...5)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }

            Section("Subtitle file") {
                Button { model.captions.exportSRT() } label: {
                    Label("Export SRT", systemImage: "doc.text")
                }
                .disabled(model.captions.cues.isEmpty)
                if let shareURL = model.captions.shareURL {
                    ShareLink(item: shareURL) { Label("Share or save SRT", systemImage: "square.and.arrow.up") }
                }
                Text("SRT files are saved in Files → Local Cut → Exports.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

}

private struct EditorMediaHeader: View {
    let title: String
    let sourceInfo: String

    var body: some View {
        HStack {
            Text(title).font(.headline).lineLimit(1)
            Spacer(minLength: 8)
            Text(sourceInfo).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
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
