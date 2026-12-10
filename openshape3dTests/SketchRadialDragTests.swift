import XCTest
import simd
@testable import openshape3d

final class SketchRadialDragTests: XCTestCase {
    func testArcTransformPreservesDrivenSizeAndWholeLockOrientation() throws {
        let id = UUID()
        let arc = SketchEntity.arc(id: id, center: SIMD2(2, 3), radius: 4,
                                  startAngle: 0, endAngle: .pi)
        var sketch = Sketch(plane: .ground, entities: [arc])
        sketch.dimensions = [.init(kind: .radius, refs: [.init(entityID: id, role: .whole)], value: 4),
                             .init(kind: .angle, refs: [.init(entityID: id, role: .whole)], value: .pi)]
        let shifted = SketchTransform.translate(entities: [arc], by: SIMD2(1, 2))
        let targets = SketchTransform.rotate(entities: shifted, about: SIMD2(3, 5), angle: .pi / 4)
        let moved = try XCTUnwrap(SketchSolverBridge.solvePointTransform(sketch, targets: targets))
        guard case let .arc(_, center, radius, start, end) = moved[0] else { return XCTFail() }
        XCTAssertEqual(center.x, 3, accuracy: 1e-5)
        XCTAssertEqual(center.y, 5, accuracy: 1e-5)
        XCTAssertEqual(radius, 4, accuracy: 1e-5)
        XCTAssertEqual(start, .pi / 4, accuracy: 1e-5)
        XCTAssertEqual(SketchEntity.arcSweep(startAngle: start, endAngle: end), .pi, accuracy: 1e-5)
        sketch.constraints = [.init(kind: .fixed, refs: [.init(entityID: id, role: .whole)])]
        let locked = try XCTUnwrap(SketchSolverBridge.solvePointTransform(sketch, targets: targets))
        XCTAssertEqual(locked, sketch.entities, "Lock must preserve orientation, not merely the center")
    }

    func testCircleTransformRespectsLockAndDiameterWithoutMovingUnselectedGeometry() throws {
        let id = UUID()
        let circle = SketchEntity.circle(id: id, center: SIMD2(2, 3), radius: 4)
        let line = SketchEntity.line(id: UUID(), a: SIMD2(-10, -10), b: SIMD2(-5, -10))
        var sketch = Sketch(plane: .ground, entities: [circle, line])
        let targets = SketchTransform.translate(entities: [circle], by: SIMD2(0, 2))
        sketch.dimensions = [.init(kind: .diameter,
            refs: [.init(entityID: id, role: .whole)], value: 8)]
        let moved = try XCTUnwrap(SketchSolverBridge.solvePointTransform(sketch, targets: targets))
        guard case let .circle(_, center, radius) = moved[0] else { return XCTFail() }
        XCTAssertEqual(center.x, 2, accuracy: 1e-5)
        XCTAssertEqual(center.y, 5, accuracy: 1e-5)
        XCTAssertEqual(radius, 4, accuracy: 1e-5)
        XCTAssertEqual(moved[1], line)
        for role in [ConstraintRef(entityID: id, role: .whole), ConstraintRef(entityID: id, role: .center)] {
            sketch.constraints = [.init(kind: .fixed, refs: [role])]
            let locked = try XCTUnwrap(SketchSolverBridge.solvePointTransform(sketch, targets: targets))
            XCTAssertEqual(locked, sketch.entities, "A saved circle lock must not move with the target")
        }
    }

    func testFreeRadiusRetainsCenterSweepAndCrossingLineWithoutSavingIntent() throws {
        let arcID = UUID(), lineID = UUID()
        let arc = SketchEntity.arc(id: arcID, center: SIMD2(2, 3), radius: 4,
                                  startAngle: -.pi / 2, endAngle: .pi / 2)
        let line = SketchEntity.line(id: lineID, a: SIMD2(2, -5), b: SIMD2(2, 11))
        let sketch = Sketch(plane: .ground, entities: [arc, line])
        let result = try XCTUnwrap(SketchRadialDrag.solve(sketch, entityID: arcID, radius: 6))
        guard case let .arc(_, center, radius, start, end) = result[0] else { return XCTFail() }
        XCTAssertEqual(center.x, 2, accuracy: 1e-6)
        XCTAssertEqual(center.y, 3, accuracy: 1e-6)
        XCTAssertEqual(radius, 6, accuracy: 1e-5)
        XCTAssertEqual(start, -.pi / 2, accuracy: 1e-6)
        XCTAssertEqual(end, .pi / 2, accuracy: 1e-6)
        XCTAssertEqual(result[1], line)
        XCTAssertTrue(sketch.dimensions.isEmpty)
        XCTAssertTrue(sketch.constraints.isEmpty)
    }

