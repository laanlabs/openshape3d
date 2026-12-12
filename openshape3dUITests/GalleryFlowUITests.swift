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

    /// One writer per design: the second time a design is opened in the same
    /// window it is NOT the second writer. The first editor gave the pen back
    /// when it left the screen, so the design opens for editing as usual.
    func testReopeningADesignIsNotReadOnly() throws {
        let app = XCUIApplication()
        app.launchEnvironment["OS3D_RESET_STORE"] = "1"
        app.launchEnvironment["OS3D_FRESH"] = "1"
        app.launch()
        XCTAssertTrue(app.buttons["SketchGroup"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["ReadOnlyBanner"].exists)

        for _ in 0..<2 {
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(app.buttons["SketchGroup"].waitForNonExistence(timeout: 5))
            let card = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Untitled'")).firstMatch
            XCTAssertTrue(card.waitForExistence(timeout: 5))
            card.tap()
            XCTAssertTrue(app.buttons["SketchGroup"].waitForExistence(timeout: 15))
            sleep(1)
            XCTAssertFalse(app.buttons["ReadOnlyBanner"].exists, "reopened for editing, not read-only")
            XCTAssertFalse(app.alerts.firstMatch.exists, "no already-open warning")
        }
    }

    /// The context-menu Delete asks first, and Cancel keeps the design.
    func testDeletingADesignFromItsMenuAsksFirst() throws {
        let app = XCUIApplication()
        app.launchEnvironment["OS3D_RESET_STORE"] = "1"
        app.launchEnvironment["OS3D_FRESH"] = "1"
        app.launch()
        XCTAssertTrue(app.buttons["SketchGroup"].waitForExistence(timeout: 15))
        app.navigationBars.buttons.firstMatch.tap()
        let card = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Untitled'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))

        card.press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: 3))
        app.buttons["Delete"].tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 3), "Delete asks before deleting")
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(card.waitForExistence(timeout: 3), "Cancel keeps the design")

        card.press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: 3))
        app.buttons["Delete"].tap()
        let confirm = app.alerts.buttons["ConfirmDeleteDesign"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 5), "confirmed: the design is gone")
    }

    /// A library that will not open is a screen, not a crash: Try Again
    /// reaches the gallery once the store opens.
    func testALibraryThatWillNotOpenOffersRecovery() throws {
        let app = XCUIApplication()
        app.launchEnvironment["OS3D_RESET_STORE"] = "1"
        app.launchEnvironment["OS3D_DEBUG_LIBRARY_FAILURE"] = "1"
        app.launch()
        XCTAssertTrue(app.buttons["LibraryRecoveryRetry"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["LibraryRecoveryFresh"].exists)
        XCTAssertEqual(app.state, .runningForeground)
        app.buttons["LibraryRecoveryRetry"].tap()
        XCTAssertTrue(app.buttons["NewDesignButton"].waitForExistence(timeout: 15),
                      "the gallery, once the library opens")
    }
}
