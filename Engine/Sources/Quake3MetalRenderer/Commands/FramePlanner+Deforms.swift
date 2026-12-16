// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Game

extension FramePlanner {
    /// Runs a batch's deforms that must run on the CPU, and packs the rest for the GPU (the start of
    /// `RB_StageIteratorGeneric`, `tr_shade.c`, which calls `RB_DeformTessGeometry`).
    ///
    /// Deforms up to the last that rebuilds quads (sprites, long sprites, text) run here, in id's order, on the
    /// batch's vertices and indexes; the rest move each vertex on its own and are left to the deform kernel.
    ///
    /// - Parameters:
    ///   - material: The batch's material.
    ///   - placement: The batch's placement, whose deform scene is used at the batch's time.
    /// - Returns: The deforms for the kernel, or `nil` when none is left for it.
    /// - Throws: `EngineError.drop` with id's message for a wave without a table.
    mutating func runDeforms(_ material: Material, placement: BatchPlacement) throws(EngineError) -> DeformProgram? {
        let deforms = material.deforms
        guard !deforms.isEmpty else { return nil }
        var scene = placement.deform
        scene.time = batchTime
        let split = DeformMaths.cpuCount(deforms)
        if split > 0 {
            try DeformMaths.deform(
                &batchVertices, indexes: &batchIndices, deforms: deforms[..<split], material: material.name,
                scene: scene, notices: &frame.notices)
        }
        guard split < deforms.count else { return nil }
        return try DeformProgram(
            deforms[split...], material: material.name, scene: scene, vertexCount: batchVertices.count)
    }

    /// Returns what deforms read about a view and the entity being drawn in it.
    ///
    /// - Parameters:
    ///   - rendered: The view.
    ///   - orientation: The entity's place, or the world's.
    ///   - entity: The entity, or `nil` for the world.
    ///   - lightDirection: The direction the entity's light comes from, in its space.
    /// - Returns: The scene, its time still the view's; the batch sets its own.
    static func deformScene(
        _ rendered: RenderedView, orientation: Orientation, entity: RenderEntity?, lightDirection: Vector3
    ) -> DeformScene {
        var scene = DeformScene(time: 0, viewTime: rendered.view.time)
        scene.viewAxis = rendered.parameters.axis
        scene.isMirror = rendered.parameters.isMirror
        scene.entityAxis = orientation.axis
        scene.entityOrigin = orientation.origin
        scene.texts = rendered.view.text
        if let entity {
            scene.isWorld = false
            scene.hasUnnormalisedAxes = entity.hasUnnormalisedAxes != 0
            scene.shadowPlane = entity.shadowPlane
            scene.lightDirection = lightDirection
        }
        return scene
    }
}