    func testCircleRadialIntentPreservesCenterAndRespectsDiameter() throws {
        let id = UUID()
        let circle = SketchEntity.circle(id: id, center: SIMD2(2, 3), radius: 4)
        var sketch = Sketch(plane: .ground, entities: [circle])
        let result = try XCTUnwrap(SketchRadialDrag.solve(sketch, entityID: id, radius: 6))
        guard case let .circle(_, center, radius) = result[0] else { return XCTFail() }
        XCTAssertEqual(center.x, 2, accuracy: 1e-6)
        XCTAssertEqual(center.y, 3, accuracy: 1e-6)
        XCTAssertEqual(radius, 6, accuracy: 1e-5)
        XCTAssertTrue(sketch.dimensions.isEmpty)
        sketch.dimensions = [SketchDimension(kind: .diameter,
            refs: [.init(entityID: id, role: .whole)], value: 8)]
        XCTAssertNil(SketchRadialDrag.solve(sketch, entityID: id, radius: 6))
        sketch.dimensions = []
        sketch.constraints = [SketchConstraint(kind: .fixed, refs: [.init(entityID: id, role: .whole)])]
        XCTAssertNil(SketchRadialDrag.solve(sketch, entityID: id, radius: 6))
    }

    func testDrivingRadiusAndLockRefuseConflictingDrag() {
        let id = UUID()
        let arc = SketchEntity.arc(id: id, center: .zero, radius: 4, startAngle: 0, endAngle: .pi)
        var sketch = Sketch(plane: .ground, entities: [arc])
        sketch.dimensions = [SketchDimension(kind: .radius, refs: [.init(entityID: id, role: .whole)], value: 4)]
        XCTAssertNil(SketchRadialDrag.solve(sketch, entityID: id, radius: 6))
        sketch.dimensions = []
        sketch.constraints = [SketchConstraint(kind: .fixed, refs: [.init(entityID: id, role: .whole)])]
        XCTAssertNil(SketchRadialDrag.solve(sketch, entityID: id, radius: 6))
        XCTAssertNil(SketchRadialDrag.solve(sketch, entityID: id, radius: .nan))
    }

    /// Reported from the store: dragging a line by its body left what was
    /// welded or tangent to it behind. A body drag now solves the same
    /// rigid move the Move gizmo does.
    func testABodyDragCarriesWeldedAndTangentNeighbours() throws {
        let a = UUID(), b = UUID(), c = UUID()
        let dragged = SketchEntity.line(id: a, a: SIMD2(0, 0), b: SIMD2(10, 0))
        let welded = SketchEntity.line(id: b, a: SIMD2(10, 0), b: SIMD2(10, 8))
        let circle = SketchEntity.circle(id: c, center: SIMD2(4, 3), radius: 3)
        var sketch = Sketch(plane: .ground, entities: [dragged, welded, circle])
        sketch.constraints = [
            .init(kind: .coincident, refs: [.init(entityID: a, role: .endpointB),
                                            .init(entityID: b, role: .endpointA)]),
            .init(kind: .tangent, refs: [.init(entityID: a, role: .whole),
                                         .init(entityID: c, role: .whole)]),
        ]
        XCTAssertTrue(EditorViewModel.bodyDragUsesSolver(dragged, in: sketch))
        XCTAssertFalse(EditorViewModel.bodyDragUsesSolver(
            dragged, in: Sketch(plane: .ground, entities: [dragged])))

        let target = SketchHitTester.translated(dragged, by: SIMD2(1, -2))
        let solved = try XCTUnwrap(SketchSolverBridge.solvePointTransform(sketch, targets: [target]))
        guard case let .line(_, a0, a1) = solved[0], case let .line(_, b0, _) = solved[1],
              case let .circle(_, centre, radius) = solved[2] else { return XCTFail() }
        XCTAssertEqual(simd_distance(a0, SIMD2(1, -2)), 0, accuracy: 1e-5)
        XCTAssertEqual(simd_distance(a1, SIMD2(11, -2)), 0, accuracy: 1e-5)
        XCTAssertEqual(simd_distance(b0, a1), 0, accuracy: 1e-5, "the welded end comes along")
        XCTAssertEqual(abs(centre.y - a0.y), radius, accuracy: 1e-5, "the circle stays tangent")
    }

    /// The sketch two chained Line strokes leave: a horizontal and a
    /// vertical line meeting at a corner, no saved coincident.
    func testABodyDragMovesAChainDrawnCorner() throws {
        let a = UUID(), b = UUID()
        let dragged = SketchEntity.line(id: a, a: SIMD2(-4, -2), b: SIMD2(2, -2))
        let upright = SketchEntity.line(id: b, a: SIMD2(2, -2), b: SIMD2(2, 3))
        var sketch = Sketch(plane: .ground, entities: [dragged, upright])
        sketch.constraints = [
            .init(kind: .horizontal, refs: [.init(entityID: a, role: .whole)]),
            .init(kind: .vertical, refs: [.init(entityID: b, role: .whole)]),
        ]
        let target = SketchHitTester.translated(dragged, by: SIMD2(0, -1.5))
        let solved = SketchSolverBridge.solvePointTransform(sketch, targets: [target])
        let out = try XCTUnwrap(solved)
        guard case let .line(_, a0, a1) = out[0], case let .line(_, b0, b1) = out[1] else { return XCTFail() }
        XCTAssertEqual(a0.y, -3.5, accuracy: 1e-5)
        XCTAssertEqual(a1.y, -3.5, accuracy: 1e-5)
        XCTAssertEqual(simd_distance(b0, a1), 0, accuracy: 1e-5, "the corner stays joined")
        XCTAssertEqual(b1.y, 3, accuracy: 1e-5)
    }
}
