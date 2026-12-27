//
//  ToolPaletteView.swift
//  openshape3d
//
//  Floating left tool palette, Shapr3D style. Context-sensitive: sketch tools
//  show only while sketching, body/3D tools only otherwise. Tools are described
//  as `ToolItem`s; related ones collapse into `ToolGroup`s that expand into a
//  floating flyout row of icon buttons beside the palette.
//

import SwiftUI

// MARK: - Palette model (view-layer only; values captured at build time)

private enum ToolMenu { case constrain, dimension, insert, mirror, plane, axis }

private struct ToolItem: Identifiable {
    let id: String
    let label: String
    let icon: String
    var enabled: Bool = true
    var active: Bool = false
    var activeTint: Color = .blue
    /// Explicit accessibility identifier; nil = rely on the visible label text.
    var accessibilityID: String? = nil
    var run: () -> Void = {}
    var menu: ToolMenu? = nil
}

private struct ToolGroup: Identifiable {
    let id: String
    let label: String
    let icon: String
    let items: [ToolItem]
}

/// One palette row: a standalone tool, or a group that opens a flyout.
private enum PaletteEntry: Identifiable {
    case item(ToolItem)
    case group(ToolGroup)
    var id: String {
        switch self {
        case .item(let i): return "i_" + i.id
        case .group(let g): return "g_" + g.id
        }
    }
}

/// Records each group button's frame (in the palette coordinate space) so the
/// flyout can be positioned beside the tapped group.
private struct GroupFrameKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

struct ToolPaletteView: View {
    @Bindable var viewModel: EditorViewModel

    private var paletteOnRight: Bool { AppSettings.shared.paletteOnRight }

    @State private var expandedGroupID: String?
    @State private var groupFrames: [String: CGRect] = [:]

