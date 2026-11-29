//
//  DrawingSheet.swift
//  openshape3d
//
//  Drawings (spec §15): a sheet laid out from projected views — Front as
//  the base view with Top and the side view placed by the projection
//  standard (ANSI third angle: Top above, Right to the right; ISO first
//  angle: Top below, Right to the left), an optional isometric in the
//  free corner, overall dimensions, a border and a title block. Everything
//  is in sheet millimetres with the origin at the bottom-left corner, ready
//  for the PDF / SVG / DXF writers in `DrawingExport`.
//

import Foundation
import simd

nonisolated enum DrawingSheetSize: String, CaseIterable, Codable, Sendable {
    case a4, a3, letter, tabloid

    var title: String {
        switch self {
        case .a4: "A4"
        case .a3: "A3"
        case .letter: L("Letter")
        case .tabloid: L("Tabloid")
        }
    }

    /// Landscape width × height, mm.
    var size: SIMD2<Double> {
        switch self {
        case .a4: SIMD2(297, 210)
        case .a3: SIMD2(420, 297)
        case .letter: SIMD2(279.4, 215.9)
        case .tabloid: SIMD2(431.8, 279.4)
        }
    }
}

nonisolated enum DrawingStandard: String, CaseIterable, Codable, Sendable {
    /// Third-angle projection (US).
    case ansi
    /// First-angle projection (Europe and most of the world).
    case iso

    var title: String { self == .ansi ? L("ANSI (third angle)") : L("ISO (first angle)") }
}

/// The title block in the sheet's bottom-right corner.
nonisolated enum DrawingTitleBlock: String, CaseIterable, Codable, Sendable {
    /// The title over scale, sheet, projection and date.
    case simple
    /// Adds company, part number, revision, material, drawn and checked by.
    case detailed
    /// The border alone.
    case none

    var title: String {
        switch self {
        case .simple: L("Simple")
        case .detailed: L("Detailed")
        case .none: L("None")
        }
    }

    /// Width × height of the layout itself, mm (custom fields add rows:
    /// `DrawingOptions.titleBlockSize`).
    var size: SIMD2<Double> {
        switch self {
        case .simple: SIMD2(120, 28)
        case .detailed: SIMD2(180, 36)
        case .none: .zero
        }
    }

    /// The text fields a detailed block carries, typed in by hand.
    enum Field: String, CaseIterable, Codable, Sendable {
        case company, partNumber, revision, material, drawnBy, checkedBy

        var title: String {
            switch self {
            case .company: L("Company")
            case .partNumber: L("Part Number")
            case .revision: L("Revision")
            case .material: L("Material", context: "title block field")
            case .drawnBy: L("Drawn By")
            case .checkedBy: L("Checked By")
            }
        }

        /// As the block heads its cell.
        var label: String {
            switch self {
            case .company: L("COMPANY")
            case .partNumber: L("PART NO.")
            case .revision: L("REV")
            case .material: L("MATERIAL")
            case .drawnBy: L("DRAWN BY")
            case .checkedBy: L("CHECKED BY")
            }
        }
    }
}

/// A field of the user's own in the title block — "Project", "Customer",
/// "Tolerance" — as a label over its value, in rows above the layout's.
nonisolated struct DrawingTitleCustomField: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var label: String
    var value: String

    init(label: String, value: String = "") {
        self.label = label
        self.value = value
    }
}

/// A company logo for the title block: a JPEG laid on white (a sheet is
/// white paper, so transparency has nothing to show through), which PDF
/// takes as it is.
nonisolated struct DrawingTitleLogo: Codable, Equatable, Sendable {
    var jpeg: Data
    var pixelWidth: Int
    var pixelHeight: Int

    /// Images are kept at most this many pixels on a side.
    static let maxPixels = 800

    /// A logo from JPEG data, or nil when it is not a JPEG this can read.
    init?(jpeg: Data) {
        guard let size = JPEGInfo.size(of: jpeg) else { return nil }
        self.jpeg = jpeg
        pixelWidth = size.width
        pixelHeight = size.height
    }

    /// Height ÷ width.
    var aspect: Double { Double(pixelHeight) / Double(max(pixelWidth, 1)) }

    /// The largest box of the logo's shape inside `width` × `height`, mm.
    func fitted(width: Double, height: Double) -> SIMD2<Double> {
        guard aspect > 0 else { return SIMD2(width, height) }
        return width * aspect > height ? SIMD2(height / aspect, height) : SIMD2(width, width * aspect)
    }
}

/// A JPEG's pixel size and colour components, read from its frame header.
nonisolated enum JPEGInfo {
    static func size(of data: Data) -> (width: Int, height: Int, components: Int)? {
        let b = [UInt8](data)
        guard b.count > 4, b[0] == 0xFF, b[1] == 0xD8 else { return nil }
        var i = 2
        while i + 9 < b.count {
            guard b[i] == 0xFF else { return nil }
            let marker = b[i + 1]
            if marker == 0xFF { i += 1; continue }
            if marker == 0xD8 || marker == 0x01 || (0xD0...0xD7).contains(marker) { i += 2; continue }
            let length = Int(b[i + 2]) << 8 | Int(b[i + 3])
            // Start of frame: baseline, extended, progressive, lossless (not
            // DHT C4, JPG C8 or DAC CC).
            if (0xC0...0xCF).contains(marker), ![0xC4, 0xC8, 0xCC].contains(marker) {
                let height = Int(b[i + 5]) << 8 | Int(b[i + 6])
                let width = Int(b[i + 7]) << 8 | Int(b[i + 8])
                let components = Int(b[i + 9])
                guard width > 0, height > 0, [1, 3, 4].contains(components) else { return nil }
                return (width, height, components)
            }
            guard length >= 2 else { return nil }
            i += 2 + length
        }
        return nil
    }
}

/// What a title block carries from drawing to drawing: Settings ▸ Save as
/// Default Title Block keeps one, and every new drawing starts with it.
nonisolated struct DrawingTitleTemplate: Codable, Equatable, Sendable {
    var titleBlock: DrawingTitleBlock = .simple
    /// The detailed fields that stay the same (company, drawn by, …):
    /// part number and revision belong to the part, so they are left out.
    var titleFields: [String: String] = [:]
    var customFields: [DrawingTitleCustomField] = []
    var logo: DrawingTitleLogo?

    init(titleBlock: DrawingTitleBlock = .simple) { self.titleBlock = titleBlock }

    init(from options: DrawingOptions) {
        titleBlock = options.titleBlock
        titleFields = options.titleFields.filter {
            ![DrawingTitleBlock.Field.partNumber.rawValue, DrawingTitleBlock.Field.revision.rawValue].contains($0.key)
        }
        customFields = options.titleCustomFields
        logo = options.titleLogo
    }

    /// `options` wearing this title block (its title, sheet and views kept).
    func applied(to options: DrawingOptions) -> DrawingOptions {
        var out = options
        out.titleBlock = titleBlock
        for (key, value) in titleFields { out.titleFields[key] = value }
        out.titleCustomFields = customFields.map { DrawingTitleCustomField(label: $0.label, value: $0.value) }
        out.titleLogo = logo
        return out
    }

    private enum CodingKeys: String, CodingKey { case titleBlock, titleFields, customFields, logo }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        titleBlock = (try? c.decodeIfPresent(DrawingTitleBlock.self, forKey: .titleBlock)) ?? .simple
        titleFields = (try? c.decodeIfPresent([String: String].self, forKey: .titleFields)) ?? [:]
        customFields = (try? c.decodeIfPresent([DrawingTitleCustomField].self, forKey: .customFields)) ?? []
        logo = try? c.decodeIfPresent(DrawingTitleLogo.self, forKey: .logo)
    }
}

