import PhotosUI
import AVKit
import SwiftUI
import UniformTypeIdentifiers

private enum EditorPanel: String, Identifiable, CaseIterable {
    case console = "Console", effects = "Effects", crop = "Crop", cleanup = "Cleanup", color = "Color", audio = "Audio", captions = "Captions", export = "Export", assistant = "Edit Assistant"
    var id: String { rawValue }
    var symbol: String {
        switch self { case .console: "terminal"; case .effects: "camera.filters"; case .crop: "crop.rotate"; case .cleanup: "sparkles"; case .color: "slider.horizontal.3"; case .audio: "waveform"; case .captions: "captions.bubble"; case .export: "square.and.arrow.up"; case .assistant: "sparkles" }
    }
}

struct StudioView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Bindable var composition: StudioCompositionRoot
    @State private var photoError: String?
    @State private var photo: PhotosPickerItem?
    @State private var photoTask: Task<Void, Never>?
    @State private var showImporter = false
    @State private var showLibrary = false
    @State private var showFullscreen = false
    @State private var panel: EditorPanel?
    @State private var showingResetConfirmation = false

    private var choices: EditorChoices { composition.capabilities.choices }
    private var busy: Bool { composition.renderCoordinator.isExporting || composition.renderCoordinator.isInspecting || composition.libraryStore.isImporting || composition.libraryStore.isLoading }

    var body: some View {
        NavigationStack {
            Group {
                if composition.libraryStore.isLoaded { editor }
                else {
                    LibraryLandingView(store: composition.libraryStore,
                                       photo: $photo,
                                       onImport: { showImporter = true },
                                       onExample: {
                                           if let url = Bundle.main.url(forResource: "variable22", withExtension: "mp4") {
                                               Task { await composition.importFile(url) }
                                           }
                                       },
                                       onCompatibility: { item in
                                           Task {
                                               guard composition.libraryStore.pendingCompatibility?.id == item.id else { return }
                                               await composition.select(item, allowCompatibility: true)
                                           }
                                       },
                                       onBrowse: { showLibrary = true })
                }
            }
            .background(Color.black)
            .safeAreaInset(edge: .top) {
                if photoTask != nil {
                    HStack {
                        ProgressView()
                        Text(composition.libraryStore.status).font(.caption)
                        if !composition.libraryStore.isLoading {
                            Button("Cancel import") { photoTask?.cancel() }
                        }
                    }.padding(8)
                } else if composition.libraryStore.isLoaded && !busy {
                    CapabilityNotice(capabilities: composition.capabilities)
                }
            }
            .safeAreaInset(edge: .bottom) { RenderActivity(renderer: composition.renderCoordinator) }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active && composition.capabilities.evidence != nil { composition.capabilities.refresh() }
            }
            .onChange(of: composition.livePreview.currentSettings) { _, _ in composition.livePreview.refresh() }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showLibrary = true } label: { Image(systemName: "square.stack.3d.up") }
                        .accessibilityLabel("Media library")
                }
                ToolbarItem(placement: .principal) {
                    if composition.libraryStore.isLoaded {
                        Button("Console",systemImage:"terminal") { panel = .console }.accessibilityIdentifier("processingConsole")
                    } else { Text("LOCAL CUT").font(.caption.bold().monospaced()).tracking(2) }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 18) {
                        Button { panel = .assistant } label: { Image(systemName: "sparkles") }
                            .accessibilityLabel("Edit assistant")
                            .disabled(!composition.libraryStore.isLoaded || busy || choices.evidence == nil)
                        Menu {
                            PhotosPicker(selection: $photo, matching: .videos, preferredItemEncoding: .current) {
                                Label("Photos", systemImage: "photo.on.rectangle")
                            }
                            Button("Files", systemImage: "folder") { showImporter = true }
                        } label: { Image(systemName: "plus") }
                            .disabled(busy)
                            .accessibilityLabel("Import video")
                    }
                }
            }
            .toolbarBackground(.black, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .sheet(isPresented: $showLibrary) {
                LibrarySheet(store: composition.libraryStore, isPresented: $showLibrary,
                             canSelect: !composition.renderCoordinator.isExporting && !composition.renderCoordinator.isInspecting && !composition.libraryStore.isImporting,
                             onSelect: { item in
                                 Task {
                                     if await composition.select(item) { showLibrary = false }
                                 }
                             })
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(item: $panel) { selected in panelSheet(selected) }
            .fullScreenCover(isPresented: $showFullscreen) { fullscreenPlayer }
            .onChange(of: photo) { _, item in
                guard let item, photoTask == nil else { return }
                photo = nil
                photoTask = Task { @MainActor in
                    defer { photoTask = nil }
                    let previous = composition.libraryStore.currentSelection
                    await composition.importPhoto { try await item.loadTransferable(type: PhotosMovie.self) }
                    if !Task.isCancelled, composition.libraryStore.currentSelection == previous {
                        photoError = composition.libraryStore.status
                    }
                }
            }
            .alert("Couldn’t import video", isPresented: Binding(
                get: { photoError != nil }, set: { if !$0 { photoError = nil } }
            )) {
                Button("OK") { photoError = nil }
            } message: { Text(photoError ?? "") }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.item], allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls): if let url = urls.first { Task { await composition.importFile(url) } }
                case .failure(let error): composition.renderCoordinator.status = "Import: \(error.localizedDescription)"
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
                    PlaybackViewer(playback: composition.playback, preview: composition.livePreview,
                                   isExternalCanvasConnected: composition.externalDisplays > 0,
                                   isFullscreenPresented: $showFullscreen,
                                   canUseCanvas: !composition.canvasSessions.isEmpty,
                                   toggleCanvas: composition.toggleCanvas)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .frame(maxWidth: geometry.size.width * 0.58)
                        .background(.black)
                    VStack(spacing: 0) {
                        EditorTimeline(playback: composition.playback, project: composition.editProject,
                                       isDisabled: composition.renderCoordinator.isExporting || composition.renderCoordinator.isInspecting,
                                       markStart: { composition.markStart() }, markEnd: { composition.markEnd() })
                            .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 14)
                            .background(Color(uiColor: .secondarySystemBackground))
                        EditorMediaHeader(title: selectedTitle, store: composition.libraryStore)
                            .padding(.horizontal, 14).padding(.vertical, 10)
                        Spacer(minLength: 0)
                        toolBar
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                VStack(spacing: 0) {
                    PlaybackViewer(playback: composition.playback, preview: composition.livePreview,
                                   isExternalCanvasConnected: composition.externalDisplays > 0,
                                   isFullscreenPresented: $showFullscreen,
                                   canUseCanvas: !composition.canvasSessions.isEmpty,
                                   toggleCanvas: composition.toggleCanvas)
                        .frame(maxWidth: .infinity)
                        .frame(height: min(360, max(220, geometry.size.height * 0.40)))
                        .background(.black)
                    EditorTimeline(playback: composition.playback, project: composition.editProject,
                                   isDisabled: composition.renderCoordinator.isExporting || composition.renderCoordinator.isInspecting,
                                   markStart: { composition.markStart() }, markEnd: { composition.markEnd() })
                        .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 18)
                        .background(Color(uiColor: .secondarySystemBackground))
                    EditorMediaHeader(title: selectedTitle, store: composition.libraryStore)
                        .padding(.horizontal, 18).padding(.vertical, 12)
                    Spacer(minLength: 0)
                    toolBar
                }
            }
        }
        .background(Color(uiColor: .systemBackground))
    }

    private var selectedTitle: String {
        composition.libraryStore.items.first(where: { $0.id == composition.libraryStore.selectedID })?.title ?? "Video"
    }

    private var toolBar: some View {
        HStack(spacing: 0) {
            ForEach(EditorPanel.allCases.filter { $0 != .assistant && $0 != .console }) { item in
                Button { panel = item } label: {
                    VStack(spacing: 6) {
                        Image(systemName: item.symbol).font(.system(size: 19, weight: .medium))
                        Text(item.rawValue).font(.caption2.weight(.medium))
                    }.frame(maxWidth: .infinity).contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(item == .export ? .mint : .primary)
                    .disabled(unavailable(item))
                    .accessibilityLabel(item.rawValue)
                    .accessibilityHint("Opens \(item.rawValue.lowercased()) controls")
            }
        }.padding(.top, 12).padding(.bottom, 8).background(Color(uiColor: .secondarySystemBackground))
    }

    private func unavailable(_ panel: EditorPanel) -> Bool {
        switch panel {
        case .console: return false
        case .effects: return busy
        case .captions: return !choices.hasAudio || busy
        case .export: return false
        case .crop: return busy || !choices.canCrop(.original)
        case .audio: return busy || !choices.hasAudio || choices.expert
        case .color: return busy || !choices.allows(\.brightness, 0.1)
        case .cleanup: return busy || !choices.allows(\.sharpen, 0.5)
        case .assistant: return busy || choices.expert
        }
    }

    private func panelSheet(_ selected: EditorPanel) -> some View {
        NavigationStack {
            Group {
                switch selected {
                case .console: ConsolePanel(studio:composition)
                case .effects: EffectsPanel(studio:composition)
                case .crop:
                    CropPanel(project: composition.editProject, choices: choices,
                              rotation: Binding(
                                  get: { composition.editProject.ffmpeg.rotation },
                                  set: { composition.editProject.ffmpeg.rotation = $0 }
                              ),
                              flip: Binding(
                                  get: { composition.editProject.ffmpeg.flip },
                                  set: { composition.editProject.ffmpeg.flip = $0 }
                              ))
                case .cleanup:
                    Form {
                        engineNotice
                        CleanupPanel(
                            project: composition.editProject, choices: choices,
                            exportEngine: composition.editProject.exportEngine,
                            isDisabled: composition.renderCoordinator.isExporting || composition.renderCoordinator.isInspecting ||
                                (composition.editProject.exportEngine == "FFmpeg" && composition.editProject.ffmpeg.useCustom)
                        )
                    }
                case .color:
                    Form {
                        engineNotice
                        ColorPanel(
                            project: composition.editProject, choices: choices,
                            isDisabled: composition.renderCoordinator.isExporting || composition.renderCoordinator.isInspecting ||
                                (composition.editProject.exportEngine == "FFmpeg" && composition.editProject.ffmpeg.useCustom)
                        )
                    }
                case .audio:
                    Form {
                        engineNotice
                        OutputActions(capabilities:composition.capabilities)
                        AudioPanel(
                            project: composition.editProject, choices: choices,
                            exportEngine: composition.editProject.exportEngine,
                            isDisabled: composition.renderCoordinator.isExporting || composition.renderCoordinator.isInspecting ||
                                (composition.editProject.exportEngine == "FFmpeg" && composition.editProject.ffmpeg.useCustom)
                        )
                    }
                case .captions:
                    CaptionsPanel(captions: composition.captions,
                                  canGenerate: composition.libraryStore.isLoaded && !busy && choices.hasAudio,
                                  onGenerate: { Task { await composition.generateCaptions() } })
                case .export:
                    exportPanel
                case .assistant:
                    EditRecipeAssistant(
                        studio: composition,
                        canGenerate: composition.libraryStore.isLoaded && !composition.renderCoordinator.isExporting && !composition.renderCoordinator.isInspecting,
                        canApply: !composition.renderCoordinator.isExporting && !composition.renderCoordinator.isInspecting,
                        problem: choices.proposalProblem,
                        onApply: { if choices.proposalProblem($0) == nil { composition.editProject.applyAssistantProposal($0) } }
                    )
                }
            }
            .safeAreaInset(edge: .bottom) { RenderActivity(renderer: composition.renderCoordinator) }
            .safeAreaInset(edge: .top) {
                if !busy { CapabilityNotice(capabilities: composition.capabilities) }
            }
            .navigationTitle(selected.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if selected != .console && selected != .captions && selected != .assistant {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Reset") { showingResetConfirmation = true }
                            .disabled(!composition.libraryStore.isLoaded || busy || choices.evidence == nil)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { panel = nil } }
            }
            .confirmationDialog(
                "Reset this video's edit settings?",
                isPresented: $showingResetConfirmation,
                titleVisibility: .visible
            ) {
                Button("Reset to Defaults", role: .destructive) { composition.resetEdits() }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("Restores full trim, original crop and source-aware Apple defaults. Clears the effect stack.")
            }
        }
        .presentationDetents(selected == .console || selected == .export || selected == .assistant || selected == .captions ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var engineNotice: some View {
        if composition.editProject.exportEngine == "Apple" {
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
                capabilities: composition.capabilities,
                project: composition.editProject,
                choices: choices,
                ffmpegSettingsDisabled: composition.renderCoordinator.isExporting || composition.renderCoordinator.isInspecting || composition.editProject.ffmpeg.useCustom,
                canRender: composition.libraryStore.isLoaded && !busy && choices.canRender,
                isExporting: composition.renderCoordinator.isExporting,
                status: composition.renderCoordinator.status,
                onTestRender: renderTestPreview,
                onExport: { Task { await composition.renderCoordinator.export(test: false) } }
            )
            if let result = composition.renderCoordinator.result {
                Section("Rendered result") {
                    Button { composition.playback.select(.output); composition.playback.play(); panel = nil } label: { Label("Watch result", systemImage: "play.rectangle") }
                    ShareLink(item: result) { Label("Share or save to Files", systemImage: "square.and.arrow.up") }
                }
            }
            if let report = composition.renderCoordinator.lastReportURL {
                Section("Processing report") {
                    ShareLink(item: report) { Label("Share last report", systemImage: "doc.text") }
                    if let artifact = composition.renderCoordinator.completedArtifact,
                       artifact.job.motionSummary != nil, report.deletingLastPathComponent() == artifact.job.destination.deletingLastPathComponent() {
                        ShareLink(item: report.deletingLastPathComponent().appendingPathComponent("frames.csv")) {
                            Label("Share frame origins", systemImage: "tablecells")
                        }
                    }
                    Text("Review before sharing. Reports can include local file paths and processing settings.").font(.caption)
                }
            }
            if let trace = composition.renderCoordinator.lastPerformance,
               let data = try? JSONEncoder().encode(trace) {
                Section("Last render performance") {
                    if let seconds = trace.cancellationToCleanup {
                        Text("Cancellation to cleanup · \(seconds.formatted()) s")
                    }
                    ShareLink("Share performance", item:String(decoding:data,as:UTF8.self))
                }
            }
            Section("Advanced · compatibility") {
                EnginePicker(capabilities:composition.capabilities).disabled(busy)
            }
            if composition.editProject.exportEngine == "FFmpeg" { advancedFFmpegControls.disabled(busy) }
        }
    }

    private var advancedFFmpegControls: some View {
        let renderer = composition.renderCoordinator
        let isFFmpegSelected = composition.editProject.exportEngine == "FFmpeg"
        let canInspect = !renderer.isExporting && !renderer.isInspecting
        return AdvancedFFmpegControls(
            project: composition.editProject,
            isFFmpegSelected: isFFmpegSelected,
            hasAudio: choices.hasAudio,
            canEditCustomArguments: isFFmpegSelected && canInspect && choices.canEditExpert,
            canInspect: canInspect,
            isInspecting: renderer.isInspecting,
            commandPreview: { renderer.commandPreview },
            engineLog: { renderer.engineLog },
            onInspect: { Task { await renderer.inspectFFmpeg() } }
        )
    }

    private func renderTestPreview() {
        Task {
            guard let result = await composition.renderCoordinator.export(test: true), composition.renderCoordinator.result == result else { return }
            composition.playback.select(.output)
            composition.playback.play()
            panel = nil
        }
    }

    private var fullscreenPlayer: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if composition.externalDisplays == 0 && composition.playback.hasSelection {
                NativePlayerController(player: composition.playback.player, showsPlaybackControls: true)
                    .ignoresSafeArea()
            }
            VStack {
                HStack {
                    Button { showFullscreen = false } label: { Label("Back to editor", systemImage: "chevron.down").padding(10).background(.black.opacity(0.65), in: Capsule()) }
                    Spacer()
                    Picker("Playback source", selection: Binding(get: { composition.playback.selection }, set: { composition.playback.select($0) })) {
                        Text("Original").tag(PlaybackController.Selection.source)
                        if composition.playback.hasOutput { Text("Result").tag(PlaybackController.Selection.output) }
                    }.pickerStyle(.segmented).frame(maxWidth: 220)
                }
                Spacer()
                HStack {
                    LocalTransport(playback: composition.playback)
                    NativeRoutePicker(playback: composition.playback).frame(width: 44, height: 44)
                    if composition.externalDisplays > 0 { Button("Return video", action: composition.toggleCanvas) }
                }.padding(.horizontal).background(.black.opacity(0.8), in: Capsule())
            }.padding(.top, 12).foregroundStyle(.white)
        }
        .safeAreaInset(edge: .top) { RenderActivity(renderer: composition.renderCoordinator) }
        .statusBarHidden().accessibilityIdentifier("fullscreenPlayer")
    }
}

private struct EditorMediaHeader: View {
    let title: String
    let store: MediaLibraryStore
    @State private var showingDetails = false

    var body: some View {
        HStack {
            Text(title).font(.headline).lineLimit(1)
            Spacer(minLength: 8)
            Text(store.sourceInfo).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Button { showingDetails = true } label: { Image(systemName: "info.circle") }
                .accessibilityLabel("Original stream details")
                .sheet(isPresented: $showingDetails) { SourceDetails(store: store) }
        }
    }
}
