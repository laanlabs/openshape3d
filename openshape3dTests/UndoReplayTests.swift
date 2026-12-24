import XCTest
import simd
@testable import openshape3d

/// An Undo or Redo replays the whole history to refresh its error badges
/// only when the step changed something a replay reads. From an in-app
/// report: 32 features, and every Undo of one sketch line took as long as
/// rebuilding the model.
final class UndoReplayTests: XCTestCase {
    private func document() -> (DesignDocument, used: SketchID, spare: SketchID) {
        let used = SketchID(), spare = SketchID(), rect = UUID()
        var document = DesignDocument()
        document.sketches = [
            Sketch(id: used, name: "Used", plane: .ground, entities: [
                .rect(id: rect, min: SIMD2(0, 0), max: SIMD2(20, 10))]),
            Sketch(id: spare, name: "Spare", plane: .ground, entities: [])]
        document.features = FeatureGraph(nodes: [FeatureNode(id: FeatureID(), name: "E", kind: .extrude(
            profile: ProfileRef(sketchID: used, entityIDs: [rect], holeEntityIDs: [], seedPoint: SIMD2(10, 5)),
            plane: PlaneRef(source: .sketch(used)), distance: Expr(value: 10),
            symmetric: false, boolean: BooleanIntent(op: .newBody, resolvedTargets: []),
            extraProfiles: []), outputBodyIDs: [BodyID()])])
        return (document, used, spare)
    }

    func testALineInASketchNoFeatureUsesChangesNothingAReplayReads() throws {
        var (document, _, spare) = document()
        let before = try XCTUnwrap(DocumentSession.evalInputsDigest(of: document))
        let index = try XCTUnwrap(document.sketches.firstIndex { $0.id == spare })
        document.sketches[index].entities.append(.line(id: UUID(), a: SIMD2(0, 0), b: SIMD2(5, 5)))
        document.sketches.append(Sketch(id: SketchID(), name: "New", plane: .ground, entities: []))
        XCTAssertEqual(DocumentSession.evalInputsDigest(of: document), before)
    }

    func testAnEditToASketchAFeatureUsesDoes() throws {
        var (document, used, _) = document()
        let before = try XCTUnwrap(DocumentSession.evalInputsDigest(of: document))
        let index = try XCTUnwrap(document.sketches.firstIndex { $0.id == used })
        document.sketches[index].entities.append(.line(id: UUID(), a: SIMD2(0, 0), b: SIMD2(5, 5)))
        XCTAssertNotEqual(DocumentSession.evalInputsDigest(of: document), before)
    }

    func testAChangedFeatureDoes() throws {
        var (document, _, _) = document()
        let before = try XCTUnwrap(DocumentSession.evalInputsDigest(of: document))
        document.features.nodes[0].suppressed.toggle()
        XCTAssertNotEqual(DocumentSession.evalInputsDigest(of: document), before)
    }

    func testTheSameDocumentGivesTheSameDigest() throws {
        let (document, _, _) = document()
        XCTAssertEqual(DocumentSession.evalInputsDigest(of: document), DocumentSession.evalInputsDigest(of: document))
    }
}
