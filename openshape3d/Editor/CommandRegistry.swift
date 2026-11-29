//
//  CommandRegistry.swift
//  openshape3d
//
//  Spec §8.4 — hotkeys and Command Search. One catalog of named commands, each
//  with an optional key chord, feeding both: the hardware-keyboard path looks a
//  chord up, the launcher fuzzy-matches a query against the same titles.
//
//  Keeping them in one place is what makes the spec's "Single Key Action"
//  setting possible at all: a bare letter is EITHER a hotkey or the first
//  character typed into Command Search, and both readings have to resolve
//  against the same list.
//

import Foundation

// MARK: - Key chords

nonisolated struct KeyChord: Hashable, Codable, Sendable {
    nonisolated struct Modifiers: OptionSet, Hashable, Codable, Sendable {
        let rawValue: Int
        static let command = Modifiers(rawValue: 1 << 0)
        static let shift = Modifiers(rawValue: 1 << 1)
        static let option = Modifiers(rawValue: 1 << 2)
    }

    /// Lowercased character, or a name like "space" / "up" / "left".
    var key: String
    var modifiers: Modifiers

    init(_ key: String, _ modifiers: Modifiers = []) {
        self.key = key.lowercased()
        self.modifiers = modifiers
    }

    /// Menu-style label, e.g. "⇧⌘I".
    var label: String {
        var out = ""
        if modifiers.contains(.option) { out += "⌥" }
        if modifiers.contains(.shift) { out += "⇧" }
        if modifiers.contains(.command) { out += "⌘" }
        return out + (key.count == 1 ? key.uppercased() : key.capitalized)
    }

    /// A chord with no modifiers — the "Single Key Action" setting decides
    /// whether these fire a command or open Command Search.
    var isBareKey: Bool { modifiers.isEmpty && key.count == 1 }
}

// MARK: - Commands

nonisolated struct AppCommand: Identifiable, Hashable, Sendable {
    nonisolated enum Category: String, Sendable, CaseIterable {
        case sketch, modeling, boolean, transform, view, edit, project
    }

    let id: String
    var title: String
    var category: Category
    var chord: KeyChord?
}

/// What a bare letter does (spec's Settings > Single Key Action).
nonisolated enum SingleKeyAction: String, Codable, Sendable, CaseIterable {
    case hotkeys, commandSearch
}

// MARK: - Registry

