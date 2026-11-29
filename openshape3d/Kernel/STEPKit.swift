//
//  STEPKit.swift
//  openshape3d
//
//  STEP AP214 interchange (spec §12.1 / §12.2), the document-level layer on
//  top of `OCCTKernel.writeSTEP` / `readSTEP`.
//
//  STEP is the odd one out among our formats. STL/OBJ/3MF/GLB export
//  TRIANGLES — a cylinder leaves as a many-sided prism and can never come
//  back round. STEP carries the EXACT B-rep, so an analytic cylinder is still
//  a cylinder in the CAD tool that opens it, and a STEP file we import stays
//  analytic here: its solids become `Body.brep`, which is what lets fillet,
//  shell and boolean run on the OCCT path afterwards.
//
//  That exactness is also the one limit worth stating plainly: a body with no
//  `brep` (an imported STL, anything the mesh path built) has no analytic
//  geometry to write, so it is SKIPPED rather than silently triangulated into
//  a file whose whole point is that it is not triangles. Callers surface the
//  skipped names.
//
//  Units: our model unit is mm and OCCT reads/writes STEP in mm by default,
//  so no scaling happens on either side.
//

import Foundation
import simd

/// The exact-geometry interchange formats: STEP AP214 and IGES 5.3. Both
/// carry the analytic B-rep, so everything below applies to either.
nonisolated enum ExchangeFormat: String, Sendable {
    case step, iges

    var title: String { self == .step ? L("STEP") : L("IGES") }
    var fileExtension: String { self == .step ? "step" : "igs" }
}

/// What a STEP or IGES read found, beyond the shapes: how many solids the file
/// declared, how many were stitched closed from loose faces, how many open
/// sheets were kept, how many loose faces there were, and how many shapes
/// would not heal and were left out. A file that only ever held declared
/// solids reads as all zeros but `solids`.
nonisolated struct STEPReadSummary: Sendable, Equatable {
    var solids = 0
    var sewnSolids = 0
    var openShells = 0
    var freeFaces = 0
    var dropped = 0

    /// Wording for the import notice; empty when there is nothing to say.
    var notice: String {
        var notes: [String] = []
        if sewnSolids > 0 {
            notes.append(sewnSolids == 1
                ? LCount(freeFaces,
                         one: "Stitched \(freeFaces) loose face into 1 solid the file had not declared.",
                         other: "Stitched \(freeFaces) loose faces into 1 solid the file had not declared.")
                : LCount(freeFaces,
                         one: "Stitched \(freeFaces) loose face into \(sewnSolids) solids the file had not declared.",
                         other: "Stitched \(freeFaces) loose faces into \(sewnSolids) solids the file had not declared."))
        }
        if openShells > 0 {
            notes.append(LCount(
                openShells,
                one: "\(openShells) open surface imported as a sheet, not a solid — "
                    + "booleans and STEP export need closed solids.",
                other: "\(openShells) open surfaces imported as sheets, not solids — "
                    + "booleans and STEP export need closed solids."))
        }
        if dropped > 0 {
            notes.append(LCount(dropped,
                                one: "\(dropped) shape could not be healed and was left out.",
                                other: "\(dropped) shapes could not be healed and were left out."))
        }
        return notes.joined(separator: " ")
    }
}

