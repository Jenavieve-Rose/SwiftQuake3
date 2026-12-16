// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import Quake3Game

extension FramePlanner {
    /// Adds an entity drawn as one generated surface to the batch (`RB_SurfaceEntity`, `tr_surface.c`).
    ///
    /// Sprites, rails and lightning become points and triangles of the batch, piece by piece, making room as
    /// id's `RB_CHECKOVERFLOW` did. A beam is drawn at once as a pass of its own, as id drew it past `tess`. A
    /// model that failed to load, which id marked with a small axis in OpenGL lines, draws nothing
    /// (`Reference/DIFFERENCES.md`).
    ///
    /// - Parameters:
    ///   - entity: The entity.
    ///   - rendered: The view it belongs to.
    /// - Throws: `EngineError.drop` from drawing a full batch.
    mutating func addEffect(_ entity: RenderEntity, of rendered: RenderedView) throws(EngineError) {
        if entity.type == EffectSurfaces.beam {
            try addBeam(entity)
            return
        }
        var view = EffectSurfaces.View(
            origin: rendered.parameters.origin, axis: rendered.parameters.axis,
            railWidth: Int32(truncatingIfNeeded: worldSettings.railWidth),
            railCoreWidth: Int32(truncatingIfNeeded: worldSettings.railCoreWidth),
            railSegmentLength: worldSettings.railSegmentLength)
        view.isMirror = rendered.parameters.isMirror
        for piece in EffectSurfaces.pieces(of: entity, view: view) {
            try makeRoom(vertices: piece.vertices.count, indexes: piece.indexes.count)
            let first = UInt32(batchVertices.count)
            batchVertices += piece.vertices
            batchIndices += piece.indexes.map { first + $0 }
        }
    }

    /// Draws a beam as a pass of its own: a red strip of six sides, added to what is there (`RB_SurfaceBeam`).
    ///
    /// The pass tests depth but doesn't write it, and culls nothing, because id's strip was drawn with whatever
    /// culling the last material left.
    ///
    /// - Parameter entity: The beam.
    /// - Throws: `EngineError.drop` never in practice; the stage program's maths may throw for a bad wave.
    private mutating func addBeam(_ entity: RenderEntity) throws(EngineError) {
        let strip = EffectSurfaces.beamStrip(of: entity)
        guard let placement = batchPlacement, let handle = batchMaterial, !strip.isEmpty else { return }
        let material = registry[handle]
        let vertexStart = frame.vertices.count
        let indexStart = frame.indices.count
        for point in strip {
            frame.vertices.append(SurfaceVertex(position: point, normal: .zero, colour: [255, 0, 0, 255]))
        }
        for corner in 0..<UInt32(strip.count - 2) {
            frame.indices +=
                corner.isMultiple(of: 2) ? [corner, corner + 1, corner + 2] : [corner + 1, corner, corner + 2]
        }
        let texture = registry.textures.builtIn.white
        var stage = Self.rawStage(texture)
        stage.colour = .exactVertex
        stage.depthTest = .lessOrEqual
        let scene = StageScene(
            time: batchTime, identityLight: identityLight, viewOrigin: placement.viewOrigin,
            worldViewOrigin: placement.worldViewOrigin, entity: placement.entity)
        frame.draws.append(
            StageDraw(
                material: handle, stage: material.stages.count,
                program: try StageProgram(stage, of: material, scene: scene, vertexCount: strip.count),
                key: Self.lightKeys.additive, writesDepth: false, depthTest: .lessOrEqual, culling: .none,
                texture0: texture, texture1: nil, film: nil, vertices: vertexStart..<frame.vertices.count,
                indices: indexStart..<frame.indices.count, transform: placement.transform, view: placement.view,
                hasPolygonOffset: false, depthRange: placement.depthRange))
    }
}
