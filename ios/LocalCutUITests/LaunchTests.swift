import XCTest

final class LaunchTests: XCTestCase {
    func testLocalTransportAndCancellationRespondDuringRender() {
        let app = XCUIApplication()
        app.launchArguments = ["-exercise-render"]
        app.launch()
        let cancel = app.buttons["cancelRender"]
        guard app.staticTexts["Encoding"].waitForExistence(timeout: 60) else {
            return XCTFail("Fixture failed to enter the encoder")
        }
        XCTAssertTrue(cancel.exists)
        let transport = app.buttons["localPlayPause"]
        XCTAssertTrue(transport.isHittable)
        transport.tap()
        XCTAssertTrue(cancel.isHittable)
        cancel.tap()
        XCTAssertTrue(app.staticTexts["renderCancelled"].waitForExistence(timeout: 30))
        XCTAssertFalse(cancel.exists)
        XCTAssertTrue(transport.isHittable)
    }

    func testStudioAppearsAndImportOpens() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["ffmpegVersion"].waitForExistence(timeout: 15), "Bundled native FFmpeg version must be visible")
        let importButton = app.buttons["Import from Files"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 15), "Studio must render, not a blank window")
        XCTAssertTrue(importButton.isHittable)
        let libraryButton = app.buttons["Media library"]
        XCTAssertTrue(libraryButton.exists, "The library sheet must be reachable from the landing screen")
        libraryButton.tap()
        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 5))
        let doneButton = app.buttons["Done"]
        XCTAssertTrue(doneButton.waitForExistence(timeout: 5))
        doneButton.tap()
        XCTAssertTrue(importButton.waitForExistence(timeout: 5), "Dismissing the library must return to the landing screen")
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Local Cut launch"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        importButton.tap()
        XCTAssertTrue(app.navigationBars["Browse"].waitForExistence(timeout: 5)
                      || app.buttons["Cancel"].waitForExistence(timeout: 5), "Files picker should appear")
    }
}
