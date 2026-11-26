import XCTest

final class LaunchTests: XCTestCase {
    func testStudioAppearsAndImportOpens() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["ffmpegVersion"].waitForExistence(timeout: 15), "Bundled native FFmpeg version must be visible")
        let importButton = app.buttons["Import from Files"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 15), "Studio must render, not a blank window")
        XCTAssertTrue(importButton.isHittable)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Local Cut launch"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        importButton.tap()
        XCTAssertTrue(app.navigationBars["Browse"].waitForExistence(timeout: 5)
                      || app.buttons["Cancel"].waitForExistence(timeout: 5), "Files picker should appear")
    }
}
