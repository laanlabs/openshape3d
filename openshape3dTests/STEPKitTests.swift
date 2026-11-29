//
//  STEPKitTests.swift
//  openshape3dTests
//
//  STEP interchange at the DOCUMENT level (spec §12.1/§12.2). `OCCTKernelTests`
//  already proves a single solid survives a STEP round trip analytically; what
//  this file covers is everything `STEPKit` adds on top of that — which bodies
//  are written, where they end up, and what an imported solid becomes.
//
//  Pure values throughout: `Body` in, `Body` out, no session or model
//  container (the house rule for geometry tests).
//

import XCTest
import simd
import Euclid
@testable import openshape3d

final class STEPKitTests: XCTestCase {

    /// A body whose geometry OCCT owns — a cylinder, so its analytic wall is
    /// the thing to look for on the far side of a round trip.
    private func cylinderBody(name: String = "Cyl", radius: Double = 5,
                              height: Double = 20,
                              transform: Transform3D = .identity) -> Body {
        let spec = PrimitiveSpec.cylinder(radius: radius, height: height)
        var body = Body(name: name, transform: transform, primitive: spec,
                        euclidMesh: .primitive(.cylinder(radius: radius, height: height)),
                        revision: 1)
        guard let handle = OCCTKernel.primitiveShape(spec, placement: .identity) else {
            XCTFail("could not build the analytic cylinder")
            return body
        }
        XCTAssertTrue(body.adoptBRep(handle))
        body.transform = transform
        return body
    }

    /// A mesh-only body: no `brep`, exactly like an imported STL.
    private func meshBody(name: String = "Mesh") -> Body {
        Body(name: name, transform: .identity,
             primitive: .box(width: 10, depth: 10, height: 10),
             euclidMesh: .primitive(.box(width: 10, depth: 10, height: 10)),
             revision: 1)
    }

    // MARK: - Export

    /// The whole point of STEP over STL: the cylinder is still ONE cylindrical
    /// surface after the round trip, not a barrel of flat facets.
    func testExportedCylinderStaysAnalyticThroughAFullRoundTrip() throws {
        let body = cylinderBody()
        guard case let .success(data, skipped) = STEPKit.export(bodies: [body]) else {
            return XCTFail("a body with a brep must export")
        }
        XCTAssertTrue(skipped.isEmpty, "nothing to skip")
        XCTAssertFalse(data.isEmpty)
        XCTAssertTrue(String(decoding: data.prefix(20), as: UTF8.self).hasPrefix("ISO-10303-21"),
                      "a STEP part-21 file must start with its ISO header")

        let solids = STEPKit.solids(from: data)
        XCTAssertEqual(solids.count, 1, "one solid out")
        let counts = OCCTKernel.faceTypeCounts(try XCTUnwrap(solids.first))
        XCTAssertEqual(counts.cylindrical, 1, "the analytic wall survives — this is not a mesh")
        XCTAssertEqual(counts.planar, 2, "both caps survive")
    }