nonisolated struct DrawingOptions: Equatable, Codable, Sendable {
    var title = L("Drawing")
    var sheet: DrawingSheetSize = .a4
    var standard: DrawingStandard = .iso
    var includeIsometric = true
    var showHiddenLines = true
    var showDimensions = true
    /// Sheet scale as drawn ÷ real (0.5 = 1:2); nil picks the largest
    /// standard scale that fits.
    var scale: Double?
    /// A cross of chain lines through the centre of every circle seen end on.
    var showCenterMarks = true
    var titleBlock: DrawingTitleBlock = .simple
    /// The detailed title block's fields, by `DrawingTitleBlock.Field` raw
    /// value (a field this build lacks is kept, not dropped).
    var titleFields: [String: String] = [:]
    /// Fields of the user's own, in rows of up to four above the layout.
    var titleCustomFields: [DrawingTitleCustomField] = []
    /// A logo by the title (Simple) or the company name (Detailed).
    var titleLogo: DrawingTitleLogo?

    init(title: String = L("Drawing")) { self.title = title }

    /// Custom fields per row, and the 11 mm rows they take.
    static let customFieldsPerRow = 4
    var titleCustomRows: Int {
        titleBlock == .none ? 0
            : (titleCustomFields.count + Self.customFieldsPerRow - 1) / Self.customFieldsPerRow
    }

    /// The title block's width × height with its custom rows, mm.
    var titleBlockSize: SIMD2<Double> {
        let base = titleBlock.size
        return titleBlock == .none ? base : SIMD2(base.x, base.y + Double(titleCustomRows) * 11)
    }

    subscript(field: DrawingTitleBlock.Field) -> String {
        get { titleFields[field.rawValue] ?? "" }
        set { titleFields[field.rawValue] = newValue.isEmpty ? nil : newValue }
    }

    private enum CodingKeys: String, CodingKey {
        case title, sheet, standard, includeIsometric, showHiddenLines, showDimensions, scale, showCenterMarks,
             titleBlock, titleFields, titleCustomFields, titleLogo
    }

    // Every field optional on the way in: drawings saved before a setting
    // existed still open.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DrawingOptions()
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? d.title
        sheet = (try? c.decodeIfPresent(DrawingSheetSize.self, forKey: .sheet)) ?? d.sheet
        standard = (try? c.decodeIfPresent(DrawingStandard.self, forKey: .standard)) ?? d.standard
        includeIsometric = try c.decodeIfPresent(Bool.self, forKey: .includeIsometric) ?? d.includeIsometric
        showHiddenLines = try c.decodeIfPresent(Bool.self, forKey: .showHiddenLines) ?? d.showHiddenLines
        showDimensions = try c.decodeIfPresent(Bool.self, forKey: .showDimensions) ?? d.showDimensions
        scale = try c.decodeIfPresent(Double.self, forKey: .scale)
        showCenterMarks = try c.decodeIfPresent(Bool.self, forKey: .showCenterMarks) ?? d.showCenterMarks
        titleBlock = (try? c.decodeIfPresent(DrawingTitleBlock.self, forKey: .titleBlock)) ?? d.titleBlock
        titleFields = (try? c.decodeIfPresent([String: String].self, forKey: .titleFields)) ?? [:]
        titleCustomFields = (try? c.decodeIfPresent([DrawingTitleCustomField].self, forKey: .titleCustomFields)) ?? []
        titleLogo = try? c.decodeIfPresent(DrawingTitleLogo.self, forKey: .titleLogo)
    }
}

nonisolated enum DrawingLineStyle: String, Sendable {
    case visible, hidden, thin, border
    /// Thin chain line: cutting planes.
    case chain
    /// Thin hatching across cut faces.
    case hatch

    /// Back to front: what is drawn last sits on top.
    static let drawOrder: [DrawingLineStyle] = [.border, .thin, .hatch, .chain, .hidden, .visible]
}

nonisolated struct DrawingLine: Equatable, Sendable {
    var a: SIMD2<Double>
    var b: SIMD2<Double>
    var style: DrawingLineStyle
}

nonisolated struct DrawingText: Equatable, Sendable {
    enum Anchor: String, Sendable { case start, middle, end }
    var position: SIMD2<Double>
    var height: Double
    var string: String
    var anchor: Anchor = .start
    /// Counter-clockwise, radians (vertical dimension values read upward).
    var rotation: Double = 0
}

/// A picture on the sheet (the title block's logo): `origin` is its
/// lower-left corner, sheet mm.
nonisolated struct DrawingImage: Equatable, Sendable {
    var origin: SIMD2<Double>
    var size: SIMD2<Double>
    var logo: DrawingTitleLogo
}

nonisolated struct DrawingLayout: Sendable {
    var size: SIMD2<Double>
    var lines: [DrawingLine] = []
    var texts: [DrawingText] = []
    var images: [DrawingImage] = []
    /// Drawn ÷ real.
    var scale: Double = 1
    /// Where each standard view landed (sheet mm), for tests and labels.
    var viewFrames: [DrawingViewDirection: (min: SIMD2<Double>, max: SIMD2<Double>)] = [:]
    /// Every placed view — standard, section and detail — by
    /// `DrawingSheet.viewKey`, for dragging views on the sheet.
    var placedViews: [String: (min: SIMD2<Double>, max: SIMD2<Double>)] = [:]
    /// How each placed view maps onto the sheet, and the corners and line
    /// ends a dimension snaps to (view coordinates) — for placing
    /// annotations on the preview.
    var viewTransforms: [String: DrawingViewTransform] = [:]
    var snapPoints: [String: [SIMD2<Double>]] = [:]
    /// The ends of a view's long lines — true corners and where a straight
    /// edge meets a curve — which win over the points a curve is sampled at.
    var strongSnapPoints: [String: [SIMD2<Double>]] = [:]
    /// The circles and arcs each view shows (view coordinates).
    var circles: [String: [DrawingCircle]] = [:]
    /// Each view's straight edges — its long visible lines (view
    /// coordinates) — for angle and edge-to-edge dimensions.
    var edges: [String: [DrawingSegment]] = [:]
    /// Each view's long hidden lines, where it shows them — for centrelines.
    var hiddenEdges: [String: [DrawingSegment]] = [:]
    /// The centrelines that line up with another view (Through Aligned
    /// Views can carry them on).
    var spannableCenterlines: Set<UUID> = []
    /// Each annotation's handle (its text), sheet mm — to select or drag it.
    var annotationHandles: [UUID: SIMD2<Double>] = [:]

    var isEmpty: Bool { viewFrames.isEmpty }
}

/// Projected views kept between layouts of the same model, so changing a
/// sheet option or dragging a view does not project the bodies again. The
/// owner empties it whenever the bodies change.
nonisolated final class DrawingViewCache {
    private var views: [String: ProjectedView] = [:]

    init() {}

    func view(_ key: String, _ make: () -> ProjectedView) -> ProjectedView {
        if let hit = views[key] { return hit }
        let view = make()
        views[key] = view
        return view
    }

    func removeAll() { views.removeAll() }
}

