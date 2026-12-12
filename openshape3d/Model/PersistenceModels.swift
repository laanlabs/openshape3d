//
//  PersistenceModels.swift
//  openshape3d
//

import Foundation
import SwiftData

@Model
final class Project {
    var name: String = "Untitled"
    var createdAt: Date = Date()
    var modifiedAt: Date = Date()
    @Attribute(.externalStorage) var thumbnail: Data?

    @Relationship(deleteRule: .cascade, inverse: \PersistedBody.project)
    var bodies: [PersistedBody] = []

    @Relationship(deleteRule: .cascade, inverse: \PersistedSketch.project)
    var sketches: [PersistedSketch] = []

    @Relationship(deleteRule: .cascade, inverse: \PersistedPlane.project)
    var planes: [PersistedPlane] = []

    /// Construction axes (spec §6.2). Defaulted so pre-axis stores migrate:
    /// an old project loads with none.
    @Relationship(deleteRule: .cascade, inverse: \PersistedAxis.project)
    var axes: [PersistedAxis] = []

    @Relationship(deleteRule: .cascade, inverse: \PersistedImage.project)
    var images: [PersistedImage] = []

    @Relationship(deleteRule: .cascade, inverse: \PersistedSymbol.project)
    var symbols: [PersistedSymbol] = []

    /// Phase D feature graph. Defaulted so pre-Phase-D stores migrate: an old
    /// project loads with an empty graph and renders from its baked
    /// `PersistedBody` meshes until the first parametric edit.
    @Relationship(deleteRule: .cascade, inverse: \PersistedFeature.project)
    var features: [PersistedFeature] = []

    /// Phase D parametric variables. Defaulted so pre-Phase-D stores migrate: an
    /// old project loads with no variables.
    @Relationship(deleteRule: .cascade, inverse: \PersistedVariable.project)
    var variables: [PersistedVariable] = []

    /// Phase D (Tranche 5) feature-graph rollback marker: the number of ACTIVE
    /// (leading) feature nodes. `nil` means all nodes are active (no rollback).
    /// A scalar column, defaulted so pre-Tranche-5 stores migrate without a
    /// `VersionedSchema` (repo convention) — an old project loads with
    /// `rollbackIndex == nil`. Load/save wiring into/out of
    /// `document.features.rollbackIndex` lives in task B1.
    var rollbackIndex: Int? = nil

    /// Store format version, bumped ONLY on a non-additive change to any
    /// persisted payload (the JSON kind/sketch blobs, `MeshBlob`, the brep
    /// blob). Defaulted so every pre-versioning store reads as v1 (repo
    /// convention). A store whose version is NEWER than this build's
    /// `Project.currentFormatVersion` opens for viewing but `save()` refuses
    /// to touch it — an older app must never rewrite (or diff-delete) rows it
    /// can't fully decode. 2026-08-25 review, finding C2.
    var formatVersion: Int = 1

    /// The newest store format this build reads AND writes.
    static let currentFormatVersion = 1

    /// The gallery folder this design sits in (`ProjectFolder.folderID`);
    /// `nil` = the top level. A defaulted scalar rather than a relationship
    /// so pre-folder stores migrate lightly and every existing design lands
    /// in the root — see `ProjectFolder.swift` for why. A folder deletion
    /// deletes its designs, so a dangling ID only ever means a damaged
    /// store; the gallery lists such a design at the root.
    var folderID: UUID? = nil

    /// Items Manager folders (spec §11) as one JSON blob (`[ItemFolder]`);
    /// `nil` = none. A defaulted scalar so old stores migrate lightly.
    var itemFoldersData: Data? = nil
    /// `DesignDocument.deletedFeatureBodyIDs` as a JSON array of UUIDs; nil
    /// when nothing the history produces was deleted.
    var deletedBodyIDsData: Data? = nil

    /// Pinned measurements (spec §16.3) as one JSON blob
    /// (`[PinnedMeasurement]`); `nil` = none. Defaulted, so stores migrate lightly.
    var pinnedMeasurementsData: Data? = nil

    /// Saved drawings (spec §15) as one JSON blob (`[SavedDrawing]`);
    /// `nil` = none. Defaulted, so stores migrate lightly.
    var drawingsData: Data? = nil

