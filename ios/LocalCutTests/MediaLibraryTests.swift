import XCTest
@testable import LocalCut

final class MediaLibraryTests: XCTestCase {
    func testLegacyLibraryManifestLoadsWithoutNewMetadata() throws {
        let id = UUID()
        let legacy = "[{\"id\":\"\(id.uuidString)\",\"filename\":\"clip.mov\",\"title\":\"Clip\",\"imported\":0}]"

        let items = try JSONDecoder().decode([MediaItem].self, from: Data(legacy.utf8))

        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].id, id)
        XCTAssertNil(items[0].duration)
        XCTAssertNil(items[0].width)
        XCTAssertNil(items[0].height)
        XCTAssertEqual(items[0].details, "")
    }

    func testMediaMetadataRoundTripsForCatalogDisplayAndSearch() throws {
        let item = MediaItem(
            id: UUID(),
            filename: "clip.mov",
            title: "Family clip.mov",
            imported: Date(timeIntervalSince1970: 1_700_000_000),
            duration: 65,
            width: 1920,
            height: 1080
        )

        let decoded = try JSONDecoder().decode(MediaItem.self, from: JSONEncoder().encode(item))

        XCTAssertEqual(decoded.details, "1920 × 1080 · 1:05")
        XCTAssertTrue(decoded.title.localizedCaseInsensitiveContains("family"))
    }

    func testLibraryQueryMatchesTitleAndCatalogMetadata() {
        let item = MediaItem(
            id: UUID(),
            filename: "clip.mov",
            title: "Family picnic.mov",
            imported: Date(timeIntervalSince1970: 1_700_000_000),
            duration: 65,
            width: 1920,
            height: 1080
        )

        XCTAssertTrue(item.matchesLibraryQuery("PICNIC"))
        XCTAssertTrue(item.matchesLibraryQuery("1920 × 1080"))
        XCTAssertTrue(item.matchesLibraryQuery("1:05"))
        XCTAssertTrue(item.matchesLibraryQuery("  \n"))
        XCTAssertFalse(item.matchesLibraryQuery("portrait"))
    }
}
