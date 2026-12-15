import AVFoundation
import Foundation
import Observation
import Speech

@MainActor
protocol CaptionTranscribing: AnyObject {
    func cancel() async
    func transcribe(sourceURL: URL, status: @escaping (String) -> Void) async throws -> [CaptionCue]
}

/// Owns per-source caption drafts and their SRT export. Speech work stays separate
/// from the shared playback session and the video render coordinators.
@MainActor
@Observable
final class CaptionStore {
    private(set) var cues: [CaptionCue] = []
    private(set) var isGenerating = false
    private(set) var status = "Generate captions for the selected video."
    private(set) var shareURL: URL?
    @ObservationIgnored private var mediaID: UUID?
    @ObservationIgnored private var selectionGeneration = UUID()
    @ObservationIgnored private var cancellationRequested = false
    @ObservationIgnored private var transcriber: CaptionTranscribing?
    @ObservationIgnored private let makeTranscriber: (() -> CaptionTranscribing)?
    @ObservationIgnored private let storage: URL

    init(storage: URL? = nil, makeTranscriber: (() -> CaptionTranscribing)? = nil) {
        self.makeTranscriber = makeTranscriber
        self.storage = storage ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Captions", isDirectory: true)
    }

    func clearSelection() {
        selectionGeneration = UUID()
        if isGenerating { cancelGeneration() }
        mediaID = nil
        cues = []
        shareURL = nil
        status = "Generate captions for the selected video."
    }

    func load(for id: UUID) {
        guard mediaID != id else { return }
        clearSelection()
        mediaID = id
        shareURL = nil
        do {
            try FileManager.default.createDirectory(at: storage, withIntermediateDirectories: true)
            let file = storage.appendingPathComponent("\(id.uuidString).json")
            if let data = try? Data(contentsOf: file) {
                cues = try JSONDecoder().decode([CaptionCue].self, from: data)
                status = cues.isEmpty ? "No captions saved for this video." : "\(cues.count) caption cues saved."
            } else {
                cues = []
                status = "Generate captions for the selected video."
            }
        } catch {
            cues = []
            status = "Could not load captions: \(error.localizedDescription)"
        }
    }

    func generate(from sourceURL: URL?) async {
        guard !isGenerating else { return }
        guard let mediaID, let sourceURL else {
            status = "Select a video before generating captions."
            return
        }
        let worker: CaptionTranscribing
        if let makeTranscriber {
            worker = makeTranscriber()
        } else {
            guard #available(iOS 26.0, *) else {
                status = "Native transcription requires iOS 26 or later."
                return
            }
            guard SpeechTranscriber.isAvailable else {
                status = "Apple's on-device transcription is unavailable on this device."
                return
            }
            worker = NativeCaptionTranscriber()
        }

        // Invalidate callbacks from earlier attempts, including retries on the same clip.
        let generation = UUID()
        selectionGeneration = generation
        cancellationRequested = false
        isGenerating = true
        shareURL = nil
        status = "Preparing audio for transcription…"
        transcriber = worker
        defer {
            transcriber = nil
            isGenerating = false
        }

        do {
            let result = try await worker.transcribe(sourceURL: sourceURL) { [weak self] message in
                guard let self, self.isGenerating, self.selectionGeneration == generation, !self.cancellationRequested else { return }
                self.status = message
            }
            try Task.checkCancellation()
            guard selectionGeneration == generation, self.mediaID == mediaID else { return }
            if cancellationRequested { throw CancellationError() }
            try save(result, for: mediaID)
            cues = result
            status = result.isEmpty ? "No speech was detected." : "Review \(result.count) caption cues, then export SRT."
        } catch is CancellationError {
            if selectionGeneration == generation { status = "Caption generation cancelled." }
        } catch {
            if selectionGeneration == generation {
                status = cancellationRequested ? "Caption generation cancelled." : "Caption generation failed: \(error.localizedDescription)"
            }
        }
    }

    func cancelGeneration() {
        guard isGenerating, !cancellationRequested else { return }
        cancellationRequested = true
        if let worker = transcriber {
            Task { await worker.cancel() }
        }
        status = "Cancelling caption generation…"
    }

    func updateText(_ text: String, for cueID: UUID) {
        guard let index = cues.firstIndex(where: { $0.id == cueID }) else { return }
        cues[index].text = text
        persistCurrentCues()
    }

    func remove(_ cueID: UUID) {
        cues.removeAll { $0.id == cueID }
        persistCurrentCues()
    }

    func exportSRT() {
        guard let mediaID, !cues.isEmpty else {
            status = "Generate captions before exporting an SRT file."
            return
        }
        do {
            let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Exports", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appendingPathComponent("LocalCut-Captions-\(mediaID.uuidString.prefix(8)).srt")
            try Data(SRTDocument.text(from: cues).utf8).write(to: file, options: .atomic)
            shareURL = file
            status = "SRT saved in Files → Local Cut → Exports."
        } catch {
            status = "Could not export SRT: \(error.localizedDescription)"
        }
    }

    private func save(_ cues: [CaptionCue], for id: UUID) throws {
        try FileManager.default.createDirectory(at: storage, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(cues)
        try data.write(to: storage.appendingPathComponent("\(id.uuidString).json"), options: .atomic)
    }

    private func persistCurrentCues() {
        guard let mediaID else { return }
        shareURL = nil
        do {
            try save(cues, for: mediaID)
            status = "Caption edits saved."
        } catch {
            status = "Could not save caption edits: \(error.localizedDescription)"
        }
    }
}

