//
//  DocumentSession.swift
//  openshape3d
//
//  Owns the in-memory DesignDocument for one open project, routes commands
//  through the undo stack, and mirrors changes back to SwiftData with a
//  debounced autosave.
//

import Foundation
import SwiftData
import Observation

@MainActor
@Observable
final class DocumentSession {
    let project: Project
    private let modelContext: ModelContext

    private(set) var document = DesignDocument()
    let undoStack = UndoStack()

    /// Topological-naming strategy used when replaying the feature graph
    /// (labels faces, propagates labels through booleans/push-pull, re-resolves
    /// persisted `FaceRef`s against rebuilt geometry). Phase D, Task C1.
    let naming: TopoNaming = SignatureNaming()

    /// Per-node errors from the most recent `rebuildFrom` evaluation, surfaced
    /// to the editor/history panel (broken-ref / empty-geometry / kernel-failure
    /// badges). Empty when the last rebuild was clean.
    /// The replay memo (docs/INCREMENTAL_EVAL_DESIGN.md): per feature node, the
    /// fingerprint of its inputs and the delta it produced last time, so a
    /// rebuild re-runs only what changed. Threaded through `performRebuild`
    /// and adopted to the document's bodies after each apply; the read-only
    /// replays (`refreshEvalErrors`, `inputBody`) use a discarded copy.
    private var evalCache = EvalCache()
    /// True from a load until its background replay has been adopted: see
    /// `adoptMissingBodiesBeforeFirstRebuild`.
    private var loadReplayPending = false
    private(set) var lastEvalErrors: [FeatureID: FeatureError] = [:]

    /// The face tables of the most recent APPLIED rebuild — the tables whose
    /// triangle indices are valid against the documents' CURRENT renders,
    /// which is what lets a live pick read a face's `elementName` at mint
    /// time (TOPO_NAMING_HISTORY_DESIGN step 4). Deliberately NOT populated
    /// by `refreshEvalErrors()`: that replay discards its bodies, so its
    /// tables describe scratch renders, and a name minted off a misaligned
    /// table would be a WRONG name — worse than the nil a fresh load mints.
    private(set) var lastFaceTables: [BodyID: FaceTable] = [:]

    /// Per-body kernel-face name maps from the same rebuild — what edge
    /// picks mint `EdgeName`s from (step 4b).
    private(set) var lastKernelNames: [BodyID: [Int: ElementName]] = [:]

    /// The `meshRevision` each retained table/name map describes. Live tools
    /// replace bodies WITHOUT re-evaluating (ReplaceBodyCommand), so the
    /// retained maps go stale the moment one runs — and a stale map could
    /// mint a WRONG name. Mint sites must check the body's current revision
    /// against this before trusting either map.
    private(set) var lastNamingRevisions: [BodyID: UInt64] = [:]

    /// Bumped on every document mutation; the editor observes this to rebuild
    /// the viewport scene.
    private(set) var changeCount = 0

    /// IDs of persisted rows this build could not decode at `load()` — an
    /// unknown feature kind written by a newer build, a newer `MeshBlob`
    /// version, or a corrupt blob. They are absent from `document`, but
    /// `save()` MUST treat them as live: skipping a row is recoverable, while
    /// letting the save diff delete it is permanent data loss (2026-08-25
    /// review, finding C1). A preserved feature row's `orderIndex` can drift
    /// relative to renumbered live rows; a fuzzy position on later recovery
    /// beats deletion.
    private var unreadableRows = UnreadableRows()

    private struct UnreadableRows {
        var bodies: Set<UUID> = []
        var sketches: Set<UUID> = []
        var planes: Set<UUID> = []
        var axes: Set<UUID> = []
        var images: Set<UUID> = []
        var symbols: Set<UUID> = []
        var features: Set<UUID> = []
        /// Where each unreadable feature sat, so `save()` can keep its place.
        var featureSlots: [UnreadableFeatureSlot] = []
        /// Bodies whose row decoded but one COLUMN did not — the column's
        /// blob must not be overwritten by the nil we decoded to.
        var bodyPrimitive: Set<UUID> = []
        var bodyMaterial: Set<UUID> = []
        var bodyFaceMaterials: Set<UUID> = []
        var bodyBrep: Set<UUID> = []
        /// The Items-folder blob failed to decode — leave the column alone.
        var itemFolders = false
        /// The pinned-measurements blob failed to decode — leave the column alone.
        var pinnedMeasurements = false
        /// The drawings blob failed to decode — leave the column alone.
        var drawings = false
        /// The visualization blob failed to decode — leave the column alone.
        var visualization = false
        /// The decals blob failed to decode — leave the column alone.
        var decals = false
        /// Whole rows that could not be decoded (absent from the document).
        var rowCount: Int {
            bodies.count + sketches.count + planes.count + axes.count
                + images.count + symbols.count + features.count
        }
        /// Bodies present in the document but missing some detail.
        var partialBodyCount: Int {
            bodyPrimitive.union(bodyMaterial).union(bodyFaceMaterials).union(bodyBrep).count
        }
        var count: Int { rowCount + partialBodyCount }
    }

    /// True when the store's `formatVersion` is newer than this build writes.
    /// The document still opens for viewing, but `save()` refuses to run —
    /// an older app must never rewrite a newer store.
    private(set) var storeIsNewerThanApp = false

    /// One-shot user-facing warning from `load()` (newer-format store, or
    /// "N items couldn't be read"); the editor surfaces it once on open.
    private(set) var loadWarning: String?

    /// Most recent `modelContext.save()` failure, nil after a clean save.
    /// Swallowing these silently was part of review finding C1.
    private(set) var lastSaveError: String?

    private var saveTask: Task<Void, Never>?

    // MARK: - One writer per project

    /// Why this session never writes to the store, nil when it may: the
    /// store is in a newer format, or the design was already open in another
    /// window when this one opened it. The editor shows it for as long as
    /// the design is open.
    private(set) var readOnlyReason: String?

    /// The design was already open for editing when this session loaded it.
    /// Each session saves by making the store match its own document, so two
    /// of them on one project delete each other's new rows; the later one
    /// stays read-only for its whole life (its copy goes stale the moment
    /// the first one saves).
    private var openedBesideAnotherWriter = false

    private final class WeakSession {
        weak var session: DocumentSession?
        init(_ session: DocumentSession) { self.session = session }
    }

    /// The session allowed to save each open project. Windows share one
    /// `ModelContext`, so the `Project` object identifies the project.
    private static var writers: [ObjectIdentifier: WeakSession] = [:]

    /// Take (or confirm) the right to save this project.
    private func holdsWriteAccess() -> Bool {
        guard !openedBesideAnotherWriter else { return false }
        let key = ObjectIdentifier(project)
        if let holder = Self.writers[key]?.session, holder !== self { return false }
        Self.writers[key] = WeakSession(self)
        return true
    }

    /// The editor is leaving the screen: let another window edit the design.
    func releaseWriteAccess() {
        let key = ObjectIdentifier(project)
        if Self.writers[key]?.session === self { Self.writers[key] = nil }
    }

    init(project: Project, modelContext: ModelContext) {
        self.project = project
        self.modelContext = modelContext
        openedBesideAnotherWriter = !holdsWriteAccess()
        load()
    }

    // MARK: - Mutations

    func perform(_ command: DocumentCommand) {
        sealLiveSketchRebuild()
        undoStack.perform(command, on: &document)
        didChange()
    }

    /// Coalesce with the previous command (live drags, slider edits).
    func amend(_ command: DocumentCommand) {
        if liveSketchRebuildOnTop {
            undoStack.amendBelowLast(command, on: &document)
        } else {
            undoStack.amendLast(command, on: &document)
        }
        didChange()
    }

    /// A live sketch drag's provisional rebuild is the newest undo step
    /// (`rebuildDuringSketchDrag`). Any other perform, undo or redo ends that.
    private var liveSketchRebuildOnTop = false

    /// History is moving on while a live drag's provisional rebuild is still
    /// on top (an Undo mid-drag, or a drag dropped without its end): the move
    /// and its rebuild become one step, so they are undone and redone
    /// together and the sketch and its solids cannot part ways.
    private func sealLiveSketchRebuild() {
        guard liveSketchRebuildOnTop else { return }
        liveSketchRebuildOnTop = false
        undoStack.collapse(since: undoStack.performedCount - 2)
    }

    /// Run `edits` and leave everything they performed as ONE undo step.
    /// For edits that fan out (a variable, then the feature and sketch
    /// rebuilds that depend on it): as separate steps, one Undo reverted
    /// only the last rebuild and left values and solids out of step.
    func performAsOneStep(title: String? = nil, _ edits: () -> Void) {
        let mark = undoStack.performedCount
        edits()
        undoStack.collapse(since: mark, title: title)
    }