    /// The Visualization environment (spec §14) as JSON
    /// (`VisualizationEnvironment`); `nil` = the default. Defaulted, so
    /// stores migrate lightly.
    var visualizationData: Data? = nil

    /// Where this design's versions are kept (`ProjectVersionStore`, spec
    /// §13.3); `nil` until its first version. A restored design keeps it.
    /// Defaulted, so stores migrate lightly.
    var versionsKey: UUID? = nil

    /// Decals (spec §14) as one JSON blob (`[Decal]`, images inside);
    /// `nil` = none. Defaulted, so stores migrate lightly.
    @Attribute(.externalStorage) var decalsData: Data? = nil

    init(name: String) {
        self.name = name
        self.createdAt = Date()
        self.modifiedAt = Date()
    }
}

@Model
final class PersistedBody {
    @Attribute(.unique) var bodyID: UUID = UUID()
    var name: String = "Body"
    /// JSON-encoded Transform3D (tiny).
    var transformData: Data = Data()
    /// JSON-encoded PrimitiveSpec, nil once the body is baked (extruded/booleaned).
    var primitiveData: Data?
    /// Compact binary mesh blob ("OS3D" format) — exactly the RenderMesh buffers.
    @Attribute(.externalStorage) var meshData: Data = Data()
    /// Items Manager visibility (spec §11). Defaulted so pre-A8 stores migrate.
    var isHidden: Bool = false
    /// JSON-encoded BodyMaterialSpec (plan §B15); nil (pre-B15 stores) keeps
    /// the legacy default look.
    var materialData: Data?
    /// JSON-encoded [FaceMaterial] (spec §14 per-face materials); nil when
    /// the body has none, and in every older store.
    var faceMaterialsData: Data? = nil
    /// OCCT BRep blob for bodies built through the B-rep path, so analytic
    /// geometry (round cylinders, boolean composability) survives a reload.
    /// Nil for Euclid-only bodies and every pre-OCCT store — those keep the
    /// persisted render mesh exactly as before.
    @Attribute(.externalStorage) var brepData: Data?
    var project: Project?

    init(bodyID: UUID, name: String, transformData: Data, primitiveData: Data?, meshData: Data) {
        self.bodyID = bodyID
        self.name = name
        self.transformData = transformData
        self.primitiveData = primitiveData
        self.meshData = meshData
    }
}

@Model
final class PersistedSketch {
    @Attribute(.unique) var sketchID: UUID = UUID()
    /// JSON-encoded Sketch (plane + entities, tiny).
    @Attribute(.externalStorage) var sketchData: Data = Data()
    var project: Project?

    init(sketchID: UUID, sketchData: Data) {
        self.sketchID = sketchID
        self.sketchData = sketchData
    }
}

@Model
final class PersistedImage {
    @Attribute(.unique) var imageID: UUID = UUID()
    /// JSON-encoded InsertedImage with the picture blob stripped (tiny);
    /// reassembled with `imageData` on load.
    var infoData: Data = Data()
    /// Original PNG/JPEG bytes exactly as picked.
    @Attribute(.externalStorage) var imageData: Data = Data()
    var project: Project?

    init(imageID: UUID, infoData: Data, imageData: Data) {
        self.imageID = imageID
        self.infoData = infoData
        self.imageData = imageData
    }
}

@Model
final class PersistedSymbol {
    @Attribute(.unique) var symbolID: UUID = UUID()
    /// JSON-encoded Symbol (entities in symbol-local coordinates).
    @Attribute(.externalStorage) var symbolData: Data = Data()
    var project: Project?

    init(symbolID: UUID, symbolData: Data) {
        self.symbolID = symbolID
        self.symbolData = symbolData
    }
}

@Model
final class PersistedPlane {
    @Attribute(.unique) var planeID: UUID = UUID()
    /// JSON-encoded ConstructionPlane (tiny).
    var planeData: Data = Data()
    var project: Project?

    init(planeID: UUID, planeData: Data) {
        self.planeID = planeID
        self.planeData = planeData
    }
}

