//
//  NumericInputBar.swift
//  openshape3d
//
//  Bottom contextual numeric input: dimension fields for the primitive being
//  edited. Committing a value goes through the same command path as any other
//  mutation, so it's undoable.
//

import SwiftUI

struct NumericInputBar: View {
    @Bindable var viewModel: EditorViewModel

    @State private var values: [Double] = []
    @FocusState private var focusedField: Int?

    /// The extrude bar's Distance field holds TEXT, not a formatted number:
    /// it takes the evaluator's arithmetic like every other numeric field
    /// (the arrow pill, the dimension field, the History rows), and the
    /// Extrude button applies whatever is typed before committing — a
    /// formatted field only flushed on Return, so a tap on Extrude used to
    /// commit the stale value silently (gotcha 37).
    ///
    /// The text lives in `extrudeEntry`, which the field (a view of its own,
    /// `ExtrudeDistanceField`) shows and the bar's buttons read when tapped.
    /// The bar itself never reads it while building its body: the text
    /// changes on every step of an arrow drag, and only the field should be
    /// evaluated again for that (#139).
    @State private var extrudeEntry = ExtrudeDistanceEntry()

    private func submitExtrudeDistance() {
        if applyExtrudeDistanceText() {
            viewModel.commitTool()
        } else {
            viewModel.errorMessage =
                L("Couldn't read \"\(extrudeEntry.text)\" as a distance.")
        }
    }

    fileprivate static func extrudeDistanceDisplay(_ mm: Double?) -> String {
        let shown = AppSettings.shared.unit.display(fromMM: mm ?? 0)
        if abs(shown - shown.rounded()) < 1e-6 { return String(Int(shown.rounded())) }
        return String(format: "%g", (shown * 100).rounded() / 100)
    }

    /// Parse the field (arithmetic allowed) into the tool's distance.
    /// Returns false when the text is not a number, leaving the tool alone.
    @discardableResult
    private func applyExtrudeDistanceText() -> Bool {
        guard let typed = ExpressionEvaluator.evaluate(extrudeEntry.text) else { return false }
        viewModel.setExtrudeDistance(AppSettings.shared.unit.mm(fromDisplay: typed))
        return true
    }

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    /// A couple of bars carry controls too wide to share one row at iPhone
    /// width and move them to the bar's own row instead.
    private var isCompact: Bool { horizontalSizeClass == .compact }

    var body: some View {
        // (Exact-distance moves are typed in the pill riding the gizmo arrow —
        // `MoveDistanceOverlay` — not down here, so the field sits where the
        // user is looking.)
        if viewModel.scaleEntryActive {
            scaleBar
        } else if viewModel.mode == .rotatingAroundAxis,
                  viewModel.rotateAxisState?.hasAxis == true {
            rotateAxisBar
        } else if viewModel.mode == .patterning, let state = viewModel.patternState {
            patternBar(state)
        } else if let image = viewModel.selectedImage {
            imageBar(image)
        } else if let outline = viewModel.toolOutline, viewModel.mode != .pickingRevolveAxis,
                  !outline.curvedRegion,
                  !viewModel.faceMoveActive, !viewModel.faceScaleActive, !viewModel.faceRotateActive {
            // The tool in outline, not `toolContext`: that one changes on
            // every step of an arrow drag, and reading it here rebuilt the
            // whole bar each time (#139). The fields read their own numbers.
            //
            // While a face Move/Scale/Rotate tool is armed, the extrude bar is
            // hidden — only that gizmo (which deforms the solid) is shown.
            switch outline.kind {
            case .extrude:
                // While the sweep path pick is armed but empty, the sweep bar
                // carries the prompt/cancel instead of the extrude controls.
                if viewModel.mode == .pickingSweepPath {
                    sweepBar(outline)
                } else {
                    extrudeBar(outline)
                }
            case .revolve:
                revolveBar
            case .offsetPlane:
                offsetPlaneBar
            case .sweep:
                sweepBar(outline)
            case .loft:
                loftBar(outline)
            }
        } else if case .sketching(_, .some(.polygon)) = viewModel.mode {
            polygonBar
        } else if let body = viewModel.editingPrimitiveBody, let spec = body.primitive {
            AdaptiveBar {
                Text(spec.displayName)
                    .font(.headline)
                    .fixedSize()

                ForEach(Array(fieldLabels(for: spec).enumerated()), id: \.offset) { index, label in
                    HStack(spacing: 6) {
                        Text(label)
                            .font(.caption)
                            .foregroundStyle(.barLabel)
                            .fixedSize()
                        // Raw millimetres: `.length` converts for display, so
                        // `unit.binding` here would convert twice. Values apply
                        // live, and Done / the pad's commit push them.
                        ExpressionValueField(
                            placeholder: label,
                            value: binding(at: index),
                            kind: .length,
                            clamp: nil,
                            width: 80,
                            identifier: "PrimitiveField-\(index)",
                            onSubmit: { commit() }
                        )
                    }
                }

                Spacer()
            } actions: {
                Button("Done") {
                    commit()
                    viewModel.finishEditing()
                }
                .buttonStyle(.borderedProminent)
            }
            .onAppear { values = fieldValues(for: spec) }
            .onChange(of: body.id) {
                if let spec = viewModel.editingPrimitiveBody?.primitive {
                    values = fieldValues(for: spec)
                }
            }
            .onChange(of: focusedField) { old, new in
                // Commit when a field loses focus.
                if old != nil, new != old { commit() }
            }
        }
    }