@available(iOS 26.0, *)
@MainActor
private final class NativeCaptionTranscriber: CaptionTranscribing {
    private var exporter: AVAssetExportSession?
    private var analyzer: SpeechAnalyzer?
    private var cancelled = false
    private let ffmpeg = FFmpegService()

    func cancel() async {
        cancelled = true
        exporter?.cancelExport()
        if let analyzer { try? await analyzer.cancelAndFinishNow() }
        ffmpeg.cancel()
    }

    func transcribe(sourceURL: URL, status: @escaping (String) -> Void) async throws -> [CaptionCue] {
        cancelled = false
        let audioURL = try await makeAudioFile(from: sourceURL, status: status)
        defer { try? FileManager.default.removeItem(at: audioURL) }
        try checkCancelled()

        status("Checking language and downloading Apple's speech model if needed…")
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale.current) else {
            throw StudioError.message("No supported transcription language matches the device language.")
        }
        let transcriber = SpeechTranscriber(locale: locale, preset: .transcription)
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }
        try checkCancelled()

        status("Transcribing on device in \(locale.localizedString(forIdentifier: locale.identifier) ?? locale.identifier)…")
        let input = try AVAudioFile(forReading: audioURL)
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        self.analyzer = analyzer
        let resultsTask = Task<[CaptionCue], Error> {
            var cues: [CaptionCue] = []
            for try await result in transcriber.results where result.isFinal {
                let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                let start = result.range.start.seconds
                let duration = result.range.duration.seconds
                guard !text.isEmpty, start.isFinite, duration.isFinite, start >= 0 else { continue }
                cues.append(CaptionCue(start: start, end: max(start + 0.2, start + duration), text: text))
            }
            return cues.sorted { $0.start < $1.start }
        }

        do {
            let lastSample = try await analyzer.analyzeSequence(from: input)
            if let lastSample { try await analyzer.finalizeAndFinish(through: lastSample) }
            else { try await analyzer.cancelAndFinishNow() }
            let cues = try await resultsTask.value
            self.analyzer = nil
            try checkCancelled()
            return cues
        } catch {
            try? await analyzer.cancelAndFinishNow()
            resultsTask.cancel()
            self.analyzer = nil
            throw error
        }
    }

    private func makeAudioFile(from sourceURL: URL, status: @escaping (String) -> Void) async throws -> URL {
        let temporary = FileManager.default.temporaryDirectory
        let destination = temporary.appendingPathComponent("LocalCut-\(UUID().uuidString).m4a")
        do {
            let asset = AVURLAsset(url: sourceURL)
            let tracks = try await asset.loadTracks(withMediaType: .audio)
            try checkCancelled()
            guard !tracks.isEmpty else { throw StudioError.message("This video has no audio track to transcribe.") }
            let preset = AVAssetExportPresetAppleM4A
            if AVAssetExportSession.exportPresets(compatibleWith: asset).contains(preset),
               let session = AVAssetExportSession(asset: asset, presetName: preset) {
                session.outputURL = destination
                session.outputFileType = .m4a
                session.shouldOptimizeForNetworkUse = false
                exporter = session
                status("Extracting audio with AVFoundation…")
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    session.exportAsynchronously { continuation.resume() }
                }
                exporter = nil
                try checkCancelled()
                if session.status == .completed,
                   ((try? destination.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) > 0 {
                    return destination
                }
                try? FileManager.default.removeItem(at: destination)
            }
        } catch is CancellationError {
            try? FileManager.default.removeItem(at: destination)
            throw CancellationError()
        } catch {
            try? FileManager.default.removeItem(at: destination)
            guard !cancelled else { throw CancellationError() }
        }

        // FFmpeg is a compatibility decoder for source formats AVFoundation cannot extract.
        let fallback = temporary.appendingPathComponent("LocalCut-\(UUID().uuidString).wav")
        status("Using FFmpeg to decode this audio format…")
        do {
            try checkCancelled()
            try await ffmpeg.execute(["-y", "-i", sourceURL.path, "-map", "0:a:0", "-vn", "-ac", "1", "-ar", "16000", "-c:a", "pcm_s16le", fallback.path])
            let size = (try? fallback.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size > 44 else { throw StudioError.message("Audio extraction produced an empty file.") }
            return fallback
        } catch {
            try? FileManager.default.removeItem(at: fallback)
            if cancelled { throw CancellationError() }
            throw error
        }
    }

    private func checkCancelled() throws {
        if cancelled || Task.isCancelled { throw CancellationError() }
    }
}