    var body: some View {
        ViewThatFits(in: .vertical) {
            paletteColumn(spacing: 12, verticalPadding: 16)
            // Compact height (an iPhone in portrait under the extrude bar):
            // a tighter column keeps every entry on screen — with the wide
            // spacing the last one, Delete, scrolled off and was untappable.
            paletteColumn(spacing: 6, verticalPadding: 10)
            // The identifier lives on the scroll view only: on the plain
            // column it would make the VStack one accessibility element and
            // hide every tool button from the UI tests.
            ScrollView(.vertical, showsIndicators: false) {
                paletteColumn(spacing: 12, verticalPadding: 16)
            }
            .accessibilityIdentifier("ToolPalette")
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .shadow(color: .black.opacity(0.15), radius: 10, y: 3)
        .coordinateSpace(name: "palette")
        .onPreferenceChange(GroupFrameKey.self) { groupFrames = $0 }
        .overlay(alignment: paletteOnRight ? .topTrailing : .topLeading) { flyoutOverlay }
        // A context flip (enter/leave sketch) closes any open flyout.
        .onChange(of: viewModel.mode.isSketching) { _, _ in expandedGroupID = nil }
    }

    private func paletteColumn(spacing: CGFloat, verticalPadding: CGFloat) -> some View {
        VStack(spacing: spacing) {
            ForEach(entries) { entry in
                switch entry {
                case .item(let item): toolView(item)
                case .group(let group): groupButton(group)
                }
            }
        }
        .padding(.vertical, verticalPadding)
        .padding(.horizontal, 10)
    }

    // MARK: - Entries by context

    private var entries: [PaletteEntry] {
        viewModel.mode.isSketching ? sketchEntries : bodyEntries
    }

    private var bodyEntries: [PaletteEntry] {
        [.group(sketchGroup), .group(modifyGroup), .group(transformGroup), .group(combineGroup),
         .group(constructGroup), .item(measureItem), .item(materialItem),
         .item(selectItem), .item(deleteItem)]
    }

    private var sketchEntries: [PaletteEntry] {
        drawItems.map(PaletteEntry.item)
        // Offset Edge sits with the sketch tools, matching the manual's order
        // (…Polygon, Offset Edge, …). Sketch-only: there is nothing to offset
        // from outside a sketch, so it is absent from the body-mode group.
        + [.item(sketchTool(L("Offset"), "square.on.square.dashed", .offset)),
           .item(sketchTool(L("Trim"), "scissors", .trim)),
           .item(mirrorSketchItem),
           .item(sketchTool(L("Project"), "square.on.square.dashed", .project)),
           .group(constrainGroup),
           .group(symbolGroup),
           .item(constructItem),
           .item(deleteItem)]
    }

    private var currentGroups: [ToolGroup] {
        entries.compactMap { if case .group(let g) = $0 { return g }; return nil }
    }

    // MARK: - Groups

    private var sketchGroup: ToolGroup {
        ToolGroup(id: "Sketch", label: L("Sketch"), icon: "pencil.line", items: drawItems + [
            sketchTool(L("Project"), "square.on.square.dashed", .project),
        ])
    }

    private var modifyGroup: ToolGroup {
        ToolGroup(id: "Modify", label: L("Modify"), icon: "cube", items: [
            modifyItem(L("Extrude"), "arrow.up.to.line", .extrude, "ExtrudeButton"),
            modifyItem(L("Revolve"), "arrow.trianglehead.2.clockwise.rotate.90", .revolve, "RevolveButton"),
            modifyItem(L("Sweep"), "scribble.variable", .sweep, "SweepButton"),
            modifyItem(L("Loft"), "square.stack.3d.up", .loft, "LoftButton"),
            modifyItem(L("Helix"), "tornado", .helix, "HelixButton"),
            toggleItem(L("Chamfer"), "square.on.circle", "ChamferButton",
                       active: isMode { if case .pickingBlendEdges(.chamfer) = $0 { return true }; return false },
                       enabled: !viewModel.session.document.bodies.isEmpty, tint: .blue,
                       begin: { viewModel.beginBlend(.chamfer) }, cancel: { viewModel.cancelBlend() }),
            toggleItem(L("Fillet"), "circle.circle", "FilletButton",
                       active: isMode { if case .pickingBlendEdges(.fillet) = $0 { return true }; return false },
                       enabled: !viewModel.session.document.bodies.isEmpty, tint: .blue,
                       begin: { viewModel.beginBlend(.fillet) }, cancel: { viewModel.cancelBlend() }),
            toggleItem(L("Shell"), "cube.transparent", "ShellButton",
                       active: isMode { if case .pickingShellFaces = $0 { return true }; return false },
                       enabled: !viewModel.session.document.bodies.isEmpty, tint: .blue,
                       begin: { viewModel.beginShell() }, cancel: { viewModel.cancelShell() }),
            toggleItem(L("Replace Face"), "arrow.up.and.down.square", "ReplaceFaceButton",
                       active: isMode { if case .pickingReplaceFace = $0 { return true }; return false },
                       enabled: !viewModel.session.document.bodies.isEmpty, tint: .blue,
                       begin: { viewModel.beginReplaceFace() },
                       cancel: { viewModel.cancelReplaceFace() }),
            toggleItem(L("Imprint Edge"), "square.dashed.inset.filled", "ImprintButton",
                       active: isMode { if case .pickingImprintSketch = $0 { return true }; return false },
                       enabled: viewModel.selection.count == 1, tint: .blue,
                       begin: { viewModel.beginImprint() },
                       cancel: { viewModel.cancelImprint() }),
            toggleItem(L("Delete Face"), "square.slash", "DeleteFaceButton",
                       active: isMode { if case .pickingDeleteFaces = $0 { return true }; return false },
                       enabled: !viewModel.session.document.bodies.isEmpty, tint: .blue,
                       begin: { viewModel.beginDeleteFace() },
                       cancel: { viewModel.cancelDeleteFace() }),
        ])
    }

    private var transformGroup: ToolGroup {
        ToolGroup(id: "Transform", label: L("Transform"), icon: "move.3d", items: [
            toggleItem(L("Scale"), "arrow.down.left.and.arrow.up.right", "ScaleButton",
                       active: viewModel.isScaleToolActive,
                       enabled: !viewModel.selection.isEmpty, tint: .purple,
                       begin: { viewModel.beginScaleTool() }, cancel: { viewModel.cancelScaleTool() }),
            ToolItem(id: "Mirror", label: L("Mirror"), icon: "rectangle.on.rectangle",
                     enabled: viewModel.selection.count == 1, menu: .mirror),
            toggleItem(L("Move"), "arrow.up.and.down.and.arrow.left.and.right", "TranslateButton",
                       active: viewModel.isMoveToolActive,
                       enabled: !viewModel.selection.isEmpty, tint: .purple,
                       begin: { viewModel.beginMoveTool() }, cancel: { viewModel.cancelMoveTool() }),
            toggleItem(L("Rotate"), "arrow.clockwise", "RotateAxisButton",
                       active: viewModel.isRotateToolActive,
                       enabled: !viewModel.selection.isEmpty, tint: .purple,
                       begin: { viewModel.beginRotateTool() }, cancel: { viewModel.cancelRotateTool() }),
            toggleItem(L("Align"), "point.3.connected.trianglepath.dotted", "AlignButton",
                       active: isMode { if case .aligning = $0 { return true }; return false },
                       enabled: viewModel.session.document.bodies.count >= 2, tint: .purple,
                       begin: { viewModel.beginAlignPick() }, cancel: { viewModel.cancelAlign() }),
            toggleItem(L("Split"), "square.split.1x2", "SplitButton",
                       active: isMode { if case .pickingSplitCutter = $0 { return true }; return false },
                       enabled: viewModel.selection.count == 1, tint: .purple,
                       begin: { viewModel.beginSplitCutterPick() }, cancel: { viewModel.cancelSplitCutterPick() }),
            toggleItem(L("Pattern"), "square.grid.3x3", "PatternButton",
                       active: isMode { if case .patterning = $0 { return true }; return false },
                       enabled: viewModel.canBeginPattern, tint: .blue,
                       begin: { viewModel.beginPattern() }, cancel: { viewModel.cancelPattern() }),
        ])
    }

    private var combineGroup: ToolGroup {
        ToolGroup(id: "Combine", label: L("Combine"), icon: "square.on.square.dashed", items: [
            booleanItem(L("Union"), "plus.square.on.square", .union),
            booleanItem(L("Subtract"), "minus.square", .subtract),
            booleanItem(L("Intersect"), "square.on.square.intersection.dashed", .intersect),
        ])
    }

    private var constrainGroup: ToolGroup {
        ToolGroup(id: "Constrain", label: L("Constrain"), icon: "link", items: [
            ToolItem(id: "Constrain", label: L("Constrain"), icon: "link",
                     enabled: viewModel.mode.isSketching,
                     accessibilityID: "ConstraintsMenu", menu: .constrain),
            ToolItem(id: "Dimension", label: L("Dimension"), icon: "ruler",
                     enabled: viewModel.canDimensionSelection,
                     accessibilityID: "DimensionButton",
                     run: { viewModel.beginDimensionForSelection() },
                     menu: viewModel.dimensionKindChoices.count > 1 ? .dimension : nil),
        ])
    }

    private var symbolGroup: ToolGroup {
        ToolGroup(id: "Symbol", label: L("Symbol"), icon: "rectangle.stack", items: [
            ToolItem(id: "Symbol", label: L("Symbol"), icon: "rectangle.stack.badge.plus",
                     enabled: viewModel.canMakeSymbol, accessibilityID: "MakeSymbolButton",
                     run: { viewModel.showMakeSymbolPrompt = true }),
            ToolItem(id: "Insert", label: L("Insert"), icon: "rectangle.stack",
                     enabled: viewModel.mode.isSketching && !viewModel.session.document.symbols.isEmpty,
                     active: viewModel.pendingSymbolID != nil,
                     accessibilityID: "InsertSymbolMenu", menu: .insert),
        ])
    }

    // MARK: - Standalone items

    private var drawItems: [ToolItem] {
        [sketchTool(L("Line"), "line.diagonal", .line),
         sketchTool(L("Spline"), "point.bottomleft.forward.to.point.topright.scurvepath", .spline),
         sketchTool(L("Rectangle"), "rectangle", .rect),
         sketchTool(L("Circle"), "circle", .circle),
         sketchTool(L("Arc"), "point.topleft.down.to.point.bottomright.curvepath", .arc),
         sketchTool(L("Ellipse"), "oval", .ellipse),
         sketchTool(L("Polygon"), "hexagon", .polygon),
         sketchTool(L("Text"), "textformat", .text)]
    }

    /// Construct (spec §6.1–6.2): Plane and Axis, each a menu of the
    /// constructions it offers. Construction geometry, so it sits with the
    /// reference tools rather than inside Modify — nothing it makes is a body.
    private var constructGroup: ToolGroup {
        ToolGroup(id: "Construct", label: L("Construct"), icon: "square.3.layers.3d", items: [
            ToolItem(id: "Plane", label: L("Plane"), icon: "square.3.layers.3d.top.filled",
                     active: isMode { if case .pickingPlaneReferences = $0 { return true }; return false },
                     accessibilityID: "PlaneButton", menu: .plane),
            ToolItem(id: "Axis", label: L("Axis"), icon: "line.diagonal.arrow",
                     active: isMode { if case .pickingAxisReferences = $0 { return true }; return false },
                     accessibilityID: "AxisButton", menu: .axis),
        ])
    }

    private var measureItem: ToolItem {
        ToolItem(id: "Measure", label: L("Measure"), icon: "ruler",
                 active: isMode { if case .measuring = $0 { return true }; return false },
                 accessibilityID: "MeasureButton", run: { viewModel.toggleMeasure() })
    }

    private var materialItem: ToolItem {
        ToolItem(id: "Material", label: L("Material"), icon: "paintpalette",
                 enabled: !viewModel.selection.isEmpty, accessibilityID: "MaterialButton",
                 run: { viewModel.showMaterialSheet = true })
    }

    private var selectItem: ToolItem {
        ToolItem(id: "Select", label: L("Select"), icon: "cursorarrow.and.square.on.square.dashed",
                 active: viewModel.selectModeActive, accessibilityID: "SelectModeButton",
                 run: { viewModel.toggleSelectMode() })
    }

    private var constructItem: ToolItem {
        ToolItem(id: "Construct", label: L("Construct"), icon: "square.dashed",
                 enabled: viewModel.mode.isSketching && !viewModel.selectedSketchEntityIDs.isEmpty,
                 active: viewModel.selectionIsConstruction, accessibilityID: "ConstructionButton",
                 run: { viewModel.toggleConstructionOnSelection() })
    }

    /// Mirror the selected sketch entities across the one selected line.
    /// Lit only for that selection, like Construct: the copies land in one
    /// undoable step, linked to their originals by symmetry where the solver
    /// can hold it.
    private var mirrorSketchItem: ToolItem {
        ToolItem(id: "MirrorSketch", label: L("Mirror"), icon: "rectangle.on.rectangle",
                 enabled: viewModel.canMirrorSketchSelection,
                 accessibilityID: "SketchMirrorButton",
                 run: { viewModel.mirrorSketchSelection() })
    }

    private var deleteItem: ToolItem {
        ToolItem(id: "Delete", label: L("Delete"), icon: "trash",
                 enabled: viewModel.mode.isSketching
                    ? (!viewModel.selectedSketchEntityIDs.isEmpty || viewModel.hasSketchGlyphSelection)
                    : (!viewModel.selection.isEmpty || viewModel.selectedImage != nil
                       || !viewModel.selectedSketchEntityIDs.isEmpty),
                 accessibilityID: "DeleteButton", run: { viewModel.deleteSelection() })
    }

    // MARK: - Item builders

    private func sketchTool(_ label: String, _ icon: String, _ tool: SketchTool) -> ToolItem {
        let active: Bool = {
            if case .sketching(_, let current) = viewModel.mode { return current == tool }
            return false
        }()
        // Tapping the active tool deselects it (same toggle as CreateTool):
        // with no tool armed, empty-space drags orbit the sketch view.
        return ToolItem(id: label, label: label, icon: icon, active: active,
                        accessibilityID: tool == .rect ? L("Rect") : nil,
                        run: {
                            if active {
                                viewModel.deselectSketchTool()
                            } else {
                                viewModel.startSketch(tool: tool)
                            }
                        })
    }

    private func modifyItem(_ label: String, _ icon: String, _ tool: CreateTool, _ axid: String) -> ToolItem {
        ToolItem(id: label, label: label, icon: icon,
                 enabled: viewModel.hasExtrudableProfile,
                 active: viewModel.pendingCreateTool == tool, activeTint: .blue,
                 accessibilityID: axid,
                 run: { viewModel.pendingCreateTool == tool ? viewModel.cancelCreate() : viewModel.beginCreate(tool) })
    }

    private func booleanItem(_ label: String, _ icon: String, _ kind: BooleanKind) -> ToolItem {
        let isArming: Bool = {
            if case .pickingBooleanTool(let current, _) = viewModel.mode { return current == kind }
            return false
        }()
        return ToolItem(id: label, label: label, icon: icon,
                        enabled: viewModel.selection.count == 1 || isArming,
                        active: isArming, activeTint: .purple,
                        run: { isArming ? viewModel.cancelBooleanPicking() : viewModel.armBoolean(kind) })
    }

    private func toggleItem(_ label: String, _ icon: String, _ axid: String,
                            active: Bool, enabled: Bool, tint: Color,
                            begin: @escaping () -> Void, cancel: @escaping () -> Void) -> ToolItem {
        ToolItem(id: label, label: label, icon: icon,
                 enabled: enabled || active, active: active, activeTint: tint,
                 accessibilityID: axid, run: { active ? cancel() : begin() })
    }

    private func isMode(_ predicate: (EditorMode) -> Bool) -> Bool { predicate(viewModel.mode) }

    // MARK: - Group button + flyout

    private func groupButton(_ group: ToolGroup) -> some View {
        let anyActive = group.items.contains { $0.active }
        let expanded = expandedGroupID == group.id
        return Button {
            withAnimation(.snappy(duration: 0.18)) {
                expandedGroupID = expanded ? nil : group.id
            }
        } label: {
            paletteIcon(group.icon, label: group.label)
                .foregroundStyle(anyActive ? Color.blue : Color.primary)
        }
        .buttonStyle(.plain)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill((expanded || anyActive) ? Color.blue.opacity(0.15) : Color.clear)
        )
        .background(GeometryReader { geo in
            Color.clear.preference(
                key: GroupFrameKey.self,
                value: [group.id: geo.frame(in: .named("palette"))]
            )
        })
        .accessibilityIdentifier(group.id + "Group")
    }

