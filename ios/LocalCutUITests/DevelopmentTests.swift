import XCTest

/// Identical application entry point, bundled sample and controls in both
/// simulator configurations. No special launch arguments or injected jobs.
final class DevelopmentTests: XCTestCase {
    func testVideoOnlyWriterFromLandingScreen() {
        let app = XCUIApplication()
        app.launch()
        func tap(_ element: XCUIElement, _ timeout: TimeInterval = 20) -> Bool {
            guard element.waitForExistence(timeout: timeout) else {
                XCTFail("Missing control: \(element)"); return false
            }
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: element)
            guard XCTWaiter.wait(for: [ready], timeout: timeout) == .completed else {
                XCTFail("Disabled control: \(element)"); return false
            }
            if !element.isHittable { app.swipeUp() }
            element.tap()
            return true
        }
        guard tap(app.buttons["Open VFR example"]), tap(app.buttons["Export"]),
              tap(app.descendants(matching: .any)["developmentControls"].firstMatch),
              tap(app.buttons["enableNativeWriter"]) else { return }
        let writer = app.descendants(matching: .any)["nativeWriter"].firstMatch
        guard tap(writer) else { return }
        XCTAssertTrue(app.buttons["HEVC Main10 · PQ"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["AVC · known range failure"].exists)
        guard tap(app.buttons["AVC · average bitrate"]) else { return }
        app.navigationBars.buttons.element(boundBy: 0).tap()
        guard tap(app.buttons["Export selected range"]) else { return }
        XCTAssertTrue(app.buttons["Watch result"].waitForExistence(timeout: 60))
        XCTAssertTrue(app.buttons["Share last report"].waitForExistence(timeout: 10))
    }
}
