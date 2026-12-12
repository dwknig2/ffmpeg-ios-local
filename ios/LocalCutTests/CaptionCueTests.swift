import XCTest
@testable import LocalCut

@MainActor
final class CaptionCueTests: XCTestCase {
    func testSRTExportSortsCuesAndFormatsMillisecondTimecodes() {
        let cues = [
            CaptionCue(start: 61.238, end: 63.4, text: "Second cue"),
            CaptionCue(start: 1.006, end: 2.25, text: "First cue")
        ]

        XCTAssertEqual(SRTDocument.text(from: cues), """
        1
        00:00:01,006 --> 00:00:02,250
        First cue

        2
        00:01:01,238 --> 00:01:03,400
        Second cue

        """)
    }

    func testEmptyCuesProduceEmptySRT() {
        XCTAssertEqual(SRTDocument.text(from: []), "")
    }

    func testCaptionStorePersistsEditsAndRemovalsPerMedia() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let mediaID = UUID()
        let otherMediaID = UUID()
        let first = CaptionCue(start: 1, end: 2, text: "First")
        let second = CaptionCue(start: 3, end: 4, text: "Second")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode([first, second]).write(to: folder.appendingPathComponent("\(mediaID.uuidString).json"))

        let captions = CaptionStore(storage: folder)
        captions.load(for: mediaID)
        XCTAssertEqual(captions.cues, [first, second])

        captions.updateText("Corrected", for: first.id)
        captions.remove(second.id)
        XCTAssertEqual(captions.cues, [CaptionCue(id: first.id, start: 1, end: 2, text: "Corrected")])

        captions.load(for: otherMediaID)
        XCTAssertTrue(captions.cues.isEmpty, "A different source must not inherit the previous video's caption cues")
        captions.load(for: mediaID)
        XCTAssertEqual(captions.cues, [CaptionCue(id: first.id, start: 1, end: 2, text: "Corrected")])
    }
}