nonisolated enum DrawingSheet {

    /// Standard scales, largest first.
    static let standardScales: [Double] = [10, 5, 2, 1, 0.5, 0.2, 0.1, 0.05, 0.02, 0.01, 0.005, 0.002, 0.001]

    /// "1:2", "2:1", "1:1".
    static func scaleLabel(_ scale: Double) -> String {
        if scale >= 1 { return "\(Int(scale.rounded())):1" }
        return "1:\(Int((1 / scale).rounded()))"
    }

    /// "2026-10-12" in the given offset from UTC (seconds) — plain
    /// arithmetic, so it needs no locale data.
    static func isoDate(_ date: Date, utcOffset: Int = TimeZone.current.secondsFromGMT()) -> String {
        let days = Int(((date.timeIntervalSince1970 + Double(utcOffset)) / 86_400).rounded(.down))
        // Days since 1970-01-01 to a civil date (Howard Hinnant's algorithm).
        let z = days + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        let y = yoe + era * 400 + (m <= 2 ? 1 : 0)
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    static let margin = 10.0
    static let viewGap = 18.0

    /// Lay out a sheet for `bodies`. `formatLength` writes a dimension value
    /// (mm in, display text out); `date` fills the title block.
    static func layout(
        bodies: [DrawingBodyInput], options: DrawingOptions,
        formatLength: (Double) -> String = { String(format: "%.2f", $0) },
        date: String = ""
    ) -> DrawingLayout {
        layout(bodies: bodies, drawing: SavedDrawing(options: options), formatLength: formatLength, date: date)
    }

    /// The key a view's frame and drag offset are stored under.
    static func viewKey(_ direction: DrawingViewDirection) -> String { direction.rawValue }
    static func viewKey(section id: UUID) -> String { "section:\(id.uuidString)" }
    static func viewKey(detail id: UUID) -> String { "detail:\(id.uuidString)" }

    /// The view under `point` (sheet mm) for dragging: the smallest frame
    /// within `slop` mm of it, so a detail inside a big view's box wins.
    static func view(at point: SIMD2<Double>, in layout: DrawingLayout, slop: Double = 3) -> String? {
        layout.placedViews
            .filter { point.x >= $0.value.min.x - slop && point.x <= $0.value.max.x + slop
                && point.y >= $0.value.min.y - slop && point.y <= $0.value.max.y + slop }
            .min { a, b in
                let areaA = (a.value.max.x - a.value.min.x) * (a.value.max.y - a.value.min.y)
                let areaB = (b.value.max.x - b.value.min.x) * (b.value.max.y - b.value.min.y)
                return areaA != areaB ? areaA < areaB : a.key < b.key
            }?
            .key
    }

    /// A section or detail view, stacked in a column beside the main views.
    private struct ExtraView {
        var key: String
        var label: String
        var view: ProjectedView
        /// Times the sheet scale (detail views).
        var magnification: Double
        var isSection: Bool
        var showHidden: Bool
        var detailMagnification: Double?
    }

    /// Lay out sheet `sheet` of `drawing` for `bodies` (that sheet's
    /// bodies): the standard views, then its section and detail views in a
    /// column to the right, each moved by the sheet's view offsets.
    /// `formatFixed` writes a dimension set to a precision (mm and decimal
    /// places in).
    static func layout(
        bodies: [DrawingBodyInput], drawing whole: SavedDrawing, sheet sheetIndex: Int = 0,
        formatLength: (Double) -> String = { String(format: "%.2f", $0) },
        formatFixed: (Double, Int) -> String = DrawingAnnotationKit.fixedNumber,
        date: String = "", cache: DrawingViewCache = DrawingViewCache()
    ) -> DrawingLayout {
        // What is drawn on the sheet is written in English: the PDF's font is
        // Latin only, so a translated caption would come out as "?".
        Localization.inEnglish {
            layoutSheet(bodies: bodies, drawing: whole, sheet: sheetIndex, formatLength: formatLength,
                        formatFixed: formatFixed, date: date, cache: cache)
        }
    }

    private static func layoutSheet(
        bodies: [DrawingBodyInput], drawing whole: SavedDrawing, sheet sheetIndex: Int,
        formatLength: (Double) -> String, formatFixed: (Double, Int) -> String,
        date: String, cache: DrawingViewCache
    ) -> DrawingLayout {
        let drawing = whole.onSheet(sheetIndex)
        let options = drawing.options
        let sheetLabel = whole.sheetCount > 1
            ? "\(options.sheet.title), \(min(max(sheetIndex, 0), whole.sheetCount - 1) + 1) of \(whole.sheetCount)"
            : options.sheet.title
        let paper = options.sheet.size
        var out = DrawingLayout(size: paper)
        guard !bodies.isEmpty else {
            appendFrame(into: &out, options: options, sheet: sheetLabel, scale: "", date: date)
            return out
        }

        func project(_ direction: DrawingViewDirection) -> ProjectedView {
            cache.view(direction.rawValue) { DrawingProjection.project(bodies, direction: direction) }
        }
        let front = project(.front)
        guard !front.isEmpty else {
            appendFrame(into: &out, options: options, sheet: sheetLabel, scale: "", date: date)
            return out
        }
        let top = project(.top)
        let side = project(.right)
        let iso = options.includeIsometric ? project(.isometric) : nil
        var baseViews: [DrawingViewDirection: ProjectedView] = [.front: front, .top: top, .right: side]
        if let iso { baseViews[.isometric] = iso }
        func baseView(_ direction: DrawingViewDirection) -> ProjectedView {
            if let view = baseViews[direction] { return view }
            let view = project(direction)
            baseViews[direction] = view
            return view
        }

        // Section and detail views.
        var extras: [ExtraView] = []
        var cuts: [(section: DrawingSectionView, cut: DrawingViewKit.SectionCut)] = []
        for section in drawing.sections where DrawingSectionView.bases.contains(section.base) {
            let base = baseView(section.base)
            guard !base.isEmpty else { continue }
            let cut = DrawingViewKit.cut(section, baseView: base)
            cuts.append((section, cut))
            let cutKey = "section:\(section.base.rawValue):\(section.cut.rawValue):\(section.position):\(section.flipped)"
            let view = cache.view(cutKey) { DrawingViewKit.section(bodies, cut: cut) }
            guard !view.isEmpty else { continue }
            extras.append(ExtraView(key: viewKey(section: section.id),
                                    label: L("SECTION \(section.label)-\(section.label)"), view: view,
                                    magnification: 1, isSection: true, showHidden: false))
        }
        var circles: [(detail: DrawingDetailView, center: SIMD2<Double>, radius: Double)] = []
        for detail in drawing.details where DrawingDetailView.bases.contains(detail.base) {
            let base = baseView(detail.base)
            guard !base.isEmpty else { continue }
            let circle = DrawingViewKit.detailCircle(detail, baseView: base)
            circles.append((detail, circle.center, circle.radius))
            let magnification = Swift.max(1, detail.magnification)
            extras.append(ExtraView(key: viewKey(detail: detail.id), label: L("DETAIL \(detail.label)"),
                                    view: DrawingViewKit.detail(detail, baseView: base),
                                    magnification: magnification, isSection: false,
                                    showHidden: options.showHiddenLines && detail.base != .isometric,
                                    detailMagnification: magnification))
        }

        // Drawing area: inside the border, above the title block's height.
        let areaMin = SIMD2(margin + 6, margin + options.titleBlockSize.y + 6)
        // A vertical cutting line lifts its view's name (see below): keep
        // room for it under the border.
        let liftRoom = cuts.contains { $0.section.cut == .vertical } ? 5.0 : 0
        // The top views' names sit 3 mm over their frames: room for them too.
        let areaMax = paper - SIMD2(margin + 6, margin + 6 + 3 + liftRoom)
        let area = areaMax - areaMin
        let dimRoom = options.showDimensions ? 14.0 : 0
        // A 2×2 grid: Front's column also holds Top, the side view's column
        // the isometric; each column / row is as big as its larger view.
        let isoReal = iso.map(\.size) ?? .zero
        let frontColumn = Swift.max(front.size.x, top.size.x)
        let sideColumn = Swift.max(side.size.x, isoReal.x)
        let frontRow = Swift.max(front.size.y, side.size.y)
        let topRow = Swift.max(top.size.y, isoReal.y)
        let gap = viewGap + dimRoom
        // The extra column: as wide as its widest view, as tall as its views
        // stacked with a label gap between them.
        let extraColumn = extras.map { $0.view.size.x * $0.magnification }.max() ?? 0
        let extraHeight = extras.reduce(0) { $0 + $1.view.size.y * $1.magnification }
        let extraGaps = Double(Swift.max(0, extras.count - 1)) * viewGap
        let extraRoom = extras.isEmpty ? 0 : viewGap
        let scale: Double
        if let fixed = options.scale, fixed > 0 {
            scale = fixed
        } else {
            var fit = Swift.min((area.x - gap - dimRoom - extraRoom) / Swift.max(frontColumn + sideColumn + extraColumn, 1e-6),
                                (area.y - gap - dimRoom) / Swift.max(frontRow + topRow, 1e-6))
            if !extras.isEmpty {
                fit = Swift.min(fit, (area.y - extraGaps) / Swift.max(extraHeight, 1e-6))
            }
            scale = standardScales.first { $0 <= fit } ?? standardScales.last!
        }
        out.scale = scale

        let mainBlock = SIMD2((frontColumn + sideColumn) * scale + gap + dimRoom,
                              (frontRow + topRow) * scale + gap + dimRoom)
        let extraBlock = SIMD2(extraColumn * scale, extraHeight * scale + extraGaps)
        let block = SIMD2(mainBlock.x + (extras.isEmpty ? 0 : extraRoom + extraBlock.x),
                          Swift.max(mainBlock.y, extraBlock.y))
        let origin = areaMin + simd_max((area - block) / 2, .zero)

        // Third angle: Front bottom-left, Top above it, Right to its right.
        // First angle: Front top-right, Top below it, Right to its left.
        let third = options.standard == .ansi
        let frontX = third ? origin.x + dimRoom : origin.x + dimRoom + sideColumn * scale + gap
        let sideX = third ? frontX + frontColumn * scale + gap : origin.x + dimRoom
        let frontY = third ? origin.y + dimRoom : origin.y + dimRoom + topRow * scale + gap
        let topY = third ? frontY + frontRow * scale + gap : origin.y + dimRoom

        // Dragged views. Top and the side view stay lined up with Front: they
        // move with it, and on their own only along their shared axis.
        func offset(_ key: String) -> SIMD2<Double> { drawing.viewOffsets[key] ?? .zero }
        let frontShift = offset(viewKey(.front))
        var origins: [DrawingViewDirection: SIMD2<Double>] = [:]
        func placeStandard(_ view: ProjectedView, at: SIMD2<Double>, direction: DrawingViewDirection) {
            place(view, at: at, scale: scale, key: viewKey(direction), label: direction.title.uppercased(),
                  hidden: options.showHiddenLines && direction != .isometric, into: &out)
            out.viewFrames[direction] = out.placedViews[viewKey(direction)]
            origins[direction] = at
        }
        placeStandard(front, at: SIMD2(frontX, frontY) + frontShift, direction: .front)
        // Projected views line up with the front: Top shares its x, the side
        // view its y.
        placeStandard(top, at: SIMD2(frontX, topY) + frontShift + SIMD2(0, offset(viewKey(.top)).y), direction: .top)
        placeStandard(side, at: SIMD2(sideX, frontY) + frontShift + SIMD2(offset(viewKey(.right)).x, 0),
                      direction: .right)
        if let iso, !iso.isEmpty {
            // Centred in the free cell.
            let isoPos = SIMD2(sideX + (sideColumn - iso.size.x) * scale / 2,
                               topY + (topRow - iso.size.y) * scale / 2)
            placeStandard(iso, at: isoPos + offset(viewKey(.isometric)), direction: .isometric)
        }
        /// A point of a placed standard view on the sheet.
        func sheet(_ direction: DrawingViewDirection, _ p: SIMD2<Double>) -> SIMD2<Double>? {
            guard let at = origins[direction], let view = baseViews[direction] else { return nil }
            return at + (p - view.min) * scale
        }

        // The extra column, top down.
        var y = origin.y + block.y
        let columnX = origin.x + mainBlock.x + extraRoom
        for extra in extras {
            let k = scale * extra.magnification
            let size = extra.view.size * k
            y -= size.y
            let at = SIMD2(columnX + (extraColumn * scale - size.x) / 2, y) + offset(extra.key)
            var label = extra.label
            if let m = extra.detailMagnification { label += " (\(scaleLabel(scale * m)))" }
            place(extra.view, at: at, scale: k, key: extra.key, label: label, hidden: extra.showHidden, into: &out)
            if extra.isSection {
                let loops = extra.view.sectionLoops.map { $0.map { at + ($0 - extra.view.min) * k } }
                for (a, b) in DrawingViewKit.hatch(loops, spacing: 2.5) {
                    out.lines.append(DrawingLine(a: a, b: b, style: .hatch))
                }
            }
            if extra.detailMagnification != nil, let frame = out.placedViews[extra.key] {
                // The detail's own boundary.
                circle(center: (frame.min + frame.max) / 2, radius: (frame.max.x - frame.min.x) / 2,
                       style: .thin, into: &out)
            }
            y -= viewGap
        }

        // Cutting lines and detail circles on their base views.
        for (section, cut) in cuts {
            guard let a = sheet(section.base, cut.line.a), let b = sheet(section.base, cut.line.b) else { continue }
            cuttingLine(from: a, to: b, sight: cut.sight, label: section.label, into: &out)
            if section.cut == .vertical, let frame = out.viewFrames[section.base] {
                // The line's top end and its arrow sit where the view's name
                // does: lift the name clear of them.
                let title = section.base.title.uppercased()
                for i in out.texts.indices where out.texts[i].string == title
                    && abs(out.texts[i].position.y - (frame.max.y + 3)) < 1e-9 {
                    out.texts[i].position.y = frame.max.y + 8
                }
            }
        }
        for (detail, center, radius) in circles {
            guard let c = sheet(detail.base, center), let frame = out.viewFrames[detail.base] else { continue }
            let r = radius * scale
            circle(center: c, radius: r, style: .thin, into: &out)
            // The letter sits outside the circle, on the side away from the
            // middle of the view (where there is room).
            var away = c - (frame.min + frame.max) / 2
            away = simd_length(away) > 1e-6 ? simd_normalize(away) : simd_normalize(SIMD2(1, 1))
            let at = c + away * (r + 2.5)
            out.texts.append(DrawingText(position: at - SIMD2(0, 1.75), height: 3.5, string: detail.label,
                                         anchor: away.x > 0.3 ? .start : away.x < -0.3 ? .end : .middle))
        }

        if options.showDimensions {
            let f = out.viewFrames[.front]!, s = out.viewFrames[.right]!
            // A cutting line ends where a dimension would sit: move the
            // dimension further out, past the line's arrow and letter.
            func offset(_ view: DrawingViewDirection, _ cut: DrawingSectionView.Cut) -> Double {
                cuts.contains { $0.section.base == view && $0.section.cut == cut } ? -12 : -8
            }
            // Width under the front view, height to its left, depth under the
            // side view.
            dimension(from: SIMD2(f.min.x, f.min.y), to: SIMD2(f.max.x, f.min.y), offset: offset(.front, .vertical),
                      value: formatLength(front.size.x), into: &out)
            dimension(from: SIMD2(f.min.x, f.min.y), to: SIMD2(f.min.x, f.max.y), offset: offset(.front, .horizontal),
                      value: formatLength(front.size.y), into: &out)
            dimension(from: SIMD2(s.min.x, s.min.y), to: SIMD2(s.max.x, s.min.y), offset: offset(.right, .vertical),
                      value: formatLength(side.size.x), into: &out)
        }
        if options.showCenterMarks {
            for (key, circles) in out.circles where key != viewKey(.isometric) {
                guard let t = out.viewTransforms[key] else { continue }
                for circle in circles where circle.full {
                    centerMark(at: t.sheet(circle.center), radius: circle.radius * t.k, into: &out)
                }
            }
        }
        // Notes on the bare sheet are kept in sheet mm.
        out.viewTransforms[""] = DrawingViewTransform(at: .zero, min: .zero, k: 1)
        for annotation in drawing.annotations {
            guard let transform = out.viewTransforms[annotation.view] else { continue }
            switch annotation.kind {
            case .linear:
                out.annotationHandles[annotation.id] = linear(
                    from: transform.sheet(annotation.a), to: transform.sheet(annotation.b),
                    orientation: annotation.orientation, offset: annotation.offset,
                    value: DrawingAnnotationKit.valuePieces(annotation, format: formatLength, fixed: formatFixed), into: &out)
            case .note:
                out.annotationHandles[annotation.id] = note(annotation, transform: transform, into: &out)
            case .diameter, .radius:
                out.annotationHandles[annotation.id] = circleDimension(
                    center: transform.sheet(annotation.a), rim: transform.sheet(annotation.b),
                    diameter: annotation.kind == .diameter, offset: annotation.offset,
                    value: DrawingAnnotationKit.valuePieces(annotation, format: formatLength, fixed: formatFixed), into: &out)
            case .centerline:
                var a = transform.sheet(annotation.a), b = transform.sheet(annotation.b)
                guard simd_distance(a, b) > 1e-9 else { continue }
                let handle = (a + b) / 2
                if let through = DrawingAnnotationKit.spanned(a, b, view: annotation.view, frames: out.placedViews) {
                    out.spannableCenterlines.insert(annotation.id)
                    if annotation.span { (a, b) = through }
                }
                let u = simd_normalize(b - a), over = DrawingAnnotationKit.centerlineOverrun
                out.lines.append(DrawingLine(a: a - u * over, b: b + u * over, style: .chain))
                out.annotationHandles[annotation.id] = handle
            case .boltCircle:
                let c = transform.sheet(annotation.a), r = simd_distance(transform.sheet(annotation.b), c)
                guard r > 1e-9 else { continue }
                circle(center: c, radius: r, style: .chain, into: &out)
                out.annotationHandles[annotation.id] = c + SIMD2(0, r)
            case .angle:
                out.annotationHandles[annotation.id] = angular(
                    annotation, transform: transform,
                    value: DrawingAnnotationKit.valuePieces(annotation, format: formatLength, fixed: formatFixed), into: &out)
            }
        }
        appendFrame(into: &out, options: options, sheet: sheetLabel, scale: scaleLabel(scale), date: date)
        return out
    }

    /// A placed dimension between two sheet points; returns where its value
    /// sits (the handle that drags it).
    private static func linear(from a: SIMD2<Double>, to b: SIMD2<Double>,
                               orientation: DrawingAnnotation.Orientation, offset: Double,
                               value: [DrawingAnnotationKit.ValuePiece], into out: inout DrawingLayout) -> SIMD2<Double> {
        let (l0, l1) = DrawingAnnotationKit.dimensionLine(a, b, orientation: orientation, offset: offset)
        let mid = (l0 + l1) / 2
        let length = simd_distance(l0, l1)
        guard length > 1e-6 else { return mid }
        // Extension lines: a small gap at the part, 2 mm past the line.
        for (p, q) in [(a, l0), (b, l1)] {
            let d = q - p, len = simd_length(d)
            guard len > 1e-6 else { continue }
            let u = d / len
            out.lines.append(DrawingLine(a: p + u * Swift.min(1.5, len), b: q + u * 2, style: .thin))
        }
        out.lines.append(DrawingLine(a: l0, b: l1, style: .thin))
        let dir = (l1 - l0) / length
        let arrow = Swift.min(2.5, length / 4), side = SIMD2(-dir.y, dir.x)
        for (tip, back) in [(l0, dir), (l1, -dir)] {
            out.lines.append(DrawingLine(a: tip, b: tip + back * arrow + side * arrow * 0.35, style: .thin))
            out.lines.append(DrawingLine(a: tip, b: tip + back * arrow - side * arrow * 0.35, style: .thin))
        }
        // The value reads along the line, never upside down, just off it.
        var angle = atan2(dir.y, dir.x)
        if angle > .pi / 2 + 1e-9 { angle -= .pi } else if angle <= -.pi / 2 + 1e-9 { angle += .pi }
        let up = SIMD2(-sin(angle), cos(angle))
        write(value, at: mid + up, anchor: .middle, rotation: angle, into: &out)
        return mid + up * 2
    }

    /// An angle: an arc of `offset` mm round where the edges meet, from one
    /// edge to the other with an arrowhead at each, extension lines carrying
    /// the edges out (or in) to it, and the value just outside its middle.
    /// A negative offset puts the arc across the corner, the edges carried
    /// on past it. Returns the value's position (its handle).
    private static func angular(_ angle: DrawingAnnotation, transform t: DrawingViewTransform,
                                value: [DrawingAnnotationKit.ValuePiece],
                                into out: inout DrawingLayout) -> SIMD2<Double> {
        let v = DrawingAnnotationKit.vertex(angle)
        let c = t.sheet(v)
        let across = angle.offset < 0
        let r = Swift.max(abs(angle.offset), 3)
        let e1 = angle.b - angle.a, e2 = angle.d - angle.c
        guard simd_length(e1) > 1e-12, simd_length(e2) > 1e-12 else { return c }
        let u1 = simd_normalize(across ? -e1 : e1), u2 = simd_normalize(across ? -e2 : e2)
        let theta1 = atan2(u1.y, u1.x)
        var sweep = atan2(u2.y, u2.x) - theta1
        if sweep > .pi { sweep -= 2 * .pi } else if sweep < -.pi { sweep += 2 * .pi }
        let n = Swift.max(8, Int((abs(sweep) * r).rounded(.up)))
        var previous = c + u1 * r
        for i in 1...n {
            let th = theta1 + sweep * Double(i) / Double(n)
            let p = c + SIMD2(cos(th), sin(th)) * r
            out.lines.append(DrawingLine(a: previous, b: p, style: .thin))
            previous = p
        }
        // Each edge carried to the arc where it falls short of it (or starts past it).
        for (u, near, far) in [(u1, angle.a, angle.b), (u2, angle.c, angle.d)] {
            let t0 = simd_distance(near, v) * t.k, t1 = simd_distance(far, v) * t.k
            if across {
                // From the edge's end nearest the corner, through it, out past the arc.
                let start = t0 >= 1.5 ? -(t0 - 1.5) : Swift.min(1.5 - t0, r / 2)
                out.lines.append(DrawingLine(a: c + u * start, b: c + u * (r + 2), style: .thin))
            } else if r > t1 + 0.5 {
                out.lines.append(DrawingLine(a: c + u * (t1 + 1.5), b: c + u * (r + 2), style: .thin))
            } else if r < t0 - 0.5 {
                out.lines.append(DrawingLine(a: c + u * Swift.max(r - 2, 0), b: c + u * (t0 - 1.5), style: .thin))
            }
        }
        // Arrowheads at both ends, pointing out along the arc.
        let arrow = Swift.min(2.5, abs(sweep) * r / 3)
        let s = sweep >= 0 ? 1.0 : -1.0
        for (u, into) in [(u1, s), (u2, -s)] {
            let tip = c + u * r
            let back = SIMD2(-u.y, u.x) * into
            out.lines.append(DrawingLine(a: tip, b: tip + back * arrow + u * arrow * 0.35, style: .thin))
            out.lines.append(DrawingLine(a: tip, b: tip + back * arrow - u * arrow * 0.35, style: .thin))
        }
        let mid = theta1 + sweep / 2
        let bisector = SIMD2(cos(mid), sin(mid))
        let edge = c + bisector * (r + 1.5)
        let anchor: DrawingText.Anchor = bisector.x > 0.3 ? .start : bisector.x < -0.3 ? .end : .middle
        let at = edge + SIMD2(0, bisector.y < -0.3 ? -2.5 : bisector.y > 0.3 ? 0 : -1.25)
        let width = write(value, at: at, anchor: anchor, into: &out)
        let x = anchor == .start ? at.x + width / 2 : anchor == .end ? at.x - width / 2 : at.x
        return SIMD2(x, at.y + 1.25)
    }

    /// Writes a dimension's value from `at`, reading along `rotation`, placed
    /// by `anchor` as one line of text would be: deviations and limits
    /// stacked smaller, a basic value boxed. Returns its width, sheet mm.
    @discardableResult
    private static func write(_ pieces: [DrawingAnnotationKit.ValuePiece], at: SIMD2<Double>,
                              anchor: DrawingText.Anchor, rotation: Double = 0, height: Double = 2.5,
                              into out: inout DrawingLayout) -> Double {
        let small = height * 0.7, pad = 0.7
        func width(_ piece: DrawingAnnotationKit.ValuePiece) -> Double {
            switch piece {
            case .text(let s): DrawingAnnotationKit.textWidth(s, height: height)
            case .stack(let u, let l): Swift.max(DrawingAnnotationKit.textWidth(u, height: small),
                                                 DrawingAnnotationKit.textWidth(l, height: small)) + 0.4
            case .boxed(let s): DrawingAnnotationKit.textWidth(s, height: height) + 2 * pad + 0.4
            }
        }
        let total = pieces.reduce(0) { $0 + width($1) }
        // One plain line is written as it always was, anchored as asked.
        if pieces.count == 1, case .text(let s) = pieces[0] {
            out.texts.append(DrawingText(position: at, height: height, string: s, anchor: anchor, rotation: rotation))
            return total
        }
        let dir = SIMD2(cos(rotation), sin(rotation)), up = SIMD2(-dir.y, dir.x)
        var x = anchor == .start ? 0 : anchor == .middle ? -total / 2 : -total
        for piece in pieces {
            let base = at + dir * x
            switch piece {
            case .text(let s):
                out.texts.append(DrawingText(position: base, height: height, string: s, rotation: rotation))
            case .stack(let u, let l):
                out.texts.append(DrawingText(position: base + dir * 0.2 + up * (height * 0.55), height: small,
                                             string: u, rotation: rotation))
                out.texts.append(DrawingText(position: base + dir * 0.2 - up * (height * 0.2), height: small,
                                             string: l, rotation: rotation))
            case .boxed(let s):
                out.texts.append(DrawingText(position: base + dir * (0.2 + pad), height: height, string: s,
                                             rotation: rotation))
                let w = width(piece) - 0.4
                let corners = [base + dir * 0.2 - up * pad, base + dir * (0.2 + w) - up * pad,
                               base + dir * (0.2 + w) + up * (height + pad),
                               base + dir * 0.2 + up * (height + pad)]
                for i in 0..<4 {
                    out.lines.append(DrawingLine(a: corners[i], b: corners[(i + 1) % 4], style: .thin))
                }
            }
            x += width(piece)
        }
        return total
    }

    /// A circle's centre mark: two chain lines crossing at the centre, 2 mm
    /// past the outline (a plain small cross on a circle too small for dashes).
    private static func centerMark(at c: SIMD2<Double>, radius r: Double, into out: inout DrawingLayout) {
        let reach = r + 2
        let style: DrawingLineStyle = r >= 4 ? .chain : .thin
        out.lines.append(DrawingLine(a: c - SIMD2(reach, 0), b: c + SIMD2(reach, 0), style: style))
        out.lines.append(DrawingLine(a: c - SIMD2(0, reach), b: c + SIMD2(0, reach), style: style))
    }

    /// A diameter (across the circle, through the centre) or radius (from the
    /// centre) dimension, its arrow touching the outline at `rim`, the line
    /// carried `offset` mm out to a short shoulder and the value. Returns the
    /// value's position (its handle).
    private static func circleDimension(center c: SIMD2<Double>, rim: SIMD2<Double>, diameter: Bool, offset: Double,
                                        value: [DrawingAnnotationKit.ValuePiece],
                                        into out: inout DrawingLayout) -> SIMD2<Double> {
        let r = simd_distance(c, rim)
        guard r > 1e-9 else { return c }
        let u = (rim - c) / r, side = SIMD2(-u.y, u.x)
        let outside = rim + u * Swift.max(offset, 3)
        out.lines.append(DrawingLine(a: diameter ? c - u * r : c, b: outside, style: .thin))
        let arrow = Swift.min(2.5, r)
        // Arrowheads point out at the outline: at `rim`, and across a diameter.
        var tips = [(rim, -u)]
        if diameter { tips.append((c - u * r, u)) }
        for (tip, back) in tips {
            out.lines.append(DrawingLine(a: tip, b: tip + back * arrow + side * arrow * 0.35, style: .thin))
            out.lines.append(DrawingLine(a: tip, b: tip + back * arrow - side * arrow * 0.35, style: .thin))
        }
        let right = u.x >= 0
        let shoulder = outside + SIMD2(right ? 4 : -4, 0)
        out.lines.append(DrawingLine(a: outside, b: shoulder, style: .thin))
        let at = shoulder + SIMD2(right ? 1 : -1, -0.9)
        write(value, at: at, anchor: right ? .start : .end, into: &out)
        return shoulder + SIMD2(right ? 5 : -5, 0)
    }

    /// A note: its lines of text at `a`, and a leader with an arrowhead to
    /// `b`. Returns the text's position (its handle).
    private static func note(_ note: DrawingAnnotation, transform: DrawingViewTransform,
                             into out: inout DrawingLayout) -> SIMD2<Double> {
        let at = transform.sheet(note.a)
        let height = 3.5
        let tip = transform.sheet(note.b)
        let pointsLeft = note.leader && tip.x < at.x
        let lines = note.text.isEmpty ? ["Note"] : note.text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        for (i, line) in lines.enumerated() {
            out.texts.append(DrawingText(position: at - SIMD2(0, Double(i) * height * 1.4), height: height,
                                         string: line, anchor: pointsLeft || !note.leader ? .start : .end))
        }
        if note.leader, simd_distance(at, tip) > 1 {
            let start = at + SIMD2(pointsLeft ? -1 : 1, height * 0.35)
            out.lines.append(DrawingLine(a: start, b: tip, style: .thin))
            let d = start - tip, u = d / simd_length(d), side = SIMD2(-u.y, u.x)
            out.lines.append(DrawingLine(a: tip, b: tip + u * 2.5 + side * 0.9, style: .thin))
            out.lines.append(DrawingLine(a: tip, b: tip + u * 2.5 - side * 0.9, style: .thin))
        }
        return at + SIMD2(0, height / 2)
    }

    /// Draw a projected view with its lower-left corner at `at`, `scale`
    /// sheet mm per model mm, labelled above.
    private static func place(_ view: ProjectedView, at: SIMD2<Double>, scale: Double, key: String,
                              label: String, hidden: Bool, into out: inout DrawingLayout) {
        func map(_ p: SIMD2<Double>) -> SIMD2<Double> { at + (p - view.min) * scale }
        for s in view.visible { out.lines.append(DrawingLine(a: map(s.a), b: map(s.b), style: .visible)) }
        // Pictorial views are drawn without hidden lines, as drafting does.
        if hidden {
            for s in view.hidden { out.lines.append(DrawingLine(a: map(s.a), b: map(s.b), style: .hidden)) }
        }
        let frame = (min: at, max: at + view.size * scale)
        out.placedViews[key] = frame
        out.viewTransforms[key] = DrawingViewTransform(at: at, min: view.min, k: scale)
        // Line ends (corners, and the vertices of curves), each once. A
        // straight line drawn in pieces (a circle seen edge-on) is one edge,
        // with no points along it.
        func cell(_ p: SIMD2<Double>) -> SIMD2<Int64> {
            SIMD2<Int64>(Int64((p.x * 1e4).rounded()), Int64((p.y * 1e4).rounded()))
        }
        var seen = Set<SIMD2<Int64>>(), seenStrong = Set<SIMD2<Int64>>()
        var snaps: [SIMD2<Double>] = [], strong: [SIMD2<Double>] = []
        var edges: [DrawingSegment] = []
        // A curve is sampled into lines well under 2 sheet mm long.
        let long = 2 / Swift.max(scale, 1e-9)
        var along = Set<SIMD2<Int64>>()
        for run in DrawingCircleKit.straightRuns(view.visible) {
            let isLong = simd_distance(run.line.a, run.line.b) >= long
            if isLong {
                edges.append(run.line)
                for p in run.joins { along.insert(cell(p)) }
            }
            for p in [run.line.a, run.line.b] {
                if isLong, seenStrong.insert(cell(p)).inserted { strong.append(p) }
            }
        }
        for s in view.visible {
            for p in [s.a, s.b] {
                let c = cell(p)
                if !along.contains(c) || seenStrong.contains(c), seen.insert(c).inserted { snaps.append(p) }
            }
        }
        out.snapPoints[key] = snaps
        out.strongSnapPoints[key] = strong
        out.edges[key] = edges
        if hidden {
            out.hiddenEdges[key] = DrawingCircleKit.straightRuns(view.hidden).map(\.line)
                .filter { simd_distance($0.a, $0.b) >= long }
        }
        out.circles[key] = DrawingCircleKit.circles(in: view.visible + (hidden ? view.hidden : []))
        out.texts.append(DrawingText(position: SIMD2((frame.min.x + frame.max.x) / 2, frame.max.y + 3),
                                     height: 2.5, string: label, anchor: .middle))
    }

    /// A circle as a 72-sided polygon.
    private static func circle(center: SIMD2<Double>, radius: Double, style: DrawingLineStyle,
                               into out: inout DrawingLayout) {
        let n = 72
        for i in 0..<n {
            let a0 = Double(i) / Double(n) * 2 * .pi, a1 = Double(i + 1) / Double(n) * 2 * .pi
            out.lines.append(DrawingLine(a: center + SIMD2(cos(a0), sin(a0)) * radius,
                                         b: center + SIMD2(cos(a1), sin(a1)) * radius, style: style))
        }
    }

    /// A cutting-plane line: chain line across the view, thick ends, arrows
    /// pointing the way the section looks, and the section letter just past
    /// each arrow's tip.
    private static func cuttingLine(from a: SIMD2<Double>, to b: SIMD2<Double>, sight: SIMD2<Double>,
                                    label: String, into out: inout DrawingLayout) {
        let length = simd_distance(a, b)
        guard length > 1e-9 else { return }
        let dir = (b - a) / length
        let overshoot = 3.0
        let ends = [a - dir * overshoot, b + dir * overshoot]
        out.lines.append(DrawingLine(a: ends[0], b: ends[1], style: .chain))
        for (end, inward) in [(ends[0], dir), (ends[1], -dir)] {
            out.lines.append(DrawingLine(a: end, b: end + inward * Swift.min(6, length / 3), style: .visible))
            let tip = end + sight * 6
            out.lines.append(DrawingLine(a: end, b: tip, style: .visible))
            let side = SIMD2(-sight.y, sight.x)
            out.lines.append(DrawingLine(a: tip, b: tip - sight * 2.5 + side * 0.9, style: .visible))
            out.lines.append(DrawingLine(a: tip, b: tip - sight * 2.5 - side * 0.9, style: .visible))
            // Beside a sideways arrow; under (or over) an up/down one.
            let height = 3.5
            let at: SIMD2<Double>
            let anchor: DrawingText.Anchor
            if abs(sight.x) > abs(sight.y) {
                at = tip + sight * 1.5 - SIMD2(0, height / 2)
                anchor = sight.x > 0 ? .start : .end
            } else {
                at = tip + SIMD2(0, sight.y > 0 ? 1.5 : -1.5 - height * 1.4)
                anchor = .middle
            }
            out.texts.append(DrawingText(position: at, height: height, string: label, anchor: anchor))
        }
    }

    /// A linear dimension between two points, its line `offset` mm off to the
    /// right of a→b (negative: below a horizontal span, left of a vertical).
    private static func dimension(from a: SIMD2<Double>, to b: SIMD2<Double>, offset: Double,
                                  value: String, into out: inout DrawingLayout) {
        let d = b - a
        let length = simd_length(d)
        guard length > 1e-6 else { return }
        let dir = d / length
        // Normal pointing to the side the dimension sits on.
        let normal = abs(dir.x) > abs(dir.y) ? SIMD2<Double>(0, offset < 0 ? -1 : 1)
                                              : SIMD2<Double>(offset < 0 ? -1 : 1, 0)
        let dist = abs(offset)
        let a1 = a + normal * dist, b1 = b + normal * dist
        // Extension lines (with a small gap at the part), the dimension line,
        // and two arrowheads.
        out.lines.append(DrawingLine(a: a + normal * 1.5, b: a1 + normal * 2, style: .thin))
        out.lines.append(DrawingLine(a: b + normal * 1.5, b: b1 + normal * 2, style: .thin))
        out.lines.append(DrawingLine(a: a1, b: b1, style: .thin))
        let arrow = Swift.min(2.5, length / 4)
        let side = SIMD2(-dir.y, dir.x)
        for (tip, back) in [(a1, dir), (b1, -dir)] {
            out.lines.append(DrawingLine(a: tip, b: tip + back * arrow + side * arrow * 0.35, style: .thin))
            out.lines.append(DrawingLine(a: tip, b: tip + back * arrow - side * arrow * 0.35, style: .thin))
        }
        let mid = (a1 + b1) / 2
        let vertical = abs(dir.y) > abs(dir.x)
        // The value sits just off the line: above a horizontal one, to the
        // left of a vertical one (rotated to read upward).
        out.texts.append(DrawingText(
            position: mid + (vertical ? SIMD2(-1, 0) : SIMD2(0, 1)),
            height: 2.5, string: value, anchor: .middle, rotation: vertical ? .pi / 2 : 0))
    }

    /// Border and title block.
    /// `string` at `position`, shrunk (to no less than 60 %) to fit `width`,
    /// then cut short with "..." if it still does not.
    static func fitted(_ string: String, at position: SIMD2<Double>, height: Double, width: Double) -> DrawingText {
        var h = height, s = string
        let natural = DrawingAnnotationKit.textWidth(s, height: h)
        if natural > width { h = Swift.max(height * 0.6, h * width / natural) }
        while s.count > 1, DrawingAnnotationKit.textWidth(s, height: h) > width {
            s = String(s.dropLast(s.hasSuffix("...") ? 4 : 1)).trimmingCharacters(in: .whitespaces) + "..."
        }
        return DrawingText(position: position, height: h, string: s)
    }

    private static func appendFrame(into out: inout DrawingLayout, options: DrawingOptions, sheet: String,
                                    scale: String, date: String) {
        let size = out.size
        let lo = SIMD2(margin, margin), hi = size - SIMD2(margin, margin)
        func rect(_ a: SIMD2<Double>, _ b: SIMD2<Double>, _ style: DrawingLineStyle) {
            out.lines.append(DrawingLine(a: a, b: SIMD2(b.x, a.y), style: style))
            out.lines.append(DrawingLine(a: SIMD2(b.x, a.y), b: b, style: style))
            out.lines.append(DrawingLine(a: b, b: SIMD2(a.x, b.y), style: style))
            out.lines.append(DrawingLine(a: SIMD2(a.x, b.y), b: a, style: style))
        }
        rect(lo, hi, .border)
        let block = options.titleBlock
        guard block != .none else { return }
        // The layout's own rows from tbLo to tbHi; custom rows above, to top.
        let tbLo = SIMD2(hi.x - block.size.x, lo.y), tbHi = SIMD2(hi.x, lo.y + block.size.y)
        let top = lo.y + options.titleBlockSize.y
        rect(tbLo, SIMD2(tbHi.x, top), .border)
        let projection = options.standard == .ansi ? "Third angle" : "First angle"
        func rule(_ a: SIMD2<Double>, _ b: SIMD2<Double>) { out.lines.append(DrawingLine(a: a, b: b, style: .thin)) }
        /// A row of cells from `y`, `height` tall: each a small label over its
        /// value (smaller in an 11 mm row, so the two keep apart).
        func row(_ y: Double, height: Double, _ cells: [(width: Double, label: String, value: String)]) {
            let roomy = height >= 14
            var x = tbLo.x
            for (i, cell) in cells.enumerated() {
                if i > 0 { rule(SIMD2(x, y), SIMD2(x, y + height)) }
                out.texts.append(fitted(cell.label, at: SIMD2(x + 2, y + height - (roomy ? 4.5 : 3)),
                                        height: roomy ? 1.8 : 1.6, width: cell.width - 4))
                if !cell.value.isEmpty {
                    out.texts.append(fitted(cell.value, at: SIMD2(x + 2, y + (roomy ? 3.5 : 1.8)),
                                            height: roomy ? 3 : 2.5, width: cell.width - 4))
                }
                x += cell.width
            }
        }
        /// The logo at the left of a 14 mm cell from `x`, `y`: at most
        /// `maxWidth` wide; how much of the cell it takes.
        func logo(x: Double, y: Double, maxWidth: Double) -> Double {
            guard let logo = options.titleLogo else { return 0 }
            let size = logo.fitted(width: maxWidth, height: 11)
            out.images.append(DrawingImage(origin: SIMD2(x + 2, y + (14 - size.y) / 2), size: size, logo: logo))
            return size.x + 2
        }
        switch block {
        case .simple:
            // Rows: title (14 mm) over a row of four fields (14 mm).
            let split = tbLo.y + 14
            rule(SIMD2(tbLo.x, split), SIMD2(tbHi.x, split))
            let inset = logo(x: tbLo.x, y: split, maxWidth: 36)
            out.texts.append(fitted(options.title, at: SIMD2(tbLo.x + 3 + inset, split + 5), height: 5,
                                    width: block.size.x - 6 - inset))
            let w = block.size.x / 4
            row(tbLo.y, height: 14, [(w, "SCALE", scale), (w, "SHEET", sheet),
                                     (w, "PROJECTION", projection), (w, "DATE", date)])
        case .detailed:
            // Company and title (14 mm) over who and what (11 mm) over the
            // sheet's own fields (11 mm).
            let mid = tbLo.y + 11, upper = tbLo.y + 22
            rule(SIMD2(tbLo.x, mid), SIMD2(tbHi.x, mid))
            rule(SIMD2(tbLo.x, upper), SIMD2(tbHi.x, upper))
            rule(SIMD2(tbLo.x + 60, upper), SIMD2(tbLo.x + 60, tbHi.y))
            // With a logo the company cell is the logo and the name beside
            // it, unlabelled — as a letterhead reads.
            let inset = logo(x: tbLo.x, y: upper, maxWidth: options[.company].isEmpty ? 56 : 22)
            if inset == 0 {
                out.texts.append(DrawingText(position: SIMD2(tbLo.x + 2, tbHi.y - 4.5), height: 1.8,
                                             string: DrawingTitleBlock.Field.company.label))
            }
            if !options[.company].isEmpty {
                out.texts.append(fitted(options[.company], at: SIMD2(tbLo.x + 2 + inset, upper + (inset == 0 ? 3 : 5.5)),
                                        height: 3.5, width: 56 - inset))
            }
            out.texts.append(fitted(options.title, at: SIMD2(tbLo.x + 63, upper + 4.5), height: 5, width: 114))
            row(mid, height: 11, [(40, DrawingTitleBlock.Field.drawnBy.label, options[.drawnBy]),
                                  (40, DrawingTitleBlock.Field.checkedBy.label, options[.checkedBy]),
                                  (50, DrawingTitleBlock.Field.material.label, options[.material]),
                                  (50, DrawingTitleBlock.Field.partNumber.label, options[.partNumber])])
            row(tbLo.y, height: 11, [(32, "SCALE", scale), (32, "SHEET", sheet),
                                     (44, "PROJECTION", projection), (44, "DATE", date),
                                     (28, DrawingTitleBlock.Field.revision.label, options[.revision])])
        case .none:
            break
        }
        // The user's own fields, four to a row, the first row on top.
        let fields = options.titleCustomFields, perRow = DrawingOptions.customFieldsPerRow
        for start in stride(from: 0, to: fields.count, by: perRow) {
            let y = top - Double(start / perRow + 1) * 11
            rule(SIMD2(tbLo.x, y), SIMD2(tbHi.x, y))
            let cells = fields[start..<min(start + perRow, fields.count)]
            let w = block.size.x / Double(cells.count)
            row(y, height: 11, cells.map { (w, $0.label.uppercased(), $0.value) })
        }
        out.texts.append(DrawingText(position: SIMD2(tbHi.x - 2, top + 2), height: 1.8,
                                     string: "openshape3d", anchor: .end))
    }
}
