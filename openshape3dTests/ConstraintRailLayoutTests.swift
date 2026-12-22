import XCTest
@testable import openshape3d

/// The constraint rail sits beside a panel open on its edge, never over it
/// (GitHub issue #190: the rail hid Items rows, which then could not be used).
final class ConstraintRailLayoutTests: XCTestCase {
    func testTheRailKeepsItsEdgeMarginWhenNoPanelIsOpen() {
        XCTAssertEqual(EditorView.constraintRailInset(panelWidth: 0, available: 1024), 14)
    }

    func testTheRailClearsTheItemsPanel() {
        // The panel is 290 pt wide, 14 pt from the edge; the rail starts 14 pt past it.
        XCTAssertEqual(EditorView.constraintRailInset(panelWidth: 290, available: 1024), 318)
    }

    func testTheRailClearsTheAssistantPanel() {
        XCTAssertEqual(EditorView.constraintRailInset(panelWidth: 320, available: 1024), 348)
    }

    func testTheMenuButtonStaysOnScreenInANarrowWindow() {
        // 320 pt wide: the 44 pt button keeps 14 pt from the far edge.
        XCTAssertEqual(EditorView.constraintRailInset(panelWidth: 290, available: 320), 262)
        XCTAssertEqual(EditorView.constraintRailInset(panelWidth: 290, available: 40), 14)
    }
}
