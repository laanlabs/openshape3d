//
//  ToolOutlineTests.swift
//  openshape3dTests
//
//  #139: what the bars and the palette read about an armed tool must not
//  change while an arrow drag changes the tool's numbers, and the extrude
//  bar's Distance field must follow a drag without being reset on every step.
//

import XCTest
import simd
@testable import openshape3d

@MainActor
final class ToolOutlineTests: XCTestCase {

    private func context(distance: Double = 0) -> EditorViewModel.ToolContext {
        let square: [SIMD2<Double>] = [SIMD2(0, 0), SIMD2(10, 0), SIMD2(10, 10), SIMD2(0, 10)]
        return EditorViewModel.ToolContext(
            profile: Profile(loop: square, kind: .polygonal, sourceEntityIDs: []), holes: [],
            plane: .ground, sketchID: SketchID(), sourceBody: nil, kind: .extrude(distance: distance))
    }

    /// The numbers a drag changes on every step leave the outline as it was:
    /// that is what keeps the bar and the palette from being rebuilt.
    func testADragLeavesTheOutlineUnchanged() {
        let armed = context()
        var dragged = context(distance: 12.5)
        dragged.previewRevision += 40
        dragged.isPendingValid = false
        XCTAssertEqual(EditorViewModel.ToolOutline(armed), EditorViewModel.ToolOutline(dragged))
    }

    /// What the bar does show changes it.
    func testWhatTheBarShowsChangesTheOutline() {
        let base = EditorViewModel.ToolOutline(context())
        XCTAssertEqual(base.kind, .extrude)
        XCTAssertTrue(base.hasSketch)
        XCTAssertFalse(base.hasSourceBody)
        XCTAssertNil(base.cylinderRadius)

        var symmetric = context(); symmetric.symmetric = true
        XCTAssertNotEqual(EditorViewModel.ToolOutline(symmetric), base)
        var joined = context(); joined.booleanOverride = .union
        XCTAssertNotEqual(EditorViewModel.ToolOutline(joined), base)
        var revolve = context(); revolve.kind = .revolve(axis: RevolveAxis(point: .zero, direction: SIMD2(0, 1)), angle: 90)
        XCTAssertEqual(EditorViewModel.ToolOutline(revolve).kind, .revolve)
        var sweep = context(); sweep.sweepPathEntityIDs = [UUID()]
        XCTAssertEqual(EditorViewModel.ToolOutline(sweep).sweepPathCount, 1)
        var face = context(); face.sketchID = nil; face.sourceBody = BodyID()
        let onFace = EditorViewModel.ToolOutline(face)
        XCTAssertFalse(onFace.hasSketch)
        XCTAssertTrue(onFace.hasSourceBody)
    }

    // MARK: The Distance field during a drag

    /// The first change shows at once; the ones right behind it are held and
    /// arrive together, a moment later, as the newest value.
    func testTheFieldFollowsADragAFewTimesASecond() async throws {
        let entry = ExtrudeDistanceEntry()
        var distance = 1.0
        entry.mirror { String(distance) }
        XCTAssertEqual(entry.text, "1.0")

        for step in 2...6 {
            distance = Double(step)
            entry.mirror { String(distance) }
        }
        XCTAssertEqual(entry.text, "1.0", "still within the interval: nothing new shown yet")

        try await Task.sleep(for: .seconds(ExtrudeDistanceEntry.mirrorInterval * 3))
        XCTAssertEqual(entry.text, "6.0", "the newest value, once")
    }

    /// A button about to read the field first brings a change still on its
    /// way up to date, so an older distance is never taken for typed text.
    func testSettleShowsAChangeStillOnItsWay() {
        let entry = ExtrudeDistanceEntry()
        var distance = 1.0
        entry.mirror { String(distance) }
        distance = 2
        entry.mirror { String(distance) }
        XCTAssertEqual(entry.text, "1.0")
        entry.settle("2.0")
        XCTAssertEqual(entry.text, "2.0")

        // With nothing on its way, what is in the field was typed: leave it.
        entry.text = "7 + 1"
        entry.settle("2.0")
        XCTAssertEqual(entry.text, "7 + 1")
    }

    /// Nothing is written into the field while the person is typing in it.
    func testTypingIsNotOverwritten() async throws {
        let entry = ExtrudeDistanceEntry()
        entry.text = "15"
        entry.isFocused = true
        entry.mirror { "3" }
        XCTAssertEqual(entry.text, "15")
        entry.isFocused = false
        entry.padOpen = true
        entry.mirror { "3" }
        XCTAssertEqual(entry.text, "15")

        // A change that was on its way when the person started typing is dropped.
        entry.padOpen = false
        entry.mirror { "4" }
        XCTAssertEqual(entry.text, "4")
        entry.mirror { "5" }
        entry.isFocused = true
        entry.text = "4.5"
        try await Task.sleep(for: .seconds(ExtrudeDistanceEntry.mirrorInterval * 3))
        XCTAssertEqual(entry.text, "4.5")
    }
}
