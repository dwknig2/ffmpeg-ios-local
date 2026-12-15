import AVFoundation
import XCTest
@testable import LocalCut

@MainActor
final class MediaSelectionTests: XCTestCase {
    func testOverlappingSelectionsProtectCurrentRecipeCaptionsPlaybackAndStatus() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
        let a = MediaItem(id: UUID(), filename: "a.mov", title: "A", imported: Date())
        let b = MediaItem(id: UUID(), filename: "b.mkv", title: "B", imported: Date())
        let c = MediaItem(id: UUID(), filename: "c.mov", title: "C", imported: Date())
        let playback = PlaybackController()
        let sourceGate = ProxyGate()
        let previewGate = ProxyGate()
        let library = MediaLibraryStore(playback: playback, storage: folder, nativeProbe: { asset in
            switch asset.url.lastPathComponent {
            case "a.mov":
                await sourceGate.pause()
                return MediaProbe(duration: 20, width: 640, height: 360)
            case "b.mkv":
                throw StudioError.message("Needs proxy")
            case "c.mov":
                return MediaProbe(duration: 9, width: 640, height: 360)
            default:
                await previewGate.pause()
                throw StudioError.message("Stale preview failure")
            }
        }, proxyEncoder: { _, output in try Data([1]).write(to: output) })
        let project = EditingProject(defaults: defaults)
        project.load(for: c.id, duration: 9)
        project.setTrim(start: 2, end: 7)
        let saved = [CaptionCue(start: 2, end: 3, text: "C only")]
        try JSONEncoder().encode(saved).write(to: folder.appendingPathComponent("\(c.id.uuidString).json"))
        let root = StudioCompositionRoot(playback: playback, library: library, project: project,
                                         captions: CaptionStore(storage: folder))
        let first = Task { await root.select(a) }
        await sourceGate.waitUntilPaused()
        let second = Task { await root.select(b) }
        await previewGate.waitUntilPaused()
        let selected = await root.select(c)
        XCTAssertTrue(selected)
        let current = library.currentSelection
        let item = try XCTUnwrap(playback.player.currentItem)
        let status = library.status
        root.renderCoordinator.status = "C edited"
        previewGate.resume()
        sourceGate.resume()
        let staleA = await first.value
        let staleB = await second.value
        XCTAssertFalse(staleA)
        XCTAssertFalse(staleB)
        XCTAssertEqual(library.currentSelection, current)
        XCTAssertEqual(library.selectedID, c.id)
        XCTAssertEqual(library.status, status)
        XCTAssertEqual(root.renderCoordinator.status, "C edited")
        XCTAssertTrue(playback.player.currentItem === item)
        XCTAssertEqual(project.start, 2)
        XCTAssertEqual(project.end, 7)
        XCTAssertEqual(root.captions.cues, saved)
        XCTAssertNil(library.proxyDescriptor)
        XCTAssertFalse(library.isLoading)
        let previews = folder.appendingPathComponent("Previews")
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: previews.path).isEmpty)
    }

    func testStartupCleanupAndOriginalMetadataReverification() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let previews = folder.appendingPathComponent("Previews")
        let fm = FileManager.default
        try fm.createDirectory(at: previews, withIntermediateDirectories: true)
        let item = MediaItem(id: UUID(), filename: "original.mov", title: "clip", imported: Date(),
                             duration: 8, width: 1280, height: 720)
        let original = folder.appendingPathComponent(item.filename)
        let contents = Data([3, 4, 5])
        try contents.write(to: original)
        let manifest = folder.appendingPathComponent("library.json")
        try JSONEncoder().encode([item]).write(to: manifest)
        let orphan = previews.appendingPathComponent("preview-\(UUID().uuidString).mp4")
        let unrelated = previews.appendingPathComponent("preview-personal.mp4")
        let link = previews.appendingPathComponent("preview-\(UUID().uuidString).mp4")
        try contents.write(to: orphan)
        try contents.write(to: unrelated)
        try fm.createSymbolicLink(at: link, withDestinationURL: original)
        let library = MediaLibraryStore(playback: PlaybackController(), storage: folder, nativeProbe: { _ in
            MediaProbe(duration: 9, width: 3840, height: 2160)
        })
        library.removeOrphanedPreviewsAtLaunch()
        XCTAssertFalse(fm.fileExists(atPath: orphan.path))
        XCTAssertTrue(fm.fileExists(atPath: link.path))
        XCTAssertTrue(fm.fileExists(atPath: unrelated.path))
        XCTAssertEqual(try Data(contentsOf: original), contents)
        await library.select(item)
        let reloaded = try JSONDecoder().decode([MediaItem].self, from: Data(contentsOf: manifest))
        XCTAssertEqual(reloaded.first?.sourceMetadataVerified, true)
        XCTAssertEqual(reloaded.first?.duration, 9)
        XCTAssertEqual(reloaded.first?.width, 3840)
        XCTAssertEqual(reloaded.first?.height, 2160)
    }

    func testFailedEncodeRemovesPartialFileAndRetryKeepsVerifiedOriginalTiming() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let item = MediaItem(id: UUID(), filename: "a.mkv", title: "A", imported: Date(),
                             duration: 9, width: 3840, height: 2160, sourceMetadataVerified: true)
        try JSONEncoder().encode([item]).write(to: folder.appendingPathComponent("library.json"))
        var fail = true
        let library = MediaLibraryStore(playback: PlaybackController(), storage: folder, nativeProbe: { asset in
            if asset.url.lastPathComponent == item.filename { throw StudioError.message("Needs proxy") }
            return MediaProbe(duration: 8, width: 1280, height: 720)
        }, proxyEncoder: { _, output in
            try Data([1]).write(to: output)
            if fail { throw StudioError.message("Interrupted") }
        })
        await library.select(item)
        let previews = folder.appendingPathComponent("Previews")
        XCTAssertFalse(library.isLoaded)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: previews.path).isEmpty)
        fail = false
        await library.select(item)
        let proxy = try XCTUnwrap(library.proxyDescriptor)
        XCTAssertEqual(proxy.originalDuration, 9)
        XCTAssertEqual(proxy.metadata.duration, 8)
        XCTAssertEqual(library.duration, 8)
        XCTAssertTrue(library.status.contains("approximate"))
        await library.select(MediaItem(id: UUID(), filename: "c.mov", title: "C", imported: Date()))
        XCTAssertFalse(FileManager.default.fileExists(atPath: proxy.url.path))
    }

    func testSupersededSameMediaGenerationCannotCommit() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let gate = ProbeGate()
        let item = MediaItem(id: UUID(), filename: "a.mov", title: "A", imported: Date())
        let other = MediaItem(id: UUID(), filename: "b.mov", title: "B", imported: Date())
        let library = MediaLibraryStore(playback: PlaybackController(), storage: folder, nativeProbe: { asset in
            try await gate.probe(asset)
        })
        var commits: [MediaSelection] = []
        let first = Task { await library.select(item, onCommit: { commits.append($0) }) }
        await gate.waitForFirstProbe()
        let second = await library.select(other, onCommit: { commits.append($0) })
        XCTAssertTrue(second)
        let third = await library.select(item, onCommit: { commits.append($0) })
        XCTAssertTrue(third)
        let latest = library.currentSelection
        gate.resumeFirst()
        let stale = await first.value
        XCTAssertFalse(stale)
        XCTAssertEqual(library.currentSelection, latest)
        XCTAssertEqual(library.selectedID, item.id)
        XCTAssertEqual(commits.count, 2)
        XCTAssertEqual(commits.last, latest)
        XCTAssertTrue(library.isLoaded)
    }

    func testSupersededProxyIsDeletedAndDoesNotReplaceCatalogMetadata() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let item = MediaItem(id: UUID(), filename: "unsupported.mkv", title: "Original", imported: Date(), duration: 9, width: 3840, height: 2160)
        let other = MediaItem(id: UUID(), filename: "native.mov", title: "Native", imported: Date())
        try JSONEncoder().encode([item, other]).write(to: folder.appendingPathComponent("library.json"))
        let gate = ProxyGate()
        let library = MediaLibraryStore(playback: PlaybackController(), storage: folder, nativeProbe: { asset in
            if asset.url.lastPathComponent == item.filename { throw StudioError.message("Use proxy") }
            return MediaProbe(duration: 9, width: 1280, height: 720)
        }, proxyEncoder: { _, output in
            try Data([1, 2, 3]).write(to: output)
            await gate.pause()
        })
        let first = Task { await library.select(item) }
        await gate.waitUntilPaused()
        let selected = await library.select(other)
        XCTAssertTrue(selected)
        gate.resume()
        let stale = await first.value
        XCTAssertFalse(stale)
        XCTAssertNil(library.proxyDescriptor)
        XCTAssertEqual(library.items.first?.width, 3840)
        XCTAssertEqual(library.items.first?.height, 2160)
        XCTAssertEqual(library.items.first?.duration, 9)
        XCTAssertEqual(library.selectedID, other.id)
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("Previews").path)
        XCTAssertTrue(files.isEmpty)
    }

    func testCommittedProxyKeepsOriginalMetadataSeparate() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let item = MediaItem(id: UUID(), filename: "unsupported.mkv", title: "Original", imported: Date(), duration: 9, width: 3840, height: 2160)
        try JSONEncoder().encode([item]).write(to: folder.appendingPathComponent("library.json"))
        let library = MediaLibraryStore(playback: PlaybackController(), storage: folder, nativeProbe: { asset in
            if asset.url.lastPathComponent == item.filename { throw StudioError.message("Use proxy") }
            return MediaProbe(duration: 8, width: 1280, height: 720)
        }, proxyEncoder: { _, output in
            try Data([1, 2, 3]).write(to: output)
        })
        let selected = await library.select(item)
        XCTAssertTrue(selected)
        XCTAssertTrue(library.isLoaded)
        XCTAssertFalse(library.appleExportAvailable)
        XCTAssertEqual(library.proxyDescriptor?.metadata.width, 1280)
        XCTAssertEqual(library.proxyDescriptor?.metadata.duration, 8)
        XCTAssertEqual(library.items.first?.width, 3840)
        XCTAssertEqual(library.items.first?.duration, 9)
        XCTAssertNil(library.items.first?.sourceMetadataVerified)
        XCTAssertNil(library.proxyDescriptor?.originalDuration)
        XCTAssertTrue(library.status.contains("Original duration unknown"))
    }
}

@MainActor
private final class ProbeGate {
    private var first: CheckedContinuation<Void, Never>?
    private var entered: CheckedContinuation<Void, Never>?
    private var count = 0

    func probe(_ asset: AVURLAsset) async throws -> MediaProbe {
        count += 1
        if count == 1 {
            await withCheckedContinuation { continuation in
                first = continuation
                entered?.resume()
                entered = nil
            }
        }
        return MediaProbe(duration: 2, width: 64, height: 96)
    }

    func waitForFirstProbe() async {
        if first != nil { return }
        await withCheckedContinuation { entered = $0 }
    }

    func resumeFirst() {
        first?.resume()
        first = nil
    }
}

@MainActor
private final class ProxyGate {
    private var waiting: CheckedContinuation<Void, Never>?
    private var entered: CheckedContinuation<Void, Never>?

    func pause() async {
        await withCheckedContinuation { continuation in
            waiting = continuation
            entered?.resume()
            entered = nil
        }
    }

    func waitUntilPaused() async {
        if waiting != nil { return }
        await withCheckedContinuation { entered = $0 }
    }

    func resume() {
        waiting?.resume()
        waiting = nil
    }
}