    @ViewBuilder
    private var flyoutOverlay: some View {
        if let id = expandedGroupID,
           let group = currentGroups.first(where: { $0.id == id }),
           let frame = groupFrames[id] {
            HStack(spacing: 4) {
                ForEach(group.items) { item in
                    toolView(item, inFlyout: true)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            .shadow(color: .black.opacity(0.18), radius: 8, y: 2)
            .fixedSize()
            .offset(x: paletteOnRight ? -(frame.width + 10) : frame.maxX + 10, y: frame.minY)
            .transition(.move(edge: .leading).combined(with: .opacity))
        }
    }

    // MARK: - Rendering

    @ViewBuilder
    private func toolView(_ item: ToolItem, inFlyout: Bool = false) -> some View {
        switch item.menu {
        case .constrain: constraintsMenu
        case .dimension: dimensionMenu
        case .insert: insertSymbolMenu
        case .mirror: mirrorMenu
        case .plane: planeMenu(item)
        case .axis: axisMenu(item)
        case nil: actionButton(item, inFlyout: inFlyout)
        }
    }

    @ViewBuilder
    private func actionButton(_ item: ToolItem, inFlyout: Bool) -> some View {
        let button = Button {
            item.run()
            if inFlyout { expandedGroupID = nil }
        } label: {
            paletteIcon(item.icon, label: item.label)
                .foregroundStyle(item.active ? item.activeTint : Color.primary)
        }
        .buttonStyle(.plain)
        .disabled(!item.enabled)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(item.active ? item.activeTint.opacity(0.15) : Color.clear)
        )
        if let axid = item.accessibilityID {
            button.accessibilityIdentifier(axid)
        } else {
            button
        }
    }

    // MARK: - Menu-backed tools (kept bespoke)

    private var dimensionMenu: some View {
        Menu {
            ForEach(viewModel.dimensionKindChoices, id: \.rawValue) { kind in
                Button(dimensionKindTitle(kind)) {
                    viewModel.beginDimensionForSelection(kind: kind)
                    expandedGroupID = nil
                }
                .accessibilityIdentifier("DimensionKind-" + kind.rawValue)
            }
        } label: {
            paletteIcon("ruler", label: L("Dimension"))
                .foregroundStyle(Color.primary)
        }
        .disabled(!viewModel.canDimensionSelection)
        .accessibilityIdentifier("DimensionButton")
    }

    private func dimensionKindTitle(_ kind: DimensionKind) -> String {
        switch kind {
        case .distance: L("Absolute")
        case .horizontal: L("Horizontal")
        case .vertical: L("Vertical")
        default: EditorViewModel.dimensionTitle(.init(kind: kind, refs: [], value: 0))
        }
    }

    private func planeMenu(_ item: ToolItem) -> some View {
        Menu {
            ForEach(PlaneConstruction.allCases, id: \.self) { construction in
                Button {
                    viewModel.beginPlaneTool(construction)
                    expandedGroupID = nil
                } label: {
                    Label(construction.title, systemImage: construction.symbol)
                }
                .accessibilityIdentifier("PlaneConstruction-" + construction.rawValue)
            }
        } label: {
            paletteIcon(item.icon, label: item.label)
                .foregroundStyle(item.active ? Color.blue : Color.primary)
        }
        .accessibilityIdentifier("PlaneButton")
    }

    private func axisMenu(_ item: ToolItem) -> some View {
        Menu {
            ForEach(AxisConstruction.allCases, id: \.self) { construction in
                Button {
                    viewModel.beginAxisTool(construction)
                    expandedGroupID = nil
                } label: {
                    Label(construction.menuTitle, systemImage: construction.symbol)
                }
                .accessibilityIdentifier("AxisConstruction-" + construction.rawValue)
            }
        } label: {
            paletteIcon(item.icon, label: item.label)
                .foregroundStyle(item.active ? Color.blue : Color.primary)
        }
        .disabled(viewModel.session.document.bodies.isEmpty && viewModel.session.document.planes.isEmpty
                  && viewModel.session.document.sketches.isEmpty)
        .accessibilityIdentifier("AxisButton")
    }

    private var mirrorMenu: some View {
        Menu {
            ForEach(Array(viewModel.mirrorPlaneOptions.enumerated()), id: \.offset) { _, option in
                Button(option.label) {
                    viewModel.mirrorSelection(across: option.plane)
                    expandedGroupID = nil
                }
            }
        } label: {
            // A Menu label keeps its own colour when disabled, so dim it by
            // hand: otherwise Mirror looks available with nothing selected.
            paletteIcon("rectangle.on.rectangle", label: L("Mirror"))
                .foregroundStyle(Color.primary)
                .opacity(viewModel.selection.count == 1 ? 1 : 0.35)
        }
        .disabled(viewModel.selection.count != 1)
    }

    private var insertSymbolMenu: some View {
        let armed = viewModel.pendingSymbolID != nil
        return Menu {
            ForEach(viewModel.session.document.symbols) { symbol in
                Button(symbol.name) {
                    viewModel.beginInsertSymbol(symbol.id)
                    expandedGroupID = nil
                }
            }
        } label: {
            paletteIcon("rectangle.stack", label: L("Insert"))
                .foregroundStyle(armed ? Color.blue : Color.primary)
        }
        .disabled(!viewModel.mode.isSketching || viewModel.session.document.symbols.isEmpty)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(armed ? Color.blue.opacity(0.15) : Color.clear)
        )
        .accessibilityIdentifier("InsertSymbolMenu")
    }