/// What a STEP file says about one of its shapes beyond the geometry (#133):
/// its name, its colour, and the faces coloured on their own.
nonisolated struct STEPPart: Sendable, Equatable {
    struct Face: Sendable, Equatable {
        /// A point on the face and its outward normal, where the file put it.
        var point: SIMD3<Double>
        var normal: SIMD3<Double>
        var color: SIMD4<Double>
        /// mm².
        var area: Double
    }
    var name = ""
    var color: SIMD4<Double>?
    var faces: [Face] = []

    /// The name to give the body, or nil when the file has none worth
    /// showing: empty, a placeholder, or the name a writer fills in by
    /// itself ("SOLID", "Open CASCADE STEP translator 7.8 1").
    var usableName: String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let placeholders: Set<String> = ["NONE", "UNKNOWN", "UNNAMED", "SOLID", "COMPOUND", "COMPSOLID", "SHELL",
                                         "FACE", "SHAPE", "PART", "ASSEMBLY", "MANIFOLD_SOLID_BREP"]
        if placeholders.contains(trimmed.uppercased()) { return nil }
        if trimmed.hasPrefix("Open CASCADE") { return nil }
        return String(trimmed.prefix(120))
    }

    /// The body's colour and the faces that differ from it. A file that
    /// colours every face and not the solid (many CAD exporters do) gives
    /// the colour covering the most area to the body. At most
    /// `maximumFaces` faces keep a colour of their own, the largest first.
    static let maximumFaces = 128
    var appearance: (body: SIMD4<Double>?, faces: [Face]) {
        func same(_ a: SIMD4<Double>, _ b: SIMD4<Double>) -> Bool {
            let d = a - b
            return max(abs(d.x), abs(d.y), abs(d.z), abs(d.w)) < 1.0 / 512
        }
        var body = color
        if body == nil, !faces.isEmpty {
            var groups: [(color: SIMD4<Double>, area: Double)] = []
            for face in faces {
                if let index = groups.firstIndex(where: { same($0.color, face.color) }) {
                    groups[index].area += max(face.area, 0)
                } else {
                    groups.append((face.color, max(face.area, 0)))
                }
            }
            body = groups.max { $0.area < $1.area }?.color
        }
        guard let body else { return (nil, []) }
        let own = faces.filter { !same($0.color, body) }.sorted { $0.area > $1.area }
        return (body, Array(own.prefix(Self.maximumFaces)))
    }
}

