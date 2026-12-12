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
    @State private var showingResetConfirmation = false

    var body: some View {
        NavigationStack {
            Group {
                if model.libraryStore.isLoaded { editor }
                else {
                    LibraryLandingView(store: model.libraryStore,
                                       onImport: { showImporter = true },
                                       onBrowse: { showLibrary = true })
                }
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
                            .disabled(!model.libraryStore.isLoaded || model.exporting || model.inspecting)
                        Button { showImporter = true } label: { Image(systemName: "plus") }
                            .accessibilityLabel("Import video")
                    }
                }
            }
            .toolbarBackground(.black, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .sheet(isPresented: $showLibrary) {
                LibrarySheet(store: model.libraryStore, isPresented: $showLibrary,
                             canSelect: !model.exporting && !model.inspecting,
                             onSelect: { item in
                                 Task {
                                     await model.select(item)
                                     showLibrary = false
                                 }
                             })
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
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
                    PlaybackViewer(playback: model.playback, preview: model.livePreview,
                                   isExternalCanvasConnected: model.externalDisplays > 0,
                                   isFullscreenPresented: $showFullscreen)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .frame(maxWidth: geometry.size.width * 0.58)
                        .background(.black)
                    VStack(spacing: 0) {
                        EditorTimeline(playback: model.playback, project: model.editProject,
                                       isDisabled: model.exporting || model.inspecting,
                                       markStart: { model.markStart() }, markEnd: { model.markEnd() })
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
                    PlaybackViewer(playback: model.playback, preview: model.livePreview,
                                   isExternalCanvasConnected: model.externalDisplays > 0,
                                   isFullscreenPresented: $showFullscreen)
                        .frame(maxWidth: .infinity)
                        .frame(height: min(360, max(220, geometry.size.height * 0.40)))
                        .background(.black)
                    EditorTimeline(playback: model.playback, project: model.editProject,
                                   isDisabled: model.exporting || model.inspecting,
                                   markStart: { model.markStart() }, markEnd: { model.markEnd() })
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
        model.libraryStore.items.first(where: { $0.id == model.libraryStore.selectedID })?.title ?? "Video"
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

    private func panelSheet(_ selected: EditorPanel) -> some View {
        NavigationStack {
            Group {
                switch selected {
                case .crop:
                    CropPanel(project: model.editProject,
                              rotation: Binding(
                                  get: { model.editProject.ffmpeg.rotation },
                                  set: { model.editProject.ffmpeg.rotation = $0 }
                              ),
                              flip: Binding(
                                  get: { model.editProject.ffmpeg.flip },
                                  set: { model.editProject.ffmpeg.flip = $0 }
                              ))
                case .cleanup:
                    Form {
                        engineNotice
                        CleanupPanel(
                            project: model.editProject,
                            exportEngine: model.exportEngine,
                            isDisabled: model.exporting || model.inspecting ||
                                (model.exportEngine == "FFmpeg" && model.editProject.ffmpeg.useCustom)
                        )
                    }
                case .color:
                    Form {
                        engineNotice
                        ColorPanel(
                            project: model.editProject,
                            isDisabled: model.exporting || model.inspecting ||
                                (model.exportEngine == "FFmpeg" && model.editProject.ffmpeg.useCustom)
                        )
                    }
                case .audio:
                    Form {
                        engineNotice
                        AudioPanel(
                            project: model.editProject,
                            exportEngine: model.exportEngine,
                            isDisabled: model.exporting || model.inspecting ||
                                (model.exportEngine == "FFmpeg" && model.editProject.ffmpeg.useCustom)
                        )
                    }
                case .captions:
                    CaptionsPanel(captions: model.captions,
                                  canGenerate: model.libraryStore.isLoaded && !model.exporting && !model.inspecting,
                                  onGenerate: { Task { await model.generateCaptions() } })
                case .export:
                    exportPanel
                case .assistant:
                    EditRecipeAssistant(
                        canGenerate: model.loaded && !model.exporting && !model.inspecting,
                        canApply: !model.exporting && !model.inspecting,
                        onApply: { model.editProject.applyAssistantProposal($0) }
                    )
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
                Text("Apple export applies crop, rotate, mirror, color, denoising, sharpen, and volume reduction with AVFoundation, Core Image, and AVAudioMix. Deinterlacing, stabilization, and advanced filters still require FFmpeg.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var exportPanel: some View {
        Form {
            ExportPanel(
                project: model.editProject,
                appleExportAvailable: model.appleExportAvailable,
                ffmpegSettingsDisabled: model.exporting || model.inspecting || model.editProject.ffmpeg.useCustom,
                canRender: model.loaded,
                isExporting: model.exporting,
                progress: model.progress,
                status: model.status,
                onTestRender: renderTestPreview,
                onExport: { Task { await model.export(test: false) } },
                onCancel: { model.cancelExport() }
            )
            if let result = model.result {
                Section("Rendered result") {
                    Button { model.playback.select(.output); model.playback.play(); panel = nil } label: { Label("Watch result", systemImage: "play.rectangle") }
                    ShareLink(item: result) { Label("Share or save to Files", systemImage: "square.and.arrow.up") }
                }
            }
            advancedFFmpegControls
        }
    }

    private var advancedFFmpegControls: some View {
        let renderer = model.renderCoordinator
        let isFFmpegSelected = model.editProject.exportEngine == "FFmpeg"
        let canInspect = !renderer.isExporting && !renderer.isInspecting
        return AdvancedFFmpegControls(
            project: model.editProject,
            isFFmpegSelected: isFFmpegSelected,
            canEditCustomArguments: isFFmpegSelected && canInspect,
            canInspect: canInspect,
            isInspecting: renderer.isInspecting,
            commandPreview: { renderer.commandPreview },
            engineLog: { renderer.engineLog },
            onInspect: { Task { await renderer.inspectFFmpeg() } }
        )
    }

    private func renderTestPreview() {
        Task {
            guard let result = await model.export(test: true), model.result == result else { return }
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
