import SwiftUI

/// Common sketch relationships stay visible independently of drawing tools.
/// Compact windows retain the same actions in a single reachable menu.
struct SketchConstraintRail: View {
    @Bindable var viewModel: EditorViewModel
    @Environment(\.horizontalSizeClass) private var sizeClass

    private struct Action: Identifiable {
        var title: String
        var kind: SketchConstraintKind
        var prerequisite: String
        var id: String { kind.rawValue }
    }
    private let common: [Action] = [
        .init(title: L("Coincident"), kind: .coincident, prerequisite: L("Select two points, a point and line, or meeting lines")),
        .init(title: L("Horizontal"), kind: .horizontal, prerequisite: L("Select lines or two points")),
        .init(title: L("Vertical"), kind: .vertical, prerequisite: L("Select lines or two points")),
        .init(title: L("Parallel"), kind: .parallel, prerequisite: L("Select two or more lines")),
        .init(title: L("Perpendicular"), kind: .perpendicular, prerequisite: L("Select two lines")),
        .init(title: L("Tangent"), kind: .tangent, prerequisite: L("Select a line and circle/arc, or two circles")),
        .init(title: L("Lock"), kind: .fixed, prerequisite: L("Select geometry or a point"))
    ]
    private let more: [Action] = [
        .init(title: L("Equal Length"), kind: .equalLength, prerequisite: L("Select two lines")),
        .init(title: L("Equal Radius"), kind: .equalRadius, prerequisite: L("Select two circular entities")),
        .init(title: L("Concentric"), kind: .concentric, prerequisite: L("Select two circular entities")),
        .init(title: L("Midpoint"), kind: .midpoint, prerequisite: L("Select one point and one line")),
        .init(title: L("Symmetric"), kind: .symmetric, prerequisite: L("Select two lines or circles, or two points and an axis line")),
        .init(title: L("Collinear"), kind: .colinear, prerequisite: L("Select two lines"))
    ]

    var body: some View {
        if sizeClass == .compact {
            compactMenu
        } else {
            ViewThatFits(in: .vertical) {
                expandedRail
                compactMenu
            }
        }
    }

    private var expandedRail: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Constraints").font(.caption.weight(.semibold))
                Spacer()
                Button { viewModel.showConstraintSettings = true } label: {
                    Image(systemName: "gearshape").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Constraint Settings")
                .accessibilityIdentifier("ConstraintRailSettings")
            }
            ForEach(common) { action in
                Button { perform(action) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title(action)).font(.caption.weight(.semibold))
                        if !viewModel.canApplyConstraint(action.kind) {
                            Text(action.prerequisite).font(.caption2).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                    .padding(.vertical, 7)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!viewModel.canApplyConstraint(action.kind))
                .accessibilityIdentifier("ConstraintRail-" + action.id)
                .accessibilityHint(action.prerequisite)
                .help(action.prerequisite)
            }
            Button("Disconnect") { viewModel.disconnectSketchSelection() }
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .disabled(!viewModel.canDisconnectSketchSelection)
                .accessibilityIdentifier("ConstraintRailDisconnect")
            Divider()
            Menu {
                ForEach(more) { menuAction($0) }
            } label: {
                Label("More", systemImage: "ellipsis").frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            }
            .accessibilityIdentifier("ConstraintRailMore")
        }
        .padding(10)
        .frame(width: 156)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private var compactMenu: some View {
        Menu {
            ForEach(common + more) { menuAction($0) }
            Button("Disconnect") { viewModel.disconnectSketchSelection() }
                .disabled(!viewModel.canDisconnectSketchSelection)
                .accessibilityIdentifier("ConstraintRailDisconnect")
            Divider()
            Button("Constraint Settings") { viewModel.showConstraintSettings = true }
        } label: {
            Label("Constraints", systemImage: "link")
                .labelStyle(.iconOnly).frame(width: 44, height: 44)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        }
        .accessibilityIdentifier("ConstraintRailMenu")
    }

    private func title(_ action: Action) -> String {
        action.kind == .fixed && viewModel.canUnlockSketchSelection ? L("Unlock") : action.title
    }

    private func perform(_ action: Action) {
        if action.kind == .fixed { viewModel.toggleSketchSelectionLock() }
        else { viewModel.applyConstraint(action.kind) }
    }

    private func menuAction(_ action: Action) -> some View {
        Button(title(action)) { perform(action) }
            .disabled(!viewModel.canApplyConstraint(action.kind))
            .accessibilityHint(action.prerequisite)
    }
}
