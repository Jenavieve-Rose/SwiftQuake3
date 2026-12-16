// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import Quake3Game

/// A model surface's points for one moment of an entity, blended between two frames (`LerpMeshVertexes`,
/// `tr_surface.c`).
///
/// The back end makes one for each model surface it draws; tests compare its numbers with id's to the bit.
///
/// ```swift
/// let blended = MeshPoints(surface, entity: entity)
/// blended.positions[0]  // the first point, in the entity's space
/// ```
struct MeshPoints {
    /// Each point's position in the entity's space.
    let positions: [Vector3]

    /// Each point's normal, of about unit length.
    let normals: [Vector3]

    /// Blends a surface's points between the entity's two frames.
    ///
    /// The fraction toward the old frame is the entity's `backlerp`, or 0 when both frames are the same. With
    /// none, the new frame's points are copied and their normals decoded. Otherwise every position and normal
    /// is `old × backlerp + new × (1 − backlerp)`, and the normals are made unit length again with id's fast
    /// approximation. The scales are worked out in double and kept as floats, as id's C did.
    ///
    /// - Parameters:
    ///   - surface: The surface, of the level being drawn.
    ///   - entity: The entity, its frames already checked by the front end.
    init(_ surface: ModelSurface, entity: RenderEntity) {
        let backLerp = entity.oldFrame == entity.frame ? 0 : entity.backLerp
        // MD3_XYZ_SCALE is the double (1.0/64).
        let newPositionScale = Float(1.0 / 64 * (1.0 - Double(backLerp)))
        let newNormalScale = Float(1.0 - Double(backLerp))
        let newFrame = surface.vertices(inFrame: Int(entity.frame))
        guard backLerp != 0 else {
            positions = newFrame.map { Vector3($0.packedPosition) * newPositionScale }
            normals = newFrame.map(\.normal)
            return
        }
        let oldFrame = surface.vertices(inFrame: Int(entity.oldFrame))
        let oldPositionScale = Float(1.0 / 64 * Double(backLerp))
        var positions: [Vector3] = []
        var normals: [Vector3] = []
        positions.reserveCapacity(newFrame.count)
        normals.reserveCapacity(newFrame.count)
        for (old, new) in zip(oldFrame, newFrame) {
            let oldPart = Vector3(old.packedPosition) * oldPositionScale
            let newPart = Vector3(new.packedPosition) * newPositionScale
            positions.append(oldPart + newPart)
            let oldNormal = old.normal * backLerp
            let newNormal = new.normal * newNormalScale
            normals.append((oldNormal + newNormal).approximatelyNormalized)
        }
        self.positions = positions
        self.normals = normals
    }
}

extension FramePlanner {
    /// Adds a model surface's triangles to the batch, blended for its entity (`RB_SurfaceMesh`, `tr_surface.c`).
    ///
    /// id never wrote a model point's colour, so each keeps what the arrays held before; here every point is
    /// white.
    ///
    /// - Parameters:
    ///   - surface: The surface, of the level the front end chose.
    ///   - entity: The entity, as the front end left it.
    /// - Throws: `EngineError.drop` when the surface alone is larger than a batch, or from drawing a full batch.
    mutating func addMesh(_ surface: ModelSurface, entity: RenderEntity) throws(EngineError) {
        try makeRoom(vertices: surface.vertexCount, indexes: surface.indexes.count)
        let points = MeshPoints(surface, entity: entity)
        let first = UInt32(batchVertices.count)
        for index in 0..<surface.vertexCount {
            batchVertices.append(
                SurfaceVertex(
                    position: points.positions[index], normal: points.normals[index],
                    texture: surface.textureCoordinates[index], colour: [255, 255, 255, 255]))
        }
        for index in surface.indexes { batchIndices.append(first + UInt32(index)) }
    }
}
