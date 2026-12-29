import XCTest

/// Identical application entry point, bundled sample and controls in both
/// simulator configurations. No special launch arguments or injected jobs.
final class DevelopmentTests: XCTestCase {
    /// UI cases may share an installed app container. Reuse a ready editor when
    /// a previous case left media selected; otherwise wait for the landing
    /// sample to become actionable before tapping during selection startup.
    private func openWorkingEditor(_ app: XCUIApplication) {
        let console = app.buttons["processingConsole"]
        let consoleReady = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND hittable == true"), object: console)
        if XCTWaiter.wait(for: [consoleReady], timeout: 8) == .completed { return }
        let example = app.buttons["Open VFR example"]
        if example.waitForExistence(timeout: 8) {
            let ready = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "enabled == true AND hittable == true"), object: example)
            _ = XCTWaiter.wait(for: [ready], timeout: 30)
            if example.exists && example.isEnabled && example.isHittable { example.tap() }
        }
        let editorReady = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND hittable == true"), object: console)
        XCTAssertEqual(XCTWaiter.wait(for: [editorReady], timeout: 30), .completed, "Editor did not become available")
    }

    func testLocalMeasurementsWithoutModelOrExport() {
        let app = XCUIApplication()
        app.launch()
        openWorkingEditor(app)
        let assistant = app.buttons["Edit assistant"]
        XCTAssertTrue(assistant.waitForExistence(timeout:20))
        let ready = XCTNSPredicateExpectation(predicate:NSPredicate(format:"enabled == true"),object:assistant)
        guard XCTWaiter.wait(for:[ready],timeout:30) == .completed else { return XCTFail("Assistant unavailable") }
        assistant.tap()
        let analysis = app.descendants(matching:.any)["localRestoration"].firstMatch
        XCTAssertTrue(analysis.waitForExistence(timeout:10))
        analysis.tap()
        let measure = app.buttons["Measure recording"]
        XCTAssertTrue(measure.waitForExistence(timeout:10))
        measure.tap()
        XCTAssertTrue(app.buttons["Share local analysis"].waitForExistence(timeout:30))
        XCTAssertFalse(app.buttons["Watch result"].exists)
        // Return with the navigation bar. The restoration screen is pushed into
        // the assistant's navigation stack and has no Done action.
        app.navigationBars.buttons.element(boundBy:0).tap()
    }

    func testConsoleStackToGeneratedControl() {
        let app = XCUIApplication()
        app.launch()
        func tap(_ id:String) {
            let element = app.descendants(matching:.any)[id].firstMatch
            guard element.waitForExistence(timeout:30) else { return XCTFail("Missing "+id) }
            if !element.isHittable { app.swipeUp() }
            element.tap()
        }
        openWorkingEditor(app)
        tap("processingConsole")
        tap("consoleInput")
        app.typeText("ci add CIExposureAdjust inputEV=0.8")
        let run = app.buttons["Run"]
        let runReady = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND enabled == true AND hittable == true"), object: run)
        XCTAssertEqual(XCTWaiter.wait(for: [runReady], timeout: 10), .completed,
                       "Console Run button is not accessible after entering a command")
        run.tap()
        tap("Done")
        tap("Effects")
        app.swipeUp()
        tap("stack.CIExposureAdjust")
        let slider = app.sliders["parameter.inputEV"]
        XCTAssertTrue(slider.waitForExistence(timeout:20))
        let before = slider.value as? String
        slider.adjust(toNormalizedSliderPosition:0.25)
        XCTAssertNotEqual(before,slider.value as? String)
        tap("Reset inputEV")
        XCTAssertTrue(slider.exists)
    }

    func testVideoOnlyWriterFromLandingScreen() { exerciseWriter(interpolate:false) }

    func testExplicitInterpolationFromLandingScreen() { exerciseWriter(interpolate:true) }

    private func exerciseWriter(interpolate: Bool) {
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
              tap(app.descendants(matching: .any)["developmentControls"].firstMatch) else { return }
        if app.buttons["enableNativeWriter"].exists { guard tap(app.buttons["enableNativeWriter"]) else { return } }
        let writer = app.descendants(matching: .any)["nativeWriter"].firstMatch
        guard tap(writer) else { return }
        XCTAssertTrue(app.buttons["HEVC Main10 · PQ"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["AVC · known range failure"].exists)
        guard tap(app.buttons["AVC · average bitrate"]) else { return }
        if interpolate {
            guard tap(app.descendants(matching:.any)["presentationGrid"].firstMatch),
                  tap(app.buttons["CFR 24/1"]) else { return }
            let motion = app.descendants(matching:.any)["motionMethod"].firstMatch
            guard tap(motion) else { return }
            XCTAssertTrue(app.buttons["Vision flow + Metal"].waitForExistence(timeout:10))
            XCTAssertTrue(app.buttons["VideoToolbox interpolation"].exists)
            XCTAssertTrue(app.buttons["Adaptive block motion"].exists)
            guard tap(app.buttons["Frame blending"]) else { return }
        }
        app.navigationBars.buttons.element(boundBy: 0).tap()
        guard tap(app.buttons["Export selected range"]) else { return }
        XCTAssertTrue(app.buttons["Watch result"].waitForExistence(timeout: 60))
        if !app.buttons["shareLastReport"].exists { app.swipeUp() }
        XCTAssertTrue(app.buttons["shareLastReport"].waitForExistence(timeout: 10))
    }
}