/// A construction axis (spec §6.2), persisted.
///
/// All properties are defaulted and the `Project` relationship is optional so
/// stores written before axes existed migrate without a `VersionedSchema` —
/// the same route `PersistedFeature` and `PersistedVariable` took.
@Model
final class PersistedAxis {
    @Attribute(.unique) var axisID: UUID = UUID()
    /// JSON-encoded ConstructionAxis (tiny).
    var axisData: Data = Data()
    var project: Project?

    init(axisID: UUID, axisData: Data) {
        self.axisID = axisID
        self.axisData = axisData
    }
}

/// One node of the Phase D feature graph (`FeatureNode`), persisted.
///
/// All properties are defaulted so pre-Phase-D stores migrate without a
/// `VersionedSchema` (repo convention). `kindData` is the JSON-encoded
/// `FeatureKind` and `outputBodyIDData` the JSON-encoded `[BodyID]`; both are
/// produced/consumed by `encodeFeature`/`decodeFeature` below. `orderIndex`
/// records the node's position in `FeatureGraph.nodes` so replay order survives
/// a store round-trip (SwiftData relationships are unordered).
@Model
final class PersistedFeature {
    @Attribute(.unique) var featureID: UUID = UUID()
    var orderIndex: Int = 0
    var name: String = "Feature"
    var suppressed: Bool = false
    /// JSON-encoded `FeatureKind`.
    @Attribute(.externalStorage) var kindData: Data = Data()
    /// JSON-encoded `[BodyID]` (the node's minted-once output body IDs).
    var outputBodyIDData: Data = Data()
    var project: Project?

    init(featureID: UUID,
         orderIndex: Int,
         name: String,
         suppressed: Bool,
         kindData: Data,
         outputBodyIDData: Data) {
        self.featureID = featureID
        self.orderIndex = orderIndex
        self.name = name
        self.suppressed = suppressed
        self.kindData = kindData
        self.outputBodyIDData = outputBodyIDData
    }
}

/// One Phase D parametric `Variable`, persisted.
///
/// All properties are defaulted so pre-Phase-D stores migrate without a
/// `VersionedSchema` (repo convention). Columns map directly to `Variable`'s
/// fields (no JSON blob needed); `orderIndex` records the variable's position in
/// `DesignDocument.variables` so creation order — which drives resolution —
/// survives a store round-trip (SwiftData relationships are unordered).
@Model
final class PersistedVariable {
    @Attribute(.unique) var variableID: UUID = UUID()
    var orderIndex: Int = 0
    var name: String = ""
    var expression: String = ""
    var value: Double = 0
    var project: Project?

    init(variableID: UUID,
         orderIndex: Int,
         name: String,
         expression: String,
         value: Double) {
        self.variableID = variableID
        self.orderIndex = orderIndex
        self.name = name
        self.expression = expression
        self.value = value
    }
}

// MARK: - Variable encode/decode helpers
//
// Free functions bridging `Variable` (A1 model) <-> `PersistedVariable`. Called
// by `DocumentSession.save`/`load` (wired in task B1). Per-column, no JSON blob:
// id/name/expression/value map directly. Context insertion + `project` wiring are
// the caller's job (mirrors `DocumentSession.save`'s PersistedFeature path).

/// Build a fresh `PersistedVariable` from a `Variable`. `orderIndex` is the
/// variable's position in `DesignDocument.variables`.
func encodeVariable(_ v: Variable, orderIndex: Int) -> PersistedVariable {
    PersistedVariable(
        variableID: v.id.raw,
        orderIndex: orderIndex,
        name: v.name,
        expression: v.expression,
        value: v.value
    )
}

/// Rebuild a `Variable` from a persisted row.
func decodeVariable(_ pv: PersistedVariable) -> Variable {
    Variable(
        id: VariableID(raw: pv.variableID),
        name: pv.name,
        expression: pv.expression,
        value: pv.value
    )
}

// MARK: - Feature encode/decode helpers
//
// Free functions bridging `FeatureNode` (B1 graph model) <-> `PersistedFeature`.
// Called by `DocumentSession.save`/`load` (wired in a later step). The pure JSON
// helpers are `nonisolated` so they can be exercised off the main actor and unit
// tested without touching SwiftData.

/// JSON-encode a `FeatureKind`; `Data()` on failure (empty decodes back to nil).
nonisolated func encodeFeatureKind(_ kind: FeatureKind) -> Data {
    (try? JSONEncoder().encode(kind)) ?? Data()
}