    /// The undo stack's running count of performed commands: the mark a
    /// multi-step gesture notes when it begins, for `collapseSteps(since:)`.
    var undoMark: Int { undoStack.performedCount }

    /// Fold everything performed since `mark` into one undo step.
    func collapseSteps(since mark: Int, title: String? = nil) {
        undoStack.collapse(since: mark, title: title)
    }

    /// Whether any feature reads `sketchID`, i.e. whether editing the sketch
    /// changes a solid.
    func featuresDepend(on sketchID: SketchID) -> Bool {
        document.features.nodes.contains { $0.referencedSketchIDs.contains(sketchID) }
    }

    /// `rebuildForSketchChange` for the ticks of a live drag: the solids
    /// follow the sketch while the finger is still down. The rebuild is a
    /// provisional step on top of the drag's move command. Each call takes
    /// the previous one back first, so the step always goes from the solids
    /// as they were before the drag to the solids for the sketch as it is
    /// now, and a long drag leaves two steps, not hundreds. `amend` keeps
    /// amending the move command underneath; `finishSketchDragRebuild` ends it.
    func rebuildDuringSketchDrag(_ sketchID: SketchID) {
        dropLiveSketchRebuild()
        let mark = undoStack.performedCount
        rebuildForSketchChange(sketchID)
        liveSketchRebuildOnTop = undoStack.performedCount != mark
    }

    /// Take back the provisional rebuild of a live drag, if one is on top.
    /// Call before performing anything else at the end of the drag.
    func dropLiveSketchRebuild() {
        guard liveSketchRebuildOnTop else { return }
        liveSketchRebuildOnTop = false
        undoStack.dropLast(on: &document)
    }

    /// The rebuild at the end of a sketch drag, and everything the drag
    /// performed since `mark` folded into one undo step.
    func finishSketchDragRebuild(_ sketchID: SketchID, since mark: Int) {
        dropLiveSketchRebuild()
        rebuildForSketchChange(sketchID)
        collapseSteps(since: mark)
    }

    /// Transient (non-undoable) document update, e.g. live transform during a
    /// drag before the final command is pushed on gesture end.
    func preview(_ mutate: (inout DesignDocument) -> Void) {
        mutate(&document)
        didChange(autosave: false)
    }

    func undo() {
        sealLiveSketchRebuild()
        let before = Self.evalInputsDigest(of: document)
        undoStack.undo(on: &document)
        // A rebuild's errors were computed for the state being undone;
        // recompute for the restored state so badges track the document
        // rather than the last live edit (review S6 residual).
        refreshEvalErrorsIfInputsChanged(since: before)
        didChange()
    }

    func redo() {
        sealLiveSketchRebuild()
        let before = Self.evalInputsDigest(of: document)
        undoStack.redo(on: &document)
        refreshEvalErrorsIfInputsChanged(since: before)
        didChange()
    }

    /// Everything a replay of the history reads: the feature graph, the
    /// sketches a feature refers to, and the construction planes. Two
    /// documents with the same digest replay to the same errors. Nil when it
    /// cannot be made (then the caller replays, as before).
    nonisolated static func evalInputsDigest(of document: DesignDocument) -> Data? {
        struct Inputs: Encodable {
            var features: FeatureGraph
            var sketches: [Sketch]
            var planes: [ConstructionPlane]
        }
        let referenced = Set(document.features.nodes.flatMap(\.referencedSketchIDs))
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try? encoder.encode(Inputs(
            features: document.features,
            sketches: document.sketches.filter { referenced.contains($0.id) },
            planes: document.planes))
    }

    /// The error refresh after an Undo or Redo, skipped when the step changed
    /// nothing a replay reads (a line in a sketch no feature uses, a rename,
    /// a colour, a hidden body). The refresh replays the whole history, and
    /// against a memo that is still empty (a design just opened, nothing
    /// rebuilt yet) that is every feature again: an in-app report had 32
    /// features, 22 of them fillets, and every Undo of a sketch line took as
    /// long as rebuilding the whole model.
    private func refreshEvalErrorsIfInputsChanged(since before: Data?) {
        if let before, before == Self.evalInputsDigest(of: document) { return }
        refreshEvalErrors()
    }

    private func didChange(autosave: Bool = true) {
        changeCount += 1
        // A material column this build could not read is kept as stored only
        // until the person gives the body a material of their own. From then
        // on the column is theirs, and clearing it must reach disk too.
        if !unreadableRows.bodyMaterial.isEmpty || !unreadableRows.bodyFaceMaterials.isEmpty {
            for body in document.bodies {
                if body.material != nil { unreadableRows.bodyMaterial.remove(body.id.raw) }
                if !body.faceMaterials.isEmpty { unreadableRows.bodyFaceMaterials.remove(body.id.raw) }
            }
        }
        if autosave {
            scheduleAutosave()
        }
    }

    // MARK: - Feature graph (Phase D, Task C1)

    /// Record a new feature node in the history as its own undoable step.
    ///
    /// Recording/undo approach: the undoable primitive is `AppendFeatureCommand`.
    /// When a feature is born alongside geometry (a primitive box, a new-body
    /// extrude), the editor bundles `AppendFeatureCommand` into the SAME
    /// `CompositeCommand` as the geometry command (`AddBodyCommand`,
    /// `BooleanCommand`, …) and performs that — so one undo drops both the mesh
    /// and the node. `record(_:)` is the standalone convenience for a node that
    /// has no paired geometry command; routing it through `perform` keeps it
    /// undoable and never leaves an orphan node behind on undo.
    func record(_ node: FeatureNode) {
        perform(AppendFeatureCommand(node: node))
    }

    /// Re-evaluate the feature graph and commit the resulting mesh changes as a
    /// single undo step, optionally applying a pending parameter edit first.
    ///
    /// Flow: apply `edit` to a graph copy so `evaluate` sees the new parameters →
    /// replay → diff the produced bodies against the current feature-owned bodies
    /// → build `ReplaceBody` (changed) / `AddBody` (new) / `DeleteBodies`
    /// (consumed) commands → bundle them with `edit` into one
    /// `CompositeCommand("Edit Feature")` and `perform` it, so a single undo
    /// reverts BOTH the parameter change and every downstream mesh.
    ///
    /// Non-feature bodies (imported meshes, copies) are untouched — only IDs a
    /// node minted (`FeatureNode.outputBodyIDs`, reused across rebuilds) are
    /// diffed. User-owned metadata evaluate doesn't model (name, transform,
    /// visibility, material) is carried forward onto rebuilt bodies so a param
    /// edit doesn't clobber a rename / gizmo move / hide / material.
    ///
    /// The `id` names the edited node for callers/telemetry; the replay itself is
    /// whole-graph (tranche 1 has no partial/rollback replay). Any evaluation
    /// errors are stored in `lastEvalErrors`; the good bodies are still applied.
    /// The body a feature CONSUMES, as it was before that feature ran.
    ///
    /// Read-only: replays a copy of the graph truncated just before `featureID`
    /// and hands back the requested body from that state. Nothing is committed
    /// and the document's revision counter is untouched — a local counter feeds
    /// the replay, because the result is a transient source for a preview and
    /// must not consume revisions the real document will hand out later.
    ///
    /// Needed because a blend REPLACES its body in place: by the time the user
    /// asks to edit the feature, the body under that `BodyID` already has the
    /// blend on it, and re-picking edges against it would pick the edges of the
    /// result rather than of the input.
    func inputBody(for featureID: FeatureID, bodyID: BodyID) -> Body? {
        var graph = document.features
        guard let index = graph.index(of: featureID) else { return nil }
        graph.rollbackIndex = index
        var counter: UInt64 = 1
        var scratch = evalCache   // read-only use of the memo; discarded
        let result = graph.evaluate(
            sketches: document.sketches,
            planes: document.planes,
            naming: naming,
            nextRevision: { counter &+= 1; return counter },
            cache: &scratch
        )
        return result.bodies.first { $0.id == bodyID }
    }

    func rebuildFrom(_ id: FeatureID, edit: EditFeatureCommand? = nil) {
        // Graph with the pending parameter edit applied, so replay sees the new
        // parameters without mutating the live document yet.
        var editedGraph = document.features
        if let edit, let index = editedGraph.index(of: edit.featureID) {
            editedGraph.nodes[index].kind = edit.after
        }
        let leading: [DocumentCommand] = edit.map { [$0] } ?? []
        performRebuild(editedGraph, leadingCommands: leading, title: L("Edit Feature"))
    }

