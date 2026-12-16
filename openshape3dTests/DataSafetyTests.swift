//
//  DataSafetyTests.swift
//  openshape3dTests
//
//  The pure halves of the 2026-12 data-safety pass: undo history that stays
//  consistent when an Undo lands in the middle of a drag, a multi-command
//  edit folded into one step, feature rows that keep their order around
//  rows this build cannot read, and a library that is set aside rather than
//  crashing the launch.
//

import XCTest
import simd
@testable import openshape3d

@MainActor
final class DataSafetyTests: XCTestCase {

    /// A command that sets the single variable's expression: absolute, like
    /// a drag tick (each tick goes from the same baseline to a new value).
    private struct SetExpression: DocumentCommand {
        let title: String
        let before: String
        let after: String
        func apply(to document: inout DesignDocument) { document.variables[0].expression = after }
        func revert(in document: inout DesignDocument) { document.variables[0].expression = before }
    }

    private func document() -> DesignDocument {
        var document = DesignDocument()
        document.variables = [Variable(name: "a", expression: "start")]
        return document
    }

    // MARK: - Undo stack

    func testAnAmendAfterUndoDoesNotOverwriteAnEarlierCommand() {
        let stack = UndoStack()
        var doc = document()
        stack.perform(SetExpression(title: "Earlier", before: "start", after: "earlier"), on: &doc)
        // A drag: first tick performs, then Undo lands (Pencil double-tap),
        // then the drag's next tick amends.
        stack.perform(SetExpression(title: "Drag", before: "earlier", after: "drag 1"), on: &doc)
        stack.undo(on: &doc)
        XCTAssertEqual(doc.variables[0].expression, "earlier")
        stack.amendLast(SetExpression(title: "Drag", before: "earlier", after: "drag 2"), on: &doc)

        XCTAssertEqual(stack.undoCommands.map(\.title), ["Earlier", "Drag"],
                       "the earlier command is still there; the tick became its own step")
        XCTAssertFalse(stack.canRedo, "the undone tick cannot be redone over the new one")
        stack.undo(on: &doc)
        XCTAssertEqual(doc.variables[0].expression, "earlier")
        stack.undo(on: &doc)
        XCTAssertEqual(doc.variables[0].expression, "start")
    }

    func testAmendStillCoalescesAnUninterruptedDrag() {
        let stack = UndoStack()
        var doc = document()
        stack.perform(SetExpression(title: "Drag", before: "start", after: "1"), on: &doc)
        stack.amendLast(SetExpression(title: "Drag", before: "start", after: "2"), on: &doc)
        stack.amendLast(SetExpression(title: "Drag", before: "start", after: "3"), on: &doc)
        XCTAssertEqual(stack.undoCommands.count, 1)
        XCTAssertEqual(doc.variables[0].expression, "3")
        stack.undo(on: &doc)
        XCTAssertEqual(doc.variables[0].expression, "start")
    }

    func testAnAmendAfterRedoIsItsOwnStep() {
        let stack = UndoStack()
        var doc = document()
        stack.perform(SetExpression(title: "A", before: "start", after: "a"), on: &doc)
        stack.undo(on: &doc)
        stack.redo(on: &doc)
        stack.amendLast(SetExpression(title: "B", before: "a", after: "b"), on: &doc)
        XCTAssertEqual(stack.undoCommands.map(\.title), ["A", "B"])
    }

    func testCollapseFoldsAFanOutIntoOneStep() {
        let stack = UndoStack()
        var doc = document()
        stack.perform(SetExpression(title: "Before", before: "start", after: "0"), on: &doc)
        let mark = stack.performedCount
        stack.perform(SetExpression(title: "Edit Variable", before: "0", after: "1"), on: &doc)
        stack.perform(SetExpression(title: "Variables", before: "1", after: "2"), on: &doc)
        stack.perform(SetExpression(title: "Update Sketch", before: "2", after: "3"), on: &doc)
        stack.collapse(since: mark)

        XCTAssertEqual(stack.undoCommands.map(\.title), ["Before", "Edit Variable"])
        stack.undo(on: &doc)
        XCTAssertEqual(doc.variables[0].expression, "0", "one Undo reverts the whole edit")
        stack.redo(on: &doc)
        XCTAssertEqual(doc.variables[0].expression, "3", "and one Redo brings all of it back")
    }