    /// #133: a body leaves with its name and its colour. Colours are read
    /// back as numbers and compared loosely: OCCT keeps them as linear
    /// floats and encodes them again on the way out.
    func testSTEPCarriesBodyNamesAndColours() throws {
        var brass = cylinderBody(name: "Brass Pin")
        brass.material = BodyMaterialSpec(baseColor: SIMD4(0.8, 0.6, 0.2, 1), metallic: 1, roughness: 0.3)
        var moved = Transform3D.identity
        moved.translation = SIMD3(30, 0, 0)
        var steel = cylinderBody(name: "Steel Pin", transform: moved)
        steel.material = BodyMaterialSpec(baseColor: SIMD4(0.55, 0.57, 0.6, 1), metallic: 0.9, roughness: 0.25)
        let plain = cylinderBody(name: "Spare", transform: { var t = Transform3D.identity; t.translation = SIMD3(60, 0, 0); return t }())

        guard case let .success(data, _) = STEPKit.export(bodies: [brass, steel, plain]) else {
            return XCTFail("three analytic bodies must export")
        }
        let text = String(decoding: data, as: UTF8.self)
        for name in ["Brass Pin", "Steel Pin", "Spare"] {
            XCTAssertTrue(text.contains("PRODUCT('\(name)'"), "no product named \(name)")
        }
        let pattern = try NSRegularExpression(pattern: #"COLOUR_RGB\('[^']*',([-0-9.Ee+]+),([-0-9.Ee+]+),([-0-9.Ee+]+)\)"#)
        let colours: [SIMD3<Double>] = pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { match in
            let n = (1...3).map { Double(text[Range(match.range(at: $0), in: text)!])! }
            return SIMD3(n[0], n[1], n[2])
        }
        XCTAssertEqual(colours.count, 2, "two bodies have a colour; the third has none to state")
        for want in [SIMD3(0.8, 0.6, 0.2), SIMD3(0.55, 0.57, 0.6)] {
            XCTAssertTrue(colours.contains { simd_length($0 - want) < 1e-4 }, "\(want) is not among \(colours)")
        }

        // The geometry is what it was without names: three analytic cylinders.
        let solids = STEPKit.solids(from: data)
        XCTAssertEqual(solids.count, 3)
        for solid in solids { XCTAssertEqual(OCCTKernel.faceTypeCounts(solid).cylindrical, 1) }
    }

    // MARK: Faces in their own colour, and names and colours read back (#133)

    /// A point on the cylinder's far cap and that cap's outward normal, read
    /// off the body's own mesh: the triangle furthest out along its normal.
    private func farCap(of body: Body) throws -> (point: SIMD3<Double>, normal: SIMD3<Double>) {
        let mesh = body.render
        var best: (point: SIMD3<Double>, normal: SIMD3<Double>, reach: Double)?
        for t in 0..<mesh.triangleCount {
            let p = (0..<3).map { SIMD3<Double>(mesh.positions[Int(mesh.indices[t * 3 + $0])]) }
            let cross = simd_cross(p[1] - p[0], p[2] - p[0])
            guard simd_length(cross) > 1e-9 else { continue }
            let normal = simd_normalize(cross)
            let centre = (p[0] + p[1] + p[2]) / 3
            let reach = simd_dot(normal, centre)
            if reach > (best?.reach ?? -.infinity) { best = (centre, normal, reach) }
        }
        let found = try XCTUnwrap(best)
        return (found.point, found.normal)
    }

    private func colours(in file: String) throws -> [SIMD3<Double>] {
        // The writer wraps long lines, in the middle of an entity too.
        let text = file.components(separatedBy: .whitespacesAndNewlines).joined()
        let pattern = try NSRegularExpression(pattern: #"COLOUR_RGB\('[^']*',([-0-9.Ee+]+),([-0-9.Ee+]+),([-0-9.Ee+]+)\)"#)
        return pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { match in
            let n = (1...3).map { Double(text[Range(match.range(at: $0), in: text)!])! }
            return SIMD3(n[0], n[1], n[2])
        }
    }

    private func area(of triangles: [Int], in mesh: RenderMesh) -> Double {
        triangles.reduce(0) { sum, t in
            let p = (0..<3).map { SIMD3<Double>(mesh.positions[Int(mesh.indices[t * 3 + $0])]) }
            return sum + simd_length(simd_cross(p[1] - p[0], p[2] - p[0])) / 2
        }
    }

    /// A face painted on its own leaves in its colour, and the file read
    /// back gives the body its name, its colour and that face again.
    func testAPaintedFaceLeavesAndReturnsInItsOwnColour() throws {
        let blue = SIMD4<Double>(0.2, 0.4, 0.8, 1), red = SIMD4<Double>(0.9, 0.1, 0.1, 1)
        var body = cylinderBody(name: "Capped Pin")
        body.material = BodyMaterialSpec(baseColor: blue)
        let cap = try farCap(of: body)
        body.faceMaterials = [FaceMaterial(point: cap.point, normal: cap.normal, material: BodyMaterialSpec(baseColor: red))]

        guard case let .success(data, _) = STEPKit.export(bodies: [body]) else { return XCTFail("must export") }
        let written = try colours(in: String(decoding: data, as: UTF8.self))
        for want in [blue, red] {
            XCTAssertTrue(written.contains { simd_length($0 - SIMD3(want.x, want.y, want.z)) < 1e-4 },
                          "\(want) is not among \(written)")
        }

        let read = STEPKit.read(from: data)
        XCTAssertEqual(read.solids.count, 1)
        let part = try XCTUnwrap(read.parts.first)
        XCTAssertEqual(part.name, "Capped Pin")
        XCTAssertEqual(part.usableName, "Capped Pin")
        XCTAssertLessThan(simd_length(try XCTUnwrap(part.color) - blue), 1e-4)
        XCTAssertEqual(part.faces.count, 1, "one face has a colour of its own")
        let face = try XCTUnwrap(part.faces.first)
        XCTAssertLessThan(simd_length(face.color - red), 1e-4)
        XCTAssertGreaterThan(simd_dot(face.normal, cap.normal), 0.999)
        XCTAssertEqual(face.area, Double.pi * 25, accuracy: 0.01)

        // As a body: the material, and the face found again on its mesh.
        var imported = try XCTUnwrap(STEPKit.body(from: read.solids[0], name: "x", revision: 1))
        STEPKit.apply(part, to: &imported)
        XCTAssertLessThan(simd_length(try XCTUnwrap(imported.material).baseColor - blue), 1e-4)
        XCTAssertEqual(imported.faceMaterials.count, 1)
        XCTAssertLessThan(simd_length(imported.faceMaterials[0].material.baseColor - red), 1e-4)
        let triangles = try XCTUnwrap(FaceMaterialKit.resolve(imported.faceMaterials, in: imported.render).first)
        XCTAssertEqual(area(of: triangles, in: imported.render), Double.pi * 25, accuracy: 2,
                       "the cap, and nothing but the cap")
    }

    /// The painted face is written where the design shows it: a body that
    /// was moved and turned carries the paint on the same face.
    func testAPaintedFaceFollowsTheBodysPlacement() throws {
        var placement = Transform3D.identity
        placement.translation = SIMD3(40, -15, 8)
        placement.rotation = simd_quatd(angle: 1.1, axis: simd_normalize(SIMD3(1, 0.3, -0.5)))
        placement.scale = 2
        var body = cylinderBody(name: "Turned", transform: placement)
        let cap = try farCap(of: body)
        let green = SIMD4<Double>(0.1, 0.7, 0.3, 1)
        body.faceMaterials = [FaceMaterial(point: cap.point, normal: cap.normal, material: BodyMaterialSpec(baseColor: green))]

        guard case let .success(data, _) = STEPKit.export(bodies: [body]) else { return XCTFail("must export") }
        let part = try XCTUnwrap(STEPKit.read(from: data).parts.first)
        XCTAssertNil(part.color, "the body itself has no colour")
        let face = try XCTUnwrap(part.faces.first)
        XCTAssertEqual(part.faces.count, 1)
        XCTAssertLessThan(simd_length(face.color - green), 1e-4)
        let normal = placement.rotation.act(cap.normal)
        let point = placement.rotation.act(cap.point * placement.scale) + placement.translation
        XCTAssertGreaterThan(simd_dot(face.normal, normal), 0.999)
        XCTAssertEqual(simd_dot(face.point - point, normal), 0, accuracy: 1e-3, "on the cap's plane")
        XCTAssertEqual(face.area, Double.pi * 100, accuracy: 0.05, "the cap, at twice the size")
        // Read on its own, a part whose only colour is on one face gives
        // that colour to the body (the largest coloured area), and then no
        // face is left that differs from it.
        XCTAssertLessThan(simd_length(try XCTUnwrap(part.appearance.body) - green), 1e-4)
        XCTAssertTrue(part.appearance.faces.isEmpty)
    }

    /// Many CAD exporters colour every face and not the solid. The colour
    /// over the most area becomes the body's, the others stay on their faces.
    func testAFileThatColoursOnlyFacesGivesTheBodyTheLargest() throws {
        let body = cylinderBody(name: "Faces Only")
        let brep = try XCTUnwrap(body.brep)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("os3d-faces-\(UUID().uuidString).step")
        defer { try? FileManager.default.removeItem(at: url) }
        let palette: [SIMD4<Double>] = [SIMD4(0.9, 0.2, 0.2, 1), SIMD4(0.2, 0.9, 0.2, 1), SIMD4(0.2, 0.2, 0.9, 1)]
        XCTAssertTrue(OCCTKernel.writeSTEP(
            [brep], names: ["Faces Only"], colors: [nil],
            faceColors: [palette.enumerated().map { (face: $0.offset + 1, color: $0.element) }], to: url))

        let read = OCCTKernel.readSTEPWithParts(from: url)
        let part = try XCTUnwrap(read.parts.first)
        XCTAssertNil(part.color)
        XCTAssertEqual(part.faces.count, 3, "wall and two caps")
        let wall = try XCTUnwrap(part.faces.max { $0.area < $1.area })
        XCTAssertEqual(wall.area, 2 * Double.pi * 5 * 20, accuracy: 0.05)
        let appearance = part.appearance
        XCTAssertEqual(appearance.body, wall.color)
        XCTAssertEqual(appearance.faces.count, 2)
        XCTAssertFalse(appearance.faces.contains { $0.color == wall.color })
    }

    /// Names a writer fills in by itself are not names.
    func testPlaceholderNamesAreNotUsed() {
        for name in ["", "  ", "NONE", "solid", "COMPOUND", "Open CASCADE STEP translator 7.8 1"] {
            XCTAssertNil(STEPPart(name: name).usableName, name)
        }
        XCTAssertEqual(STEPPart(name: " Bracket \n").usableName, "Bracket")
        XCTAssertEqual(STEPPart(name: "Träger 4×2").usableName, "Träger 4×2")
    }

    /// A file written by something else: each solid takes the name of its
    /// own product. (A plain two-body write, with its products renamed.)
    func testSolidsTakeTheirProductNames() throws {
        let far: Transform3D = { var t = Transform3D.identity; t.translation = SIMD3(30, 0, 0); return t }()
        let handles = try [cylinderBody(name: "a"), cylinderBody(name: "b", radius: 3, transform: far)].map { body in
            try XCTUnwrap(OCCTKernel.transformed(try XCTUnwrap(body.brep), by: body.transform))
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("os3d-products-\(UUID().uuidString).step")
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertTrue(OCCTKernel.writeSTEP(handles, to: url))
        var text = try String(contentsOf: url, encoding: .utf8)
        let pattern = try NSRegularExpression(pattern: #"PRODUCT\(\s*'([^']*)'\s*,\s*'([^']*)'"#)
        let names = ["Wide Pin", "Thin Pin"]
        let matches = pattern.matches(in: text, range: NSRange(text.startIndex..., in: text))
        XCTAssertEqual(matches.count, 2)
        for (match, name) in zip(matches, names).reversed() {
            text.replaceSubrange(Range(match.range, in: text)!, with: "PRODUCT('\(name)','\(name)'")
        }
        let read = STEPKit.read(from: Data(text.utf8))
        XCTAssertEqual(read.solids.count, 2)
        XCTAssertEqual(Set(read.parts.compactMap(\.usableName)), ["Wide Pin", "Thin Pin"])
        // The wide one is the one called wide.
        for (solid, part) in zip(read.solids, read.parts) {
            XCTAssertEqual(part.usableName, OCCTKernel.volume(solid) > 1000 ? "Wide Pin" : "Thin Pin")
        }
        // Left as the writer named them, they are not names at all.
        let plain = STEPKit.read(from: try Data(contentsOf: url))
        XCTAssertEqual(plain.solids.count, 2)
        XCTAssertTrue(plain.parts.allSatisfy { $0.usableName == nil }, "\(plain.parts.map(\.name))")
    }

    /// An assembly: a product that places two parts, one of them twice.
    /// Every placed solid arrives, named after its part and in its colour.
    /// (The fixture is described in Fixtures/STEP/README.md.)
    func testAnAssemblysPartsKeepTheirNamesAndColours() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/STEP/assembly-names-colours.step")
        let read = STEPKit.read(from: try Data(contentsOf: url))
        XCTAssertEqual(read.solids.count, 3)
        XCTAssertEqual(read.parts.compactMap(\.usableName).sorted(), ["Pin", "Pin", "Plate"])
        for (solid, part) in zip(read.solids, read.parts) {
            let isPlate = OCCTKernel.volume(solid) > 1000
            XCTAssertEqual(part.usableName, isPlate ? "Plate" : "Pin")
            let want = isPlate ? SIMD4<Double>(0.2, 0.4, 0.8, 1) : SIMD4<Double>(0.9, 0.6, 0.1, 1)
            XCTAssertLessThan(simd_length(try XCTUnwrap(part.appearance.body) - want), 1e-3)
        }
        // The two pins are one part placed twice: 30 mm apart.
        let pins = read.solids.filter { OCCTKernel.volume($0) < 1000 }
        let centres = pins.compactMap { OCCTKernel.bounds($0) }.map { ($0.min + $0.max) / 2 }
        XCTAssertEqual(centres.count, 2)
        XCTAssertEqual(simd_distance(centres[0], centres[1]), 30, accuracy: 1e-6)
    }

    /// IGES carries the exact B-rep too: the cylinder comes back as one
    /// cylindrical surface and two planar caps, and two bodies as two solids.
    func testIGESRoundTripStaysAnalytic() throws {
        guard case let .success(data, skipped) = STEPKit.export(
            bodies: [cylinderBody(name: "A"), cylinderBody(name: "B", radius: 3)], format: .iges)
        else { return XCTFail("bodies with a brep must export to IGES") }
        XCTAssertTrue(skipped.isEmpty)
        XCTAssertFalse(data.isEmpty)
        let solids = STEPKit.solids(from: data, format: .iges)
        XCTAssertEqual(solids.count, 2, "one solid per body")
        let counts = OCCTKernel.faceTypeCounts(try XCTUnwrap(solids.first))
        XCTAssertEqual(counts.cylindrical, 1, "the analytic wall survives")
        XCTAssertEqual(counts.planar, 2)
        XCTAssertTrue(STEPKit.solids(from: Data("not an iges file".utf8), format: .iges).isEmpty)
    }

    /// Each solid in the file is a separate body, so a two-body design
    /// round-trips as two bodies rather than one merged compound.
    func testEveryBodyBecomesItsOwnSolid() {
        let bodies = [cylinderBody(name: "A"), cylinderBody(name: "B", radius: 3)]
        guard case let .success(data, _) = STEPKit.export(bodies: bodies) else {
            return XCTFail("both bodies carry a brep")
        }
        XCTAssertEqual(STEPKit.solids(from: data).count, 2)
    }

    /// A moved body must be written WHERE THE USER SEES IT. The brep lives in
    /// body-local space, so if the transform were not baked in, a part dragged
    /// 100 mm away would export back at the origin — silently wrong, and only
    /// visible once the file is opened somewhere else.
    func testBodyTransformIsBakedIntoTheExportedSolid() throws {
        var moved = Transform3D.identity
        moved.translation = SIMD3<Double>(100, 0, 0)
        guard case let .success(data, _) = STEPKit.export(bodies: [cylinderBody(transform: moved)])
        else { return XCTFail("export must succeed") }

        let solid = try XCTUnwrap(STEPKit.solids(from: data).first)
        let mesh = OCCTKernel.renderMesh(from: solid)
        XCTAssertFalse(mesh.positions.isEmpty)
        let xs = mesh.positions.map(\.x)
        let centerX = (xs.min()! + xs.max()!) / 2
        XCTAssertEqual(centerX, 100, accuracy: 0.5,
                       "the exported solid sits at the body's world position, not the origin")
    }

    /// Mesh-only bodies have no analytic geometry to write. They are named,
    /// not silently dropped — and not triangulated into a format whose whole
    /// value is that it is not triangles.
    func testMeshOnlyBodiesAreSkippedByNameAlongsideAnalyticOnes() {
        guard case let .success(data, skipped) =
                STEPKit.export(bodies: [cylinderBody(name: "Cyl"), meshBody(name: "FromSTL")])
        else { return XCTFail("the analytic body must still export") }
        XCTAssertEqual(skipped, ["FromSTL"], "the mesh body is reported by name")
        XCTAssertEqual(STEPKit.solids(from: data).count, 1, "only the analytic body is written")
    }

    func testAllMeshBodiesExportNothingAndSayWhich() {
        let outcome = STEPKit.export(bodies: [meshBody(name: "One"), meshBody(name: "Two")])
        XCTAssertEqual(outcome, .nothingAnalytic(skipped: ["One", "Two"]))
    }

    func testEmptyDocumentExportsNothing() {
        XCTAssertEqual(STEPKit.export(bodies: []), .nothingAnalytic(skipped: []))
    }

    // MARK: - Import

    /// Garbage in must be a recoverable "no solids", never a crash or a body
    /// made of nothing.
    func testUnreadableDataYieldsNoSolids() {
        XCTAssertTrue(STEPKit.solids(from: Data("not a step file".utf8)).isEmpty)
        XCTAssertTrue(STEPKit.solids(from: Data()).isEmpty)
    }

    /// An imported solid becomes a fully-formed body: named, meshed for the
    /// renderer, and — the part that matters — still carrying its `brep`, so
    /// fillet/shell/boolean stay on the OCCT path afterwards.
    func testImportedSolidBecomesAnAnalyticBody() throws {
        guard case let .success(data, _) = STEPKit.export(bodies: [cylinderBody()]) else {
            return XCTFail("export must succeed")
        }
        let solid = try XCTUnwrap(STEPKit.solids(from: data).first)
        let body = try XCTUnwrap(STEPKit.body(from: solid, name: "Part", revision: 7))

        XCTAssertEqual(body.name, "Part")
        XCTAssertEqual(body.meshRevision, 7)
        XCTAssertEqual(body.transform, .identity, "the solid is left where the file put it")
        XCTAssertNotNil(body.brep, "an imported body must stay analytic")
        XCTAssertGreaterThan(body.render.triangleCount, 0, "it renders")
        XCTAssertGreaterThan(body.edges.segmentCount, 0, "feature edges are extracted, so it is "
                             + "selectable and blendable like any modelled body")
        XCTAssertFalse(body.euclidMesh().polygons.isEmpty, "CSG mesh is derived too")
    }

    /// Round-trip through a body, not just a handle: the imported body's size
    /// matches what went in.
    func testImportedBodyKeepsTheOriginalDimensions() throws {
        guard case let .success(data, _) =
                STEPKit.export(bodies: [cylinderBody(radius: 4, height: 12)])
        else { return XCTFail("export must succeed") }
        let solid = try XCTUnwrap(STEPKit.solids(from: data).first)
        let body = try XCTUnwrap(STEPKit.body(from: solid, name: "P", revision: 1))

        let aabb = body.render.localAABB
        let size = aabb.max - aabb.min
        // A cylinder r=4 h=12 spans 8 across both round axes and 12 along its own.
        let extents = [size.x, size.y, size.z].sorted()
        XCTAssertEqual(Double(extents[0]), 8, accuracy: 0.2)
        XCTAssertEqual(Double(extents[1]), 8, accuracy: 0.2)
        XCTAssertEqual(Double(extents[2]), 12, accuracy: 0.2)
    }
}
