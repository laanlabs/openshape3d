//
//  SketchMirrorUITests.swift
//  openshape3dUITests
//
//  Sketch Mirror from the palette (issue #197): the button is there while
//  sketching, unlit until the selection has a line to mirror across plus
//  something to mirror, and one tap adds the copy as one undo step.
//

import XCTest

final class SketchMirrorUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    func testMirrorALineAcrossAConstructionLine() throws {
        let app = XCUIApplication()
        app.launchEnvironment["OS3D_FRESH"] = "1"
        app.launchEnvironment["OS3D_RESET_STORE"] = "1"
        app.launch()
        let window = app.windows.firstMatch
        XCTAssertTrue(app.buttons["SketchGroup"].waitForExistence(timeout: 10))
        startSketchTool(app, "Line")
        XCTAssertTrue(app.staticTexts["Choose a sketch plane"].waitForExistence(timeout: 3))
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.80, dy: 0.78)).tap()
        XCTAssertTrue(app.staticTexts["Sketching on ground plane"].waitForExistence(timeout: 3))
        sleep(2)
        lookAtSketch(app)

        func p(_ dx: CGFloat, _ dy: CGFloat) -> XCUICoordinate {
            window.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: dy))
        }

        // The shape: one slanted line. Then the axis, a separate upright line.
        p(0.55, 0.45).press(forDuration: 0.15, thenDragTo: p(0.70, 0.62))
        p(0.42, 0.38).press(forDuration: 0.15, thenDragTo: p(0.42, 0.70))
        sleep(1)

        let mirror = app.buttons["SketchMirrorButton"]
        XCTAssertTrue(mirror.waitForExistence(timeout: 3), "Mirror should be in the sketch palette")
        XCTAssertFalse(mirror.isEnabled, "one selected line and nothing to mirror: unlit")

        // The axis was drawn last, so it is the selection: make it a
        // construction line, then add the shape to the selection.
        let construct = app.buttons["ConstructionButton"]
        XCTAssertTrue(construct.isEnabled)
        construct.tap()
        p(0.625, 0.535).tap()
        sleep(1)
        XCTAssertTrue(mirror.isEnabled, "two lines, one of them construction: Mirror is lit")

        mirror.tap()
        sleep(1)

        // Two draws, Construct, Mirror.
        let undo = app.buttons["UndoButton"]
        var steps = 0
        while undo.isEnabled && steps < 10 { undo.tap(); steps += 1 }
        XCTAssertEqual(steps, 4, "the mirrored copy is one undo step")
    }
}
