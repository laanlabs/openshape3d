//
//  UndoStack.swift
//  openshape3d
//
//  Own command stack rather than UndoManager: no responder-chain surprises,
//  and drag coalescing is explicit (amendLast).
//

import Foundation
import Observation

@MainActor
@Observable
final class UndoStack {
    private(set) var undoCommands: [DocumentCommand] = []
    private(set) var redoCommands: [DocumentCommand] = []
    private let limit = 50

    /// True while the newest undo command is the one the running interaction
    /// pushed: set by `perform` and `amendLast`, cleared when history moves
    /// any other way. An amend arriving after an Undo (a Pencil double-tap
    /// in the middle of a drag) used to overwrite whatever unrelated command
    /// was then on top, without reverting it, and left the undone command
    /// on the redo stack to be re-applied over the result.
    private var lastIsAmendable = false

    /// How many commands `perform` has taken, ever. A caller notes it before
    /// a multi-step edit and hands it to `collapse(since:)` afterwards.
    private(set) var performedCount = 0

    var canUndo: Bool { !undoCommands.isEmpty }
    var canRedo: Bool { !redoCommands.isEmpty }
    var undoTitle: String? { undoCommands.last?.title }

    func perform(_ command: DocumentCommand, on document: inout DesignDocument) {
        command.apply(to: &document)
        undoCommands.append(command)
        if undoCommands.count > limit {
            undoCommands.removeFirst()
        }
        redoCommands.removeAll()
        lastIsAmendable = true
        performedCount += 1
    }

    /// Replace the most recent command (drag coalescing: push once on gesture
    /// end, then amend if the same interaction continues). When the command
    /// it would replace is no longer on top — history moved since — this is
    /// a new step of its own.
    func amendLast(_ command: DocumentCommand, on document: inout DesignDocument) {
        guard lastIsAmendable, !undoCommands.isEmpty else {
            perform(command, on: &document)
            return
        }
        undoCommands[undoCommands.count - 1] = command
        command.apply(to: &document)
    }

    func undo(on document: inout DesignDocument) {
        guard let command = undoCommands.popLast() else { return }
        command.revert(in: &document)
        redoCommands.append(command)
        lastIsAmendable = false
    }

    func redo(on document: inout DesignDocument) {
        guard let command = redoCommands.popLast() else { return }
        command.apply(to: &document)
        undoCommands.append(command)
        lastIsAmendable = false
    }

    /// Fold every command performed since `mark` (a `performedCount` read
    /// earlier) into one undo step, so an edit that fans out into several
    /// commands — a variable and the rebuilds that follow it — undoes and
    /// redoes as a whole. Nothing is applied; the commands already ran.
    func collapse(since mark: Int, title: String? = nil) {
        let count = min(performedCount - mark, undoCommands.count)
        guard count >= 2 else { return }
        let tail = Array(undoCommands.suffix(count))
        undoCommands.removeLast(count)
        undoCommands.append(CompositeCommand(title: title ?? tail[0].title, commands: tail))
        lastIsAmendable = false
    }

    func reset() {
        undoCommands.removeAll()
        redoCommands.removeAll()
        lastIsAmendable = false
    }
}
