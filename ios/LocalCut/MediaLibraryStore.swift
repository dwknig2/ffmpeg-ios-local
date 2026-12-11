import AVFoundation
import Foundation
import Observation

struct MediaItem: Codable, Identifiable {
    let id: UUID
    let filename: String
    let title: String
    let imported: Date
    var duration: Double? = nil
    var width: Int? = nil
    var height: Int? = nil

    var details: String {
        let size: String?
        if let width, let height { size = "\(width) × \(height)" }
        else { size = nil }
        let length = duration.map(PlaybackController.timestamp)
        return [size, length].compactMap { $0 }.joined(separator: " · ")
    }

    func matchesLibraryQuery(_ query: String) -> Bool {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return true }
        return title.localizedCaseInsensitiveContains(term)
            || details.localizedCaseInsensitiveContains(term)
    }
}

enum StudioError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        if case let .message(text) = self { return text }
        return nil
    }
}

/// Owns imported files, the persisted catalog, and source metadata.
@MainActor
@Observable
final class MediaLibraryStore {
    private(set) var items: [MediaItem] = []
    private(set) var selectedID: UUID?
    private(set) var isImporting = false
    private(set) var isLoading = false
    private(set) var isLoaded = false
    private(set) var appleExportAvailable = true
    private(set) var duration: Double = 0
    private(set) var sourceInfo = "Import a recording to begin."
    private(set) var status = "Ready"
    private(set) var asset: AVURLAsset?
    private(set) var sourceURL: URL?

    @ObservationIgnored private let playback: PlaybackController
    @ObservationIgnored private let ffmpeg = FFmpegService()
    @ObservationIgnored private let storage: URL
    @ObservationIgnored private let manifest: URL
    @ObservationIgnored private var previewURL: URL?
    @ObservationIgnored private var selectionToken = UUID()

    init(playback: PlaybackController) {
        self.playback = playback
        storage = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Media", isDirectory: true)
        manifest = storage.appendingPathComponent("library.json")
        do {
            try FileManager.default.createDirectory(at: storage, withIntermediateDirectories: true)
            if let data = try? Data(contentsOf: manifest) {
                items = try JSONDecoder().decode([MediaItem].self, from: data)
            }
        } catch {
            status = "Library setup: \(error.localizedDescription)"
        }
    }

    func importFile(_ url: URL) async {
        guard !isImporting else { return }
        isImporting = true
        defer { isImporting = false }
        status = "Copying recording into the library…"
        let filename = UUID().uuidString + "." + (url.pathExtension.isEmpty ? "mov" : url.pathExtension)
        let destination = storage.appendingPathComponent(filename)
        do {
            try await Task.detached(priority: .userInitiated) {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                var coordinationError: NSError?
                var copyError: Error?
                NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { source in
                    do { try FileManager.default.copyItem(at: source, to: destination) }
                    catch { copyError = error }
                }
                if let error = coordinationError ?? (copyError as NSError?) { throw error }
            }.value

            let item = MediaItem(id: UUID(), filename: filename, title: url.lastPathComponent, imported: Date())
            var updated = items
            updated.insert(item, at: 0)
            do { try persist(updated) }
            catch { try? FileManager.default.removeItem(at: destination); throw error }
            items = updated
            await select(item)
        } catch {
            status = "Import failed: \(error.localizedDescription)"
        }
    }

    func select(_ item: MediaItem) async {
        let token = UUID()
        selectionToken = token
        selectedID = item.id
        isLoading = true
        defer { if selectionToken == token { isLoading = false } }
        isLoaded = false
        duration = 0
        asset = nil
        sourceURL = storage.appendingPathComponent(item.filename)
        playback.setSource(nil)
        if let previewURL {
            try? FileManager.default.removeItem(at: previewURL)
            self.previewURL = nil
        }

        guard let sourceURL else { return }
        let next = AVURLAsset(url: sourceURL)
        status = "Reading recording…"
        do {
            let mediaDuration = try await next.load(.duration)
            guard token == selectionToken else { return }
            guard mediaDuration.seconds.isFinite, mediaDuration.seconds > 0 else {
                throw StudioError.message("No finite playable duration.")
            }
            let tracks = try await next.loadTracks(withMediaType: .video)
            guard let track = tracks.first else { throw StudioError.message("This version requires a video track.") }
            let natural = try await track.load(.naturalSize)
            let preferred = try await track.load(.preferredTransform)
            guard token == selectionToken else { return }

            let oriented = CGRect(origin: .zero, size: natural).applying(preferred).standardized.size
            sourceInfo = "\(Int(oriented.width)) × \(Int(oriented.height)) · \(Int(mediaDuration.seconds)) seconds"
            updateMetadata(for: item.id, duration: mediaDuration.seconds, width: Int(oriented.width), height: Int(oriented.height))
            duration = mediaDuration.seconds
            asset = next
            appleExportAvailable = true
            playback.setSource(AVPlayerItem(asset: next))
            isLoaded = true
            status = "Source ready. Preview is unfiltered; render a test to inspect edits."
        } catch {
            guard token == selectionToken else { return }
            do {
                status = "Preparing an FFmpeg preview copy…"
                let preview = try await makePreviewProxy(from: sourceURL)
                guard token == selectionToken else { return }
                previewURL = preview
                let previewAsset = AVURLAsset(url: preview)
                let previewDuration = try await previewAsset.load(.duration)
                let tracks = try await previewAsset.loadTracks(withMediaType: .video)
                guard previewDuration.seconds.isFinite, previewDuration.seconds > 0, let track = tracks.first else {
                    throw StudioError.message("FFmpeg created no playable video preview.")
                }
                let size = try await track.load(.naturalSize)
                guard token == selectionToken else { return }
                duration = previewDuration.seconds
                sourceInfo = "FFmpeg preview · \(Int(size.width)) × \(Int(size.height)) · \(Int(duration)) seconds"
                updateMetadata(for: item.id, duration: duration, width: Int(size.width), height: Int(size.height))
                asset = previewAsset
                appleExportAvailable = false
                playback.setSource(AVPlayerItem(asset: previewAsset))
                isLoaded = true
                status = "Preview uses a temporary compatibility transcode. FFmpeg export reads the original file."
            } catch {
                status = "Cannot preview this file: \(error.localizedDescription)"
            }
        }
    }

    private func makePreviewProxy(from source: URL) async throws -> URL {
        let folder = storage.appendingPathComponent("Previews", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let proxy = folder.appendingPathComponent("preview-\(UUID().uuidString).mp4")
        try await ffmpeg.execute(
            ["-y", "-i", source.path, "-map", "0:v:0", "-map", "0:a:0?", "-vf", "scale='min(1280,iw)':-2", "-c:v", "libx264", "-preset", "ultrafast", "-crf", "28", "-c:a", "aac", "-b:a", "96k", "-movflags", "+faststart", proxy.path]
        )
        let size = (try? proxy.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard FileManager.default.fileExists(atPath: proxy.path), size > 0 else {
            throw StudioError.message("FFmpeg could not decode this media into a preview.")
        }
        return proxy
    }

    private func updateMetadata(for id: UUID, duration: Double, width: Int, height: Int) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        var updated = items
        updated[index].duration = duration
        updated[index].width = width
        updated[index].height = height
        do {
            try persist(updated)
            items = updated
        } catch {
            status = "Could not save library details: \(error.localizedDescription)"
        }
    }

    private func persist(_ items: [MediaItem]) throws {
        let data = try JSONEncoder().encode(items)
        try data.write(to: manifest, options: .atomic)
    }
}
