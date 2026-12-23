import XCTest

final class LaunchTests: XCTestCase {
    func testOnlySwitchToAppleThenRenderFromPrimaryWorkspace() {
        let app = XCUIApplication()
        app.launchArguments = ["-exercise-editor"]
        app.launch()
        let export = app.buttons["Export"]
        XCTAssertTrue(export.waitForExistence(timeout:60))
        export.tap()
        let advanced = app.descendants(matching:.any)["advancedCompatibility"].firstMatch
        let loaded = XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == true AND enabled == true"),object:advanced)
        guard XCTWaiter.wait(for:[loaded],timeout:60) == .completed else { return XCTFail("Missing advanced controls") }
        advanced.tap()
        let engine = app.descendants(matching: .any)["processingEngine"].firstMatch
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND enabled == true"), object: engine)
        guard XCTWaiter.wait(for: [ready], timeout: 60) == .completed else {
            return XCTFail("Source evidence unavailable")
        }
        XCTAssertEqual(engine.value as? String, "Apple")
        let legacy = app.buttons["Switch to FFmpeg"]
        guard legacy.waitForExistence(timeout:20) else { return XCTFail("Missing FFmpeg override") }
        legacy.tap()
        if app.buttons["Use FFmpeg"].waitForExistence(timeout:3) { app.buttons["Use FFmpeg"].tap() }
        XCTAssertEqual(engine.value as? String, "FFmpeg")
        let apple = app.buttons["Switch to Apple"]
        guard apple.waitForExistence(timeout: 10) else { return XCTFail("Apple should accept this H.264 CFR fixture") }
        apple.tap()
        if app.buttons["Use Apple"].waitForExistence(timeout:3) { app.buttons["Use Apple"].tap() }
        XCTAssertEqual(engine.value as? String, "Apple")
        app.navigationBars.buttons.element(boundBy:0).tap()
        let render = app.buttons["Export selected range"]
        if !render.isHittable { app.swipeUp() }
        XCTAssertTrue(render.waitForExistence(timeout: 10))
        XCTAssertTrue(render.isEnabled)
        render.tap()
        XCTAssertTrue(app.buttons["Watch result"].waitForExistence(timeout: 60))
    }

    func testInputRateMenuUpdatesManualOptionsWithoutTyping() {
        let app = XCUIApplication()
        app.launchArguments = ["-exercise-menus"]
        app.launch()
        let menu = app.descendants(matching: .any)["Input frame rate"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 20))
        menu.tap()
        let choice = app.buttons["15 fps"].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 5))
        choice.tap()
        let field = app.descendants(matching: .any)["expertInputText"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "-r 15")
        menu.tap()
        let reset = app.buttons["Use source timestamps"].firstMatch
        XCTAssertTrue(reset.waitForExistence(timeout: 5))
        reset.tap()
        XCTAssertNotEqual(field.value as? String, "-r 15")
    }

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

    func testPhotosPickerOpens() {
        let app = XCUIApplication()
        app.launch()
        let photos = app.buttons["Import from Photos"]
        guard photos.waitForExistence(timeout: 15) else { return XCTFail("Photos entry missing") }
        photos.tap()
        let dismissButton = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "Close", "Dismiss"])).firstMatch
        XCTAssertTrue(dismissButton.waitForExistence(timeout: 20), "System Photos picker should open")
    }

    func testStudioAppearsAndImportOpens() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["ffmpegVersion"].waitForExistence(timeout: 15), "Bundled native FFmpeg version must be visible")
        let photos = app.buttons["Import from Photos"]
        XCTAssertTrue(photos.waitForExistence(timeout: 10))
        XCTAssertTrue(photos.isHittable)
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
        XCTAssertTrue(importButton.isHittable)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Local Cut launch"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        importButton.tap()
        XCTAssertTrue(app.navigationBars["Browse"].waitForExistence(timeout: 20)
                      || app.buttons["Cancel"].waitForExistence(timeout: 5), "Files picker should appear")
    }
}