    /// Append feature nodes and rebuild in ONE undo step (the appends ride as
    /// the composite's leading commands, so a single undo removes the nodes
    /// and reverts every body they moved or made). The interactive transform
    /// tools commit through here: a gizmo move becomes a `.transform` node,
    /// and from then on the graph owns the placement — `RebuildPlanner`
    /// deliberately resets document-level transforms on every replay.
    ///
    /// `extra` rides in the same composite after the appends — the sketch
    /// auto-hides a committing create tool owes (spec §11), so one undo
    /// also brings the sketch back.
    func recordAndRebuild(_ nodes: [FeatureNode], extra: [DocumentCommand] = [], title: String) {
        guard !nodes.isEmpty else { return }
        var editedGraph = document.features
        editedGraph.nodes.append(contentsOf: nodes)
        let appends: [DocumentCommand] = nodes.map { AppendFeatureCommand(node: $0, title: title) }
        performRebuild(editedGraph, leadingCommands: appends + extra, title: title)
    }

    /// Suppress / un-suppress a node and rebuild everything downstream in one
    /// undo step (History panel eye toggle). No-op if the flag is unchanged.
    func setSuppressed(_ id: FeatureID, _ value: Bool) {
        guard let node = document.features.node(id), node.suppressed != value else { return }
        var edited = document.features
        if let index = edited.index(of: id) { edited.nodes[index].suppressed = value }
        let cmd = SetFeatureSuppressedCommand(featureID: id, before: node.suppressed, after: value)
        performRebuild(edited, leadingCommands: [cmd], title: cmd.title)
    }

    /// Move (or clear, `nil`) the feature-graph rollback marker and rebuild
    /// everything downstream in one undo step (History panel roll-back). Nodes
    /// at/after the marker are no longer replayed, so their bodies are removed by
    /// the diff; returning to `nil` (latest) replays and restores them. Mirrors
    /// `setSuppressed`: no-op if the marker is unchanged.
    func setRollback(_ newIndex: Int?) {
        guard document.features.rollbackIndex != newIndex else { return }
        var edited = document.features
        edited.rollbackIndex = newIndex
        let cmd = SetRollbackCommand(before: document.features.rollbackIndex, after: newIndex)
        performRebuild(edited, leadingCommands: [cmd], title: cmd.title)
    }

    /// Delete a node from the history and rebuild everything downstream in one
    /// undo step (History panel delete). The node's exclusively-owned bodies are
    /// removed; bodies still produced by surviving nodes are replaced.
    func deleteFeature(_ id: FeatureID) {
        guard let node = document.features.node(id),
              let index = document.features.index(of: id) else { return }
        let beforeRollback = document.features.rollbackIndex
        var edited = document.features
        edited.nodes.removeAll { $0.id == id }
        // Keep the evaluation graph's marker consistent with what
        // RemoveFeatureCommand.apply will set the live marker to: deleting an
        // ACTIVE node shortens the active prefix. Without this, `evaluate`'s
        // `prefix(rollbackIndex)` would pull a rolled-back node into the active
        // set and spuriously re-add its body while the real marker drops.
        if let cut = beforeRollback, index < cut { edited.rollbackIndex = cut - 1 }
        let cmd = RemoveFeatureCommand(index: index, node: node, beforeRollback: beforeRollback)
        performRebuild(edited, leadingCommands: [cmd], title: cmd.title)
    }

    /// Reorder a node to `newIndex` and rebuild everything downstream in one undo
    /// step (History panel drag-to-reorder). `evaluate` replays nodes in array
    /// order, so moving a node before one it references breaks that reference and
    /// surfaces a `.brokenRef` error on the dependent node (Shapr3D-style — the
    /// reorder is allowed, the error is shown). The rollback marker is a positional
    /// count and is left unchanged. No-op if the position doesn't actually change.
    func moveFeature(_ id: FeatureID, to newIndex: Int) {
        guard let from = document.features.index(of: id) else { return }
        var edited = document.features
        let node = edited.nodes.remove(at: from)
        let clamped = min(max(newIndex, 0), edited.nodes.count)
        guard clamped != from else { return }
        edited.nodes.insert(node, at: clamped)
        let cmd = MoveFeatureCommand(featureID: id, from: from, to: clamped)
        performRebuild(edited, leadingCommands: [cmd], title: cmd.title)
    }

    /// Guards `performRebuild` against re-entrancy. `performRebuild` ends by
    /// `perform`ing one internal `CompositeCommand`; that document mutation must
    /// never start a nested replay (e.g. via a sketch-driven rebuild). Set for
    /// the duration of `performRebuild`'s body (see the `defer` there).
    private var isRebuilding = false

    /// Sketch-edit hook: after a sketch-mutating command has already run (so
    /// `document.sketches` holds the NEW geometry), replay the feature graph if —
    /// and only if — some node references `sketchID`. A node's
    /// `referencedSketchIDs` union covers its profile / extra-profile / loft-section
    /// / plane / revolve-axis references, so this fires exactly when the edited
    /// sketch feeds a downstream feature.
    ///
    /// Because `performRebuild` evaluates against the current (already-mutated)
    /// `document.sketches`, the replay picks up the new geometry with NO graph
    /// edit and `leadingCommands` is empty. Skips entirely when nothing depends on
    /// the sketch (no undo noise) and when a rebuild is already in flight.
    ///
    /// This DOES land as its own undo step, so it is now only for paths that
    /// can't compose: live entity drags (the move command was amended per
    /// tick) and finishSketch's belt-and-suspenders pass. Everything else
    /// goes through `performWithSketchRebuild` for one atomic step (S6).
    func rebuildForSketchChange(_ sketchID: SketchID) {
        guard !isRebuilding else { return }
        guard document.features.nodes.contains(where: {
            $0.referencedSketchIDs.contains(sketchID)
        }) else { return }
        performRebuild(document.features, leadingCommands: [], title: L("Update Sketch"))
    }

    /// Perform a sketch-mutating command AND the downstream feature rebuild as
    /// ONE undo step (2026-08-25 review, S6 — as separate steps, one undo
    /// reverted only the rebuild, leaving new sketch geometry with old solids,
    /// permanently desynced once the redo stack cleared). The command becomes
    /// the composite's first entry; evaluation runs against a preview copy
    /// that already has it applied, since the live document is only mutated
    /// when the composite performs. Falls back to a plain `perform` when no
    /// feature references any of the touched sketches.
    ///
    /// Residual (documented): live entity DRAGS amend their move command per
    /// tick and rebuild at the drag-end boundary, so that path still lands as
    /// two steps.
    func performWithSketchRebuild(_ command: DocumentCommand, sketchIDs: Set<SketchID>) {
        guard !isRebuilding,
              document.features.nodes.contains(where: {
                  !$0.referencedSketchIDs.isDisjoint(with: sketchIDs)
              })
        else {
            perform(command)
            return
        }
        var preview = document
        command.apply(to: &preview)
        performRebuild(
            document.features,
            leadingCommands: [command],
            title: command.title,
            sketches: preview.sketches
        )
    }

    func performWithSketchRebuild(_ command: DocumentCommand, sketchID: SketchID) {
        performWithSketchRebuild(command, sketchIDs: [sketchID])
    }

    /// Core of every graph-driven rebuild: replay `editedGraph`, diff the
    /// produced bodies against the current feature-owned bodies, and commit the
    /// mesh changes plus `leadingCommands` (the graph mutation itself) as ONE
    /// undoable `CompositeCommand`. Shared by `rebuildFrom`, `setSuppressed`, and
    /// `deleteFeature` so all three stay a single undo step.
    private func performRebuild(
        _ editedGraph: FeatureGraph, leadingCommands: [DocumentCommand], title: String,
        sketches: [Sketch]? = nil
    ) {
        // Re-entrancy guard: this method ends by `perform`ing one internal
        // `CompositeCommand`; if that mutation ever routes back into a rebuild
        // (e.g. a sketch-change hook observing the change), we must NOT start a
        // nested replay. Normal callers — rebuildFrom / setSuppressed /
        // deleteFeature / rebuildForSketchChange — are unaffected: the flag is
        // false on entry, so each performs exactly as before; the guard only
        // short-circuits a RE-ENTRANT (nested) call.
        guard !isRebuilding else { return }
        isRebuilding = true
        defer { isRebuilding = false }

        adoptMissingBodiesBeforeFirstRebuild()

        // The pure core (RebuildPlanner, docs/OFF_MAIN_EVAL_DESIGN.md slice 0):
        // replay against `evalCache` (memoised — unchanged nodes are spliced),
        // diff against the live bodies, produce the commands. `nextRevision`
        // advances the REAL document counter so every emitted revision is
        // globally unique (added bodies keep theirs; replaced bodies get a
        // fresh one again in ReplaceBodyCommand.apply). `sketches` override:
        // performWithSketchRebuild evaluates against a preview that already
        // contains its (not-yet-performed) sketch edit.
        let plan = RebuildPlanner.plan(
            editedGraph: editedGraph,
            previousGraph: document.features,
            document: document,
            sketches: sketches ?? document.sketches,
            planes: document.planes,
            naming: naming,
            cache: &evalCache,
            nextRevision: { self.document.nextRevision() },
            leadingCommands: leadingCommands,
            title: title
        )
        lastEvalErrors = plan.errors
        lastFaceTables = plan.faceTables
        lastKernelNames = plan.kernelNames

        guard !plan.commands.isEmpty else {
            captureNamingRevisions(for: plan.resultBodyIDs)
            adoptCachedBodies()
            return
        }
        perform(CompositeCommand(title: title, commands: plan.commands))
        // AFTER the commands: ReplaceBodyCommand.apply re-mints meshRevision,
        // so revisions captured from the replay's bodies would mark every
        // replace-path rebuild stale and silently disable name minting (found
        // live: the guard tripped right after a successful exec fillet). The
        // retained tables/names describe these bodies exactly — the replay
        // built them — only the revision stamps had moved.
        captureNamingRevisions(for: plan.resultBodyIDs)
        adoptCachedBodies()
    }