    func testCollapseLeavesASingleCommandAlone() {
        let stack = UndoStack()
        var doc = document()
        let mark = stack.performedCount
        stack.perform(SetExpression(title: "Only", before: "start", after: "1"), on: &doc)
        stack.collapse(since: mark)
        XCTAssertEqual(stack.undoCommands.count, 1)
        XCTAssertTrue(stack.undoCommands[0] is SetExpression)
    }

    // MARK: - A live sketch drag: a move command with a provisional rebuild on top

    /// Stands in for the rebuild: it sets a second variable (the "solid")
    /// and reverts to what the solid was before the drag.
    private struct SetSolid: DocumentCommand {
        let title = "Update Sketch"
        let before: String
        let after: String
        func apply(to document: inout DesignDocument) { document.variables[1].expression = after }
        func revert(in document: inout DesignDocument) { document.variables[1].expression = before }
    }

    func testALiveDragLeavesOneStepThatUndoesTheSketchAndTheSolidTogether() {
        let stack = UndoStack()
        var doc = document()
        doc.variables.append(Variable(name: "solid", expression: "solid 0"))
        stack.perform(SetExpression(title: "Earlier", before: "start", after: "0"), on: &doc)
        let mark = stack.performedCount

        // Tick 1: move, then the provisional rebuild.
        stack.perform(SetExpression(title: "Move", before: "0", after: "1"), on: &doc)
        stack.perform(SetSolid(before: "solid 0", after: "solid 1"), on: &doc)
        // Tick 2, no rebuild due: the move under the rebuild is amended and
        // the solid stays as the last rebuild left it (no flicker back).
        stack.amendBelowLast(SetExpression(title: "Move", before: "0", after: "2"), on: &doc)
        XCTAssertEqual(doc.variables.map(\.expression), ["2", "solid 1"])
        XCTAssertEqual(stack.undoCommands.map(\.title), ["Earlier", "Move", "Update Sketch"])
        // Tick 3: move, the old rebuild taken back, a new one made.
        stack.amendBelowLast(SetExpression(title: "Move", before: "0", after: "3"), on: &doc)
        stack.dropLast(on: &doc)
        XCTAssertEqual(doc.variables[1].expression, "solid 0", "taken back to the solid before the drag")
        stack.perform(SetSolid(before: "solid 0", after: "solid 3"), on: &doc)
        // The end of the drag.
        stack.collapse(since: mark)

        XCTAssertEqual(stack.undoCommands.map(\.title), ["Earlier", "Move"],
                       "a long drag is one step, and the earlier step is not swallowed")
        XCTAssertFalse(stack.canRedo, "a dropped provisional step leaves nothing to redo")
        stack.undo(on: &doc)
        XCTAssertEqual(doc.variables.map(\.expression), ["0", "solid 0"])
        stack.redo(on: &doc)
        XCTAssertEqual(doc.variables.map(\.expression), ["3", "solid 3"])
    }

    func testLiveRebuildsArePacedByTheirOwnCost() {
        typealias VM = EditorViewModel
        XCTAssertTrue(VM.liveSketchRebuildIsDue(now: 10, lastFinished: 0, lastDuration: 0), "the first tick")
        XCTAssertFalse(VM.liveSketchRebuildIsDue(now: 10.01, lastFinished: 10, lastDuration: 0.001),
                       "never more often than every 30 ms")
        XCTAssertFalse(VM.liveSketchRebuildIsDue(now: 10.2, lastFinished: 10, lastDuration: 0.1),
                       "a 100 ms rebuild waits 300 ms")
        XCTAssertTrue(VM.liveSketchRebuildIsDue(now: 10.31, lastFinished: 10, lastDuration: 0.1))
        XCTAssertFalse(VM.liveSketchRebuildIsDue(now: 99, lastFinished: 10, lastDuration: 0.5),
                       "one slow rebuild ends live updating for the drag")
    }

    // MARK: - Feature rows around unreadable ones

    func testFeatureRowsKeepTheirNumbersWhenEverythingIsReadable() {
        let order = FeatureRowOrder.assign(liveCount: 3, marker: 2, unreadable: [])
        XCTAssertEqual(order.live, [0, 1, 2])
        XCTAssertEqual(order.marker, 2)
        XCTAssertNil(FeatureRowOrder.assign(liveCount: 3, marker: nil, unreadable: []).marker)
    }