    private var constraintsMenu: some View {
        Menu {
            constraintItem(L("Coincident"), .coincident, key: "c")
            constraintItem(L("Horizontal"), .horizontal, key: "h")
            constraintItem(L("Vertical"), .vertical, key: "v")
            constraintItem(L("Parallel"), .parallel, key: "p")
            constraintItem(L("Perpendicular"), .perpendicular, key: "e")
            constraintItem(L("Equal Length"), .equalLength, key: "q")
            constraintItem(L("Equal Radius"), .equalRadius, key: "r")
            constraintItem(L("Concentric"), .concentric, key: "o")
            constraintItem(L("Midpoint"), .midpoint, key: "m")
            constraintItem(L("Symmetric"), .symmetric, key: "y")
            constraintItem(L("Tangent"), .tangent, key: "t")
            constraintItem(L("Colinear"), .colinear, key: "l")
            constraintItem(L("Lock"), .fixed, key: "k")

            Divider()
            Button("Delete Constraint") { viewModel.deleteSelectedConstraint() }
                .disabled(viewModel.selectedConstraintID == nil)
                .accessibilityIdentifier("DeleteConstraintItem")

            Divider()
            Button("Auto-Constrain Settings…") { viewModel.showConstraintSettings = true }
                .accessibilityIdentifier("ConstraintSettingsItem")
        } label: {
            paletteIcon("link", label: L("Constrain"))
                .foregroundStyle(Color.primary)
        }
        .disabled(!viewModel.mode.isSketching)
        .accessibilityIdentifier("ConstraintsMenu")
    }

    private func constraintItem(_ label: String, _ kind: SketchConstraintKind, key: KeyEquivalent) -> some View {
        Button {
            viewModel.applyConstraint(kind)
            expandedGroupID = nil
        } label: {
            Text("\(EditorViewModel.constraintCode(kind))   \(label)")
        }
        .keyboardShortcut(key, modifiers: [.shift])
        .disabled(!viewModel.canApplyConstraint(kind))
        .accessibilityIdentifier("Constraint_\(label.replacingOccurrences(of: " ", with: ""))")
    }

    // MARK: - Shared icon renderer

    private func paletteIcon(_ systemImage: String, label: String) -> some View {
        VStack(spacing: 3) {
            Image(systemName: systemImage)
                .font(.system(size: 20))
                .frame(width: 44, height: 30)
            Text(label)
                .font(.system(size: 9))
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}
