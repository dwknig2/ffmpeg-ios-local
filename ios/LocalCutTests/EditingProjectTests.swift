import XCTest
@testable import LocalCut

@MainActor
final class EditingProjectTests: XCTestCase {
    func testResetStartsWithFullSourceAndDefaultEditSettings() {
        let project = EditingProject()
        project.reset(for: 37.5)

        XCTAssertEqual(project.duration, 37.5)
        XCTAssertEqual(project.start, 0)
        XCTAssertEqual(project.end, 37.5)
        XCTAssertEqual(project.crop, .original)
        XCTAssertEqual(project.cropPosition, 0.5)
        XCTAssertEqual(project.codec, "HEVC")
        XCTAssertEqual(project.exportEngine, "FFmpeg")
    }

    func testTrimAndMarkersStayWithinSelectedRange() {
        let project = EditingProject()
        project.reset(for: 20)
        project.setTrim(start: 3, end: 12)
        project.markStart(at: 18)
        XCTAssertEqual(project.start, 11.9, accuracy: 0.001)

        project.markEnd(at: 1)
        XCTAssertEqual(project.end, 12)

        project.setTrim(start: -1, end: 15)
        XCTAssertEqual(project.start, 11.9, accuracy: 0.001, "Invalid trim updates must not partially change state")
        XCTAssertEqual(project.end, 12)
    }
}
