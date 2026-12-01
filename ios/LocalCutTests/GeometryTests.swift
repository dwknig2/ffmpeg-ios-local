import XCTest
@testable import LocalCut

final class GeometryTests: XCTestCase {
    func testLandscapeCropFromPortraitDoesNotUpscale() {
        let geometry = FrameGeometry(natural: CGSize(width: 614, height: 1080), preferred: .identity, crop: .landscape, verticalPosition: 0.5)
        XCTAssertEqual(geometry.size, CGSize(width: 614, height: 344))
        XCTAssertEqual(geometry.transform.ty, -368, accuracy: 0.001)
    }
    func testPortraitTrackOrientationIsNormalized() {
        let transform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1080, ty: 0)
        let geometry = FrameGeometry(natural: CGSize(width: 1920, height: 1080), preferred: transform, crop: .original, verticalPosition: 0.5)
        XCTAssertEqual(geometry.size, CGSize(width: 1080, height: 1920))
        let rect = CGRect(x: 0, y: 0, width: 1920, height: 1080).applying(geometry.transform).standardized
        XCTAssertEqual(rect.minX, 0, accuracy: 0.001)
        XCTAssertEqual(rect.minY, 0, accuracy: 0.001)
    }
    func testCropPositionClamps() {
        let top = FrameGeometry(natural: CGSize(width: 1080, height: 1920), preferred: .identity, crop: .square, verticalPosition: -1)
        let bottom = FrameGeometry(natural: CGSize(width: 1080, height: 1920), preferred: .identity, crop: .square, verticalPosition: 2)
        XCTAssertEqual(top.transform.ty, 0)
        XCTAssertEqual(bottom.transform.ty, -840)
    }
    func testTrimRejectsInvalidRanges() {
        XCTAssertTrue(FrameGeometry.validRange(start: 5, end: 30, duration: 40))
        XCTAssertFalse(FrameGeometry.validRange(start: -1, end: 30, duration: 40))
        XCTAssertFalse(FrameGeometry.validRange(start: 30, end: 5, duration: 40))
        XCTAssertFalse(FrameGeometry.validRange(start: 5, end: 41, duration: 40))
        XCTAssertFalse(FrameGeometry.validRange(start: .nan, end: 30, duration: 40))
    }

    func testTimelineHandleTranslationUsesGestureOrigin() {
        let firstUpdate = TrimTimelineMath.startValue(origin: 5, translation: 30, width: 300, duration: 60, end: 25)
        let laterUpdate = TrimTimelineMath.startValue(origin: 5, translation: 60, width: 300, duration: 60, end: 25)
        XCTAssertEqual(firstUpdate, 11, accuracy: 0.001)
        XCTAssertEqual(laterUpdate, 17, accuracy: 0.001, "Drag translations are measured from the gesture start, not the last rendered position")
    }

    func testTimelineHandlesKeepValidRangeAtBounds() {
        XCTAssertEqual(TrimTimelineMath.startValue(origin: 2, translation: -1000, width: 300, duration: 10, end: 4), 0)
        XCTAssertEqual(TrimTimelineMath.startValue(origin: 3.9, translation: 1000, width: 300, duration: 10, end: 4), 3.9, accuracy: 0.001)
        XCTAssertEqual(TrimTimelineMath.endValue(origin: 8, translation: 1000, width: 300, duration: 10, start: 4), 10)
        XCTAssertEqual(TrimTimelineMath.endValue(origin: 4, translation: -1000, width: 300, duration: 10, start: 4), 4.1, accuracy: 0.001)
        XCTAssertTrue(FrameGeometry.validRange(start: 4, end: 4.1, duration: 10))
    }
}
