import AVFoundation
import XCTest
@testable import LocalCut

@MainActor
final class MediaSelectionTests: XCTestCase {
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