/// JSON-encode a `FeatureKind`, or nil when it cannot be encoded (a
/// non-finite number, say). `save()` uses this one: writing the empty blob
/// `encodeFeatureKind` falls back to would replace a good stored feature
/// with one that no longer decodes.
nonisolated func tryEncodeFeatureKind(_ kind: FeatureKind) -> Data? {
    try? JSONEncoder().encode(kind)
}

/// JSON-encode a node's `[BodyID]`, or nil on failure.
nonisolated func tryEncodeBodyIDs(_ ids: [BodyID]) -> Data? {
    try? JSONEncoder().encode(ids)
}

/// A feature row this build could not decode, and where it sat among the
/// rows it could: `liveBefore` readable features came before it.
nonisolated struct UnreadableFeatureSlot: Equatable, Sendable {
    var id: UUID
    var liveBefore: Int
    /// It sat inside the active prefix the rollback marker counts.
    var beforeMarker: Bool
}

/// Row order for the feature table when some rows could not be read.
///
/// `load()` leaves unreadable rows out of the graph and lowers the rollback
/// marker by the number that sat before it. Saving the readable nodes as
/// 0..<n with that lowered marker would give two rows the same index and
/// leave the marker short for a build that can read every row. This keeps
/// each unreadable row in its place and counts it back into the marker.
nonisolated enum FeatureRowOrder {
    static func assign(
        liveCount: Int, marker: Int?, unreadable: [UnreadableFeatureSlot]
    ) -> (live: [Int], unreadable: [UUID: Int], marker: Int?) {
        let slots = unreadable.sorted { $0.liveBefore < $1.liveBefore }
        var live: [Int] = []
        var held: [UUID: Int] = [:]
        var next = 0
        var cursor = 0
        for position in 0...max(0, liveCount) {
            while cursor < slots.count, min(max(0, slots[cursor].liveBefore), liveCount) == position {
                held[slots[cursor].id] = next
                next += 1
                cursor += 1
            }
            if position < liveCount {
                live.append(next)
                next += 1
            }
        }
        let stored = marker.map { marker in
            marker + slots.filter {
                $0.liveBefore < marker || ($0.liveBefore == marker && $0.beforeMarker)
            }.count
        }
        return (live, held, stored)
    }
}

/// JSON-decode a `FeatureKind`; nil if the blob is empty/corrupt.
nonisolated func decodeFeatureKind(_ data: Data) -> FeatureKind? {
    try? JSONDecoder().decode(FeatureKind.self, from: data)
}

/// JSON-encode a node's `[BodyID]`; `Data()` on failure.
nonisolated func encodeBodyIDs(_ ids: [BodyID]) -> Data {
    (try? JSONEncoder().encode(ids)) ?? Data()
}

/// JSON-decode `[BodyID]`; nil if the blob is empty/corrupt (caller uses `?? []`).
nonisolated func decodeBodyIDs(_ data: Data) -> [BodyID]? {
    try? JSONDecoder().decode([BodyID].self, from: data)
}

/// Build a fresh `PersistedFeature` from a graph node. `orderIndex` is the node's
/// position in `FeatureGraph.nodes`. Context insertion + `project` wiring are the
/// caller's job (mirrors `DocumentSession.save`'s PersistedBody path).
func encodeFeature(_ node: FeatureNode, orderIndex: Int) -> PersistedFeature {
    PersistedFeature(
        featureID: node.id.raw,
        orderIndex: orderIndex,
        name: node.name,
        suppressed: node.suppressed,
        kindData: encodeFeatureKind(node.kind),
        outputBodyIDData: encodeBodyIDs(node.outputBodyIDs)
    )
}

/// Rebuild a `FeatureNode` from a persisted row; nil if the kind blob won't
/// decode (a broken/forward-incompatible node is skipped rather than crashing).
func decodeFeature(_ pf: PersistedFeature) -> FeatureNode? {
    guard let kind = decodeFeatureKind(pf.kindData) else { return nil }
    return FeatureNode(
        id: FeatureID(raw: pf.featureID),
        name: pf.name,
        kind: kind,
        suppressed: pf.suppressed,
        outputBodyIDs: decodeBodyIDs(pf.outputBodyIDData) ?? []
    )
}