    /// Uniform scale about the body pivot (spec §5.4): factor field, Copy
    /// badge (scales a duplicate), commit via Apply or an empty-grid tap.
    private var scaleBar: some View {
        AdaptiveBar {
            Text("Scale")
                .font(.headline)
                .fixedSize()
            BarHint(L("Uniform, about the body pivot"))

            HStack(spacing: 6) {
                Text("Factor")
                    .font(.caption)
                    .foregroundStyle(.barLabel)
                    .fixedSize()
                // A multiplier, not a length — `.plain` so the display unit
                // never scales it.
                ExpressionValueField(
                    placeholder: L("Factor"),
                    value: Binding(
                        get: { viewModel.scalePendingFactor },
                        set: { viewModel.scalePendingFactor = $0 }
                    ),
                    kind: .plain,
                    clamp: nil,
                    width: 90,
                    identifier: "ScaleFactorField",
                    onSubmit: { viewModel.commitScale(factor: viewModel.scalePendingFactor) }
                )
            }

            Button("Copy") {
                viewModel.scaleCopyOnCommit.toggle()
            }
            .buttonStyle(.bordered)
            .tint(viewModel.scaleCopyOnCommit ? Color.blue : .barLabel)
            .accessibilityIdentifier("ScaleCopyBadge")

            Spacer()
        } actions: {
            Button("Cancel") {
                viewModel.cancelScaleEntry()
            }
            Button("Apply") {
                viewModel.commitScale(factor: viewModel.scalePendingFactor)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("ScaleApply")
        }
    }

    /// Rotate Around Axis (spec §5.3): angle entry once the axis is set;
    /// drags scrub in 5° steps, typed values are exact.
    private var rotateAxisBar: some View {
        AdaptiveBar {
            Text("Rotate")
                .font(.headline)
                .fixedSize()
            BarHint(L("Drag to rotate (5° steps), or type an angle"))

            HStack(spacing: 6) {
                Text("Angle")
                    .font(.caption)
                    .foregroundStyle(.barLabel)
                    .fixedSize()
                ExpressionValueField(
                    placeholder: L("Angle"),
                    value: Binding(
                        get: { viewModel.rotateAxisState?.angleDegrees ?? 0 },
                        set: { viewModel.setRotateAngle($0) }
                    ),
                    kind: .plain,
                    clamp: nil,
                    width: 90,
                    identifier: "RotateAxisAngle",
                    onSubmit: { viewModel.commitRotateAxis() }
                )
            }

            Spacer()
        } actions: {
            Button("Cancel") {
                viewModel.cancelRotateAxis()
            }
            Button("Apply") {
                viewModel.commitRotateAxis()
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("RotateAxisApply")
        }
    }

    /// Pattern bar (plan §B5): Linear/Circular, axis, count, spacing/angle;
    /// instances preview live as ghosts in the viewport.
    private func patternBar(_ state: EditorViewModel.PatternState) -> some View {
        let axisChoices: [EditorViewModel.PatternState.Axis] = {
            guard state.isSketchPattern else { return [.x, .y, .z] }
            // Sketch patterns are in-plane: X/Y only; circular needs no axis.
            return state.kind == .linear ? [.x, .y] : []
        }()
        // The two segmented pickers are ~220pt wide together — at iPhone width
        // they pushed Count and Spacing off the right edge, so the bar opened
        // with neither of its numbers visible. Compact width gives them their
        // own row instead; regular width keeps the original single row.
        return AdaptiveBar(showsFooter: isCompact) {
            Text("Pattern")
                .font(.headline)
                .fixedSize()

            if !isCompact { patternPickers(axisChoices) }

            HStack(spacing: 6) {
                Text("Count")
                    .font(.caption)
                    .foregroundStyle(.barLabel)
                    .fixedSize()
                // `count` is an Int; the field speaks Double, so round on the
                // way in. The range lives in `clamp` rather than the setter so
                // the field knows about it too.
                ExpressionValueField(
                    placeholder: L("Count"),
                    value: Binding(
                        get: { Double(viewModel.patternState?.count ?? 3) },
                        set: { viewModel.patternState?.count = Int($0.rounded()) }
                    ),
                    kind: .plain,
                    clamp: 1...64,
                    width: 60,
                    identifier: "PatternCount"
                )
            }

            if state.kind == .linear {
                HStack(spacing: 6) {
                    Text("Spacing")
                        .font(.caption)
                        .foregroundStyle(.barLabel)
                        .fixedSize()
                    // Bind the RAW millimetres: `.length` does the display-unit
                    // conversion itself, so wrapping in `unit.binding` here
                    // would convert twice.
                    ExpressionValueField(
                        placeholder: L("Spacing"),
                        value: Binding(
                            get: { viewModel.patternState?.spacing ?? 6 },
                            set: { viewModel.patternState?.spacing = $0 }
                        ),
                        kind: .length,
                        clamp: nil,
                        width: 80,
                        identifier: "PatternSpacing"
                    )
                }
            } else {
                HStack(spacing: 6) {
                    Text("Angle")
                        .font(.caption)
                        .foregroundStyle(.barLabel)
                        .fixedSize()
                    ExpressionValueField(
                        placeholder: L("Angle"),
                        value: Binding(
                            get: { viewModel.patternState?.totalAngle ?? 360 },
                            set: { viewModel.patternState?.totalAngle = $0 }
                        ),
                        kind: .plain,
                        clamp: nil,
                        width: 80,
                        identifier: "PatternAngle"
                    )
                }
            }

            Spacer()
        } actions: {
            Button("Cancel") {
                viewModel.cancelPattern()
            }
            Button("Apply") {
                viewModel.commitPattern()
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("PatternApply")
        } footer: {
            patternPickers(axisChoices)
        }
    }

    /// Linear/Circular and the axis choice — one row at regular width, moved to
    /// the bar's own row at compact width.
    @ViewBuilder
    private func patternPickers(_ axisChoices: [EditorViewModel.PatternState.Axis]) -> some View {
        Picker("Type", selection: Binding(
            get: { viewModel.patternState?.kind ?? .linear },
            set: { viewModel.patternState?.kind = $0 }
        )) {
            ForEach(EditorViewModel.PatternState.Kind.allCases, id: \.self) { kind in
                Text(LKey(kind.rawValue)).tag(kind)
            }
        }
        .pickerStyle(.segmented)
        .fixedSize()

        let constructionAxes = viewModel.session.document.axes
        if !constructionAxes.isEmpty {
            // With construction axes in the document the choice is no longer
            // three-way, and a segmented control carrying named axes would blow
            // the row's width apart at compact size (gotcha 11). A menu stays
            // one control wide however many axes exist.
            Menu {
                Picker("Axis", selection: axisSelection) {
                    ForEach(axisChoices, id: \.self) { axis in
                        Text(axis.rawValue).tag(PatternAxisChoice.world(axis))
                    }
                    ForEach(constructionAxes) { axis in
                        Text(axis.name).tag(PatternAxisChoice.construction(axis.id))
                    }
                }
            } label: {
                Label(currentAxisLabel(), systemImage: "line.diagonal.arrow")
                    .font(.caption)
                    .fixedSize()
            }
            .accessibilityIdentifier("PatternAxisMenu")
        } else if !axisChoices.isEmpty {
            Picker("Axis", selection: Binding(
                get: { viewModel.patternState?.axis ?? .x },
                set: { viewModel.patternState?.axis = $0 }
            )) {
                ForEach(axisChoices, id: \.self) { axis in
                    Text(axis.rawValue).tag(axis)
                }
            }
            .pickerStyle(.segmented)
            .fixedSize()
        }
    }

    /// A world axis or a construction axis, as one selectable value.
    private enum PatternAxisChoice: Hashable {
        case world(EditorViewModel.PatternState.Axis)
        case construction(ConstructionAxisID)
    }

    private var axisSelection: Binding<PatternAxisChoice> {
        Binding(
            get: {
                if let id = viewModel.patternState?.constructionAxisID {
                    return .construction(id)
                }
                return .world(viewModel.patternState?.axis ?? .x)
            },
            set: { choice in
                switch choice {
                case .world(let axis):
                    viewModel.patternState?.axis = axis
                    viewModel.patternState?.constructionAxisID = nil
                case .construction(let id):
                    viewModel.patternState?.constructionAxisID = id
                }
            }
        )
    }

    private func currentAxisLabel() -> String {
        if let id = viewModel.patternState?.constructionAxisID,
           let axis = viewModel.session.document.axes.first(where: { $0.id == id }) {
            return axis.name
        }
        return (viewModel.patternState?.axis ?? .x).rawValue
    }

    /// Opacity label + slider, sized for whichever row it lands on.
    private func opacityControl(_ image: InsertedImage, width: CGFloat) -> some View {
        HStack(spacing: 6) {
            Text("Opacity")
                .font(.caption)
                .foregroundStyle(.barLabel)
                .fixedSize()
            Slider(
                value: Binding(
                    get: { viewModel.selectedImage?.opacity ?? image.opacity },
                    set: { viewModel.setImageOpacity($0) }
                ),
                in: 0...1,
                onEditingChanged: { editing in
                    if editing {
                        viewModel.beginImageInteraction()
                    } else {
                        viewModel.endImageInteraction()
                    }
                }
            )
            .frame(width: width)
            .accessibilityIdentifier("ImageOpacitySlider")
        }
    }

    /// Selected inserted image (plan §B10): size field (max dimension, aspect
    /// preserved), opacity slider, and delete — all through UpdateImageCommand.
    private func imageBar(_ image: InsertedImage) -> some View {
        // At iPhone width the opacity slider ran off the right edge, and a
        // slider sharing a row with a horizontal ScrollView competes with it
        // for the drag. Giving it the bar's own row solves both: alone it fits,
        // so the scroll view never engages and the slider owns the gesture.
        AdaptiveBar(showsFooter: isCompact) {
            Text(image.name)
                .font(.headline)
                .lineLimit(1)
                .fixedSize()

            HStack(spacing: 6) {
                Text("Size")
                    .font(.caption)
                    .foregroundStyle(.barLabel)
                    .fixedSize()
                ExpressionValueField(
                    placeholder: L("Size"),
                    value: Binding(
                        get: {
                            viewModel.selectedImage.map { max($0.width, $0.height) }
                                ?? max(image.width, image.height)
                        },
                        set: { viewModel.setImageMaxDimension($0) }
                    ),
                    kind: .length,
                    clamp: nil,
                    width: 80,
                    identifier: "ImageSizeField"
                )
            }

            if !isCompact { opacityControl(image, width: 140) }

            Spacer()
        } actions: {
            Button("Delete", role: .destructive) {
                viewModel.deleteImage(image.id)
            }
            .accessibilityIdentifier("ImageDelete")
            Button("Done") {
                viewModel.selectedImageID = nil
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("ImageDone")
        } footer: {
            opacityControl(image, width: 220)
        }
    }

    private var polygonBar: some View {
        AdaptiveBar {
            Text("Polygon")
                .font(.headline)
                .fixedSize()
            BarHint(L("Drag from center to a vertex"))

            HStack(spacing: 6) {
                Text("Sides")
                    .font(.caption)
                    .foregroundStyle(.barLabel)
                    .fixedSize()
                ExpressionValueField(
                    placeholder: L("Sides"),
                    value: Binding(
                        get: { Double(viewModel.polygonSides) },
                        set: { viewModel.polygonSides = Int($0.rounded()) }
                    ),
                    kind: .plain,
                    clamp: 3...64,
                    width: 60,
                    identifier: "PolygonSidesField"
                )
                Stepper(
                    "Sides",
                    value: Binding(
                        get: { viewModel.polygonSides },
                        set: { viewModel.polygonSides = min(max($0, 3), 64) }
                    ),
                    in: 3...64
                )
                .labelsHidden()
            }

            Spacer()
        }
    }

    /// Radial push/pull on a cylinder edits the diameter (Shapr3D Offset Face).
    private func diameterBar(radius: Double) -> some View {
        AdaptiveBar {
            Text("Diameter")
                .font(.headline)
                .fixedSize()
            HStack(spacing: 6) {
                Text("⌀")
                    .font(.caption)
                    .foregroundStyle(.barLabel)
                    .fixedSize()
                ToolNumberField(
                    placeholder: L("Diameter"), kind: .length, width: 100, identifier: "RadialDiameterField",
                    get: { 2 * (radius + (viewModel.toolContext?.distance ?? 0)) },
                    set: { viewModel.setExtrudeDistance($0 / 2 - radius) },
                    onSubmit: { viewModel.commitTool() }
                )
            }
            Spacer()
        } actions: {
            Button("Cancel") { viewModel.cancelTool() }
            Button("Apply") { viewModel.commitTool() }
                .buttonStyle(.borderedProminent)
        }
    }

    private func extrudeBar(_ outline: EditorViewModel.ToolOutline) -> some View {
        if let radius = outline.cylinderRadius {
            return AnyView(diameterBar(radius: radius))
        }
        return AnyView(extrudeBarBody(outline))
    }

    /// The tool's distance as it stands, for a button that has just been
    /// tapped (never read while building the bar).
    private var currentExtrudeDistance: Double? { viewModel.toolContext?.distance }

    private func extrudeBarBody(_ outline: EditorViewModel.ToolOutline) -> some View {
        AdaptiveBar {
            Text("Extrude")
                .font(.headline)
                .fixedSize()

            HStack(spacing: 6) {
                Text("Distance")
                    .font(.caption)
                    .foregroundStyle(.barLabel)
                    .fixedSize()
                ExtrudeDistanceField(viewModel: viewModel, entry: extrudeEntry) {
                    submitExtrudeDistance()
                }
            }

            // End condition: Through All / Up To Next resolve to a distance
            // from the bodies in the document and land in the field, where
            // the person can still change it (spec: SOLIDWORKS end conditions).
            Menu {
                ForEach(ExtrudeEnd.allCases, id: \.self) { end in
                    Button(end.title) {
                        if end == .blind { return }
                        extrudeEntry.settle(Self.extrudeDistanceDisplay(currentExtrudeDistance))
                        // Text typed but not yet submitted still decides the
                        // direction (its sign), so apply it first.
                        if extrudeEntry.text != Self.extrudeDistanceDisplay(currentExtrudeDistance) {
                            _ = applyExtrudeDistanceText()
                        }
                        if let mm = viewModel.resolveExtrudeEnd(end) {
                            extrudeEntry.text = Self.extrudeDistanceDisplay(mm)
                        }
                    }
                }
            } label: {
                Label("End", systemImage: "arrow.down.to.line")
                    .labelStyle(.titleOnly)
            }
            .accessibilityIdentifier("ExtrudeEndMenu")

            // Symmetric sides: distance is per-side, total depth 2×.
            Button("Symmetric") {
                viewModel.setExtrudeSymmetric(!outline.symmetric)
            }
            .buttonStyle(.bordered)
            // Concrete grey, not hierarchical `.secondary` — see `.barLabel`.
            .tint(outline.symmetric ? Color.accentColor : .barLabel)

            Spacer()
        } actions: {
            // Sketch profiles can revolve about one of their lines, sweep
            // along a path, loft to more profiles, or coil into a helix.
            if outline.hasSketch {
                Button("Revolve") {
                    viewModel.beginRevolveAxisPick()
                }
                Button("Sweep") {
                    viewModel.beginSweepPathPick()
                }
                Button("Loft") {
                    viewModel.beginLoftProfilePick()
                }
                Button("Helix") {
                    viewModel.showHelixOptions = true
                }
            }
            // Face pulls can become an offset construction plane instead.
            if outline.hasSourceBody {
                Button("Offset Plane") {
                    viewModel.beginOffsetPlane()
                }
            }
            Button("Cancel") {
                viewModel.cancelTool()
            }
            Button("Extrude") {
                // Whatever is in the field is what the person means, even
                // without a Return first.
                extrudeEntry.settle(Self.extrudeDistanceDisplay(currentExtrudeDistance))
                if extrudeEntry.isFocused
                    || extrudeEntry.text != Self.extrudeDistanceDisplay(currentExtrudeDistance) {
                    guard applyExtrudeDistanceText() else {
                        viewModel.errorMessage = L("Couldn't read \"\(extrudeEntry.text)\" as a distance.")
                        return
                    }
                }
                viewModel.commitTool()
            }
            .buttonStyle(.borderedProminent)
        } footer: {
            // Boolean badge: manual result override (spec §4.1).
            HStack(spacing: 8) {
                Text("Result")
                    .font(.caption)
                    .foregroundStyle(.barLabel)
                    .fixedSize()
                Picker("Result", selection: Binding(
                    // (Making a Binding reads its value there and then, so
                    // this must not be `toolContext` either.)
                    get: { viewModel.toolOutline?.booleanOverride ?? .auto },
                    set: { viewModel.setBooleanOverride($0) }
                )) {
                    ForEach(BooleanOverride.allCases, id: \.self) { kind in
                        Text(LKey(kind.rawValue)).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
        }
        .dismissibleSheet(isPresented: $viewModel.showHelixOptions) {
            HelixOptionsSheet(axes: viewModel.helixAxisOptions()) { axis, radius, pitch, turns, reversed, leftHanded in
                viewModel.commitHelixSweep(axis: axis, radius: radius, pitch: pitch,
                                           turns: turns, reversed: reversed,
                                           leftHanded: leftHanded)
            }
        }
    }

    /// Sweep path builder (plan §B1): taps chain sketch lines/arcs into the
    /// spine; commit sweeps the armed profile along it.
    private func sweepBar(_ outline: EditorViewModel.ToolOutline) -> some View {
        let count = outline.sweepPathCount
        return AdaptiveBar {
            Text("Sweep")
                .font(.headline)
                .fixedSize()
            Text(count == 0
                ? L("Tap sketch lines or arcs to build the path")
                : LCount(count, one: "\(count) path segment", other: "\(count) path segments"))
                .font(.caption)
                .foregroundStyle(.barLabel)
                .fixedSize()

            Spacer()
        } actions: {
            Button("Cancel") {
                viewModel.cancelSweepPathPick()
            }
            Button("Sweep") {
                viewModel.commitTool()
            }
            .buttonStyle(.borderedProminent)
            .disabled(count == 0)
            .accessibilityIdentifier("SweepCommit")
        }
    }

    /// Loft section collector (plan §B2): taps append profile fills in order;
    /// commit lofts through them.
    private func loftBar(_ outline: EditorViewModel.ToolOutline) -> some View {
        let count = outline.loftProfileCount
        return AdaptiveBar {
            Text("Loft")
                .font(.headline)
                .fixedSize()
            Text(LCount(count, one: "\(count) section — tap more profile fills", other: "\(count) sections — tap more profile fills"))
                .font(.caption)
                .foregroundStyle(.barLabel)
                .fixedSize()

            Spacer()
        } actions: {
            Button("Cancel") {
                viewModel.cancelLoftProfilePick()
            }
            Button("Loft") {
                viewModel.commitTool()
            }
            .buttonStyle(.borderedProminent)
            .disabled(count < 2)
            .accessibilityIdentifier("LoftCommit")
        }
    }

    private var offsetPlaneBar: some View {
        AdaptiveBar {
            Text("Offset Plane")
                .font(.headline)
                .fixedSize()
            BarHint(L("Drag the arrow, or type a distance"))

            HStack(spacing: 6) {
                Text("Distance")
                    .font(.caption)
                    .foregroundStyle(.barLabel)
                    .fixedSize()
                ToolNumberField(
                    placeholder: L("Distance"), kind: .length, width: 90, identifier: "OffsetPlaneDistanceField",
                    get: { viewModel.toolContext?.distance ?? 0 },
                    set: { viewModel.setOffsetPlaneDistance($0) },
                    onSubmit: { viewModel.commitTool() }
                )
            }

            Spacer()
        } actions: {
            Button("Cancel") {
                viewModel.cancelTool()
            }
            Button("Add Plane") {
                viewModel.commitTool()
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var revolveBar: some View {
        AdaptiveBar {
            Text("Revolve")
                .font(.headline)
                .fixedSize()
            BarHint(L("Drag to sweep, or type an angle"))

            HStack(spacing: 6) {
                Text("Angle")
                    .font(.caption)
                    .foregroundStyle(.barLabel)
                    .fixedSize()
                ToolNumberField(
                    placeholder: L("Angle"), kind: .plain, width: 90, identifier: "RevolveAngleField",
                    get: { viewModel.toolContext?.angle ?? 360 },
                    set: { viewModel.setRevolveAngle($0) },
                    onSubmit: { viewModel.commitTool() }
                )
            }

            Spacer()
        } actions: {
            Button("Cancel") {
                viewModel.cancelTool()
            }
            Button("Revolve") {
                viewModel.commitTool()
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private func binding(at index: Int) -> Binding<Double> {
        Binding(
            get: { index < values.count ? values[index] : 0 },
            set: { newValue in
                if index < values.count { values[index] = newValue }
            }
        )
    }

    private func commit() {
        guard let spec = viewModel.editingPrimitiveBody?.primitive,
              let newSpec = makeSpec(from: values, like: spec)
        else { return }
        viewModel.commitPrimitiveSpec(newSpec)
    }

    private func fieldLabels(for spec: PrimitiveSpec) -> [String] {
        switch spec {
        case .box: ["W", "D", "H"]
        case .cylinder: ["R", "H"]
        case .sphere: ["R"]
        }
    }

    private func fieldValues(for spec: PrimitiveSpec) -> [Double] {
        switch spec {
        case let .box(w, d, h): [w, d, h]
        case let .cylinder(r, h): [r, h]
        case let .sphere(r): [r]
        }
    }

    private func makeSpec(from values: [Double], like spec: PrimitiveSpec) -> PrimitiveSpec? {
        let sane = values.map { max($0, 0.01) }
        switch spec {
        case .box where sane.count >= 3:
            return .box(width: sane[0], depth: sane[1], height: sane[2])
        case .cylinder where sane.count >= 2:
            return .cylinder(radius: sane[0], height: sane[1])
        case .sphere where sane.count >= 1:
            return .sphere(radius: sane[0])
        default:
            return nil
        }
    }
}

/// A field for one of the armed tool's numbers (a diameter, a plane's
/// distance, an angle), which a drag changes on every step.
///
/// A view of its own because making a `Binding` from a getter reads the
/// value there and then: built in the bar's body, the binding made the whole
/// bar depend on `toolContext`, and the bar was rebuilt on every step of the
/// drag (#139). Built here, only this field is.
private struct ToolNumberField: View {
    let placeholder: String
    let kind: ExpressionValueField.Kind
    let width: CGFloat
    let identifier: String
    let get: () -> Double
    let set: (Double) -> Void
    let onSubmit: () -> Void

    var body: some View {
        ExpressionValueField(
            placeholder: placeholder,
            value: Binding(get: get, set: set),
            kind: kind,
            clamp: nil,
            width: width,
            identifier: identifier,
            onSubmit: onSubmit
        )
    }
}

/// What is typed in the extrude bar's Distance field, kept where both the
/// field and the bar's buttons reach it (see `NumericInputBar.extrudeEntry`).
@MainActor
@Observable
final class ExtrudeDistanceEntry {
    var text = ""
    var padOpen = false
    var usesKeyboard = AppSettings.prefersSystemKeyboard
    /// The field's focus, mirrored for the Extrude button.
    var isFocused = false

    /// How often the field follows a distance that is changing under it.
    static let mirrorInterval: TimeInterval = 0.1
    @ObservationIgnored private var lastMirror: TimeInterval = 0
    @ObservationIgnored private var pendingMirror: Task<Void, Never>?

    /// The distance changed under the field (a drag on the arrow): show it,
    /// at once if the field has been still for a moment and otherwise a
    /// tenth of a second later with whatever the distance is by then.
    ///
    /// Setting a text field's text is not cheap, and a drag changes the
    /// distance on every step; the pill on the arrow is what shows the value
    /// under the finger (#139). Nothing is shown while the person is typing.
    func mirror(_ current: @escaping @MainActor () -> String) {
        guard !isFocused, !padOpen else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastMirror >= Self.mirrorInterval {
            pendingMirror?.cancel()
            pendingMirror = nil
            lastMirror = now
            text = current()
            return
        }
        guard pendingMirror == nil else { return }
        pendingMirror = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Self.mirrorInterval))
            guard let self, !Task.isCancelled else { return }
            self.pendingMirror = nil
            guard !self.isFocused, !self.padOpen else { return }
            self.lastMirror = ProcessInfo.processInfo.systemUptime
            self.text = current()
        }
    }

    /// Before a button reads the field: if the last change is still on its
    /// way, the text is an older distance and not something typed, so bring
    /// it up to date first.
    func settle(_ current: String) {
        guard pendingMirror != nil else { return }
        pendingMirror?.cancel()
        pendingMirror = nil
        text = current
    }
}

/// The extrude bar's Distance field.
///
/// A view of its own so that an arrow drag, which changes the distance on
/// every step, evaluates this one field again and nothing around it (#139).
private struct ExtrudeDistanceField: View {
    let viewModel: EditorViewModel
    @Bindable var entry: ExtrudeDistanceEntry
    /// Return in the field, or Done on the keypad.
    let onSubmit: () -> Void

    @FocusState private var focused: Bool

    var body: some View {
        TextField("Distance", text: $entry.text)
            .keyboardType(.numbersAndPunctuation)
            .autocorrectionDisabled()
            .textFieldStyle(.roundedBorder)
            .frame(width: 90)
            .focused($focused)
            .onAppear { entry.text = NumericInputBar.extrudeDistanceDisplay(viewModel.toolContext?.distance) }
            .onChange(of: focused) { _, now in entry.isFocused = now }
            // The distance is watched from behind the field, not from this
            // body: reading it here would rebuild the text field on every
            // step of a drag, whether or not its text is about to change.
            .background(ExtrudeDistanceWatcher(viewModel: viewModel, entry: entry))
            .onSubmit { onSubmit() }
            .allowsHitTesting(entry.usesKeyboard)
            .contentShape(Rectangle())
            .onTapGesture {
                if !entry.usesKeyboard { entry.padOpen = true }
            }
            .numericKeypad(
                isPresented: $entry.padOpen,
                text: $entry.text,
                onCommit: {
                    entry.padOpen = false
                    onSubmit()
                },
                onSwitchToSystemKeyboard: {
                    entry.padOpen = false
                    entry.usesKeyboard = true
                    focused = true
                }
            )
    }
}

/// Watches the armed tool's distance for `ExtrudeDistanceField` and hands
/// each change to the entry, which decides when the field shows it. Draws
/// nothing; it is the one view evaluated on every step of an arrow drag.
private struct ExtrudeDistanceWatcher: View {
    let viewModel: EditorViewModel
    let entry: ExtrudeDistanceEntry

    var body: some View {
        Color.clear
            // A drag on the arrow moves the distance under the field;
            // mirror it unless the person is mid-edit (`mirror` checks).
            .onChange(of: viewModel.toolContext?.distance) { _, _ in
                entry.mirror { [viewModel] in
                    NumericInputBar.extrudeDistanceDisplay(viewModel.toolContext?.distance)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Helix sweep options (plan §B16, spec §1.17): the armed profile sweeps
/// along a helix about the chosen axis, starting where it was drawn.
struct HelixOptionsSheet: View {
    let axes: [EditorViewModel.HelixAxisOption]
    @State private var axisID: String
    @State private var radius: Double
    @State private var pitch = 2.0
    @State private var turns = 3.0
    @State private var reversed = false
    @State private var leftHanded = false

    @Environment(\.dismiss) private var dismiss
    let onCreate: (HelixKit.Axis, Double, Double, Double, Bool, Bool) -> Void

    init(axes: [EditorViewModel.HelixAxisOption],
         onCreate: @escaping (HelixKit.Axis, Double, Double, Double, Bool, Bool) -> Void) {
        self.axes = axes
        self.onCreate = onCreate
        // A shaft in the sketch plane is what the profile was drawn beside;
        // without one, the coil stands on the sketch as it always has.
        let first = axes.first { $0.fixedRadius != nil } ?? axes.last
        _axisID = State(initialValue: first?.id ?? "")
        _radius = State(initialValue: first?.suggestedRadius ?? 3.0)
    }

    private var axis: EditorViewModel.HelixAxisOption? { axes.first { $0.id == axisID } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Axis", selection: $axisID) {
                        ForEach(axes) { Text(verbatim: $0.title).tag($0.id) }
                    }
                    .accessibilityIdentifier("HelixAxis")
                    .onChange(of: axisID) {
                        if let suggested = axis?.suggestedRadius { radius = suggested }
                    }
                } footer: {
                    Text("The helix starts at the profile and turns about this axis. For a thread, draw the profile on a plane through the middle of the shaft.")
                }
                // Radius and pitch are lengths and now read in the document's
                // display unit like every other length in the app; they used to
                // be bare numbers that silently meant millimetres. Turns is a
                // count, so it stays `.plain`.
                LabeledContent("Radius") {
                    if let fixed = axis?.fixedRadius {
                        // A shaft's axis is where it is: the radius is the
                        // profile's distance from it.
                        Text(verbatim: AppSettings.shared.unit.lengthString(fromMM: fixed))
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("HelixRadiusFixed")
                    } else {
                        ExpressionValueField(
                            placeholder: L("Radius"), value: $radius, kind: .length,
                            clamp: 0.001...1e6, width: 90, identifier: "HelixRadius")
                            .id(axisID)
                    }
                }
                LabeledContent("Pitch") {
                    ExpressionValueField(
                        placeholder: L("Pitch"), value: $pitch, kind: .length,
                        clamp: 0.001...1e6, width: 90, identifier: "HelixPitch")
                }
                LabeledContent("Turns") {
                    ExpressionValueField(
                        placeholder: L("Turns"), value: $turns, kind: .plain,
                        clamp: 0.01...1000, width: 90, identifier: "HelixTurns")
                }
                Toggle("Reverse Direction", isOn: $reversed)
                    .accessibilityIdentifier("HelixReverse")
                Toggle("Left-Handed", isOn: $leftHanded)
                    .accessibilityIdentifier("HelixLeftHanded")
            }
            .navigationTitle("Helix")
            .onDisappear { MacWindowTitle.restore() }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("HelixCancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        onCreate(axis?.axis ?? .perpendicular, axis?.fixedRadius ?? radius, pitch, turns,
                                 reversed != (axis?.reversedByDefault ?? false), leftHanded)
                        dismiss()
                    }
                    .accessibilityIdentifier("HelixCreate")
                }
            }
        }
        // Full height: at half height the Axis row pushed Turns and Reverse
        // below the fold.
        .presentationDetents([.large])
    }
}