    /// The memo's bodies take the DOCUMENT's post-apply geometry and revision
    /// (shared storage, the re-minted stamp), so the next replay's splices
    /// compare equal to what is live and the memo does not double the
    /// geometry it remembers — see `EvalCache.adopt`.
    private func adoptCachedBodies() {
        evalCache.adopt(Dictionary(uniqueKeysWithValues: document.bodies.map { ($0.id, $0) }),
                        order: document.features.nodes.map(\.id))
    }

    /// Stamp which body revisions `lastFaceTables`/`lastKernelNames`
    /// describe, from the DOCUMENT's post-apply state.
    private func captureNamingRevisions<S: Sequence>(for ids: S) where S.Element == BodyID {
        let wanted = Set(ids)
        lastNamingRevisions = Dictionary(uniqueKeysWithValues:
            document.bodies.filter { wanted.contains($0.id) }
                .map { ($0.id, $0.meshRevision) })
    }

    /// Convenience for the editor/VM: change a feature node's parameters and
    /// rebuild everything downstream in one undo step. Builds the
    /// `EditFeatureCommand` (capturing the current kind as `before`) and defers
    /// to `rebuildFrom`. No-op if the node is gone.
    func editFeature(_ id: FeatureID, to newKind: FeatureKind) {
        guard let node = document.features.node(id) else { return }
        let edit = EditFeatureCommand(featureID: id, before: node.kind, after: newKind)
        rebuildFrom(id, edit: edit)
    }

    /// Edit a pattern feature's `PatternSpec` and rebuild everything downstream in
    /// one undo step. Unlike `editFeature`, a pattern edit can change how many
    /// instance bodies the node owns (its `count`), so this resizes the node's
    /// `outputBodyIDs` alongside the spec:
    ///
    /// - `desiredCopies = max(0, spec.count - 1)` (the original is the source body,
    ///   not an emitted copy — see `evalPattern`, which emits ids `1..<count`).
    /// - GROW: append fresh `BodyID()`s to the node's current `outputBodyIDs` until
    ///   it holds `desiredCopies`. The extra ids aren't in the live graph's owned
    ///   set, so `performRebuild`'s diff sees them only in the produced bodies →
    ///   `AddBody`.
    /// - SHRINK: `prefix(desiredCopies)` the current ids; the dropped tail ids stay
    ///   in the live node's `outputBodyIDs`, so `performRebuild` unions them into
    ///   `ownedIDs`, finds the replay no longer produces them → `DeleteBodies`.
    ///
    /// The `EditFeatureOutputsCommand` (swapping BOTH kind and outputBodyIDs) rides
    /// the SAME `performRebuild` as the mesh diff — so one undo reverts the spec,
    /// the ownership change, and every instance mesh. The graph copy handed to
    /// `performRebuild` has both the new spec and the resized ids, so `evaluate`
    /// has exactly enough ids to emit `desiredCopies` instances. No-op unless the
    /// node exists and is a `.pattern`.
    func editPatternFeature(_ id: FeatureID, spec: PatternSpec) {
        guard let node = document.features.node(id),
              case let .pattern(bodyRef, _) = node.kind else { return }

        let desiredCopies = max(0, spec.count - 1)
        var afterOutputs = node.outputBodyIDs
        if afterOutputs.count > desiredCopies {
            afterOutputs = Array(afterOutputs.prefix(desiredCopies))
        } else {
            while afterOutputs.count < desiredCopies { afterOutputs.append(BodyID()) }
        }

        let afterKind = FeatureKind.pattern(body: bodyRef, spec: spec)
        let cmd = EditFeatureOutputsCommand(
            featureID: id,
            beforeKind: node.kind,
            afterKind: afterKind,
            beforeOutputs: node.outputBodyIDs,
            afterOutputs: afterOutputs
        )

        // Graph copy with the new spec AND resized ids so `evaluate` sees the new
        // parameters and has exactly enough ids to emit `desiredCopies` copies —
        // mirroring `rebuildFrom`'s edited-graph pattern.
        var editedGraph = document.features
        if let index = editedGraph.index(of: id) {
            editedGraph.nodes[index].kind = afterKind
            editedGraph.nodes[index].outputBodyIDs = afterOutputs
        }
        performRebuild(editedGraph, leadingCommands: [cmd], title: cmd.title)
    }

    // MARK: - Variables (Phase D, Task B1 / spec §6.6)

    /// The current `[name: value]` map of successfully-resolved document
    /// variables (creation-order rule; failed/forward refs are absent). Feature
    /// `Expr` formulas and sketch `SketchDimension` formulas evaluate against this.
    func variableValues() -> [String: Double] {
        VariableTable.resolve(document.variables).values
    }

    /// Re-evaluate every formula-bearing `Expr` on `kind` against `values`,
    /// returning a new kind if ANY of its values changed, or `nil` when nothing
    /// changed (so callers only emit an edit for genuinely affected nodes).
    /// `FeatureKind` is not Equatable, so change detection is per-`Expr` value.
    /// The `formula` is always preserved on the rebuilt `Expr`.
    static func reevaluatedKind(
        _ kind: FeatureKind, with values: [String: Double]
    ) -> FeatureKind? {
        func updated(_ expr: Expr) -> Expr? {
            guard let formula = expr.formula else { return nil }  // not variable-driven
            // A formula that no longer resolves — its variable was deleted or
            // renamed — errors to 0 (spec §6.6). Propagate the 0 so the breakage
            // surfaces (the step goes empty/errored) rather than silently keeping
            // the last resolved value with a now-dangling formula.
            let v = ExpressionEvaluator.evaluate(formula, variables: values) ?? 0
            guard v != expr.value else { return nil }
            return Expr(value: v, formula: formula)
        }
        switch kind {
        case let .extrude(profile, plane, distance, symmetric, boolean, extras):
            guard let d = updated(distance) else { return nil }
            return .extrude(
                profile: profile, plane: plane, distance: d,
                symmetric: symmetric, boolean: boolean, extraProfiles: extras)
        case let .revolve(profile, plane, axis, angle, boolean):
            guard let a = updated(angle) else { return nil }
            return .revolve(profile: profile, plane: plane, axis: axis, angle: a, boolean: boolean)
        case let .pushPull(face, distance, mode):
            guard let d = updated(distance) else { return nil }
            return .pushPull(face: face, distance: d, mode: mode)
        case let .scaleFace(face, factor):
            guard let f = updated(factor) else { return nil }
            return .scaleFace(face: face, factor: f)
        case let .rotateFace(face, angle, axis):
            guard let a = updated(angle) else { return nil }
            return .rotateFace(face: face, angle: a, axis: axis)
        default:
            return nil
        }
    }

    /// The variable formulas a node's parameters are driven by (empty when
    /// every value was typed). The same parameters `reevaluatedKind` revisits.
    static func formulas(of kind: FeatureKind) -> [String] {
        let exprs: [Expr]
        switch kind {
        case let .extrude(_, _, distance, _, _, _): exprs = [distance]
        case let .revolve(_, _, _, angle, _): exprs = [angle]
        case let .pushPull(_, distance, _): exprs = [distance]
        case let .scaleFace(_, factor): exprs = [factor]
        case let .rotateFace(_, angle, _): exprs = [angle]
        default: exprs = []
        }
        return exprs.compactMap(\.formula)
    }

