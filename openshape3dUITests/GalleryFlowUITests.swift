//
//  GalleryFlowUITests.swift
//  openshape3dUITests
//
//  Open a design, leave it, and confirm the gallery still lists it (and the
//  thumbnail-capture path on exit doesn't break navigation).
//

import XCTest

final class GalleryFlowUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testOpenDesignAndReturnToGallery() throws {
        let app = XCUIApplication()
        app.launchEnvironment["OS3D_AUTO_OPEN"] = "1"
        // Logs the main thread's peak stack depth ("[stack] peak …").
        app.launchEnvironment["OS3D_STACK_WATCH"] = "1"
        app.launch()

        // In the editor (auto-opened).
        XCTAssertTrue(app.buttons["SketchGroup"].waitForExistence(timeout: 10))

        // Navigate back to the gallery — triggers thumbnail capture + save.
        // The back button carries the previous screen's title.
        let backButton = app.buttons["Designs"].firstMatch
        XCTAssertTrue(backButton.waitForExistence(timeout: 5), "Back button should exist")
        backButton.tap()

        XCTAssertTrue(app.buttons["SketchGroup"].waitForNonExistence(timeout: 5),
                      "Editor chrome should be gone after popping to the gallery")
        XCTAssertFalse(app.staticTexts["No Designs"].exists,
                       "Existing designs should be listed")
    }

    /// Triage for a field report: open the design attached to it, leave it
    /// again. Runs only when the runner is given the file:
    /// `TEST_RUNNER_OS3D_REPORT_ARCHIVE=/path/to/report.os3d`, optionally
    /// with `TEST_RUNNER_OS3D_REPORT_LANGUAGE=de` for the reporter's language.
    func testOpenAReportedDesignAndReturnToGallery() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let archive = environment["OS3D_REPORT_ARCHIVE"] else {
            throw XCTSkip("no OS3D_REPORT_ARCHIVE given")
        }
        let app = XCUIApplication()
        app.launchEnvironment["OS3D_DEBUG_OPEN_ARCHIVE"] = archive
        app.launchEnvironment["OS3D_STACK_WATCH"] = "1"
        if let language = environment["OS3D_REPORT_LANGUAGE"] {
            app.launchArguments += ["-AppleLanguages", "(\(language))"]
        }
        app.launch()

        XCTAssertTrue(app.buttons["SketchGroup"].waitForExistence(timeout: 30))
        // Let the load-time replay and the first thumbnail settle, as a
        // person looking at the design would.
        sleep(4)
        let backButton = app.navigationBars.buttons.firstMatch
        XCTAssertTrue(backButton.waitForExistence(timeout: 5), "Back button should exist")
        backButton.tap()

        XCTAssertTrue(app.buttons["SketchGroup"].waitForNonExistence(timeout: 10),
                      "Editor chrome should be gone after popping to the gallery")
        XCTAssertEqual(app.state, .runningForeground, "the app is still running")
    }
}
