import XCTest
@testable import LocalCut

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
}