    /// Pre-resolve feature `Expr` formulas against the current variable values,
    /// writing the fresh `.value` into `document.features` IN PLACE. Optional hook
    /// for a rebuild triggered by means OTHER than a variable edit (so it still
    /// honours current variable values): `evaluate()` reads `Expr.value`, never
    /// `.formula`, so the graph must already hold the resolved values before any
    /// `performRebuild`. Not undoable — `.value` is a derived cache of `.formula`.
    func resolveExprFormulas() {
        let values = variableValues()
        for index in document.features.nodes.indices {
            if let newKind = Self.reevaluatedKind(document.features.nodes[index].kind, with: values) {
                document.features.nodes[index].kind = newKind
            }
        }
    }

    /// Fan-out after any variable add/edit/delete (the VM performs the mutating
    /// command, then calls this):
    ///
    /// (a) Re-resolve `document.variables` (creation-order rule) and write the
    ///     resolved `.value` back into each variable — a derived cache, updated in
    ///     place (not a separate undo step; undoing the triggering command restores
    ///     the prior snapshots).
    /// (b) FEATURE fan-out: recompute every feature `Expr` that carries a `formula`;
    ///     the changed nodes' `EditFeatureCommand`s ride the SAME `performRebuild`
    ///     as the downstream mesh diff, so one undo reverts the whole feature
    ///     rebuild. The edited graph is pre-resolved so `evaluate()` reads the new
    ///     `.value`.
    /// (c) SKETCH fan-out: recompute every `SketchDimension` that carries a
    ///     `formula`; each affected sketch re-solves (SketchSolverBridge) and
    ///     rebuilds its dependents via `rebuildForSketchChange` — as its OWN undo
    ///     step, SEPARATE from the feature rebuild (atomic bundling is a later
    ///     tranche).
    ///
    /// Guarded by `isRebuilding` so a rebuild already in flight never re-enters.
    func variablesDidChange() {
        guard !isRebuilding else { return }

        // (a) Resolve + cache values back into the variables.
        let resolved = VariableTable.resolve(document.variables)
        let values = resolved.values
        for index in document.variables.indices where index < resolved.resolved.count {
            document.variables[index].value = resolved.resolved[index].value
        }
        didChange()

        // (b) Feature formulas -> one rebuild step.
        var editedGraph = document.features
        var editCommands: [DocumentCommand] = []
        for (index, node) in document.features.nodes.enumerated() {
            guard let newKind = Self.reevaluatedKind(node.kind, with: values) else { continue }
            editCommands.append(EditFeatureCommand(
                featureID: node.id, before: node.kind, after: newKind))
            editedGraph.nodes[index].kind = newKind
        }
        if !editCommands.isEmpty {
            performRebuild(editedGraph, leadingCommands: editCommands, title: L("Variables"))
        }

        // (c) Sketch dimension formulas -> one re-solve + rebuild step per sketch.
        for sketchIndex in document.sketches.indices {
            let sketch = document.sketches[sketchIndex]
            var proposed = sketch
            var dimCommands: [DocumentCommand] = []
            for dimIndex in sketch.dimensions.indices {
                let before = sketch.dimensions[dimIndex]
                guard let formula = before.formula else { continue }
                // Broken formula (deleted/renamed variable) errors to 0 — surface
                // it rather than silently keeping the stale dimension value.
                let v = ExpressionEvaluator.evaluate(formula, variables: values) ?? 0
                guard v != before.value else { continue }
                var after = before
                after.value = v
                proposed.dimensions[dimIndex] = after
                dimCommands.append(UpdateSketchDimensionCommand(
                    sketchID: sketch.id, before: before, after: after))
            }
            guard !dimCommands.isEmpty else { continue }

            let outcome = SketchSolverBridge.solveOutcome(
                proposed, movingEntity: nil, dragTarget: nil)
            var commands = dimCommands
            // Same gate as the drag path (R2-3): if the new dimension values
            // make the system CONFLICTING, the dimensions still update (they
            // are what the user's variable edit means) but the solver's
            // best-fit compromise is NOT written over the geometry.
            if outcome.structuralResidual <= 1e-3 {
                for (before, after) in zip(sketch.entities, outcome.entities) where before != after {
                    commands.append(UpdateSketchEntityCommand(
                        sketchID: sketch.id, before: before, after: after))
                }
            }
            perform(CompositeCommand(title: L("Variables"), commands: commands))
            rebuildForSketchChange(sketch.id)
        }
    }

    // MARK: - Persistence