    func testAnUnreadableFeatureKeepsItsPlaceAndIsCountedBackIntoTheMarker() {
        // Stored: A, X(unreadable), B | C with the marker after three rows.
        // Loaded: A, B, C with the marker lowered to 2.
        let x = UUID()
        let order = FeatureRowOrder.assign(
            liveCount: 3, marker: 2,
            unreadable: [.init(id: x, liveBefore: 1, beforeMarker: true)])
        XCTAssertEqual(order.live, [0, 2, 3], "no two rows share an index")
        XCTAssertEqual(order.unreadable[x], 1)
        XCTAssertEqual(order.marker, 3, "the marker is back where a build that reads X expects it")
    }

    func testAnUnreadableFeatureAfterTheMarkerDoesNotMoveIt() {
        let x = UUID(), y = UUID()
        let order = FeatureRowOrder.assign(
            liveCount: 2, marker: 1,
            unreadable: [.init(id: x, liveBefore: 1, beforeMarker: false),
                         .init(id: y, liveBefore: 9, beforeMarker: false)])
        XCTAssertEqual(order.live, [0, 2])
        XCTAssertEqual(order.unreadable[x], 1)
        XCTAssertEqual(order.unreadable[y], 3, "a slot past the end goes last")
        XCTAssertEqual(order.marker, 1)
    }

    func testAFeatureThatWillNotEncodeIsNotWrittenAsAnEmptyBlob() throws {
        let kind = FeatureKind.pattern(
            body: BodyRef(producer: FeatureID(), bodyID: BodyID()),
            spec: PatternSpec(kind: .linear, axis: SIMD3(1, 0, 0), count: 2, spacing: .nan))
        XCTAssertNil(tryEncodeFeatureKind(kind), "a non-finite number cannot be stored as JSON")
        XCTAssertNotNil(tryEncodeBodyIDs([BodyID()]))
    }

    // MARK: - Archive copies

    func testDuplicatingADesignRenamesItsDeletedBodyIDsWithTheFeatures() throws {
        let body = UUID()
        var archive = ProjectArchive(name: "Design")
        archive.features = [.init(id: UUID(), orderIndex: 0, name: "Pattern", suppressed: false,
                                  kind: Data(), outputBodyIDs: try JSONEncoder().encode([body]))]
        archive.deletedBodyIDs = try JSONEncoder().encode([body])
        let copy = archive.remappingAllUUIDs()
        let outputs = try JSONDecoder().decode([UUID].self, from: copy.features[0].outputBodyIDs)
        let deleted = try JSONDecoder().decode([UUID].self, from: XCTUnwrap(copy.deletedBodyIDs))
        XCTAssertNotEqual(outputs, [body])
        XCTAssertEqual(deleted, outputs, "the deleted id still names the feature's output")
    }

    // MARK: - A library that will not open

    func testSettingTheLibraryAsideMovesTheStoreAndItsSidecars() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("library-\(UUID().uuidString)")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }
        let store = folder.appendingPathComponent("default.store")
        try Data("store".utf8).write(to: store)
        try Data("wal".utf8).write(to: URL(fileURLWithPath: store.path + "-wal"))
        try Data("other".utf8).write(to: folder.appendingPathComponent("unrelated.txt"))

        let aside = try XCTUnwrap(LibraryStore.setAside(storeAt: store, now: Date(timeIntervalSince1970: 0)))
        XCTAssertFalse(fm.fileExists(atPath: store.path))
        XCTAssertFalse(fm.fileExists(atPath: store.path + "-wal"))
        XCTAssertEqual(try Data(contentsOf: aside.appendingPathComponent("default.store")), Data("store".utf8))
        XCTAssertEqual(try Data(contentsOf: aside.appendingPathComponent("default.store-wal")), Data("wal".utf8))
        XCTAssertTrue(fm.fileExists(atPath: folder.appendingPathComponent("unrelated.txt").path))

        XCTAssertNil(try LibraryStore.setAside(storeAt: store), "nothing left to move")
        // A second damaged store on the same second gets its own folder.
        try Data("again".utf8).write(to: store)
        let second = try XCTUnwrap(LibraryStore.setAside(storeAt: store, now: Date(timeIntervalSince1970: 0)))
        XCTAssertNotEqual(second, aside)
    }
}