nonisolated enum STEPKit {

    /// What `export(bodies:)` managed to do. `skipped` names the mesh-only
    /// bodies left out, in every case, so the UI can say which ones.
    enum ExportOutcome: Equatable {
        /// At least one solid was written. `skipped` may still be non-empty —
        /// a partial export is a success with a caveat, not a failure.
        case success(Data, skipped: [String])
        /// There were bodies, but not one of them carried a B-rep.
        case nothingAnalytic(skipped: [String])
        /// OCCT refused the transfer, or the file could not be read back.
        case failed
    }

    /// Write every analytic body to a STEP file and hand back its bytes.
    ///
    /// Each body's `transform` is baked in first: a `brep` lives in the same
    /// body-local space as its render mesh, and the flat STEP we write has no
    /// per-solid placement to carry it, so a body that was moved must be
    /// written where the user actually sees it.
    static func export(bodies: [Body], format: ExchangeFormat = .step) -> ExportOutcome {
        var solids: [BRepHandle] = []
        var names: [String] = []
        var colors: [SIMD4<Double>?] = []
        var faceColors: [[(face: Int, color: SIMD4<Double>)]] = []
        var skipped: [String] = []
        for body in bodies {
            guard let brep = body.brep,
                  let placed = OCCTKernel.transformed(brep, by: body.transform) else {
                skipped.append(body.name)
                continue
            }
            solids.append(placed)
            names.append(body.name)
            colors.append(body.material.map(ExportAppearance.color))
            faceColors.append(format == .step ? paintedFaces(of: body) : [])
        }
        guard !solids.isEmpty else { return .nothingAnalytic(skipped: skipped) }

        // OCCT writes to a path, so stage a temp file and read it back.
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("os3d-\(format.rawValue)-\(UUID().uuidString)")
            .appendingPathExtension(format.fileExtension)
        defer { try? FileManager.default.removeItem(at: url) }
        // STEP carries each body's name and colour and the faces painted
        // on their own (#133); IGES has none of them.
        let written = format == .step
            ? OCCTKernel.writeSTEP(solids, names: names, colors: colors, faceColors: faceColors, to: url)
            : OCCTKernel.writeIGES(solids, to: url)
        guard written,
              let data = try? Data(contentsOf: url) else { return .failed }
        return .success(data, skipped: skipped)
    }

    /// The kernel faces of the body's solid that wear a material of their
    /// own, with its colour, numbered as `renderMeshFaceChannel` numbers
    /// them.
    ///
    /// A face material is kept as a point and a normal on the body, and
    /// found again on a mesh. So the solid is meshed with the kernel's
    /// face number on every triangle, each material's triangles are
    /// looked up on that mesh, and a kernel face takes the colour that
    /// covers more than half of it. All of it in the body's own space,
    /// where the materials were put on: placing the solid in the design
    /// keeps its faces in the same order, and a flat face tilted in space
    /// is harder to follow across its triangles.
    static func paintedFaces(of body: Body) -> [(face: Int, color: SIMD4<Double>)] {
        guard !body.faceMaterials.isEmpty, let brep = body.brep else { return [] }
        let tessellation = OCCTKernel.renderMesh(from: brep)
        let channel = OCCTKernel.renderMeshFaceChannel(from: brep)
        let mesh = RenderMesh(positions: tessellation.positions, normals: tessellation.normals,
                              indices: tessellation.indices)
        guard mesh.triangleCount > 0, channel.count == mesh.triangleCount else { return [] }
        let materials = body.faceMaterials
        func area(_ t: Int) -> Double {
            let a = SIMD3<Double>(mesh.positions[Int(mesh.indices[t * 3])])
            let b = SIMD3<Double>(mesh.positions[Int(mesh.indices[t * 3 + 1])])
            let c = SIMD3<Double>(mesh.positions[Int(mesh.indices[t * 3 + 2])])
            return simd_length(simd_cross(b - a, c - a)) / 2
        }
        var total: [Int: Double] = [:]
        for t in 0..<mesh.triangleCount where channel[t] > 0 { total[Int(channel[t]), default: 0] += area(t) }
        // Painted area per kernel face, per material; the last material to
        // claim a triangle has it, as on screen.
        var painted: [Int: [Int: Double]] = [:]
        for (index, triangles) in FaceMaterialKit.resolve(materials, in: mesh).enumerated() {
            for t in triangles where t < channel.count && channel[t] > 0 {
                painted[Int(channel[t]), default: [:]][index, default: 0] += area(t)
            }
        }
        var out: [(face: Int, color: SIMD4<Double>)] = []
        for face in painted.keys.sorted() {
            guard let whole = total[face], whole > 0,
                  let winner = painted[face]?.max(by: { $0.value < $1.value }),
                  winner.value > whole / 2 else { continue }
            out.append((face, ExportAppearance.color(materials[winner.key].material)))
        }
        return out
    }

    /// Solids in a STEP payload. Empty when the bytes are not a readable STEP
    /// file or carry no solid — the caller reports that as one recoverable
    /// import error either way, since neither gives us anything to place.
    static func solids(from data: Data, format: ExchangeFormat = .step) -> [BRepHandle] {
        read(from: data, format: format).solids
    }

    /// Everything importable in a STEP or IGES payload — declared solids,
    /// solids stitched closed from loose faces, and open sheets — with the
    /// summary that says which was which, for the import notice.
    ///
    /// `parts` runs alongside `solids`: the name and colours a STEP file
    /// gives each one (#133). IGES gives none, and neither does a shape
    /// stitched together from loose faces.
    static func read(from data: Data, format: ExchangeFormat = .step)
        -> (solids: [BRepHandle], summary: STEPReadSummary, parts: [STEPPart]) {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("os3d-\(format.rawValue)-in-\(UUID().uuidString)")
            .appendingPathExtension(format.fileExtension)
        defer { try? FileManager.default.removeItem(at: url) }
        guard (try? data.write(to: url)) != nil else { return ([], STEPReadSummary(), []) }
        if format == .step {
            let read = OCCTKernel.readSTEPWithParts(from: url)
            return (solids: read.handles, summary: read.summary, parts: read.parts)
        }
        let read = OCCTKernel.readIGESWithSummary(from: url)
        return (solids: read.handles, summary: read.summary, parts: read.handles.map { _ in STEPPart() })
    }

    /// Give an imported body the colours its STEP part carries: the body's
    /// material, and a face material for each face coloured differently.
    static func apply(_ part: STEPPart, to body: inout Body) {
        let appearance = part.appearance
        guard let color = appearance.body else { return }
        body.material = BodyMaterialSpec(baseColor: color).clamped
        body.faceMaterials = appearance.faces.map {
            FaceMaterial(point: $0.point, normal: $0.normal, material: BodyMaterialSpec(baseColor: $0.color).clamped)
        }
    }

    /// Turn one imported solid into a body. Identity transform with the solid
    /// left where the file put it, matching how the extrude/primitive paths
    /// build B-rep bodies. Nil when the solid will not tessellate — a STEP
    /// file can hold a shape OCCT reads but cannot mesh, and half a body is
    /// worse than none.
    static func body(from handle: BRepHandle, name: String, revision: UInt64) -> Body? {
        var body = Body(
            id: BodyID(), name: name, transform: .identity, primitive: nil,
            render: RenderMesh(positions: [], normals: [], indices: []),
            revision: revision)
        // A part too big to mesh at render quality in time comes in coarser
        // rather than not at all.
        guard body.adoptBRep(handle) || body.adoptBRep(handle, coarse: true) else { return nil }
        return body
    }
}