    private func load() {
        storeIsNewerThanApp = project.formatVersion > Project.currentFormatVersion
        #if DEBUG
        OpenTiming.mark("load start")
        #endif
        var loaded = DesignDocument()
        for persisted in project.bodies {
            guard let render = try? MeshBlob.decode(persisted.meshData),
                  let transform = try? JSONDecoder().decode(Transform3D.self, from: persisted.transformData)
            else {
                unreadableRows.bodies.insert(persisted.bodyID)
                continue
            }
            // Per-COLUMN decode failures need the same protection as whole
            // rows: the row itself is fine, so it isn't in `unreadableRows`,
            // and save() would happily write the decoded `nil` back over a
            // blob it merely failed to read — losing an analytic brep, a
            // material or a primitive spec permanently (2026-08-25 review
            // round 2). Record them so save() leaves those columns alone.
            let primitive = persisted.primitiveData.flatMap { data -> PrimitiveSpec? in
                let decoded = try? JSONDecoder().decode(PrimitiveSpec.self, from: data)
                if decoded == nil { unreadableRows.bodyPrimitive.insert(persisted.bodyID) }
                return decoded
            }
            var body = Body(
                id: BodyID(raw: persisted.bodyID),
                name: persisted.name,
                transform: transform,
                primitive: primitive,
                render: render,
                revision: loaded.nextRevision()
            )
            body.isHidden = persisted.isHidden
            body.material = persisted.materialData.flatMap { data -> BodyMaterialSpec? in
                let decoded = try? JSONDecoder().decode(BodyMaterialSpec.self, from: data)
                if decoded == nil { unreadableRows.bodyMaterial.insert(persisted.bodyID) }
                return decoded
            }
            if let data = persisted.faceMaterialsData {
                if let decoded = try? JSONDecoder().decode([FaceMaterial].self, from: data) {
                    body.faceMaterials = decoded
                } else {
                    unreadableRows.bodyFaceMaterials.insert(persisted.bodyID)
                }
            }
            // Restore the analytic B-rep so a reloaded cylinder stays round and
            // can still compose booleans. An unreadable blob (truncated, or
            // written by a newer OCCT) leaves the body Euclid-only for this
            // session — the persisted render mesh is already correct — but the
            // stored blob is PRESERVED rather than overwritten with nil.
            body.brep = persisted.brepData.flatMap { data -> BRepHandle? in
                let decoded = OCCTKernel.deserialize(data)
                if decoded == nil { unreadableRows.bodyBrep.insert(persisted.bodyID) }
                return decoded
            }
            loaded.bodies.append(body)
        }
        #if DEBUG
        OpenTiming.mark("\(loaded.bodies.count) bodies decoded (mesh, brep)")
        #endif
        for persisted in project.sketches {
            if let sketch = try? JSONDecoder().decode(Sketch.self, from: persisted.sketchData) {
                loaded.sketches.append(sketch)
            } else {
                unreadableRows.sketches.insert(persisted.sketchID)
            }
        }
        #if DEBUG
        OpenTiming.mark("\(loaded.sketches.count) sketches decoded")
        #endif
        for persisted in project.planes {
            if let plane = try? JSONDecoder().decode(ConstructionPlane.self, from: persisted.planeData) {
                loaded.planes.append(plane)
            } else {
                unreadableRows.planes.insert(persisted.planeID)
            }
        }
        for persisted in project.axes {
            if let axis = try? JSONDecoder().decode(ConstructionAxis.self, from: persisted.axisData) {
                loaded.axes.append(axis)
            } else {
                unreadableRows.axes.insert(persisted.axisID)
            }
        }
        for persisted in project.images {
            if var image = try? JSONDecoder().decode(InsertedImage.self, from: persisted.infoData) {
                image.imageData = persisted.imageData
                loaded.images.append(image)
            } else {
                unreadableRows.images.insert(persisted.imageID)
            }
        }
        for persisted in project.symbols {
            if let symbol = try? JSONDecoder().decode(Symbol.self, from: persisted.symbolData) {
                loaded.symbols.append(symbol)
            } else {
                unreadableRows.symbols.insert(persisted.symbolID)
            }
        }
        // Items Manager folders (spec §11): one JSON column, absent for
        // documents that never made a folder.
        if let data = project.itemFoldersData {
            if let folders = try? JSONDecoder().decode([ItemFolder].self, from: data) {
                loaded.itemFolders = folders
            } else {
                unreadableRows.itemFolders = true
            }
        }
        // Bodies the person deleted that the history still makes. A blob
        // that will not decode is dropped: the worst case is the old
        // behaviour, a deleted body returning on the next rebuild.
        if let data = project.deletedBodyIDsData,
           let ids = try? JSONDecoder().decode([UUID].self, from: data) {
            loaded.deletedFeatureBodyIDs = Set(ids.map { BodyID(raw: $0) })
        }
        if let data = project.pinnedMeasurementsData {
            if let pins = try? JSONDecoder().decode([PinnedMeasurement].self, from: data) {
                loaded.pinnedMeasurements = pins
            } else {
                unreadableRows.pinnedMeasurements = true
            }
        }
        if let data = project.drawingsData {
            if let drawings = try? JSONDecoder().decode([SavedDrawing].self, from: data) {
                loaded.drawings = drawings
            } else {
                unreadableRows.drawings = true
            }
        }
        if let data = project.decalsData {
            if let decals = try? JSONDecoder().decode([Decal].self, from: data) {
                loaded.decals = decals
            } else {
                unreadableRows.decals = true
            }
        }
        if let data = project.visualizationData {
            if let environment = try? JSONDecoder().decode(VisualizationEnvironment.self, from: data) {
                loaded.visualization = environment
            } else {
                unreadableRows.visualization = true
            }
        }
        // Phase D feature graph: replay order is `orderIndex` (SwiftData
        // relationships are unordered). A node whose kind blob won't decode is
        // skipped (decodeFeature -> nil), not fatal. Pre-Phase-D projects have no
        // PersistedFeature rows -> empty graph, and render from their baked
        // PersistedBody meshes until the first parametric edit.
        // The rollback marker is a positional count of active leading nodes. If a
        // node that sat BEFORE the marker fails to decode and is skipped, the
        // active prefix shrinks, so shift the marker down by the number of such
        // skips to keep it on the same logical boundary.
        #if DEBUG
        OpenTiming.mark("planes/axes/images/symbols decoded")
        #endif
        let savedMarker = project.rollbackIndex
        var skippedBeforeMarker = 0
        for (position, persisted) in project.features
            .sorted(by: { $0.orderIndex < $1.orderIndex }).enumerated() {
            if let node = decodeFeature(persisted) {
                loaded.features.nodes.append(node)
            } else {
                unreadableRows.features.insert(persisted.featureID)
                let beforeMarker = savedMarker.map { position < $0 } ?? false
                unreadableRows.featureSlots.append(.init(
                    id: persisted.featureID, liveBefore: loaded.features.nodes.count,
                    beforeMarker: beforeMarker))
                if beforeMarker {
                    skippedBeforeMarker += 1
                }
            }
        }
        // Phase D (Tranche 5) rollback marker: a scalar column on Project. Pre-
        // rollback stores have `rollbackIndex == nil` (all nodes active).
        loaded.features.rollbackIndex = savedMarker.map {
            max(0, min($0 - skippedBeforeMarker, loaded.features.nodes.count))
        }
        // Phase D variables (spec §6.6): ordered by `orderIndex` (SwiftData
        // relationships are unordered) so the creation-order resolution rule
        // survives the round-trip. Pre-tranche-3 projects have no PersistedVariable
        // rows -> empty list. `try?`-per-item is defensive symmetry with the other
        // decode loops (decodeVariable itself is non-throwing).
        for persisted in project.variables.sorted(by: { $0.orderIndex < $1.orderIndex }) {
            loaded.variables.append(decodeVariable(persisted))
        }
        document = loaded
        evalCache = EvalCache()   // a fresh memo for a freshly loaded document
        #if DEBUG
        OpenTiming.mark("\(loaded.features.nodes.count) features decoded, load done")
        #endif
        if storeIsNewerThanApp {
            loadWarning = L("""
            This project was saved by a newer version of the app. It opens \
            read-only here — changes will not be saved. Update the app to \
            edit it.
            """)
            readOnlyReason = loadWarning
        } else if openedBesideAnotherWriter {
            loadWarning = L("""
            This design is already open in another window. It opens \
            read-only here — changes made in this window will not be saved.
            """)
            readOnlyReason = loadWarning
        } else {
            // Both conditions can hold at once — report each, rather than
            // letting the row message hide which shapes lost detail.
            var parts: [String] = []
            if unreadableRows.rowCount > 0 {
                parts.append(L("""
                \(unreadableRows.rowCount) item(s) in this project couldn't be \
                read by this version of the app. They stay safely stored and \
                are hidden from the editor; nothing has been deleted.
                """))
            }
            if unreadableRows.partialBodyCount > 0 {
                parts.append(L("""
                \(unreadableRows.partialBodyCount) shape(s) opened without some \
                detail this version couldn't read. The stored data is kept \
                untouched, so nothing is lost.
                """))
            }
            loadWarning = parts.isEmpty ? nil : parts.joined(separator: "\n\n")
        }
        changeCount += 1
        // A document saved with broken refs used to reopen with NO badges,
        // because errors only existed after the first live rebuild (review
        // R4-N6). Surface them without holding the open: see below.
        scheduleLoadEvalRefresh()
    }

    /// The load-time badge refresh, off the open path. It is the whole graph
    /// replayed against an EMPTY memo — 5.7 s of a 6.2 s open for a
    /// 13-feature document on an iPad Pro in Debug (2026-09-13, "any drawing
    /// takes a second or two to open") — so it runs detached on value copies,
    /// as the boolean CSG does, and only its error map comes back, and only
    /// if the document has not changed meanwhile (an edit's own rebuild has
    /// fresher errors). The scratch memo is NOT adopted: its revision stamps
    /// come from a scratch counter, not the document's, so the first live
    /// rebuild still warms the memo itself.
    private func scheduleLoadEvalRefresh() {
        guard !document.features.nodes.isEmpty else {
            lastEvalErrors = [:]
            return
        }
        loadReplayPending = true
        let features = document.features
        let sketches = document.sketches
        let planes = document.planes
        let naming = naming
        let generation = changeCount
        Task.detached(priority: .utility) { [weak self] in
            var counter: UInt64 = 1
            var scratch = EvalCache()
            let result = features.evaluate(
                sketches: sketches,
                planes: planes,
                naming: naming,
                nextRevision: { counter &+= 1; return counter },
                cache: &scratch
            )
            await self?.adoptLoadEvalErrors(result.errors, produced: Set(result.bodies.map(\.id)),
                                            generation: generation)
        }
    }

    /// The main-actor half of `scheduleLoadEvalRefresh`: keep the replay's
    /// errors only if no edit has happened since it was scheduled.
    private func adoptLoadEvalErrors(_ errors: [FeatureID: FeatureError], produced: Set<BodyID>,
                                     generation: Int) {
        guard changeCount == generation else { return }
        lastEvalErrors = errors
        loadReplayPending = false
        // A design saved before deleted bodies were remembered: a body the
        // history makes that the saved design does not hold was deleted by
        // the person, so it must not return on the next rebuild.
        let missing = produced.subtracting(document.bodies.map(\.id))
        if !missing.isSubset(of: document.deletedFeatureBodyIDs) {
            document.deletedFeatureBodyIDs.formUnion(missing)
        }
    }

    /// An edit that lands before the load-time replay has reported back (it
    /// takes seconds on a long history) would make that replay's answer
    /// stale, and the edit's own rebuild would then add every body the
    /// history makes and the saved design does not hold: one the person
    /// deleted, or one a combine used up, back beside the result (reported
    /// from the field as "extrude alters my combined bodies"). So the first
    /// rebuild replays the unedited history itself. The memo keeps that
    /// replay, so the rebuild that follows only runs what the edit changed.
    private func adoptMissingBodiesBeforeFirstRebuild() {
        guard loadReplayPending else { return }
        loadReplayPending = false
        let result = document.features.evaluate(
            sketches: document.sketches,
            planes: document.planes,
            naming: naming,
            nextRevision: { self.document.nextRevision() },
            cache: &evalCache
        )
        document.deletedFeatureBodyIDs.formUnion(
            Set(result.bodies.map(\.id)).subtracting(document.bodies.map(\.id)))
    }

