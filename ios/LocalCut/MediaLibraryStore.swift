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
    // nil means legacy catalog metadata has not been verified against the original.
    var sourceMetadataVerified: Bool? = nil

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

struct MediaSelection: Equatable, Sendable, Codable {
    let mediaID: UUID
    let generation: UUID
}

struct MediaProbe {
    let duration: Double
    let width: Int
    let height: Int
}

struct PlaybackProxyDescriptor {
    let selection: MediaSelection
    let url: URL
    let metadata: MediaProbe
    let originalDuration: Double?

    var timingNote: String {
        guard let originalDuration else { return "Original duration unknown. Trim timing is approximate." }
        return String(format: "Original %.3f s, preview %.3f s. Trim timing is approximate.",
                      originalDuration, metadata.duration)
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
    @ObservationIgnored private var proxyService: FFmpegService?
    @ObservationIgnored private let nativeProbe: ((AVURLAsset) async throws -> MediaProbe)?
    @ObservationIgnored private let proxyEncoder: ((URL, URL) async throws -> Void)?
    @ObservationIgnored private let storage: URL
    @ObservationIgnored private let manifest: URL
    private(set) var proxyDescriptor: PlaybackProxyDescriptor?
    private(set) var currentSelection: MediaSelection?
    private(set) var sourceDescriptor: SourceDescriptor?
    private(set) var pendingCompatibility: MediaItem?
    private(set) var inspectionStatus = "No recording selected."
    @ObservationIgnored private var inspection: Task<Void, Never>?

    private(set) var inspectionProgress: Double?
    private var inspectionID = UUID()

    func cancelInspection() {
        inspectionID = UUID()
        inspection?.cancel()
        inspection = nil
        inspectionProgress = nil
    }

    func retryInspection(compatibility: Bool = false) {
        guard let url = sourceURL, let selection = currentSelection, isLoaded else { return }
        inspectOriginal(url, selection: selection, compatibility: compatibility)
    }

    private func inspectOriginal(_ url: URL, selection: MediaSelection, compatibility: Bool = false) {
        cancelInspection()
        let id = inspectionID
        sourceDescriptor = nil
        inspectionProgress = 0
        inspectionStatus = compatibility ? "Inspecting original with FFprobe…" : "Inspecting original with Apple…"
        inspection = Task(priority: .utility) { [weak self] in
            defer {
                if self?.inspectionID == id {
                    self?.inspectionProgress = nil
                    self?.inspection = nil
                }
            }
            do {
                let descriptor: SourceDescriptor
                if compatibility {
                    descriptor = try await SourceInspection.read(url, selection: selection)
                } else {
                    descriptor = try await NativeInspection.read(url, selection: selection) { [weak self] value in
                        guard let self, self.inspectionID == id, self.currentSelection == selection else { return }
                        self.inspectionProgress = value
                        self.inspectionStatus = "Apple inspection · " + value.formatted(.percent.precision(.fractionLength(0)))
                    }
                }
                try Task.checkCancellation()
                guard let self, self.currentSelection == selection, self.inspectionID == id else { return }
                guard descriptor.revision == (try RenderJob.Revision(source: url)) else {
                    throw StudioError.message("Recording changed. Select it again.")
                }
                self.sourceDescriptor = descriptor
                self.inspectionStatus = compatibility ? "FFprobe compatibility inspection" : "Apple inspection complete"
            } catch {
                guard let self, self.inspectionID == id, self.currentSelection == selection else { return }
                self.inspectionStatus = error.localizedDescription
            }
        }
    }

    func waitForInspection() async {
        await inspection?.value
    }

    init(playback: PlaybackController, storage: URL? = nil,
         nativeProbe: ((AVURLAsset) async throws -> MediaProbe)? = nil,
         proxyEncoder: ((URL, URL) async throws -> Void)? = nil) {
        self.playback = playback
        self.nativeProbe = nativeProbe
        self.proxyEncoder = proxyEncoder
        self.storage = storage ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Media", isDirectory: true)
        manifest = self.storage.appendingPathComponent("library.json")
        do {
            try FileManager.default.createDirectory(at: self.storage, withIntermediateDirectories: true)
            if let data = try? Data(contentsOf: manifest) {
                items = try JSONDecoder().decode([MediaItem].self, from: data)
            }
        } catch {
            status = "Library setup: \(error.localizedDescription)"
        }
    }

    // Called once by the shared composition root before any scene can select media.
    func removeOrphanedPreviewsAtLaunch() {
        guard currentSelection == nil else { return }
        let folder = storage.appendingPathComponent("Previews", isDirectory: true)
        let fm = FileManager.default
        guard fm.fileExists(atPath: folder.path) else { return }
        do {
            let info = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard info.isDirectory == true, info.isSymbolicLink == false else { return }
            let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey]
            let files = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))
            for file in files where file.pathExtension == "mp4" {
                let stem = file.deletingPathExtension().lastPathComponent
                guard stem.hasPrefix("preview-"),
                      UUID(uuidString: String(stem.dropFirst("preview-".count))) != nil,
                      let values = try? file.resourceValues(forKeys: keys),
                      values.isRegularFile == true, values.isSymbolicLink == false else { continue }
                do { try fm.removeItem(at: file) }
                catch { status = "Preview cleanup: \(error.localizedDescription)" }
            }
        } catch {
            status = "Preview cleanup: \(error.localizedDescription)"
        }
    }

    func importFile(_ url: URL,
                    onBegin: (MediaSelection) -> Void = { _ in },
                    onCommit: (MediaSelection) -> Void = { _ in }) async {
        guard !isImporting, !isLoading else { return }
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

            await registerImport(destination, title: url.lastPathComponent, onBegin: onBegin, onCommit: onCommit)
        } catch {
            status = "Import failed: \(error.localizedDescription)"
        }
    }

    func importPhoto(load: () async throws -> PhotosMovie?,
                     onBegin: (MediaSelection) -> Void = { _ in },
                     onCommit: (MediaSelection) -> Void = { _ in }) async {
        guard !isImporting, !isLoading else { return }
        isImporting = true
        defer { isImporting = false }
        status = "Loading video from Photos…"
        do {
            guard let movie = try await load() else {
                throw StudioError.message("Video unavailable. Download it in Photos and try again.")
            }
            try Task.checkCancellation()
            let destination = storage.appendingPathComponent(UUID().uuidString).appendingPathExtension(movie.url.pathExtension)
            try await Task.detached(priority: .userInitiated) {
                try FileManager.default.moveItem(at: movie.url, to: destination)
            }.value
            if Task.isCancelled {
                try? FileManager.default.removeItem(at: destination)
                throw CancellationError()
            }
            await registerImport(destination, title: movie.title, onBegin: onBegin, onCommit: onCommit)
        } catch is CancellationError {
            status = "Photos import cancelled."
        } catch {
            status = "Photos import failed: \(error.localizedDescription)"
        }
    }

    private func registerImport(_ destination: URL, title: String,
                                onBegin: (MediaSelection) -> Void, onCommit: (MediaSelection) -> Void) async {
        do {
            let item = MediaItem(id: UUID(), filename: destination.lastPathComponent, title: title, imported: Date())
            var updated = items
            updated.insert(item, at: 0)
            do { try persist(updated) }
            catch { try? FileManager.default.removeItem(at: destination); throw error }
            items = updated
            await select(item, onBegin: onBegin, onCommit: onCommit)
        } catch {
            status = "Import failed: \(error.localizedDescription)"
        }
    }

    @discardableResult
    func select(_ item: MediaItem, allowCompatibility: Bool = false,
                onBegin: (MediaSelection) -> Void = { _ in },
                onCommit: (MediaSelection) -> Void = { _ in }) async -> Bool {
        let selection = MediaSelection(mediaID: item.id, generation: UUID())
        cancelInspection()
        sourceDescriptor = nil
        pendingCompatibility = nil
        inspectionStatus = "Waiting for recording…"
        currentSelection = selection
        selectedID = item.id
        isLoading = true
        defer { if currentSelection == selection { isLoading = false } }
        isLoaded = false
        appleExportAvailable = false
        duration = 0
        asset = nil
        let source = storage.appendingPathComponent(item.filename)
        sourceURL = source
        playback.setSource(nil)
        proxyService?.cancel()
        proxyService = nil
        if let proxyDescriptor {
            try? FileManager.default.removeItem(at: proxyDescriptor.url)
            self.proxyDescriptor = nil
        }
        sourceInfo = "Reading recording…"
        status = sourceInfo
        onBegin(selection)

        let next = AVURLAsset(url: source)
        // Never use measurements from an unverified legacy catalog as source timing.
        let verified = items.first { $0.id == item.id && $0.sourceMetadataVerified == true }
        var originalDuration = verified?.duration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        do {
            let metadata = try await probe(next) { originalDuration = $0 }
            guard currentSelection == selection else { return false }
            try Task.checkCancellation()
            updateMetadata(for: item.id, duration: metadata.duration, width: metadata.width, height: metadata.height)
            sourceInfo = "\(metadata.width) × \(metadata.height) · \(Int(metadata.duration)) seconds"
            duration = metadata.duration
            asset = next
            appleExportAvailable = true
            playback.setSource(AVPlayerItem(asset: next))
            status = "Source ready. Preview is unfiltered; render a test to inspect edits."
            isLoaded = true
            inspectOriginal(source, selection: selection)
            onCommit(selection)
            return true
        } catch is CancellationError {
            guard currentSelection == selection else { return false }
            status = "Selection cancelled."
            return true
        } catch {
            guard currentSelection == selection else { return false }
            guard !Task.isCancelled else {
                status = "Selection cancelled."
                return true
            }
            guard allowCompatibility || proxyEncoder != nil else {
                pendingCompatibility = item
                status = "Apple could not open this recording. You can create a compatibility preview."
                return true
            }
            status = "Preparing an FFmpeg preview copy…"
            let service = FFmpegService()
            proxyService = service
            defer { if proxyService === service { proxyService = nil } }
            var unownedProxy: URL?
            defer {
                if let unownedProxy { try? FileManager.default.removeItem(at: unownedProxy) }
            }
            do {
                let preview = try await makePreviewProxy(from: source, service: service)
                unownedProxy = preview
                guard currentSelection == selection else { return false }
                try Task.checkCancellation()
                let previewAsset = AVURLAsset(url: preview)
                let metadata = try await probe(previewAsset)
                guard currentSelection == selection else { return false }
                try Task.checkCancellation()
                let descriptor = PlaybackProxyDescriptor(selection: selection, url: preview,
                                                         metadata: metadata, originalDuration: originalDuration)
                proxyDescriptor = descriptor
                unownedProxy = nil // The selected session now owns this file.
                duration = metadata.duration
                sourceInfo = "FFmpeg preview · \(metadata.width) × \(metadata.height) · \(Int(metadata.duration)) seconds"
                // Proxy measurements must never replace the original catalog metadata.
                asset = previewAsset
                appleExportAvailable = false
                playback.setSource(AVPlayerItem(asset: previewAsset))
                status = "\(descriptor.timingNote) FFmpeg export reads the original file."
                isLoaded = true
                inspectOriginal(source, selection: selection, compatibility: allowCompatibility)
                onCommit(selection)
                return true
            } catch {
                guard currentSelection == selection else { return false }
                status = error is CancellationError ? "Selection cancelled." : "Cannot preview this file: \(error.localizedDescription)"
                return true
            }
        }
    }

    private func probe(_ asset: AVURLAsset, onDuration: (Double) -> Void = { _ in }) async throws -> MediaProbe {
        if let nativeProbe { return try await nativeProbe(asset) }
        let mediaDuration = try await asset.load(.duration)
        guard mediaDuration.seconds.isFinite, mediaDuration.seconds > 0 else {
            throw StudioError.message("No finite playable duration.")
        }
        onDuration(mediaDuration.seconds)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        guard let track = tracks.first else { throw StudioError.message("This version requires a video track.") }
        let natural = try await track.load(.naturalSize)
        let preferred = try await track.load(.preferredTransform)
        let oriented = CGRect(origin: .zero, size: natural).applying(preferred).standardized.size
        guard oriented.width.isFinite, oriented.height.isFinite, oriented.width > 0, oriented.height > 0 else {
            throw StudioError.message("Invalid source dimensions.")
        }
        return MediaProbe(duration: mediaDuration.seconds, width: Int(oriented.width), height: Int(oriented.height))
    }

    private func makePreviewProxy(from source: URL, service: FFmpegService) async throws -> URL {
        let measurementStart = ProcessInfo.processInfo.systemUptime
        defer { PerformanceSample.logDuration("preview proxy", from: measurementStart) }
        let folder = storage.appendingPathComponent("Previews", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let proxy = folder.appendingPathComponent("preview-\(UUID().uuidString).mp4")
        var complete = false
        defer { if !complete { try? FileManager.default.removeItem(at: proxy) } }
        if let proxyEncoder {
            try await proxyEncoder(source, proxy)
        } else {
            try await service.execute(
                ["-y", "-i", source.path, "-map", "0:v:0", "-map", "0:a:0?", "-vf", "scale='min(1280,iw)':-2", "-c:v", "libx264", "-preset", "ultrafast", "-crf", "28", "-c:a", "aac", "-b:a", "96k", "-movflags", "+faststart", proxy.path]
            )
        }
        try Task.checkCancellation()
        let size = (try? proxy.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard FileManager.default.fileExists(atPath: proxy.path), size > 0 else {
            throw StudioError.message("FFmpeg could not decode this media into a preview.")
        }
        complete = true
        return proxy
    }

    private func updateMetadata(for id: UUID, duration: Double, width: Int, height: Int) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        var updated = items
        updated[index].duration = duration
        updated[index].width = width
        updated[index].height = height
        updated[index].sourceMetadataVerified = true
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
