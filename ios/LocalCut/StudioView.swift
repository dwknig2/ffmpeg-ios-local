import AVKit
import SwiftUI
import UniformTypeIdentifiers

struct StudioView: View {
    @ObservedObject var model: StudioModel
    @State private var showImporter = false
    @State private var resultPlayer: AVPlayer?
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button { showImporter = true } label: { Label("Import from Files", systemImage: "plus.rectangle.on.folder") }
                        .disabled(model.exporting || model.importing || model.inspecting)
                    Text("Imports are copied into Local Cut so access survives relaunch.")
                        .font(.caption).foregroundStyle(.secondary)
                    ForEach(model.library) { item in
                        Button {
                            Task { await model.select(item) }
                        } label: {
                            HStack { Text(item.title).lineLimit(2); Spacer()
                                if item.id == model.selectedID { Image(systemName: "checkmark.circle.fill") }
                            }
                        }.disabled(model.exporting || model.importing || model.inspecting)
                    }
                } header: { Text("Library") }
                Section("Processing engine") {
                    Picker("Export engine", selection: $model.exportEngine) {
                        Text("Native FFmpeg · editing & codecs").tag("FFmpeg")
                        Text("Apple · basic crop/export").tag("Apple")
                    }.disabled(model.exporting || model.inspecting)
                    Text("FFmpeg " + FFmpegService.version + " · full-GPL native libraries bundled")
                        .font(.caption).accessibilityIdentifier("ffmpegVersion")
                    Button("Inspect native filters & encoders") { Task { await model.inspectFFmpeg() } }
                        .disabled(model.exporting || model.inspecting || model.importing)
                }
                if model.loaded {
                    Section("Source preview") {
                        if model.externalDisplays == 0 {
                            VideoPlayer(player: model.player).frame(minHeight: 220)
                        } else {
                            Label("Canvas on external display", systemImage: "display.2")
                        }
                        Text(model.sourceInfo).font(.caption).foregroundStyle(.secondary)
                        HStack {
                            Button("Play") { model.player.play() }
                            Spacer()
                            Button("Pause") { model.player.pause() }
                        }
                        Text("Original preview. Render a test to inspect the crop.").font(.caption)
                    }
                    Section("Trim") {
                        HStack { Text("Start (seconds)"); Spacer(); TextField("0", value: $model.start, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                        HStack { Text("End (seconds)"); Spacer(); TextField("End", value: $model.end, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                        HStack {
                            Button("Mark start") { model.markStart() }; Spacer()
                            Button("Mark end") { model.markEnd() }
                        }
                    }.disabled(model.exporting || model.inspecting)
                    Section("Crop & output") {
                        Picker("Framing", selection: $model.crop) { ForEach(CropMode.allCases) { Text($0.rawValue).tag($0) } }
                        if model.crop != .original {
                            Text("Vertical framing · \(Int(model.cropPosition * 100))%")
                            Slider(value: $model.cropPosition, in: 0...1)
                            Text("0% keeps the top; 100% keeps the bottom. Horizontal framing is centered.").font(.caption)
                        }
                        Picker("Encoding", selection: $model.codec) {
                            Text("HEVC · space efficient").tag("HEVC")
                            Text("H.264 · compatible").tag("H.264")
                        }
                        Text(model.exportEngine == "Apple" ? "Apple preset export at the cropped resolution. Encoder selection is system-managed." : "Crop and trim apply to FFmpeg output. Source preview is unfiltered; render a test for comparison.")
                            .font(.caption).foregroundStyle(.secondary)
                    }.disabled(model.exporting || model.inspecting)
                    if model.exportEngine == "FFmpeg" { FFmpegControls(model: model) }
                    Section("Export") {
                        if model.exporting {
                            ProgressView(value: Double(model.progress))
                            Button("Cancel export", role: .destructive) { model.cancelExport() }
                        } else {
                            Button("Render 10-second test") { Task { await model.export(test: true) } }
                            Button("Export selected range") { Task { await model.export(test: false) } }
                        }
                    }
                }
                Section("Activity") {
                    if model.importing { ProgressView("Importing…") }
                    Text(model.status).font(.callout).textSelection(.enabled)
                }
                if !model.engineLog.isEmpty {
                    Section("FFmpeg log") {
                        ScrollView { Text(model.engineLog).font(.system(.caption2, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 240)
                        Button("Copy engine log") { UIPasteboard.general.string = model.engineLog }
                    }
                }
                if let result = model.result {
                    Section("Result") {
                        VideoPlayer(player: resultPlayer).frame(minHeight: 220)
                        ShareLink(item: result) { Label("Share / Save to Files", systemImage: "square.and.arrow.up") }
                    }
                }
                Section("External canvas") {
                    Label(model.externalDisplays > 0 ? "External scene connected" : "No external scene connected", systemImage: "display.2")
                    Text("Connect a compatible wired display or AirPlay receiver. When iOS offers an external app scene, Local Cut uses it for the canvas while this screen keeps the controls. AirPlay support depends on the receiver; mirroring alone does not guarantee an independent scene.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Local Cut")
            .tint(.mint)
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.movie], allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls): if let url = urls.first { Task { await model.importFile(url) } }
                case .failure(let error): model.status = "Import: \(error.localizedDescription)"
                }
            }
            .onChange(of: model.result) { _, url in
                resultPlayer?.pause()
                resultPlayer = url.map { AVPlayer(url: $0) }
            }
            .onDisappear { resultPlayer?.pause() }
        }
    }
}

struct ExternalCanvas: View {
    @ObservedObject var model: StudioModel
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if model.loaded {
                CanvasPlayer(player: model.player).ignoresSafeArea()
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

struct CanvasPlayer: UIViewControllerRepresentable {
    let player: AVPlayer
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.showsPlaybackControls = false
        controller.videoGravity = .resizeAspect
        return controller
    }
    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        controller.player = player
    }
    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: ()) { controller.player = nil }
}