nonisolated struct CommandRegistry: Sendable {

    /// Most-recent-first, capped; Command Search shows these on an empty query.
    private(set) var recentIDs: [String] = []
    var singleKeyAction: SingleKeyAction = .hotkeys

    static let recentsLimit = 8

    init(singleKeyAction: SingleKeyAction = .hotkeys) {
        self.singleKeyAction = singleKeyAction
    }

    // MARK: Lookup

    /// The command a chord fires, honouring Single Key Action: with the setting
    /// on Command Search a bare letter is a keystroke for the launcher, not a
    /// hotkey, so nothing is dispatched.
    func command(for chord: KeyChord) -> AppCommand? {
        if chord.isBareKey, singleKeyAction == .commandSearch { return nil }
        return Self.all.first { $0.chord == chord }
    }

    func command(id: String) -> AppCommand? { Self.all.first { $0.id == id } }

    mutating func markUsed(_ id: String) {
        recentIDs.removeAll { $0 == id }
        recentIDs.insert(id, at: 0)
        if recentIDs.count > Self.recentsLimit { recentIDs.removeLast() }
    }

    // MARK: Command Search

    /// Fuzzy launcher results, best first.
    ///
    /// An empty query returns recents (spec), so the launcher is useful before
    /// the user types. `scope` narrows to a category when a selection implies
    /// one — the spec's "pre-selection scopes results".
    func search(
        _ query: String, scope: AppCommand.Category? = nil,
        in catalog: [AppCommand] = CommandRegistry.all
    ) -> [AppCommand] {
        let pool = scope.map { s in catalog.filter { $0.category == s } } ?? catalog
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            return recentIDs.compactMap { id in pool.first { $0.id == id } }
        }
        return pool
            .compactMap { command in
                Self.score(query: trimmed, title: command.title).map { (command, $0) }
            }
            // Ties break on the shorter title: the more specific match of two
            // equally-scoring commands is the one with less unmatched text.
            .sorted {
                $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.title.count < $1.0.title.count
            }
            .map(\.0)
    }

    /// Subsequence match with a bias toward WORD STARTS, which is what makes
    /// the spec's examples work: "p3" finds "Add Plane - 3 Points" and "snu"
    /// finds "Scale - Non-uniform" even though neither is a prefix. Nil when
    /// the query is not a subsequence of the title at all.
    static func score(query: String, title: String) -> Int? {
        let needle = Array(query.lowercased().filter { !$0.isWhitespace })
        let hay = Array(title.lowercased())
        guard !needle.isEmpty else { return nil }

        var total = 0, n = 0, previousMatch = -2
        for (i, character) in hay.enumerated() {
            guard n < needle.count, character == needle[n] else { continue }
            let atWordStart = i == 0 || !hay[i - 1].isLetter && !hay[i - 1].isNumber
            var points = 1
            if atWordStart { points += 8 }
            if i == previousMatch + 1 { points += 4 }   // consecutive run
            if i == 0 { points += 4 }                   // matches the very start
            total += points
            previousMatch = i
            n += 1
        }
        guard n == needle.count else { return nil }
        return total
    }

    // MARK: - The catalog

    /// Settings ▸ Keyboard Shortcuts, laid over the defaults. Written only by
    /// `AppSettings.shared`; read on every lookup.
    nonisolated(unsafe) static var customization = ShortcutCustomization() {
        didSet { all = customization.applied(to: defaults) }
    }

    /// The catalog as the person has it: the defaults with their shortcuts.
    nonisolated(unsafe) private(set) static var all: [AppCommand] = defaults

    /// The catalog as it ships. Titles are the search corpus, so they read
    /// as the user would say them.
    static let defaults: [AppCommand] = [
        // Sketch (spec §8.4: A/C/G/I/L/O/R/T)
        AppCommand(id: "sketch.arc", title: L("Arc"), category: .sketch, chord: KeyChord("a")),
        AppCommand(id: "sketch.circle", title: L("Circle"), category: .sketch, chord: KeyChord("c")),
        AppCommand(id: "sketch.polygon", title: L("Polygon"), category: .sketch, chord: KeyChord("g")),
        /// Shapr3D: Space with the pointer over a plane or face starts a sketch
        /// there (observed live 2026-09-13 on the grid and on a box face).
        AppCommand(id: "sketch.onHoveredPlane", title: L("Sketch on Hovered Plane"), category: .sketch,
                   chord: KeyChord("space")),
        AppCommand(id: "sketch.image", title: L("Insert Image"), category: .sketch, chord: KeyChord("i")),
        AppCommand(id: "sketch.line", title: L("Line"), category: .sketch, chord: KeyChord("l")),
        AppCommand(id: "sketch.offset", title: L("Offset"), category: .sketch, chord: KeyChord("o")),
        AppCommand(id: "sketch.rectangle", title: L("Rectangle"), category: .sketch, chord: KeyChord("r")),
        AppCommand(id: "sketch.text", title: L("Text"), category: .sketch, chord: KeyChord("t")),
        AppCommand(id: "sketch.ellipse", title: L("Ellipse"), category: .sketch, chord: nil),
        AppCommand(id: "sketch.spline", title: L("Spline"), category: .sketch, chord: nil),
        AppCommand(id: "sketch.trim", title: L("Trim"), category: .sketch, chord: nil),
        AppCommand(id: "sketch.mirror", title: L("Mirror"), category: .sketch, chord: nil),
        AppCommand(id: "sketch.construction", title: L("Make Construction"), category: .sketch, chord: nil),

        // Modeling (E/F/H/M/N/P/S/V/W)
        AppCommand(id: "model.extrude", title: L("Extrude"), category: .modeling, chord: KeyChord("e")),
        AppCommand(id: "model.fillet", title: L("Fillet"), category: .modeling, chord: KeyChord("f")),
        AppCommand(id: "model.shell", title: L("Shell"), category: .modeling, chord: KeyChord("h")),
        AppCommand(id: "model.move", title: L("Move / Rotate"), category: .transform, chord: KeyChord("m")),
        AppCommand(id: "model.chamfer", title: L("Chamfer"), category: .modeling, chord: KeyChord("n")),
        AppCommand(id: "model.project", title: L("Project"), category: .modeling, chord: KeyChord("p")),
        AppCommand(id: "model.sweep", title: L("Sweep"), category: .modeling, chord: KeyChord("s")),
        AppCommand(id: "model.revolve", title: L("Revolve"), category: .modeling, chord: KeyChord("v")),
        AppCommand(id: "model.loft", title: L("Loft"), category: .modeling, chord: KeyChord("w")),
        AppCommand(id: "model.deleteFace", title: L("Delete Face"), category: .modeling, chord: nil),
        AppCommand(id: "model.replaceFace", title: L("Replace Face"), category: .modeling, chord: nil),
        AppCommand(id: "model.imprint", title: L("Imprint Edge"), category: .modeling, chord: nil),
        AppCommand(id: "model.offsetFace", title: L("Offset Face"), category: .modeling, chord: nil),
        AppCommand(id: "model.offsetEdge", title: L("Offset Edge"), category: .modeling, chord: nil),
        AppCommand(id: "model.wrap", title: L("Wrap - Emboss"), category: .modeling, chord: nil),
        AppCommand(id: "model.split", title: L("Split Body"), category: .modeling, chord: nil),

        // Booleans (Cmd+U/B/I)
        AppCommand(id: "bool.union", title: L("Union"), category: .boolean,
                   chord: KeyChord("u", .command)),
        AppCommand(id: "bool.subtract", title: L("Subtract"), category: .boolean,
                   chord: KeyChord("b", .command)),
        AppCommand(id: "bool.intersect", title: L("Intersect"), category: .boolean,
                   chord: KeyChord("i", .command)),

        // Transform
        AppCommand(id: "transform.scaleUniform", title: L("Scale - Uniform"), category: .transform, chord: nil),
        AppCommand(id: "transform.scaleNonUniform", title: L("Scale - Non-uniform"),
                   category: .transform, chord: nil),
        AppCommand(id: "transform.mirror", title: L("Mirror Bodies"), category: .transform, chord: nil),
        AppCommand(id: "transform.pattern", title: L("Pattern"), category: .transform, chord: nil),

        // Construction geometry — the spec's "p3" example lives here.
        AppCommand(id: "plane.offset", title: L("Add Plane - Offset"), category: .modeling, chord: nil),
        AppCommand(id: "plane.midplane", title: L("Add Plane - Midplane"), category: .modeling, chord: nil),
        AppCommand(id: "plane.threePoints", title: L("Add Plane - 3 Points"), category: .modeling, chord: nil),
        AppCommand(id: "plane.onCurve", title: L("Add Plane - On Curve at Point"), category: .modeling, chord: nil),
        AppCommand(id: "plane.perpendicular", title: L("Add Plane - Perpendicular to Edge at Point"), category: .modeling, chord: nil),
        AppCommand(id: "plane.angle", title: L("Add Plane - Angle"), category: .modeling, chord: nil),
        AppCommand(id: "plane.parallel", title: L("Add Plane - Parallel to Face at Point"), category: .modeling, chord: nil),
        AppCommand(id: "axis.auto", title: L("Add Axis"), category: .modeling, chord: nil),
        AppCommand(id: "axis.twoPoints", title: L("Add Axis - 2 Points"), category: .modeling, chord: nil),
        AppCommand(id: "axis.twoPlanes", title: L("Add Axis - 2 Planes"), category: .modeling, chord: nil),
        AppCommand(id: "axis.cylinder", title: L("Add Axis - Cylinder/Cone"), category: .modeling, chord: nil),
        AppCommand(id: "axis.edge", title: L("Add Axis - Along Edge"), category: .modeling, chord: nil),
        AppCommand(id: "axis.perpendicular", title: L("Add Axis - Perpendicular to Face at Point"), category: .modeling, chord: nil),

        // Edit
        AppCommand(id: "edit.undo", title: L("Undo"), category: .edit, chord: KeyChord("z", .command)),
        AppCommand(id: "edit.redo", title: L("Redo"), category: .edit, chord: KeyChord("z", [.command, .shift])),
        AppCommand(id: "edit.selectAll", title: L("Select All"), category: .edit, chord: KeyChord("a", .command)),
        AppCommand(id: "edit.delete", title: L("Delete"), category: .edit, chord: nil),
        AppCommand(id: "edit.cut", title: L("Cut"), category: .edit, chord: KeyChord("x", .command)),
        AppCommand(id: "edit.copy", title: L("Copy"), category: .edit, chord: KeyChord("c", .command)),
        AppCommand(id: "edit.paste", title: L("Paste"), category: .edit, chord: KeyChord("v", .command)),

        // View (Cmd+1…7, plus Space)
        AppCommand(id: "view.front", title: L("View - Front"), category: .view, chord: KeyChord("1", .command)),
        AppCommand(id: "view.back", title: L("View - Back"), category: .view, chord: KeyChord("2", .command)),
        AppCommand(id: "view.left", title: L("View - Left"), category: .view, chord: KeyChord("3", .command)),
        AppCommand(id: "view.right", title: L("View - Right"), category: .view, chord: KeyChord("4", .command)),
        AppCommand(id: "view.top", title: L("View - Top"), category: .view, chord: KeyChord("5", .command)),
        AppCommand(id: "view.bottom", title: L("View - Bottom"), category: .view, chord: KeyChord("6", .command)),
        AppCommand(id: "view.isometric", title: L("View - Isometric"), category: .view, chord: KeyChord("7", .command)),
        /// No chord: Space is Sketch on Hovered Plane (what the reference app
        /// does with it — the earlier "hover + Space zooms" reading was wrong).
        AppCommand(id: "view.zoomToSelection", title: L("Zoom to Selection"), category: .view,
                   chord: nil),
        AppCommand(id: "view.fit", title: L("Zoom to Fit"), category: .view, chord: nil),
        AppCommand(id: "view.nearestOrtho", title: L("Nearest Ortho View"), category: .view, chord: KeyChord("8", .command)),
        AppCommand(id: "view.rotateLeft15", title: L("Rotate View Left by 15°"), category: .view, chord: nil),
        AppCommand(id: "view.rotateRight15", title: L("Rotate View Right by 15°"), category: .view, chord: nil),
        AppCommand(id: "view.rotateUp15", title: L("Rotate View Up by 15°"), category: .view, chord: nil),
        AppCommand(id: "view.rotateDown15", title: L("Rotate View Down by 15°"), category: .view, chord: nil),
        AppCommand(id: "view.rotateLeft45", title: L("Rotate View Left by 45°"), category: .view, chord: nil),
        AppCommand(id: "view.rotateRight45", title: L("Rotate View Right by 45°"), category: .view, chord: nil),
        AppCommand(id: "view.rotateUp45", title: L("Rotate View Up by 45°"), category: .view, chord: nil),
        AppCommand(id: "view.rotateDown45", title: L("Rotate View Down by 45°"), category: .view, chord: nil),
        AppCommand(id: "view.fieldOfView", title: L("Field of View"), category: .view, chord: nil),
        AppCommand(id: "view.accuracyReport", title: L("Accuracy Report"), category: .view, chord: nil),
        AppCommand(id: "view.deviationPreview", title: L("Deviation Preview"), category: .view, chord: nil),
        AppCommand(id: "view.lockGrid", title: L("Lock Grid Size"), category: .view, chord: nil),
        AppCommand(id: "view.zebra", title: L("Zebra Analysis"), category: .view, chord: nil),
        AppCommand(id: "view.visualize", title: L("Visualize"), category: .view, chord: nil),
        AppCommand(id: "view.curvature", title: L("Curvature Map"), category: .view, chord: nil),
        AppCommand(id: "items.showHidden", title: L("Show Hidden Bodies"), category: .view, chord: nil),
        AppCommand(id: "items.invert", title: L("Invert Body Visibility"), category: .view, chord: nil),
        AppCommand(id: "items.reveal", title: L("Reveal in Items Sidebar"), category: .view, chord: nil),
        AppCommand(id: "file.newDrawing", title: L("New Drawing"), category: .view, chord: nil),
        AppCommand(id: "view.section", title: L("Section View"), category: .view, chord: nil),
        AppCommand(id: "view.editSection", title: L("Edit Section View"), category: .view, chord: nil),
        AppCommand(id: "view.section2D", title: L("2D Section View"), category: .view, chord: nil),
        AppCommand(id: "view.sectionOnly", title: L("Section Only"), category: .view, chord: nil),
        AppCommand(id: "view.sectionFlip", title: L("Flip Section"), category: .view, chord: nil),

        // Command Search itself (X or Cmd+F).
        AppCommand(id: "app.commandSearch", title: L("Command Search"), category: .edit,
                   chord: KeyChord("x")),
        AppCommand(id: "app.commandSearchAlt", title: L("Command Search (Find)"), category: .edit,
                   chord: KeyChord("f", .command)),

        // Dashboard / project. The spec calls out that importing INTO the
        // current project and importing AS a new one are distinct commands.
        AppCommand(id: "project.new", title: L("New Project"), category: .project,
                   chord: KeyChord("n", .command)),
        AppCommand(id: "project.importIntoCurrent", title: L("Import into Current Project"),
                   category: .project, chord: KeyChord("i", [.command, .shift])),
        AppCommand(id: "project.importAsNew", title: L("Import as New Project"),
                   category: .project, chord: KeyChord("i", [.command, .option])),
        AppCommand(id: "project.insertProject", title: L("Insert Project"), category: .project, chord: nil),
        AppCommand(id: "project.export", title: L("Export"), category: .project, chord: nil),
        AppCommand(id: "project.duplicate", title: L("Duplicate Project"), category: .project, chord: nil),
        AppCommand(id: "project.rename", title: L("Rename Project"), category: .project, chord: nil),
    ]

    /// Every command that has a chord, for the cheat sheet (long-press ⌘).
    static var cheatSheet: [AppCommand.Category: [AppCommand]] {
        Dictionary(grouping: all.filter { $0.chord != nil }, by: \.category)
    }
}