    /// Recompute `lastEvalErrors` WITHOUT touching any body: replay the
    /// feature graph against a scratch revision counter and keep only the
    /// error map. Bodies are discarded, so the replay can't disturb the
    /// live document (nothing is applied — the C4 path-dependence caveat
    /// doesn't bite). Called on load and after undo/redo, the two paths
    /// that used to leave stale or missing badges (R4-N6 / S6).
    private func refreshEvalErrors() {
        guard !document.features.nodes.isEmpty else {
            lastEvalErrors = [:]
            return
        }
        var counter: UInt64 = 1
        // Against a COPY of the memo: as fast as a live rebuild for unchanged
        // nodes, and still incapable of mutating the document or the memo.
        var scratch = evalCache
        let result = document.features.evaluate(
            sketches: document.sketches,
            planes: document.planes,
            naming: naming,
            nextRevision: { counter &+= 1; return counter },
            cache: &scratch
        )
        lastEvalErrors = result.errors
    }

    private func scheduleAutosave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    func save() {
        saveTask?.cancel()
        saveTask = nil

        // A store written by a NEWER format must never be rewritten by this
        // build — the diffs below would delete every row it couldn't decode.
        // The user was warned at load (`loadWarning`).
        guard !storeIsNewerThanApp else { return }
        // Nor may two sessions write one project: each would delete the rows
        // only the other holds. The window that opened it first keeps the pen.
        guard holdsWriteAccess() else {
            if readOnlyReason == nil {
                readOnlyReason = L("""
                This design is now open in another window. Changes made in \
                this window are no longer saved.
                """)
                lastSaveError = readOnlyReason
                // For good: this copy is stale once the other window saves.
                openedBesideAnotherWriter = true
            }
            return
        }
        // Items that could not be encoded this time. Each keeps what the
        // store already holds, and the save is reported as incomplete.
        var unwritten = 0

        // Diff by ID against the persisted objects. Every deletion loop
        // excludes `unreadableRows` — rows load() couldn't decode are not in
        // `document`, but deleting them would turn a recoverable skip into
        // permanent data loss. Encode failures likewise skip the row update
        // (keeping the old blob) rather than writing empty Data; the ID is
        // recorded as live FIRST so the row survives the deletion diff.
        var persistedByID = [UUID: PersistedBody]()
        for persisted in project.bodies {
            persistedByID[persisted.bodyID] = persisted
        }

        var liveIDs = Set<UUID>()
        for body in document.bodies {
            liveIDs.insert(body.id.raw)
            guard let transformData = try? JSONEncoder().encode(body.transform) else {
                unwritten += 1
                continue
            }
            let primitiveData = body.primitive.flatMap { try? JSONEncoder().encode($0) }
            let meshData = MeshBlob.encode(body.render)
            let materialData = body.material.flatMap { try? JSONEncoder().encode($0) }
            let faceMaterialsData = body.faceMaterials.isEmpty ? nil : try? JSONEncoder().encode(body.faceMaterials)
            // Analytic geometry, when this body has it — so roundness and boolean
            // composability survive a reload instead of degrading to triangles.
            let brepData = body.brep.flatMap { OCCTKernel.serialize($0) }
            // "Nothing to write" and "could not be written" both arrive as
            // nil. Only the first may clear a stored column.
            let primitiveFailed = body.primitive != nil && primitiveData == nil
            let materialFailed = body.material != nil && materialData == nil
            let faceMaterialsFailed = !body.faceMaterials.isEmpty && faceMaterialsData == nil
            let brepFailed = body.brep != nil && brepData == nil
            if primitiveFailed || materialFailed || faceMaterialsFailed { unwritten += 1 }

            if let persisted = persistedByID[body.id.raw] {
                let id = body.id.raw
                // Columns load() couldn't decode keep their stored blob: we
                // decoded them to nil, so writing that nil back would destroy
                // data this build merely couldn't read.
                //
                // But the GEOMETRY-tied columns (primitive spec, brep) may only
                // be preserved while the mesh they describe is UNCHANGED. If the
                // user reshaped the body, the preserved blob describes geometry
                // that no longer exists, and a newer build would load a stale
                // analytic solid alongside the new mesh — precisely the
                // mesh/brep divergence the B-rep work exists to prevent. So a
                // changed mesh drops them. This also covers the inverse case:
                // a body that GAINED a brep this session (rebuild composed one)
                // has a changed mesh too, so the new brep is written, not
                // discarded by the preservation rule.
                // Preserve a column ONLY while there is nothing real to put in
                // its place. Keying purely on "load couldn't decode it" would
                // freeze the column for the whole session and silently discard
                // the user's own later edits — applying a material to such a
                // body would never reach disk.
                func preserve(_ unreadable: Set<UUID>, _ encoded: Data?) -> Bool {
                    encoded == nil && unreadable.contains(id)
                }
                let preservesGeometry = unreadableRows.bodyPrimitive.contains(id)
                    || unreadableRows.bodyBrep.contains(id)
                // Only faults in the stored blob for the rare preserved rows.
                let meshUnchanged = preservesGeometry && persisted.meshData == meshData

                persisted.name = body.name
                persisted.transformData = transformData
                // A column that failed to encode keeps its stored blob the
                // same way, and under the same condition for the two tied to
                // geometry: a stored brep or primitive describing a shape the
                // body no longer has is worse than none.
                let geometryStands = (primitiveFailed || brepFailed) && persisted.meshData == meshData
                if !(preserve(unreadableRows.bodyPrimitive, primitiveData) && meshUnchanged),
                   !(primitiveFailed && geometryStands) {
                    persisted.primitiveData = primitiveData
                }
                persisted.meshData = meshData
                persisted.isHidden = body.isHidden
                // Material is independent of geometry — no mesh condition.
                if !preserve(unreadableRows.bodyMaterial, materialData), !materialFailed {
                    persisted.materialData = materialData
                }
                if !preserve(unreadableRows.bodyFaceMaterials, faceMaterialsData), !faceMaterialsFailed {
                    persisted.faceMaterialsData = faceMaterialsData
                }
                if !(preserve(unreadableRows.bodyBrep, brepData) && meshUnchanged),
                   !(brepFailed && geometryStands) {
                    persisted.brepData = brepData
                }
            } else {
                let persisted = PersistedBody(
                    bodyID: body.id.raw,
                    name: body.name,
                    transformData: transformData,
                    primitiveData: primitiveData,
                    meshData: meshData
                )
                persisted.isHidden = body.isHidden
                persisted.materialData = materialData
                persisted.faceMaterialsData = faceMaterialsData
                persisted.brepData = brepData
                persisted.project = project
                modelContext.insert(persisted)
            }
        }
        for persisted in project.bodies
        where !liveIDs.contains(persisted.bodyID)
            && !unreadableRows.bodies.contains(persisted.bodyID) {
            modelContext.delete(persisted)
        }

        var persistedSketchByID = [UUID: PersistedSketch]()
        for persisted in project.sketches {
            persistedSketchByID[persisted.sketchID] = persisted
        }
        var liveSketchIDs = Set<UUID>()
        for sketch in document.sketches {
            liveSketchIDs.insert(sketch.id.raw)
            guard let data = try? JSONEncoder().encode(sketch) else { unwritten += 1; continue }
            if let persisted = persistedSketchByID[sketch.id.raw] {
                persisted.sketchData = data
            } else {
                let persisted = PersistedSketch(sketchID: sketch.id.raw, sketchData: data)
                persisted.project = project
                modelContext.insert(persisted)
            }
        }
        for persisted in project.sketches
        where !liveSketchIDs.contains(persisted.sketchID)
            && !unreadableRows.sketches.contains(persisted.sketchID) {
            modelContext.delete(persisted)
        }

        var persistedPlaneByID = [UUID: PersistedPlane]()
        for persisted in project.planes {
            persistedPlaneByID[persisted.planeID] = persisted
        }
        var livePlaneIDs = Set<UUID>()
        for plane in document.planes {
            livePlaneIDs.insert(plane.id.raw)
            guard let data = try? JSONEncoder().encode(plane) else { unwritten += 1; continue }
            if let persisted = persistedPlaneByID[plane.id.raw] {
                persisted.planeData = data
            } else {
                let persisted = PersistedPlane(planeID: plane.id.raw, planeData: data)
                persisted.project = project
                modelContext.insert(persisted)
            }
        }
        for persisted in project.planes
        where !livePlaneIDs.contains(persisted.planeID)
            && !unreadableRows.planes.contains(persisted.planeID) {
            modelContext.delete(persisted)
        }

        var persistedAxisByID = [UUID: PersistedAxis]()
        for persisted in project.axes {
            persistedAxisByID[persisted.axisID] = persisted
        }
        var liveAxisIDs = Set<UUID>()
        for axis in document.axes {
            liveAxisIDs.insert(axis.id.raw)
            guard let data = try? JSONEncoder().encode(axis) else { unwritten += 1; continue }
            if let persisted = persistedAxisByID[axis.id.raw] {
                persisted.axisData = data
            } else {
                let persisted = PersistedAxis(axisID: axis.id.raw, axisData: data)
                persisted.project = project
                modelContext.insert(persisted)
            }
        }
        for persisted in project.axes
        where !liveAxisIDs.contains(persisted.axisID)
            && !unreadableRows.axes.contains(persisted.axisID) {
            modelContext.delete(persisted)
        }

        var persistedImageByID = [UUID: PersistedImage]()
        for persisted in project.images {
            persistedImageByID[persisted.imageID] = persisted
        }
        var liveImageIDs = Set<UUID>()
        for image in document.images {
            liveImageIDs.insert(image.id.raw)
            // Blob lives in the externalStorage column; strip it from the JSON.
            var info = image
            info.imageData = Data()
            guard let infoData = try? JSONEncoder().encode(info) else { unwritten += 1; continue }
            if let persisted = persistedImageByID[image.id.raw] {
                persisted.infoData = infoData
                persisted.imageData = image.imageData
            } else {
                let persisted = PersistedImage(
                    imageID: image.id.raw, infoData: infoData, imageData: image.imageData
                )
                persisted.project = project
                modelContext.insert(persisted)
            }
        }
        for persisted in project.images
        where !liveImageIDs.contains(persisted.imageID)
            && !unreadableRows.images.contains(persisted.imageID) {
            modelContext.delete(persisted)
        }

        var persistedSymbolByID = [UUID: PersistedSymbol]()
        for persisted in project.symbols {
            persistedSymbolByID[persisted.symbolID] = persisted
        }
        var liveSymbolIDs = Set<UUID>()
        for symbol in document.symbols {
            liveSymbolIDs.insert(symbol.id.raw)
            guard let data = try? JSONEncoder().encode(symbol) else { unwritten += 1; continue }
            if let persisted = persistedSymbolByID[symbol.id.raw] {
                persisted.symbolData = data
            } else {
                let persisted = PersistedSymbol(symbolID: symbol.id.raw, symbolData: data)
                persisted.project = project
                modelContext.insert(persisted)
            }
        }
        for persisted in project.symbols
        where !liveSymbolIDs.contains(persisted.symbolID)
            && !unreadableRows.symbols.contains(persisted.symbolID) {
            modelContext.delete(persisted)
        }

        // Phase D feature graph: diff by featureID, mirroring the PersistedBody
        // block. `orderIndex` is the node's array position so replay order
        // survives the round-trip; kind/outputBodyIDs go through the A4 helpers.
        var persistedFeatureByID = [UUID: PersistedFeature]()
        for persisted in project.features {
            persistedFeatureByID[persisted.featureID] = persisted
        }
        var liveFeatureIDs = Set<UUID>()
        // Rows this build could not read keep their place in the order, and
        // the marker counts them again (see `FeatureRowOrder`). With none,
        // this is each node's own position and the marker as it stands.
        let rowOrder = FeatureRowOrder.assign(
            liveCount: document.features.nodes.count,
            marker: document.features.rollbackIndex,
            unreadable: unreadableRows.featureSlots.filter { persistedFeatureByID[$0.id] != nil })
        for (index, node) in document.features.nodes.enumerated() {
            liveFeatureIDs.insert(node.id.raw)
            // A node that will not encode keeps its stored row untouched (or
            // is not added): an empty kind blob would not decode again.
            guard let kindData = tryEncodeFeatureKind(node.kind),
                  let outputBodyIDData = tryEncodeBodyIDs(node.outputBodyIDs)
            else { unwritten += 1; continue }
            if let persisted = persistedFeatureByID[node.id.raw] {
                persisted.orderIndex = rowOrder.live[index]
                persisted.name = node.name
                persisted.suppressed = node.suppressed
                persisted.kindData = kindData
                persisted.outputBodyIDData = outputBodyIDData
            } else {
                let persisted = PersistedFeature(
                    featureID: node.id.raw, orderIndex: rowOrder.live[index], name: node.name,
                    suppressed: node.suppressed, kindData: kindData,
                    outputBodyIDData: outputBodyIDData)
                persisted.project = project
                modelContext.insert(persisted)
            }
        }
        for (id, index) in rowOrder.unreadable {
            if let persisted = persistedFeatureByID[id], persisted.orderIndex != index {
                persisted.orderIndex = index
            }
        }
        for persisted in project.features
        where !liveFeatureIDs.contains(persisted.featureID)
            && !unreadableRows.features.contains(persisted.featureID) {
            modelContext.delete(persisted)
        }
        // Phase D (Tranche 5) rollback marker: mirror the in-memory graph's marker
        // onto the Project scalar column (nil = all nodes active).
        project.rollbackIndex = rowOrder.marker

        // Phase D variables (spec §6.6): diff by variableID, mirroring the
        // PersistedFeature block. `orderIndex` is the variable's array position so
        // creation order survives the round-trip; name/expression/value map per
        // column via the A2 helpers.
        var persistedVariableByID = [UUID: PersistedVariable]()
        for persisted in project.variables {
            persistedVariableByID[persisted.variableID] = persisted
        }
        var liveVariableIDs = Set<UUID>()
        for (index, variable) in document.variables.enumerated() {
            liveVariableIDs.insert(variable.id.raw)
            if let persisted = persistedVariableByID[variable.id.raw] {
                persisted.orderIndex = index
                persisted.name = variable.name
                persisted.expression = variable.expression
                persisted.value = variable.value
            } else {
                let persisted = encodeVariable(variable, orderIndex: index)
                persisted.project = project
                modelContext.insert(persisted)
            }
        }
        for persisted in project.variables where !liveVariableIDs.contains(persisted.variableID) {
            modelContext.delete(persisted)
        }

        // Items Manager folders: members whose item is gone stay in memory
        // (undo of a delete puts the item back in its folder) but are pruned
        // on the way to disk. A blob load() couldn't decode is left alone.
        if !unreadableRows.itemFolders {
            // Items this build could not read are still in the store, so
            // they keep their place in a folder.
            var keys = document.itemKeys
            for id in unreadableRows.bodies { keys.insert(.body(BodyID(raw: id))) }
            for id in unreadableRows.sketches { keys.insert(.sketch(SketchID(raw: id))) }
            for id in unreadableRows.planes { keys.insert(.plane(ConstructionPlaneID(raw: id))) }
            for id in unreadableRows.axes { keys.insert(.axis(ConstructionAxisID(raw: id))) }
            for id in unreadableRows.images { keys.insert(.image(InsertedImageID(raw: id))) }
            let folders = ItemFolderTree(document.itemFolders).pruned(to: keys)
            let data = folders.isEmpty ? nil : try? JSONEncoder().encode(folders)
            if project.itemFoldersData != data { project.itemFoldersData = data }
        }
        do {
            // Only ids a feature still produces are worth keeping.
            let produced = Set(document.features.nodes.flatMap(\.outputBodyIDs))
            let ids = document.deletedFeatureBodyIDs.intersection(produced)
                .map(\.raw).sorted { $0.uuidString < $1.uuidString }
            let data = ids.isEmpty ? nil : try? JSONEncoder().encode(ids)
            if project.deletedBodyIDsData != data { project.deletedBodyIDsData = data }
        }
        if !unreadableRows.pinnedMeasurements {
            let pins = document.pinnedMeasurements
            let data = pins.isEmpty ? nil : try? JSONEncoder().encode(pins)
            if project.pinnedMeasurementsData != data { project.pinnedMeasurementsData = data }
        }
        if !unreadableRows.drawings {
            let drawings = document.drawings
            let data = drawings.isEmpty ? nil : try? JSONEncoder().encode(drawings)
            if project.drawingsData != data { project.drawingsData = data }
        }
        if !unreadableRows.decals {
            let decals = document.decals
            let data = decals.isEmpty ? nil : try? JSONEncoder().encode(decals)
            if project.decalsData != data { project.decalsData = data }
        }
        if !unreadableRows.visualization {
            let environment = document.visualization
            let data = environment == VisualizationEnvironment() ? nil : try? JSONEncoder().encode(environment)
            if project.visualizationData != data { project.visualizationData = data }
        }

        project.modifiedAt = Date()
        project.formatVersion = Project.currentFormatVersion
        do {
            try modelContext.save()
            // A save that left items behind is not a clean save.
            lastSaveError = unwritten == 0 ? nil : L("""
                \(unwritten) item(s) could not be written. Each keeps its \
                last saved state.
                """)
        } catch {
            // Silent save failures were review finding C1 — record them so
            // the editor can tell the user their work isn't reaching disk.
            lastSaveError = error.localizedDescription
        }
    }
}
